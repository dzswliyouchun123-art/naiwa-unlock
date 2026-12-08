// NaiwaUnlock.mm
// NaiwaLiquid 授权门控解锁层 + 诊断探针。

// .mm 按 Objective-C++ 编译时，链接器会为 unwind 表要求 libc++abi 的异常
// personality。本文件不抛 C++ 异常，这里提供一个空实现满足 ld64.lld。
extern "C" void __gxx_personality_v0(void) {}

#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <string.h>

static NSMutableSet<NSString *> *gPatched;
static IMP gOrigAuthChanged = NULL;
static IMP gOrigBoolForKey = NULL;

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
    NSLog(@"[NaiwaUnlock] patched %s -%s (%s)", class_getName(cls), selName, types ? types : "?");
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

static void DumpAuthMethods(Class cls) {
    unsigned int n = 0;
    Method *ms = class_copyMethodList(cls, &n);
    if (!ms) return;
    for (unsigned int i = 0; i < n; i++) {
        const char *sel = sel_getName(method_getName(ms[i]));
        if (!sel) continue;
        if (NameHasKeyword(sel)) {
            NSLog(@"[NaiwaUnlock][dump] %s -%s %s", class_getName(cls), sel, method_getTypeEncoding(ms[i]));
        }
    }
    free(ms);
}

static void DumpStateObject(id obj) {
    if (!obj) return;
    Class cls = object_getClass(obj);
    NSLog(@"[NaiwaUnlock][state] object=%s", class_getName(cls));

    unsigned int n = 0;
    objc_property_t *props = class_copyPropertyList(cls, &n);
    for (unsigned int i = 0; i < n; i++) {
        const char *pn = property_getName(props[i]);
        NSString *key = [NSString stringWithUTF8String:pn];
        @try {
            id v = [obj valueForKey:key];
            NSLog(@"[NaiwaUnlock][state]   %@ = %@", key, v);
        } @catch (NSException *e) {
            NSLog(@"[NaiwaUnlock][state]   %@ = <unreadable>", key);
        }
    }
    free(props);

    unsigned int m = 0;
    Ivar *ivars = class_copyIvarList(cls, &m);
    for (unsigned int i = 0; i < m; i++) {
        const char *in = ivar_getName(ivars[i]);
        if (in) NSLog(@"[NaiwaUnlock][ivar]   %s", in);
    }
    free(ivars);
}

static void HookedAuthChanged(id self, SEL _cmd) {
    NSLog(@"[NaiwaUnlock][state] handleAuthStateDidChange on %s", class_getName([self class]));
    DumpStateObject(self);
    if (gOrigAuthChanged) ((void (*)(id, SEL))gOrigAuthChanged)(self, _cmd);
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
            NSLog(@"[NaiwaUnlock] ensureUnlockedOrPrompt found on %s", name);
        }

        if (inNamespace) {
            DumpAuthMethods(cls);
            // 只 hook 返回 BOOL 的、名字像状态判断的方法
            for (int k = 1; kSelectors[k]; k++) {
                Method m = class_getInstanceMethod(cls, sel_registerName(kSelectors[k]));
                if (!m) continue;
                const char *types = method_getTypeEncoding(m);
                if (!types || types[0] != 'B') continue;
                PatchMethod(cls, kSelectors[k]);
                hit++;
            }

            Method authChanged = class_getInstanceMethod(cls, sel_registerName("handleAuthStateDidChange"));
            if (authChanged) {
                gOrigAuthChanged = method_getImplementation(authChanged);
                method_setImplementation(authChanged, (IMP)HookedAuthChanged);
                NSLog(@"[NaiwaUnlock] hooked handleAuthStateDidChange on %s", name);
            }
        }
    }
    free(classes);
    NSLog(@"[NaiwaUnlock] sweep done, %d method(s) patched", hit);
}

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
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        @autoreleasepool {
            RealInstall();
        }
    });
}
