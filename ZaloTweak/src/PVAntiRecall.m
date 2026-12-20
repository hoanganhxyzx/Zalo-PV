#import "PVAntiRecall.h"
#import "PVBook.h"
#import "PVBookUI.h"
#import "PVLog.h"
#import <objc/runtime.h>
#import <objc/message.h>

@interface NSObject (PVRecallSel)
- (BOOL)isMessageUndoOrDelete;
@end

NSString *const PVRecallKeyEnabled = @"pvrc.enabled";
NSString *const PVRecallDidChange = @"PVRecallDidChange";

static const NSTimeInterval kCacheAge = 48 * 3600;
static const NSUInteger kCacheMax = 4000, kArchiveMax = 1500;

static id PVKV(id o, NSString *k) {
    if (!o) return nil;
    @try { return [o valueForKey:k]; } @catch (NSException *e) { return nil; }
}
static NSString *PVStr(id o, NSString *k) { id v = PVKV(o, k); return [v isKindOfClass:NSString.class] ? v : nil; }
static long long PVLL(id o, NSString *k) { id v = PVKV(o, k); return [v respondsToSelector:@selector(longLongValue)] ? [v longLongValue] : 0; }

/// "Tin nhắn đã được thu hồi" and similar texts are not originals.
static BOOL PVIsPlaceholder(NSString *s) {
    if (s.length == 0) return YES;
    NSString *f = PVBookFold(s);
    return s.length < 60 && ([f containsString:@"thu hoi"] || [f containsString:@"recalled"] || [f containsString:@"da xoa"]);
}

@interface PVAntiRecall ()
+ (void)showRecord:(NSDictionary *)r from:(UIViewController *)vc source:(UIView *)src;
@end

static NSString *gMyUid;

/// In a 1-1 chat the thread id is the other person: a message from them
/// tells us our own id (its tuid).
static void PVLearnMe(id e) {
    if ([PVKV(e, @"isGroup") boolValue]) return;
    NSString *thread = PVStr(e, @"threadId"), *fuid = PVStr(e, @"fuid"), *tuid = PVStr(e, @"tuid");
    if (thread.length && [fuid isEqualToString:thread] && tuid.length && ![tuid isEqualToString:gMyUid]) {
        gMyUid = tuid;
        [NSUserDefaults.standardUserDefaults setObject:tuid forKey:@"pvrc.me"];
    }
}

static BOOL PVIsMine(id e) {
    if ([PVKV(e, @"_isRecallDelByMySelf") boolValue]) return YES;
    NSString *fuid = PVStr(e, @"fuid"), *thread = PVStr(e, @"threadId");
    if (gMyUid.length && [fuid isEqualToString:gMyUid]) return YES;
    if (![PVKV(e, @"isGroup") boolValue] && fuid.length && thread.length && ![fuid isEqualToString:thread]) return YES;
    return NO;
}

static BOOL PVIsRecalled(id e) {
    if (PVLL(e, @"_recallTime") > 0) return YES;
    if ([e respondsToSelector:@selector(isMessageUndoOrDelete)]) {
        @try { if (((BOOL (*)(id, SEL))objc_msgSend)(e, @selector(isMessageUndoOrDelete))) return YES; } @catch (NSException *x) {}
    }
    return NO;
}

@implementation PVAntiRecall {
    NSMutableDictionary<NSString *, NSDictionary *> *_cache;   // gid → message snapshot
    NSMutableArray<NSDictionary *> *_records;
    dispatch_queue_t _io;
    BOOL _cacheDirty, _saveQueued;
}

+ (instancetype)shared {
    static PVAntiRecall *r; static dispatch_once_t once;
    dispatch_once(&once, ^{ r = [PVAntiRecall new]; });
    return r;
}

- (NSURL *)dir {
    NSURL *docs = [NSFileManager.defaultManager URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject;
    NSURL *d = [docs URLByAppendingPathComponent:@"PVBusiness" isDirectory:YES];
    [NSFileManager.defaultManager createDirectoryAtURL:d withIntermediateDirectories:YES attributes:nil error:nil];
    return d;
}

- (void)start {
    [NSUserDefaults.standardUserDefaults registerDefaults:@{ PVRecallKeyEnabled: @YES }];
    gMyUid = [NSUserDefaults.standardUserDefaults stringForKey:@"pvrc.me"];
    _io = dispatch_queue_create("pv.recall", DISPATCH_QUEUE_SERIAL);
    NSData *c = [NSData dataWithContentsOfURL:[self.dir URLByAppendingPathComponent:@"recall-cache.json"]];
    NSDictionary *cd = c ? [NSJSONSerialization JSONObjectWithData:c options:0 error:nil] : nil;
    _cache = [cd isKindOfClass:NSDictionary.class] ? [cd mutableCopy] : [NSMutableDictionary dictionary];
    NSData *a = [NSData dataWithContentsOfURL:[self.dir URLByAppendingPathComponent:@"recalled.json"]];
    NSArray *ad = a ? [NSJSONSerialization JSONObjectWithData:a options:NSJSONReadingMutableContainers error:nil] : nil;
    _records = [ad isKindOfClass:NSArray.class] ? [ad mutableCopy] : [NSMutableArray array];
    [self prune];
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:nil
                                                usingBlock:^(NSNotification *n) { [self flush]; }];
}

- (BOOL)enabled { return [NSUserDefaults.standardUserDefaults boolForKey:PVRecallKeyEnabled]; }

- (void)prune {
    double cutoff = NSDate.date.timeIntervalSince1970 - kCacheAge;
    @synchronized (self) {
        NSMutableArray *old = [NSMutableArray array];
        [_cache enumerateKeysAndObjectsUsingBlock:^(NSString *k, NSDictionary *v, BOOL *stop) {
            if ([v[@"seen"] doubleValue] < cutoff) [old addObject:k];
        }];
        [_cache removeObjectsForKeys:old];
        if (_cache.count > kCacheMax) {
            NSArray *keys = [_cache keysSortedByValueUsingComparator:^NSComparisonResult(NSDictionary *x, NSDictionary *y) { return [x[@"seen"] compare:y[@"seen"]]; }];
            [_cache removeObjectsForKeys:[keys subarrayWithRange:NSMakeRange(0, _cache.count - kCacheMax)]];
        }
    }
}

- (void)scheduleSave {
    @synchronized (self) { if (_saveQueued) return; _saveQueued = YES; }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), _io, ^{ [self flush]; });
}

- (void)flush {
    NSData *c, *a;
    @synchronized (self) {
        _saveQueued = NO;
        c = [NSJSONSerialization dataWithJSONObject:_cache options:0 error:nil];
        a = [NSJSONSerialization dataWithJSONObject:_records options:0 error:nil];
    }
    NSDataWritingOptions o = NSDataWritingAtomic | NSDataWritingFileProtectionCompleteUntilFirstUserAuthentication;
    [c writeToURL:[self.dir URLByAppendingPathComponent:@"recall-cache.json"] options:o error:nil];
    [a writeToURL:[self.dir URLByAppendingPathComponent:@"recalled.json"] options:o error:nil];
}

static NSString *PVGidKey(long long gid) { return [NSString stringWithFormat:@"%lld", gid]; }

- (NSDictionary *)snapshot:(id)e text:(NSString *)text {
    NSString *thread = PVStr(e, @"threadId") ?: @"";
    NSNumber *group = PVKV(e, @"isGroup") ?: @NO;
    return @{ @"gid": @(PVLL(e, @"globalId")), @"thread": thread, @"fuid": PVStr(e, @"fuid") ?: @"",
              @"name": PVStr(e, @"displayname") ?: @"", @"text": text ?: @"", @"type": @(PVLL(e, @"_messagetype")),
              @"group": group, @"ts": PVKV(e, @"ts") ?: @0, @"seen": @(NSDate.date.timeIntervalSince1970) };
}

- (void)noteIncoming:(id)e {
    if (!self.enabled || !e) return;
    PVLearnMe(e);
    if (PVIsMine(e)) return;
    long long gid = PVLL(e, @"globalId");
    NSString *text = PVStr(e, @"message");
    if (gid <= 0 || PVIsPlaceholder(text)) { PVLog(@"recall: incoming gid=%lld skipped (no text)", gid); return; }
    NSDictionary *s = [self snapshot:e text:text];
    @synchronized (self) { _cache[PVGidKey(gid)] = s; }
    [self scheduleSave];
}

- (void)noteSeen:(id)e {
    if (!self.enabled || !e) return;
    long long gid = PVLL(e, @"globalId");
    if (gid <= 0) return;
    PVLearnMe(e);
    NSString *key = PVGidKey(gid);
    NSDictionary *cached;
    @synchronized (self) { cached = _cache[key]; }
    if (PVIsRecalled(e)) {
        if (cached && !PVIsMine(e)) [self file:cached];
        return;
    }
    if (cached || PVIsMine(e)) return;
    NSString *text = PVStr(e, @"message");
    if (PVIsPlaceholder(text)) return;
    NSUInteger n;
    @synchronized (self) { _cache[key] = [self snapshot:e text:text]; n = _cache.count; }
    if (n % 25 == 1) PVLog(@"recall: %lu messages kept (latest gid=%lld)", (unsigned long)n, gid);
    [self scheduleSave];
}

- (void)file:(NSDictionary *)snap {
    long long gid = [snap[@"gid"] longLongValue];
    if (gid <= 0 || PVIsPlaceholder(snap[@"text"])) return;
    BOOL added = NO;
    @synchronized (self) {
        for (NSDictionary *r in _records) if ([r[@"gid"] longLongValue] == gid) return;
        NSMutableDictionary *r = [snap mutableCopy];
        r[@"recalledAt"] = @(NSDate.date.timeIntervalSince1970);
        [r removeObjectForKey:@"seen"];
        [_records insertObject:r atIndex:0];
        if (_records.count > kArchiveMax) [_records removeObjectsInRange:NSMakeRange(kArchiveMax, _records.count - kArchiveMax)];
        added = YES;
    }
    if (!added) return;
    PVLog(@"recall: kept message %lld from %@", gid, snap[@"name"]);
    [self scheduleSave];
    dispatch_async(dispatch_get_main_queue(), ^{ [NSNotificationCenter.defaultCenter postNotificationName:PVRecallDidChange object:self]; });
}

- (void)noteRecallOfEntity:(id)e original:(NSString *)text {
    if (!self.enabled || !e) return;
    long long gid = PVLL(e, @"globalId");
    NSDictionary *cached;
    @synchronized (self) { cached = gid > 0 ? _cache[PVGidKey(gid)] : nil; }
    PVLog(@"recall: entity gid=%lld mine=%d cached=%d", gid, PVIsMine(e), cached != nil);
    if (PVIsMine(e) || gid <= 0) return;   // our own recall
    if (cached) { [self file:cached]; return; }
    if (PVIsPlaceholder(text)) text = PVStr(e, @"_originTextRecallMsg");
    if (PVIsPlaceholder(text)) text = PVStr(e, @"message");
    if (!PVIsPlaceholder(text)) [self file:[self snapshot:e text:text]];
}

- (void)noteRecallOperation:(id)op from:(NSString *)where {
    if (!self.enabled || !op) return;
    NSString *by = PVStr(op, @"fromUID");
    for (NSString *k in @[ @"orgMessageID", @"messageID" ]) {
        long long gid = PVLL(PVKV(op, k), @"globalId");
        NSDictionary *cached;
        @synchronized (self) { cached = gid > 0 ? _cache[PVGidKey(gid)] : nil; }
        PVLog(@"recall: %@ %@=%lld from=%@ cached=%d", where, k, gid, by, cached != nil);
        if (!cached) continue;
        if (by.length && [cached[@"fuid"] length] && ![by isEqualToString:cached[@"fuid"]]) continue;
        [self file:cached];
    }
}

- (void)noteRecallOfGlobalId:(long long)gid byEntity:(id)u {
    if (!self.enabled || gid <= 0) return;
    NSDictionary *cached;
    @synchronized (self) { cached = _cache[PVGidKey(gid)]; }
    PVLog(@"recall: updateDBUndo gid=%lld cached=%d", gid, cached != nil);
    if (!cached) return;
    NSString *by = PVStr(u, @"fuid");
    if (by.length && [cached[@"fuid"] length] && ![by isEqualToString:cached[@"fuid"]]) return;   // not the sender's recall
    [self file:cached];
}

- (NSArray *)records { @synchronized (self) { return [_records copy]; } }
- (NSDictionary *)recordForGlobalId:(long long)gid {
    if (gid <= 0) return nil;
    @synchronized (self) { for (NSDictionary *r in _records) if ([r[@"gid"] longLongValue] == gid) return r; }
    return nil;
}
- (void)removeRecord:(NSDictionary *)r {
    @synchronized (self) { [_records removeObject:(id)r]; }
    [self scheduleSave];
    [NSNotificationCenter.defaultCenter postNotificationName:PVRecallDidChange object:self];
}
- (void)clear {
    @synchronized (self) { [_records removeAllObjects]; [_cache removeAllObjects]; }
    [self scheduleSave];
    [NSNotificationCenter.defaultCenter postNotificationName:PVRecallDidChange object:self];
}

#pragma mark - Showing it

/// Media messages carry JSON; show a label and any link instead of raw JSON.
+ (NSString *)previewOf:(NSDictionary *)r {
    NSString *t = r[@"text"];
    if ([t hasPrefix:@"{"] || [t hasPrefix:@"["]) {
        id j = [NSJSONSerialization JSONObjectWithData:[t dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
        if ([j isKindOfClass:NSDictionary.class]) {
            for (NSString *k in @[ @"title", @"description", @"msg", @"caption" ])
                if ([j[k] isKindOfClass:NSString.class] && [j[k] length]) return [@"[Đa phương tiện] " stringByAppendingString:j[k]];
        }
        return @"[Ảnh, video, sticker hoặc tệp]";
    }
    return t;
}

static NSURL *PVFirstLink(NSString *s) {
    NSDataDetector *d = [NSDataDetector dataDetectorWithTypes:NSTextCheckingTypeLink error:nil];
    NSTextCheckingResult *m = [d firstMatchInString:s ?: @"" options:0 range:NSMakeRange(0, s.length)];
    return m.URL;
}

static char kLabelKey, kLinesKey, kTapKey;

static UILabel *PVFindPlaceholderLabel(UIView *v, int depth) {
    if ([v isKindOfClass:UILabel.class] && PVIsPlaceholder(((UILabel *)v).text) && ((UILabel *)v).text.length) return (UILabel *)v;
    if (depth > 6) return nil;
    for (UIView *s in v.subviews) { UILabel *l = PVFindPlaceholderLabel(s, depth + 1); if (l) return l; }
    return nil;
}

static char kItemKey;
- (void)noteCell:(UIView *)cell item:(id)item {
    id e = PVKV(item, @"chatEntity");
    objc_setAssociatedObject(cell, &kItemKey, e, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [self noteSeen:e];
}

static id PVCellEntity(UIView *cell) {
    id e = PVKV(cell, @"chatItem");
    return e ?: objc_getAssociatedObject(cell, &kItemKey);
}

- (void)decorateCell:(UIView *)cell {
    if (!self.enabled) return;
    id e = PVCellEntity(cell);
    if (!e || !PVIsRecalled(e)) return;
    NSDictionary *r = [self recordForGlobalId:PVLL(e, @"globalId")];
    if (!r) { [self noteSeen:e]; r = [self recordForGlobalId:PVLL(e, @"globalId")]; }
    if (!r) {
        static NSMutableSet *logged; if (!logged) logged = [NSMutableSet set];
        NSNumber *g = @(PVLL(e, @"globalId"));
        if (![logged containsObject:g]) { [logged addObject:g]; PVLog(@"recall: recalled cell gid=%@ but no copy kept", g); }
        return;
    }
    NSString *line = [@"↩︎ Đã thu hồi: " stringByAppendingString:[[PVAntiRecall previewOf:r] stringByReplacingOccurrencesOfString:@"\n" withString:@" "]];
    UILabel *l = objc_getAssociatedObject(cell, &kLabelKey);
    if (!l || ![l isDescendantOfView:cell]) {
        id own = PVKV(cell, @"internalLabel");
        l = [own isKindOfClass:UILabel.class] && PVIsPlaceholder(((UILabel *)own).text) ? own : PVFindPlaceholderLabel(cell, 0);
        if (!l) { PVLog(@"recall: no placeholder label in %@", NSStringFromClass(cell.class)); return; }
        objc_setAssociatedObject(cell, &kLabelKey, l, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(cell, &kLinesKey, @(l.numberOfLines), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if ([l.text isEqualToString:line]) return;
    UIFont *f = l.font ?: [UIFont systemFontOfSize:16];
    l.attributedText = [[NSAttributedString alloc] initWithString:line attributes:@{
        NSFontAttributeName: [UIFont systemFontOfSize:f.pointSize weight:UIFontWeightSemibold],
        NSForegroundColorAttributeName: PVBizOrange() }];
    l.numberOfLines = 1;
    l.lineBreakMode = NSLineBreakByTruncatingTail;
    if (!objc_getAssociatedObject(cell, &kTapKey)) {
        UITapGestureRecognizer *g = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(cellTapped:)];
        g.cancelsTouchesInView = NO;
        [cell addGestureRecognizer:g];
        objc_setAssociatedObject(cell, &kTapKey, g, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

- (void)restoreCell:(UIView *)cell {
    UILabel *l = objc_getAssociatedObject(cell, &kLabelKey);
    if (!l) return;
    NSNumber *n = objc_getAssociatedObject(cell, &kLinesKey);
    if (n) l.numberOfLines = n.integerValue;
    objc_setAssociatedObject(cell, &kLabelKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

- (void)cellTapped:(UITapGestureRecognizer *)g {
    id e = PVCellEntity(g.view);
    if (!PVIsRecalled(e)) return;
    NSDictionary *r = [self recordForGlobalId:PVLL(e, @"globalId")];
    if (r) [PVAntiRecall showRecord:r from:PVBizTop() source:g.view];
}

+ (UIViewController *)archiveController { return [NSClassFromString(@"PVRecallController") new]; }

+ (void)showRecord:(NSDictionary *)r from:(UIViewController *)vc source:(UIView *)src {
    NSDateFormatter *f = [NSDateFormatter new];
    f.dateFormat = @"HH:mm dd/MM/yyyy";
    NSString *when = [f stringFromDate:[NSDate dateWithTimeIntervalSince1970:[r[@"recalledAt"] doubleValue]]];
    NSString *who = [r[@"name"] length] ? r[@"name"] : @"Người gửi";
    UIAlertController *a = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:@"%@ đã thu hồi lúc %@", who, when]
                                                               message:[PVAntiRecall previewOf:r] preferredStyle:UIAlertControllerStyleAlert];
    NSString *raw = r[@"text"];
    [a addAction:[UIAlertAction actionWithTitle:@"Chép nội dung" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        UIPasteboard.generalPasteboard.string = raw; [PVBookUI toast:@"Đã chép"];
    }]];
    NSURL *link = PVFirstLink(raw);
    if (link) [a addAction:[UIAlertAction actionWithTitle:@"Mở liên kết / ảnh" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        [UIApplication.sharedApplication openURL:link options:@{} completionHandler:nil];
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Đóng" style:UIAlertActionStyleCancel handler:nil]];
    [vc presentViewController:a animated:YES completion:nil];
}
@end

#pragma mark - Archive screen

@interface PVRecallController : UITableViewController <UISearchResultsUpdating>
@end
@implementation PVRecallController { NSArray *_shown; UISearchController *_search; }
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Chống thu hồi";
    self.view.tintColor = PVBizOrange();
    _search = [[UISearchController alloc] initWithSearchResultsController:nil];
    _search.searchResultsUpdater = self;
    _search.obscuresBackgroundDuringPresentation = NO;
    _search.searchBar.placeholder = @"Tìm theo tên hoặc nội dung";
    self.navigationItem.searchController = _search;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Xoá hết" style:UIBarButtonItemStylePlain target:self action:@selector(clearAll)];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(reload) name:PVRecallDidChange object:nil];
    [self reload];
}
- (void)updateSearchResultsForSearchController:(UISearchController *)s { [self reload]; }
- (void)reload {
    NSString *q = PVBookFold(_search.searchBar.text);
    NSMutableArray *out = [NSMutableArray array];
    for (NSDictionary *r in PVAntiRecall.shared.records)
        if (!q.length || [PVBookFold([NSString stringWithFormat:@"%@ %@", r[@"name"], r[@"text"]]) containsString:q]) [out addObject:r];
    _shown = out;
    [self.tableView reloadData];
}
- (void)clearAll {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Xoá toàn bộ tin đã lưu?" message:@"Tin trong Zalo không bị ảnh hưởng." preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Huỷ" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Xoá hết" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) { [PVAntiRecall.shared clear]; }]];
    [self presentViewController:a animated:YES completion:nil];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t { return 2; }
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return s == 0 ? 1 : MAX(1, (NSInteger)_shown.count); }
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s { return s == 1 ? [NSString stringWithFormat:@"Tin đã bị thu hồi (%lu)", (unsigned long)_shown.count] : nil; }
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s {
    return s == 0 ? @"Zalo PV giữ bản sao tin nhận được trong 48 giờ. Khi người gửi thu hồi, nội dung gốc hiện màu cam ngay trong khung chat (chạm để xem đủ) và được lưu ở danh sách dưới. Tin bạn tự thu hồi không lưu. Tin đến lúc Zalo đang tắt hẳn có thể không giữ được." : nil;
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    c.textLabel.font = [UIFont systemFontOfSize:18 weight:UIFontWeightSemibold];
    c.detailTextLabel.font = [UIFont systemFontOfSize:16];
    c.detailTextLabel.numberOfLines = 3;
    c.detailTextLabel.textColor = UIColor.secondaryLabelColor;
    c.imageView.tintColor = PVBizOrange();
    if (ip.section == 0) {
        UISwitch *sw = [UISwitch new]; sw.onTintColor = PVBizOrange();
        sw.on = PVAntiRecall.shared.enabled;
        [sw addTarget:self action:@selector(toggled:) forControlEvents:UIControlEventValueChanged];
        c.accessoryView = sw; c.selectionStyle = UITableViewCellSelectionStyleNone;
        c.textLabel.text = @"Chống thu hồi tin nhắn";
        c.imageView.image = [UIImage systemImageNamed:@"arrow.uturn.backward.circle.fill"];
        return c;
    }
    if (!_shown.count) {
        c.textLabel.text = @"Chưa có tin nào bị thu hồi";
        c.selectionStyle = UITableViewCellSelectionStyleNone;
        return c;
    }
    NSDictionary *r = _shown[ip.row];
    NSDateFormatter *f = [NSDateFormatter new]; f.dateFormat = @"HH:mm dd/MM";
    c.textLabel.text = [NSString stringWithFormat:@"%@ · %@%@", [r[@"name"] length] ? r[@"name"] : @"Không rõ tên",
                        [f stringFromDate:[NSDate dateWithTimeIntervalSince1970:[r[@"recalledAt"] doubleValue]]],
                        [r[@"group"] boolValue] ? @" · nhóm" : @""];
    c.detailTextLabel.text = [PVAntiRecall previewOf:r];
    c.imageView.image = [UIImage systemImageNamed:@"arrow.uturn.backward"];
    return c;
}
- (void)toggled:(UISwitch *)sw { [NSUserDefaults.standardUserDefaults setBool:sw.on forKey:PVRecallKeyEnabled]; }
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [t deselectRowAtIndexPath:ip animated:YES];
    if (ip.section == 0 || !_shown.count) return;
    [PVAntiRecall showRecord:_shown[ip.row] from:self source:[t cellForRowAtIndexPath:ip]];
}
- (BOOL)tableView:(UITableView *)t canEditRowAtIndexPath:(NSIndexPath *)ip { return ip.section == 1 && _shown.count; }
- (void)tableView:(UITableView *)t commitEditingStyle:(UITableViewCellEditingStyle)st forRowAtIndexPath:(NSIndexPath *)ip {
    [PVAntiRecall.shared removeRecord:_shown[ip.row]];
}
@end

