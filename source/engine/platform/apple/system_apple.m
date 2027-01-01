// system_apple.m — engine:system's questions on macOS and iOS
// (system_apple.odin): the network (SystemConfiguration), the model
// (sysctl), the battery (IOKit's power sources on a Mac, UIDevice on iOS),
// the rest of the device (system.device), and on iOS the motion sensors
// (CoreMotion) and notifications (UserNotifications).
#import <Foundation/Foundation.h>
#import <SystemConfiguration/SystemConfiguration.h>
#include <math.h>
#include <netinet/in.h>
#include <sys/sysctl.h>
#include <TargetConditionals.h>
#if TARGET_OS_IOS
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <CoreMotion/CoreMotion.h>
#import <UserNotifications/UserNotifications.h>
#else
#import <AppKit/AppKit.h>
#include <CoreAudio/CoreAudio.h>
#include <IOKit/ps/IOPowerSources.h>
#include <IOKit/ps/IOPSKeys.h>
#endif

// 1 a network is reachable, 0 none, -1 can't tell.
int engine_apple_online(void) {
    struct sockaddr_in zero = {0};
    zero.sin_len = sizeof(zero);
    zero.sin_family = AF_INET;
    SCNetworkReachabilityRef r = SCNetworkReachabilityCreateWithAddress(NULL, (const struct sockaddr *)&zero);
    if (!r)
        return -1;
    SCNetworkReachabilityFlags flags = 0;
    int ok = SCNetworkReachabilityGetFlags(r, &flags);
    CFRelease(r);
    if (!ok)
        return -1;
    return (flags & kSCNetworkReachabilityFlagsReachable) && !(flags & kSCNetworkReachabilityFlagsConnectionRequired) ? 1 : 0;
}

// hw.model on a Mac ("MacBookPro18,3"), hw.machine on iOS ("iPhone14,2"):
// the length written into buf.
int engine_apple_model(char *buf, int size) {
#if TARGET_OS_IOS
    const char *name = "hw.machine";
#else
    const char *name = "hw.model";
#endif
    size_t n = (size_t)size;
    if (sysctlbyname(name, buf, &n, NULL, 0) != 0)
        return 0;
    while (n > 0 && buf[n - 1] == 0)
        n--;
    return (int)n;
}

// The battery: 1 when there's one (level 0..1, charging 0 / 1).
int engine_apple_battery(float *level, int *charging) {
#if TARGET_OS_IOS
    __block float l = -1;
    __block UIDeviceBatteryState state = UIDeviceBatteryStateUnknown;
    void (^ask)(void) = ^{
      UIDevice *d = [UIDevice currentDevice];
      d.batteryMonitoringEnabled = YES;
      l = d.batteryLevel;
      state = d.batteryState;
    };
    if ([NSThread isMainThread])
        ask();
    else
        dispatch_sync(dispatch_get_main_queue(), ask);
    if (l < 0 || state == UIDeviceBatteryStateUnknown)
        return 0; // (the simulator: unknown)
    *level = l;
    *charging = state == UIDeviceBatteryStateCharging || state == UIDeviceBatteryStateFull;
    return 1;
#else
    int known = 0;
    CFTypeRef info = IOPSCopyPowerSourcesInfo();
    if (!info)
        return 0;
    CFArrayRef list = IOPSCopyPowerSourcesList(info);
    for (CFIndex i = 0; list && i < CFArrayGetCount(list) && !known; i++) {
        CFDictionaryRef ps = IOPSGetPowerSourceDescription(info, CFArrayGetValueAtIndex(list, i));
        if (!ps)
            continue;
        CFStringRef type = CFDictionaryGetValue(ps, CFSTR(kIOPSTypeKey));
        if (!type || !CFEqual(type, CFSTR(kIOPSInternalBatteryType)))
            continue;
        int now = 0, max = 0;
        CFNumberRef n = CFDictionaryGetValue(ps, CFSTR(kIOPSCurrentCapacityKey));
        CFNumberRef m = CFDictionaryGetValue(ps, CFSTR(kIOPSMaxCapacityKey));
        if (!n || !m || !CFNumberGetValue(n, kCFNumberIntType, &now) || !CFNumberGetValue(m, kCFNumberIntType, &max) || max <= 0)
            continue;
        CFBooleanRef ch = CFDictionaryGetValue(ps, CFSTR(kIOPSIsChargingKey));
        *level = (float)now / (float)max;
        *charging = ch && CFBooleanGetValue(ch);
        known = 1;
    }
    if (list)
        CFRelease(list);
    CFRelease(info);
    return known;
#endif
}

// What else the system says (system.device): the language into lang;
// out: {dark, inches, refresh Hz, power save, heat, RAM MB, low-end, volume,
// silent, screen width, height (pixels)} — -1 (0 for inches, Hz, RAM, the
// screen) where it can't tell.
void engine_apple_device(char *lang, int lang_size, float *out) {
    float v[11] = {-1, 0, 0, -1, -1, 0, -1, -1, -1, 0, 0};
    lang[0] = 0;
    NSString *l = [NSLocale preferredLanguages].firstObject;
    if (l && lang_size > 0) {
        strncpy(lang, l.UTF8String, (size_t)lang_size - 1);
        lang[lang_size - 1] = 0;
    }
    NSProcessInfo *info = [NSProcessInfo processInfo];
    v[5] = (float)(info.physicalMemory / (1024 * 1024));
    // nominal, fair, serious, critical: the engine's 0..3 already
    v[4] = (float)info.thermalState;
#if TARGET_OS_IOS
    v[3] = info.lowPowerModeEnabled ? 1 : 0;
    __block float dark = -1, hz = 0, w = 0, h = 0;
    void (^ask)(void) = ^{
      UIScreen *screen = [UIScreen mainScreen];
      hz = (float)screen.maximumFramesPerSecond;
      w = (float)screen.nativeBounds.size.width; // (pixels, portrait)
      h = (float)screen.nativeBounds.size.height;
      UIUserInterfaceStyle style = screen.traitCollection.userInterfaceStyle;
      dark = style == UIUserInterfaceStyleDark ? 1 : style == UIUserInterfaceStyleLight ? 0
                                                                                        : -1;
    };
    if ([NSThread isMainThread])
        ask();
    else
        dispatch_sync(dispatch_get_main_queue(), ask);
    v[0] = dark;
    v[2] = hz;
    v[9] = w;
    v[10] = h;
    v[7] = [AVAudioSession sharedInstance].outputVolume; // (the silent switch: no way to ask)
#else
    if (@available(macOS 12.0, *)) {
        v[3] = info.lowPowerModeEnabled ? 1 : 0;
        NSScreen *screen = [NSScreen mainScreen];
        if (screen)
            v[2] = (float)screen.maximumFramesPerSecond;
    }
    NSScreen *main = [NSScreen mainScreen];
    if (main) {
        v[9] = (float)(main.frame.size.width * main.backingScaleFactor); // (points -> pixels)
        v[10] = (float)(main.frame.size.height * main.backingScaleFactor);
    }
    NSString *style = [[NSUserDefaults standardUserDefaults] stringForKey:@"AppleInterfaceStyle"];
    v[0] = style && [style caseInsensitiveCompare:@"Dark"] == NSOrderedSame ? 1 : 0;
    CGSize mm = CGDisplayScreenSize(CGMainDisplayID());
    if (mm.width > 0 && mm.height > 0)
        v[1] = (float)(sqrt(mm.width * mm.width + mm.height * mm.height) / 25.4);
    // The default output's volume (its main channel, else the first) and mute.
    AudioObjectPropertyAddress where = {kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal, 0};
    AudioDeviceID device = 0;
    UInt32 size = sizeof(device);
    if (AudioObjectGetPropertyData(kAudioObjectSystemObject, &where, 0, NULL, &size, &device) == noErr && device) {
        Float32 volume = 0;
        for (UInt32 channel = 0; channel <= 1 && v[7] < 0; channel++) {
            AudioObjectPropertyAddress va = {kAudioDevicePropertyVolumeScalar, kAudioDevicePropertyScopeOutput, channel};
            size = sizeof(volume);
            if (AudioObjectHasProperty(device, &va) && AudioObjectGetPropertyData(device, &va, 0, NULL, &size, &volume) == noErr)
                v[7] = volume;
        }
        UInt32 mute = 0;
        AudioObjectPropertyAddress ma = {kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput, 0};
        size = sizeof(mute);
        if (AudioObjectHasProperty(device, &ma) && AudioObjectGetPropertyData(device, &ma, 0, NULL, &size, &mute) == noErr)
            v[8] = mute ? 1 : 0;
    }
#endif
    for (int i = 0; i < 11; i++)
        out[i] = v[i];
}

#if TARGET_OS_IOS
// The accelerometer and gyroscope (CoreMotion, read each frame). CoreMotion
// counts gravity the other way round: lying flat face up is z = -1, so the
// acceleration is turned to the engine's (Android's) sense.
static CMMotionManager *engine_motion_manager;

void engine_apple_motion(int on) {
    if (!engine_motion_manager)
        engine_motion_manager = [[CMMotionManager alloc] init];
    CMMotionManager *m = engine_motion_manager;
    if (on) {
        m.accelerometerUpdateInterval = 1.0 / 60;
        m.gyroUpdateInterval = 1.0 / 60;
        if (m.accelerometerAvailable && !m.accelerometerActive)
            [m startAccelerometerUpdates];
        if (m.gyroAvailable && !m.gyroActive)
            [m startGyroUpdates];
    } else {
        if (m.accelerometerActive)
            [m stopAccelerometerUpdates];
        if (m.gyroActive)
            [m stopGyroUpdates];
    }
}

// out: accel x y z (g), gyro x y z (rad/s); 1 once they answered.
int engine_apple_motion_read(float *out) {
    CMMotionManager *m = engine_motion_manager;
    CMAccelerometerData *a = m && m.accelerometerActive ? m.accelerometerData : nil;
    if (!a)
        return 0;
    out[0] = (float)-a.acceleration.x;
    out[1] = (float)-a.acceleration.y;
    out[2] = (float)-a.acceleration.z;
    CMGyroData *g = m.gyroActive ? m.gyroData : nil;
    out[3] = g ? (float)g.rotationRate.x : 0;
    out[4] = g ? (float)g.rotationRate.y : 0;
    out[5] = g ? (float)g.rotationRate.z : 0;
    return 1;
}

// Notifications (UserNotifications): the answer to "allowed?" comes back
// later, so the last one known is kept (asked again on each call).
static volatile int engine_notify_state = 0;

int engine_apple_notify_allowed(void) {
    [[UNUserNotificationCenter currentNotificationCenter] getNotificationSettingsWithCompletionHandler:^(UNNotificationSettings *settings) {
      UNAuthorizationStatus s = settings.authorizationStatus;
      engine_notify_state = s == UNAuthorizationStatusAuthorized || s == UNAuthorizationStatusProvisional ? 1 : 0;
    }];
    return engine_notify_state;
}

void engine_apple_notify_ask(void) {
    UNAuthorizationOptions options = UNAuthorizationOptionAlert | UNAuthorizationOptionSound | UNAuthorizationOptionBadge;
    [[UNUserNotificationCenter currentNotificationCenter] requestAuthorizationWithOptions:options
                                                                        completionHandler:^(BOOL granted, NSError *error) {
                                                                          engine_notify_state = granted ? 1 : 0;
                                                                        }];
}

// (Added either way: the system drops it if the player said no.)
int engine_apple_notify(int id, const char *title, int title_len, const char *text, int text_len, float seconds) {
    UNMutableNotificationContent *content = [[UNMutableNotificationContent alloc] init];
    content.title = [[NSString alloc] initWithBytes:title length:(NSUInteger)title_len encoding:NSUTF8StringEncoding] ?: @"";
    content.body = [[NSString alloc] initWithBytes:text length:(NSUInteger)text_len encoding:NSUTF8StringEncoding] ?: @"";
    content.sound = [UNNotificationSound defaultSound];
    UNTimeIntervalNotificationTrigger *when = [UNTimeIntervalNotificationTrigger triggerWithTimeInterval:MAX((double)seconds, 1.0) repeats:NO];
    NSString *name = [NSString stringWithFormat:@"engine-%d", id];
    [[UNUserNotificationCenter currentNotificationCenter] addNotificationRequest:[UNNotificationRequest requestWithIdentifier:name content:content trigger:when] withCompletionHandler:nil];
    return 1;
}

void engine_apple_notify_cancel(int id) {
    NSString *name = [NSString stringWithFormat:@"engine-%d", id];
    UNUserNotificationCenter *center = [UNUserNotificationCenter currentNotificationCenter];
    [center removePendingNotificationRequestsWithIdentifiers:@[ name ]];
    [center removeDeliveredNotificationsWithIdentifiers:@[ name ]];
}
#else
// A Mac: no motion sensors; no notifications of the game's own (they need
// an app bundle the game may not be).
void engine_apple_motion(int on) {
}

int engine_apple_motion_read(float *out) {
    return 0;
}

int engine_apple_notify_allowed(void) {
    return -1;
}

void engine_apple_notify_ask(void) {
}

int engine_apple_notify(int id, const char *title, int title_len, const char *text, int text_len, float seconds) {
    return 0;
}

void engine_apple_notify_cancel(int id) {
}
#endif
