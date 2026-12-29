//
//  Hotd0gSafe.h
//  Tendies Maker
//
//  Безопасные обёртки над hotd0g, запуск приложений и обработчик крашей.
//

#import <Foundation/Foundation.h>

NSDictionary *hd_safe_connect(void);
NSDictionary *hd_safe_photos_grant(NSString *path);
NSDictionary *hd_safe_fid_grant(NSString *path);
NSDictionary *hd_safe_status(NSString *path);
BOOL tm_open_app(NSString *bundleID);
void tm_install_crash_handlers(const char *logPath);
