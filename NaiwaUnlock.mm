// NaiwaUnlock.mm
// NaiwaLiquid 授权门控解锁层。
// 依据运行时报告定位到授权面板类 QG3_6c2255bc。

extern "C" void __gxx_personality_v0(void) {}

#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <string.h>

static NSMutableSet<NSString *> *gPatched;
static IMP gOrigBoolForKey = NULL;

static BOOL ReturnYES(id self, SEL _cmd) { return YES; }
static void ReturnVoid(id self, SEL _cmd) { }
static id ReturnNil(id self, SEL _cmd) { return nil; }
static long long ReturnOne(id self, SEL _cmd) { return 1; }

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

static void PatchMethod(Class cls, const char *selName) {
    SEL sel = sel_registerName(selName);
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return;

    NSString *key = [NSString stringWithFormat:@"%s|%s", class_getName(cls), selName];
    if ([gPatched containsObject:key]) return;

    const char *types = method_getTypeEncoding(m);
    IMP imp = ReplacementFor(types);
    if (!imp) return;

    [gPatched addObject:key];
    method_setImplementation(m, imp);
    NSLog(@"[NaiwaUnlock] patched %s -%s (%s)", class_getName(cls), selName, types);
}

static const char *kPanelSelectors[] = {
    "ensureUnlockedOrPrompt",
    "lockHidden",
    "lockedFeatureCards",
    NULL
};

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

        BOOL panel = (strcmp(name, "QG3_6c2255bc") == 0);
        BOOL ns = (strncmp(name, "NaiwaLiquid", 11) == 0) ||
                  (strncmp(name, "QG3_", 4) == 0);

        if (!ns) continue;

        if (panel) {
            for (int k = 0; kPanelSelectors[k]; k++) {
                if (class_getInstanceMethod(cls, sel_registerName(kPanelSelectors[k]))) {
                    PatchMethod(cls, kPanelSelectors[k]);
                    hit++;
                }
            }
            NSLog(@"[NaiwaUnlock] panel %s handled", name);
        }

        if (strcmp(name, "QG3_d47454b2") == 0 &&
            class_getInstanceMethod(cls, sel_registerName("status"))) {
            PatchMethod(cls, "status");
            hit++;
        }

        if (!panel && class_getInstanceMethod(cls, sel_registerName("ensureUnlockedOrPrompt"))) {
            PatchMethod(cls, "ensureUnlockedOrPrompt");
            hit++;
        }
    }
    free(classes);
    NSLog(@"[NaiwaUnlock] sweep done, %d patched", hit);
}

static BOOL HookedBoolForKey(NSUserDefaults *self, SEL _cmd, NSString *key) {
    if ([key isKindOfClass:[NSString class]]) {
        NSString *k = [key lowercaseString];
        if ([k containsString:@"unlock"] || [k containsString:@"license"] ||
            [k containsString:@"authorized"] || [k containsString:@"activated"] ||
            [k containsString:@"entitle"] || [k containsString:@"naiwaliquid.master.enabled"]) {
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

    [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification
                                                      object:nil
                                                       queue:[NSOperationQueue mainQueue]
                                                  usingBlock:^(NSNotification *n) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)),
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
