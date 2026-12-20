#import <Foundation/Foundation.h>

extern NSString *const PVReplyKeyEnabled;   // BOOL, default NO
extern NSString *const PVReplyKeyAway;      // default away text
extern NSString *const PVReplyKeyRules;     // [{keywords, text}]
extern NSString *const PVReplyKeyCooldown;  // minutes between replies to one person (default 120)

/// Replies to new 1-1 messages while Zalo runs in the background.
@interface PVAutoReply : NSObject
+ (instancetype)shared;
- (void)start;
/// Called from the incoming-message hook with Zalo's ChatEntity.
- (void)incomingChat:(id)chat;
/// Text the rules would send for a message (for the in-app tester).
- (NSString *)replyForText:(NSString *)text;
@property (nonatomic, readonly) NSArray<NSString *> *recentLog;
@end
