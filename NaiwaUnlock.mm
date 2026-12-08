// NaiwaUnlock.mm
// 诊断版：统计授权面板类的方法调用次数，判断 hook 是否命中。

extern "C" void __gxx_personality_v0(void) {}

#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <string.h>

static NSMutableSet *gPatched;
static IMP gOrigBoolForKey = NULL;
static IMP gOrigRefresh = NULL;

static int gEntryCalls = 0;
static int gLockHiddenCalls = 0;
static int gRefreshCalls = 0;
static int gPanelInits = 0;

static BOOL ReturnYES(id self, SEL _cmd) { return YES; }
static void ReturnVoid(id self, SEL _cmd) { }
static id ReturnNil(id self, SEL _cmd) { return nil; }
static long long ReturnOne(id self, SEL _cmd) { return 1; }

static BOOL HookedEntry(id self, SEL _cmd) {
    gEntryCalls++;
    NSLog(@"[NaiwaUnlock] ensureUnlockedOrPrompt called #%d on %s", gEntryCalls, class_getName([self class]));
    return YES;
}

static BOOL HookedLockHidden(id self, SEL _cmd) {
    gLockHiddenCalls++;
    return YES;
}

static void HookedRefresh(id self, SEL _cmd, BOOL animated) {
    gRefreshCalls++;
    if (gOrigRefresh) ((void (*)(id, SEL, BOOL))gOrigRefresh)(self, _cmd, animated);
}

static IMP ReplacementFor(const char *types) {
    if (!types || !*types) return NULL;
    switch (types[0]) {
        case 'v': return (IMP)ReturnVoid;
        case 'B': return (IMP)ReturnYES;
        case 'c': return (IMP)ReturnYES;
        case '@': return (IMP)ReturnNil;
        case 'q': return (IMP)ReturnOne;
        case 'i': return (IMP)ReturnOne;
        default: return NULL;
    }
}

static void PatchMethod(Class cls, const char *selName, IMP custom) {
    SEL sel = sel_registerName(selName);
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return;

    NSString *key = [NSString stringWithFormat:@"%s|%s", class_getName(cls), selName];
    if ([gPatched containsObject:key]) return;
    [gPatched addObject:key];

    IMP imp = custom;
    if (!imp) imp = ReplacementFor(method_getTypeEncoding(m));
    if (!imp) return;
    method_setImplementation(m, imp);
}

static void Sweep(void) {
    if (!gPatched) gPatched = [NSMutableSet set];

    unsigned int count = 0;
    Class *classes = objc_copyClassList(&count);
    if (!classes) return;

    for (unsigned int i = 0; i < count; i++) {
        Class cls = classes[i];
        const char *name = class_getName(cls);
        if (!name) continue;
        if (strcmp(name, "QG3_6c2255bc") != 0) continue;

        gPanelInits++;

        SEL entrySel = sel_registerName("ensureUnlockedOrPrompt");
        if (class_getInstanceMethod(cls, entrySel)) {
            PatchMethod(cls, "ensureUnlockedOrPrompt", (IMP)HookedEntry);
        }

        SEL lockSel = sel_registerName("lockHidden");
        if (class_getInstanceMethod(cls, lockSel)) {
            PatchMethod(cls, "lockHidden", (IMP)HookedLockHidden);
        }

        SEL refreshSel = sel_registerName("refreshAllStatesAnimated:");
        Method rm = class_getInstanceMethod(cls, refreshSel);
        if (rm) {
            gOrigRefresh = method_getImplementation(rm);
            method_setImplementation(rm, (IMP)HookedRefresh);
        }

        NSLog(@"[NaiwaUnlock] panel %s prepared", name);
    }
    free(classes);
}

static NSString *BuildReport(void) {
    NSMutableString *s = [NSMutableString string];
    [s appendString:@"=== NaiwaUnlock counters ===\n"];
    [s appendFormat:@"panel found      : %d\n", gPanelInits];
    [s appendFormat:@"entry calls       : %d\n", gEntryCalls];
    [s appendFormat:@"lockHidden calls  : %d\n", gLockHiddenCalls];
    [s appendFormat:@"refresh calls     : %d\n", gRefreshCalls];

    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    [s appendFormat:@"\nmaster.enabled    : %d\n", [d boolForKey:@"com.naiwaliquid.master.enabled"]];

    unsigned int count = 0;
    Class *classes = objc_copyClassList(&count);
    int panelCount = 0;
    for (unsigned int i = 0; i < count; i++) {
        const char *n = class_getName(classes[i]);
        if (n && strcmp(n, "QG3_6c2255bc") == 0) panelCount++;
    }
    free(classes);
    [s appendFormat:@"panel class copies: %d\n", panelCount];
    [s appendString:@"=== end ===\n"];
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
        alertControllerWithTitle:@"NaiwaUnlock 计数"
                         message:report
                  preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [root presentViewController:a animated:YES completion:nil];
}

static BOOL HookedBoolForKey(NSUserDefaults *self, SEL _cmd, NSString *key) {
    if ([key isKindOfClass:[NSString class]]) {
        NSString *k = [key lowercaseString];
        if ([k containsString:@"naiwaliquid.master.enabled"]) return YES;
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
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5.0 * NSEC_PER_SEC)),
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
