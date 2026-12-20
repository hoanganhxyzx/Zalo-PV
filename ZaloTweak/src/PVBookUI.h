#import <UIKit/UIKit.h>

/// Screens of Zalo PV Business: Sổ khách, mẫu trả lời nhanh, lịch hẹn,
/// and the floating PV button shown in chat screens.
@interface PVBookUI : NSObject
+ (UIViewController *)customersController;
+ (UIViewController *)templatesControllerPicking:(BOOL)pick;
+ (UIViewController *)appointmentsController;
+ (UIViewController *)controllerForCustomer:(NSMutableDictionary *)c;
/// "Lưu vào Sổ khách" / "Hồ sơ khách" for the chat on screen.
+ (UIViewController *)controllerForCurrentChat;
+ (void)attachFloatButtonTo:(UIViewController *)chat;
+ (void)detachFloatButtonFrom:(UIViewController *)chat;
+ (void)toast:(NSString *)text;
/// Orange "Zalo PV Business" card on top of Zalo's settings screen.
+ (void)addSettingsCardTo:(UIViewController *)vc;
/// Orange "Zalo PV" button pinned on the Cá nhân tab.
+ (void)addQuickButtonTo:(UIViewController *)vc;
@end

UIColor *PVBizOrange(void);
UIViewController *PVBizTop(void);
