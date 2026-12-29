//
//  Hotd0gSafe.h
//  Tendies Maker
//
//  Безопасные обёртки над hotd0g (ловят NSException) + запуск другого приложения.
//

#import <Foundation/Foundation.h>

NSDictionary *hd_safe_connect(void);
NSDictionary *hd_safe_photos_grant(NSString *path);
NSDictionary *hd_safe_fid_grant(NSString *path);
NSDictionary *hd_safe_status(NSString *path);
BOOL tm_open_app(NSString *bundleID);
