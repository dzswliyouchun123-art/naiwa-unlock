// NaiwaUnlock.mm
// 目标锁定为插件页面 QG3_d5bf8416

extern "C" void __gxx_personality_v0(void) {}

#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <string.h>

static NSMutableString *gDump;
static IMP gOrigVDA = NULL;
static BOOL gReported = NO;
static int gForced = 0;
static int gSeen = 0;

static BOOL NameHasKeyword(const char *s) {
    if (!s) return NO;
    return strstr(s, "auth") || strstr(s, "licen") || strstr(s, "unlock") ||
           strstr(s, "lock") || strstr(s, "valid") || strstr(s, "active") ||
           strstr(s, "vip") || strstr(s, "pro") || strstr(s, "status");
}

static void DumpClassChain(Class cls) {
    if (!gDump) gDump = [NSMutableString string];
    for (Class c = cls; c && c != [NSObject class]; c = class_getSuperclass(c)) {
        const char *cn = class_getName(c);
        if (!cn) break;
        [gDump appendFormat:@"\n## %s\n", cn];
        unsigned int n = 0;
        Method *ms = class_copyMethodList(c, &n);
        for (unsigned int i = 0; i < n && i < 70; i++) {
            const char *sel = sel_getName(method_getName(ms[i]));
            const char *types = method_getTypeEncoding(ms[i]);
            [gDump appendFormat:@"  -%s %s\n", sel ? sel : "?", types ? types : "?"];
        }
        free(ms);
        unsigned int v = 0;
        Ivar *ivars = class_copyIvarList(c, &v);
        for (unsigned int i = 0; i < v && i < 70; i++) {
            const char *nm = ivar_getName(ivars[i]);
            const char *tp = ivar_getTypeEncoding(ivars[i]);
            if (nm && tp) [gDump appendFormat:@"  ivar %s : %s\n", nm, tp];
        }
        free(ivars);
    }
}

static void ForceFields(id obj) {
    char *base0 = (char *)(__bridge void *)obj;
    for (Class c = object_getClass(obj); c && c != [NSObject class]; c = class_getSuperclass(c)) {
        unsigned int n = 0;
        Ivar *ivars = class_copyIvarList(c, &n);
        for (unsigned int i = 0; i < n; i++) {
            const char *name = ivar_getName(ivars[i]);
            const char *type = ivar_getTypeEncoding(ivars[i]);
            if (!name || !type || !NameHasKeyword(name)) continue;
            char *p = base0 + ivar_getOffset(ivars[i]);
            if (type[0] == 'B' || type[0] == 'c') { *(BOOL *)p = YES; gForced++; }
            else if (type[0] == 'q' || type[0] == 'i' || type[0] == 'I' || type[0] == 'Q') { *(long long *)p = 1; gForced++; }
        }
        free(ivars);
    }
}

static NSString *BuildReport(void) {
    NSMutableString *s = [NSMutableString string];
    [s appendFormat:@"=== plugin page ===\nseen: %d  forced: %d\n", gSeen, gForced];
    [s appendString:gDump ?: @"(page not reached)\n"];
    [s appendString:@"\n=== end ===\n"];
    return s;
}

static void ShowReport(void) {
    [UIPasteboard generalPasteboard].string = BuildReport();
    UIWindow *win = nil;
    for (UIWindow *w in [UIApplication sharedApplication].windows) {
        if (w.isKeyWindow) { win = w; break; }
    }
    if (!win) win = [UIApplication sharedApplication].windows.firstObject;
    UIViewController *root = win.rootViewController;
    if (!root) return;
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"插件页面"
        message:[NSString stringWithFormat:@"seen=%d forced=%d\n清单已复制到剪贴板", gSeen, gForced]
        preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [root presentViewController:a animated:YES completion:nil];
}

static void HookedVDA(id self, SEL _cmd, BOOL animated) {
    const char *cls = class_getName([self class]);
    if (cls && strcmp(cls, "QG3_d5bf8416") == 0) {
        gSeen++;
        ForceFields(self);
        if (!gReported) {
            DumpClassChain([self class]);
            gReported = YES;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{ ShowReport(); });
        }
    }
    if (gOrigVDA) ((void (*)(id, SEL, BOOL))gOrigVDA)(self, _cmd, animated);
}

static void Install(void) {
    Method m = class_getInstanceMethod([UIViewController class], @selector(viewDidAppear:));
    if (m) {
        gOrigVDA = method_getImplementation(m);
        method_setImplementation(m, (IMP)HookedVDA);
    }
}

__attribute__((constructor))
static void Entry(void) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ @autoreleasepool { Install(); } });
}
