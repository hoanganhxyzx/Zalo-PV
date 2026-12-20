#import <UIKit/UIKit.h>

/// Chống thu hồi: keeps a copy of messages received in the last 48 hours,
/// and when a sender recalls one, files the original in an archive and shows
/// it in place of "Tin nhắn đã được thu hồi" in the chat.
/// Zalo's own recall still runs (the database stays consistent); only the
/// copy kept by Zalo PV survives.
extern NSString *const PVRecallKeyEnabled;   // BOOL, default YES
extern NSString *const PVRecallDidChange;

@interface PVAntiRecall : NSObject
+ (instancetype)shared;
- (void)start;
@property (nonatomic, readonly) BOOL enabled;

/// Hook entry points, all called before Zalo's own code runs.
- (void)noteIncoming:(id)chatEntity;                       // a message arrived
- (void)noteSeen:(id)chatEntity;                           // a message was loaded for the chat list or a chat
- (void)noteRecallOfEntity:(id)chatEntity original:(NSString *)text;   // an entity is being turned into a recall
- (void)noteRecallOfGlobalId:(long long)gid byEntity:(id)undoEntity;   // a recall packet names its target
- (void)noteRecallOperation:(id)operationItem from:(NSString *)where;   // ChatOperationItem of a recall

/// Archive, newest first: {gid, thread, fuid, name, text, type, group, ts, recalledAt}.
- (NSArray<NSDictionary *> *)records;
- (NSDictionary *)recordForGlobalId:(long long)gid;
- (NSDictionary *)recordForEntity:(id)chatEntity;
/// For Zalo's text parser: the original to show in place of a recall line, or nil.
- (NSString *)displayTextForEntity:(id)chatEntity placeholder:(NSString *)text;
- (void)removeRecord:(NSDictionary *)r;
- (void)clear;

/// Puts the original back into a recalled chat cell (ALChatTableItemCell).
- (void)noteCell:(UIView *)cell item:(id)talkTableItem;
- (void)decorateCell:(UIView *)cell;
- (void)restoreCell:(UIView *)cell;

+ (UIViewController *)archiveController;
+ (NSString *)previewOf:(NSDictionary *)record;
+ (BOOL)isPlaceholder:(NSString *)text;
@end
