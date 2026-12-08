// NaiwaUnlock.mm
// 接管 QG3_6c2255bc 的 refreshAllStatesAnimated:，
// 先把面板实例上的状态字段强制成已授权，再让原实现刷 UI。

extern "C" void __gxx_personality_v0(void) {}

#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <string.h>

static NSMutableSet *gPatched;
static IMP gOrigBoolForKey = NULL;
static IMP gOrigRefresh = NULL;
static NSMutableString *gIvarDump;

static int gRefreshCalls = 0;
static int gForced = 0;

static BOOL ReturnYES(id self, SEL _cmd) { return YES; }
static id ReturnNil(id self, SEL _cmd) { return nil; }

static BOOL NameHasKeyword(const char *s) {
    if (!s) return NO;
    return strstr(s, "auth") || strstr(s, "Auth") ||
           strstr(s, "licen") || strstr(s, "Licen") ||
           strstr(s, "unlock") || strstr(s, "Unlock") ||
           strstr(s, "lock") || strstr(s, "Lock") ||
           strstr(s, "valid") || strstr(s, "Valid") ||
           strstr(s, "active") || strstr(s, "Active") ||
           strstr(s, "pro") || strstr(s, "Pro") ||
           strstr(s, "vip") || strstr(s, "Vip");
}

static void ForceAndDump(id self) {
    if (!gIvarDump) gIvarDump = [NSMutableString string];

    Class cls = object_getClass(self);
    unsigned int n = 0;
    Ivar *ivars = class_copyIvarList(cls, &n);
    int lines = 0;

    for (unsigned int i = 0; i < n; i++) {
        const char *name = ivar_getName(ivars[i]);
        const char *type = ivar_getTypeEncoding(ivars[i]);
        ptrdiff_t off = ivar_getOffset(ivars[i]);
        if (!name || !type) continue;

        if (lines < 80) {
            [gIvarDump appendFormat:@"%s : %s\n", name, type];
            lines++;
        }

        if (!NameHasKeyword(name)) continue;

        char *base = (char *)self + off;
        if (type[0] == 'B' || type[0] == 'c') {
            *(BOOL *)base = YES;
            gForced++;
        } else if (type[0] == 'q' || type[0] == 'i' || type[0] == 'I' || type[0] == 'Q') {
            *(long long *)base = 1;
            gForced++;
        }
    }
    free(ivars);
}

static void HookedRefresh(id self, SEL _cmd, BOOL animated) {
    gRefreshCalls++;
    ForceAndDump(self);
    if (gOrigRefresh) ((void (*)(id, SEL, BOOL))gOrigRefresh)(self, _cmd, animated);
}

static void PatchMethod(Class cls, const char *selName, IMP custom) {
    SEL sel = sel_registerName(selName);
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return;
    NSString *key = [NSString stringWithFormat:@"%s|%s", class_getName(cls), selName];
    if ([gPatched containsObject:key]) return;
    [gPatched addObject:key];
    method_setImplementation(m, custom);
}

static void Sweep(void) {
    if (!gPatched) gPatched = [NSMutableSet set];
    unsigned int count = 0;
    Class *classes = objc_copyClassList(&count);
    if (!classes) return;

    for (unsigned int i = 0; i < count; i++) {
        Class cls = classes[i];
        const char *name = class_getName(cls);
        if (!name || strcmp(name, "QG3_6c2255bc") != 0) continue;

        Method rm = class_getInstanceMethod(cls, sel_registerName("refreshAllStatesAnimated:"));
        if (rm) {
            gOrigRefresh = method_getImplementation(rm);
            method_setImplementation(rm, (IMP)HookedRefresh);
            NSLog(@"[NaiwaUnlock] refresh hook installed");
        }

        PatchMethod(cls, "ensureUnlockedOrPrompt", (IMP)ReturnYES);
        PatchMethod(cls, "lockHidden", (IMP)ReturnYES);
        PatchMethod(cls, "lockedFeatureCards", (IMP)ReturnNil);
    }
    free(classes);
}

static NSString *BuildReport(void) {
    NSMutableString *s = [NSMutableString string];
    [s appendFormat:@"=== counters ===\nrefresh: %d  forced fields: %d\n\n", gRefreshCalls, gForced];
    [s appendString:@"=== panel ivars ===\n"];
    [s appendString:gIvarDump ?: @"(refresh never ran)\n"];
    [s appendString:@"\n=== end ===\n"];
    return s;
}

static void PresentProbe(void) {
    NSString *report = BuildReport();
    [UIPasteboard generalPasteboard].string = report;
    NSLog(@"[NaiwaUnlock][report]\n%@", report);

    UIWindow *win = nil;
    for (UIWindow *w in [UIApplication sharedApplication].windows) {
        if (w.isKeyWindow) { win = w; break; }
    }
    if (!win) win = [UIApplication sharedApplication].windows.firstObject;
    UIViewController *root = win.rootViewController;
    if (!root) return;

    UIAlertController *a = [UIAlertController
        alertControllerWithTitle:@"NaiwaUnlock"
                         message:[NSString stringWithFormat:@"refresh=%d forced=%d\n(ivar 名单已复制到剪贴板)", gRefreshCalls, gForced]
                  preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [root presentViewController:a animated:YES completion:nil];
}

static BOOL HookedBoolForKey(NSUserDefaults *self, SEL _cmd, NSString *key) {
    if ([key isKindOfClass:[NSString class]]) {
        if ([[key lowercaseString] containsString:@"naiwaliquid.master.enabled"]) return YES;
    }
    return ((BOOL (*)(id, SEL, id))gOrigBoolForKey)(self, _cmd, key);
}

static void RealInstall(void) {
    Method m = class_getInstanceMethod([NSUserDefaults class], @selector(boolForKey:));
    if (m) {
        gOrigBoolForKey = method_getImplementation(m);
        method_setImplementation(m, (IMP)HookedBoolForKey);
    }

    Sweep();
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(6.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ PresentProbe(); });
}

__attribute__((constructor))
static void Install(void) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        @autoreleasepool {
            RealInstall();
        }
    });
}
