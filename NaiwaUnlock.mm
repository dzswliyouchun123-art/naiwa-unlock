// NaiwaUnlock.mm
// NaiwaLiquid 授权门控解锁层 + 运行时诊断。

extern "C" void __gxx_personality_v0(void) {}

#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <string.h>

static NSMutableSet<NSString *> *gPatched;
static IMP gOrigBoolForKey = NULL;

static BOOL ReturnYES(id self, SEL _cmd) { return YES; }
static void ReturnVoid(id self, SEL _cmd) { }

static BOOL InNamespace(const char *name) {
    return name && ((strncmp(name, "NaiwaLiquid", 11) == 0) ||
                    (strncmp(name, "NL", 2) == 0) ||
                    (strncmp(name, "QG3_", 4) == 0));
}

static BOOL NameHasKeyword(const char *s) {
    if (!s) return NO;
    return strstr(s, "auth") || strstr(s, "Auth") ||
           strstr(s, "licen") || strstr(s, "Licen") ||
           strstr(s, "unlock") || strstr(s, "Unlock") ||
           strstr(s, "vip") || strstr(s, "Vip") ||
           strstr(s, "lock") || strstr(s, "Lock") ||
           strstr(s, "valid") || strstr(s, "Valid") ||
           strstr(s, "state") || strstr(s, "State") ||
           strstr(s, "status") || strstr(s, "Status") ||
           strstr(s, "active") || strstr(s, "Active") ||
           strstr(s, "member") || strstr(s, "Member") ||
           strstr(s, "purchase") || strstr(s, "Purchase") ||
           strstr(s, "buy") || strstr(s, "Buy");
}

static void PatchMethod(Class cls, const char *selName) {
    SEL sel = sel_registerName(selName);
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return;

    NSString *key = [NSString stringWithFormat:@"%s|%s", class_getName(cls), selName];
    if ([gPatched containsObject:key]) return;
    [gPatched addObject:key];

    const char *types = method_getTypeEncoding(m);
    char c = (types && *types) ? types[0] : 'v';
    IMP imp = (c == 'v') ? (IMP)ReturnVoid : (IMP)ReturnYES;
    method_setImplementation(m, imp);
}

static void Sweep(void) {
    if (!gPatched) gPatched = [NSMutableSet set];

    unsigned int count = 0;
    Class *classes = objc_copyClassList(&count);
    if (!classes) return;

    int hit = 0;
    for (unsigned int i = 0; i < count; i++) {
        Class cls = classes[i];
        const char *name = class_getName(cls);
        if (!InNamespace(name)) continue;

        Method entry = class_getInstanceMethod(cls, sel_registerName("ensureUnlockedOrPrompt"));
        if (entry) {
            PatchMethod(cls, "ensureUnlockedOrPrompt");
            hit++;
        }

        unsigned int n = 0;
        Method *ms = class_copyMethodList(cls, &n);
        for (unsigned int k = 0; k < n; k++) {
            const char *sel = sel_getName(method_getName(ms[k]));
            if (!NameHasKeyword(sel)) continue;
            const char *types = method_getTypeEncoding(ms[k]);
            if (!types || types[0] != 'B') continue;
            PatchMethod(cls, sel);
            hit++;
        }
        free(ms);
    }
    free(classes);
    NSLog(@"[NaiwaUnlock] sweep done, %d patched", hit);
}

/* ---------- 诊断报告 ---------- */

static NSString *BuildReport(void) {
    NSMutableString *s = [NSMutableString string];
    [s appendString:@"=== NaiwaUnlock report ===\n"];

    unsigned int count = 0;
    Class *classes = objc_copyClassList(&count);
    int classCount = 0;

    [s appendString:@"\n## classes with license-ish methods\n"];
    for (unsigned int i = 0; i < count; i++) {
        const char *name = class_getName(classes[i]);
        if (!InNamespace(name)) continue;
        classCount++;

        NSMutableArray *hits = [NSMutableArray array];
        unsigned int n = 0;
        Method *ms = class_copyMethodList(classes[i], &n);
        for (unsigned int k = 0; k < n; k++) {
            const char *sel = sel_getName(method_getName(ms[k]));
            if (!NameHasKeyword(sel)) continue;
            const char *types = method_getTypeEncoding(ms[k]);
            [hits addObject:[NSString stringWithFormat:@"-%s %s", sel, types ? types : "?"]];
        }
        free(ms);

        if (hits.count) {
            [s appendFormat:@"%s\n  %@\n", name, [hits componentsJoinedByString:@"\n  "]];
        }
    }
    free(classes);

    [s appendFormat:@"\ntotal namespaced classes: %d\n", classCount];

    [s appendString:@"\n## defaults\n"];
    NSDictionary *d = [[NSUserDefaults standardUserDefaults] dictionaryRepresentation];
    int keyCount = 0;
    for (NSString *k in d) {
        NSString *lk = [k lowercaseString];
        if (!([lk containsString:@"naiwa"] || [lk containsString:@"license"] ||
              [lk containsString:@"auth"] || [lk containsString:@"unlock"] ||
              [lk containsString:@"vip"] || [lk containsString:@"pro"])) continue;
        keyCount++;
        if (keyCount > 80) break;
        [s appendFormat:@"%@ = %@\n", k, d[k]];
    }
    if (!keyCount) [s appendString:@"(no matching keys)\n"];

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
        alertControllerWithTitle:@"NaiwaUnlock 诊断"
                         message:@"诊断信息已复制到剪贴板，长按粘贴发给我即可。"
                  preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [root presentViewController:a animated:YES completion:nil];
}

/* ---------- 安装 ---------- */

static BOOL HookedBoolForKey(NSUserDefaults *self, SEL _cmd, NSString *key) {
    if ([key isKindOfClass:[NSString class]]) {
        NSString *k = [key lowercaseString];
        if ([k containsString:@"unlock"] || [k containsString:@"license"] ||
            [k containsString:@"licensed"] || [k containsString:@"authorized"] ||
            [k containsString:@"activated"] || [k containsString:@"entitle"]) {
            return YES;
        }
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

    [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidFinishLaunchingNotification
                                                      object:nil
                                                       queue:[NSOperationQueue mainQueue]
                                                  usingBlock:^(NSNotification *n) {
        Sweep();
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ Sweep(); });
    }];

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(4.0 * NSEC_PER_SEC)),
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
