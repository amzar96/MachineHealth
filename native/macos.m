#import <AppKit/AppKit.h>
#import <Foundation/Foundation.h>
#import <UserNotifications/UserNotifications.h>
#import <ServiceManagement/ServiceManagement.h>
#import <SystemConfiguration/SystemConfiguration.h>

#include <unistd.h>
#include <string.h>

typedef struct { double x, y; } MhPoint;

static NSStatusItem *gItem;
static id gTarget;
#define MH_UNUSED(x) ((void)(x))
static int32_t gWakeFd = -1;
static NSString *gSymbol = @"cpu";
static char gHostname[256] = "Mac";

static void mh_wake(int32_t code) {
    if (gWakeFd >= 0) {
        char c = (char)code;
        (void)!write(gWakeFd, &c, 1);
    }
}

@interface MHStatusTarget : NSObject
- (void)handleClick:(id)sender;
- (void)refreshItem:(id)sender;
- (void)settingsItem:(id)sender;
- (void)quitItem:(id)sender;
@end

@implementation MHStatusTarget
- (void)showMenu {
    NSMenu *menu = [[NSMenu alloc] initWithTitle:@"MachineHealth"];
    NSMenuItem *refresh = [[NSMenuItem alloc] initWithTitle:@"Refresh Now" action:@selector(refreshItem:) keyEquivalent:@"r"];
    refresh.target = self;
    [menu addItem:refresh];
    NSMenuItem *settings = [[NSMenuItem alloc] initWithTitle:@"Settings..." action:@selector(settingsItem:) keyEquivalent:@","];
    settings.target = self;
    [menu addItem:settings];
    [menu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *quit = [[NSMenuItem alloc] initWithTitle:@"Quit MachineHealth" action:@selector(quitItem:) keyEquivalent:@"q"];
    quit.target = self;
    [menu addItem:quit];
    NSPoint point = [NSEvent mouseLocation];
    [menu popUpMenuPositioningItem:nil atLocation:point inView:nil];
}
- (void)handleClick:(id)sender {
    NSEvent *event = [NSApp currentEvent];
    if (event != nil && (event.type == NSEventTypeRightMouseUp || event.type == NSEventTypeRightMouseDown)) {
        [self showMenu];
        return;
    }
    mh_wake(1);
}
- (void)refreshItem:(id)sender { mh_wake(4); }
- (void)settingsItem:(id)sender { mh_wake(5); }
- (void)quitItem:(id)sender { mh_wake(6); }
@end

void mh_status_install(int32_t wake_fd) {
    gWakeFd = wake_fd;
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        [NSApp finishLaunching];
        gItem = [[NSStatusBar systemStatusBar] statusItemWithLength:NSVariableStatusItemLength];
        NSStatusBarButton *button = gItem.button;
        MHStatusTarget *target = [[MHStatusTarget alloc] init];
        gTarget = target;
        MH_UNUSED(gTarget);
        button.target = target;
        button.action = @selector(handleClick:);
        [button sendActionOn:(NSEventMaskLeftMouseUp | NSEventMaskRightMouseUp)];
        button.font = [NSFont monospacedDigitSystemFontOfSize:11.5 weight:NSFontWeightMedium];
        button.imagePosition = NSImageLeft;
        button.imageScaling = NSImageScaleProportionallyDown;
        NSImage *image = [NSImage imageWithSystemSymbolName:gSymbol accessibilityDescription:@"MachineHealth"];
        image.template = YES;
        button.image = image;
        button.title = @"";
        NSString *name = nil;
        SCDynamicStoreRef store = SCDynamicStoreCreate(kCFAllocatorDefault, CFSTR("MachineHealth"), NULL, NULL);
        if (store != NULL) {
            CFStringRef computer = SCDynamicStoreCopyComputerName(store, NULL);
            if (computer != NULL) {
                NSString *s = (__bridge NSString *)computer;
                name = [s copy];
                CFRelease(computer);
            }
            CFRelease(store);
        }
        if (name == nil) { name = [[NSProcessInfo processInfo] hostName]; }
        const char *cs = name != nil ? [name UTF8String] : NULL;
        if (cs != NULL) {
            strncpy(gHostname, cs, sizeof(gHostname) - 1);
            gHostname[sizeof(gHostname) - 1] = 0;
        }
        [[NSNotificationCenter defaultCenter] addObserverForName:NSApplicationDidResignActiveNotification
                                                          object:nil
                                                           queue:[NSOperationQueue mainQueue]
                                                      usingBlock:^(NSNotification *note) {
            (void)note;
            mh_wake(7);
        }];
        if ([[NSBundle mainBundle].bundlePath hasSuffix:@".app"]) {
            @try {
                UNUserNotificationCenter *center = [UNUserNotificationCenter currentNotificationCenter];
                [center requestAuthorizationWithOptions:(UNAuthorizationOptionAlert | UNAuthorizationOptionSound) completionHandler:^(BOOL granted, NSError *error) { (void)granted; (void)error; }];
            } @catch (NSException *exception) {
                (void)exception;
            }
        }
    }
}

void mh_status_set(const char *title, unsigned long title_len, const char *symbol, unsigned long symbol_len, int32_t show_icon) {
    @autoreleasepool {
        if (gItem == nil) { return; }
        NSStatusBarButton *button = gItem.button;
        NSString *want = [[NSString alloc] initWithBytes:symbol length:symbol_len encoding:NSUTF8StringEncoding];
        if (want == nil || want.length == 0) { want = @"cpu"; }
        if (![want isEqualToString:gSymbol]) {
            gSymbol = want;
            if (show_icon) {
                NSImage *image = [NSImage imageWithSystemSymbolName:gSymbol accessibilityDescription:@"MachineHealth"];
                image.template = YES;
                button.image = image;
            }
        }
        button.image = show_icon ? button.image : nil;
        button.title = [[NSString alloc] initWithBytes:title length:title_len encoding:NSUTF8StringEncoding] ?: @"";
    }
}

MhPoint mh_status_anchor(double panel_w, double panel_h) {
    MhPoint out = { 0.0, 0.0 };
    @autoreleasepool {
        if (gItem == nil || gItem.button == nil) { return out; }
        NSWindow *win = gItem.button.window;
        if (win == nil) { return out; }
        NSInteger wid = win.windowNumber;
        CGRect wb = CGRectZero;
        CFArrayRef list = CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements, kCGNullWindowID);
        if (list != NULL) {
            for (NSDictionary *info in (__bridge NSArray *)list) {
                NSNumber *num = info[(id)kCGWindowNumber];
                if (num != nil && num.integerValue == wid) {
                    CGRectMakeWithDictionaryRepresentation((__bridge CFDictionaryRef)info[(id)kCGWindowBounds], &wb);
                    break;
                }
            }
            if (CGRectIsEmpty(wb)) {
                pid_t me = getpid();
                for (NSDictionary *info in (__bridge NSArray *)list) {
                    NSNumber *owner = info[(id)kCGWindowOwnerPID];
                    NSNumber *layer = info[(id)kCGWindowLayer];
                    if (owner != nil && layer != nil && owner.intValue == me && layer.intValue == 25) {
                        CGRectMakeWithDictionaryRepresentation((__bridge CFDictionaryRef)info[(id)kCGWindowBounds], &wb);
                        break;
                    }
                }
            }
            CFRelease(list);
        }
        if (CGRectIsEmpty(wb)) { return out; }
        NSArray<NSScreen *> *screens = [NSScreen screens];
        double primary_h = screens.count > 0 ? screens[0].frame.size.height : 0.0;
        NSRect f;
        f.origin.x = wb.origin.x;
        f.origin.y = primary_h - (wb.origin.y + wb.size.height);
        f.size.width = wb.size.width;
        f.size.height = wb.size.height;
        NSScreen *screen = [NSScreen mainScreen];
        for (NSScreen *sc in screens) {
            if (NSMidX(f) >= sc.frame.origin.x && NSMidX(f) <= sc.frame.origin.x + sc.frame.size.width) {
                screen = sc;
                break;
            }
        }
        NSRect vis = screen.visibleFrame;
        double x = NSMidX(f) - panel_w / 2.0;
        double minx = vis.origin.x + 8.0;
        double maxx = vis.origin.x + vis.size.width - panel_w - 8.0;
        if (x < minx) { x = minx; }
        if (x > maxx) { x = maxx; }
        double y = f.origin.y - panel_h - 6.0;
        if (y < vis.origin.y + 8.0) { y = vis.origin.y + 8.0; }
        out.x = x;
        out.y = y;
    }
    return out;
}

void mh_activate(void) {
    @autoreleasepool {
        [NSApp activateIgnoringOtherApps:YES];
    }
}

int32_t mh_is_active(void) {
    return [NSApp isActive] ? 1 : 0;
}

void mh_terminate(void) {
    @autoreleasepool {
        [NSApp terminate:nil];
    }
}

void mh_copy_text(const char *s, unsigned long n) {
    @autoreleasepool {
        NSPasteboard *pb = [NSPasteboard generalPasteboard];
        [pb clearContents];
        NSString *text = [[NSString alloc] initWithBytes:s length:n encoding:NSUTF8StringEncoding];
        if (text != nil) { [pb setString:text forType:NSPasteboardTypeString]; }
    }
}

int32_t mh_thermal_state(void) {
    return (int32_t)[[NSProcessInfo processInfo] thermalState];
}


const char *mh_hostname(void) {
    return gHostname;
}

int32_t mh_system_dark(void) {
    @autoreleasepool {
        NSAppearanceName name = [NSApp.effectiveAppearance bestMatchFromAppearancesWithNames:@[NSAppearanceNameAqua, NSAppearanceNameDarkAqua]];
        return [name isEqualToString:NSAppearanceNameDarkAqua] ? 1 : 0;
    }
}

void mh_notify(const char *title, unsigned long title_len, const char *body, unsigned long body_len) {
    @autoreleasepool {
        if (![[NSBundle mainBundle].bundlePath hasSuffix:@".app"]) { return; }
        @try {
            UNUserNotificationCenter *center = [UNUserNotificationCenter currentNotificationCenter];
            UNMutableNotificationContent *content = [[UNMutableNotificationContent alloc] init];
            content.title = [[NSString alloc] initWithBytes:title length:title_len encoding:NSUTF8StringEncoding] ?: @"MachineHealth";
            content.body = [[NSString alloc] initWithBytes:body length:body_len encoding:NSUTF8StringEncoding] ?: @"";
            content.sound = [UNNotificationSound defaultSound];
            NSString *identifier = [[NSUUID UUID] UUIDString];
            UNNotificationRequest *request = [UNNotificationRequest requestWithIdentifier:identifier content:content trigger:nil];
            [center addNotificationRequest:request withCompletionHandler:^(NSError *error) { (void)error; }];
        } @catch (NSException *exception) {
            (void)exception;
        }
    }
}

int32_t mh_launch_at_login_get(void) {
    @autoreleasepool {
        if (@available(macOS 13.0, *)) {
            return [SMAppService mainAppService].status == SMAppServiceStatusEnabled ? 1 : 0;
        }
        return 0;
    }
}

int32_t mh_launch_at_login_set(int32_t enabled) {
    @autoreleasepool {
        if (@available(macOS 13.0, *)) {
            NSError *error = nil;
            BOOL ok = enabled ? [[SMAppService mainAppService] registerAndReturnError:&error] : [[SMAppService mainAppService] unregisterAndReturnError:&error];
            return ok ? 1 : 0;
        }
        return 0;
    }
}


int32_t mh_pump(double timeout_ms) {
    @autoreleasepool {
        double t = timeout_ms > 0.0 ? timeout_ms / 1000.0 : 0.0;
        if (t > 60.0) { t = 60.0; }
        NSDate *until = [NSDate dateWithTimeIntervalSinceNow:t];
        NSEventMask mask = NSEventMaskLeftMouseDown | NSEventMaskLeftMouseUp | NSEventMaskRightMouseDown | NSEventMaskRightMouseUp | NSEventMaskOtherMouseUp | NSEventMaskApplicationDefined;
        NSEvent *e = [NSApp nextEventMatchingMask:mask untilDate:until inMode:NSDefaultRunLoopMode dequeue:YES];
        if (e != nil) {
            if (e.type != NSEventTypeApplicationDefined) {
                [NSApp sendEvent:e];
            }
            return 1;
        }
    }
    return 0;
}
