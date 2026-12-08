// NaiwaUnlock.mm
// NaiwaLiquid 授权门控解锁层。

// .mm 按 Objective-C++ 编译时，链接器会为 unwind 表要求 libc++abi 的异常
// personality。本文件不抛 C++ 异常，这里提供一个空实现满足 ld64.lld。
extern "C" void __gxx_personality_v0(void) {}

#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <string.h>

static NSMutableSet<NSString *> *gPatched;

static BOOL ReturnYES(id self, SEL _cmd) { return YES; }
static void ReturnVoid(id self, SEL _cmd) { }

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

static const char *kSelectors[] = {
    "ensureUnlockedOrPrompt",
    "isUnlocked",
    "isAuthorized",
    "isLicensed",
    "isActivated",
    "isPro",
    "isPremium",
    "isPaidUser",
    "hasLicense",
    "hasValidLicense",
    "hasEntitlement",
    "checkLicense",
    "validateLicense",
    NULL
};

static void DumpAuthMethods(Class cls) {
    unsigned int n = 0;
    Method *ms = class_copyMethodList(cls, &n);
    if (!ms) return;
    for (unsigned int i = 0; i < n; i++) {
        const char *sel = sel_getName(method_getName(ms[i]));
        if (!sel) continue;
        if (strstr(sel, "auth") || strstr(sel, "Auth") ||
            strstr(sel, "licen") || strstr(sel, "Licen") ||
            strstr(sel, "unlock") || strstr(sel, "Unlock") ||
            strstr(sel, "vip") || strstr(sel, "Vip") ||
            strstr(sel, "buy") || strstr(sel, "Buy")) {
            NSLog(@"[NaiwaUnlock][dump] %s -%s %s", class_getName(cls), sel, method_getTypeEncoding(ms[i]));
        }
    }
    free(ms);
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
        if (!name) continue;

        BOOL inNamespace = (strncmp(name, "NaiwaLiquid", 11) == 0) ||
                           (strncmp(name, "NL", 2) == 0) ||
                           (strncmp(name, "QG3_", 4) == 0);

        if (class_getInstanceMethod(cls, sel_registerName("ensureUnlockedOrPrompt"))) {
            PatchMethod(cls, "ensureUnlockedOrPrompt");
            hit++;
            NSLog(@"[NaiwaUnlock] ensureUnlockedOrPrompt -> %s", name);
        }

        if (inNamespace) {
            DumpAuthMethods(cls);
            for (int k = 1; kSelectors[k]; k++) {
                if (class_getInstanceMethod(cls, sel_registerName(kSelectors[k]))) {
                    PatchMethod(cls, kSelectors[k]);
                    hit++;
                }
            }
        }
    }
    free(classes);
    NSLog(@"[NaiwaUnlock] sweep done, %d method(s) patched", hit);
}

static IMP gOrigBoolForKey = NULL;

static BOOL HookedBoolForKey(NSUserDefaults *self, SEL _cmd, NSString *key) {
    if ([key isKindOfClass:[NSString class]]) {
        NSString *k = [key lowercaseString];
        if ([k containsString:@"unlock"] || [k containsString:@"license"] ||
            [k containsString:@"licensed"] || [k containsString:@"authorized"] ||
            [k containsString:@"activated"] || [k containsString:@"entitle"]) {
            NSLog(@"[NaiwaUnlock] boolForKey %@ -> YES", key);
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

    [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification
                                                      object:nil
                                                       queue:[NSOperationQueue mainQueue]
                                                  usingBlock:^(NSNotification *n) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ Sweep(); });
    }];
}

__attribute__((constructor))
static void Install(void) {
    // dyld 初始化阶段发 ObjC 消息、遍历类表是闪退高发点。
    // 全部推迟到主线程 runloop 安定后再做。
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        @autoreleasepool {
            RealInstall();
        }
    });
}
