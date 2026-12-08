// NaiwaUnlock.mm
// 追踪页面切换，定位插件设置页所在的类。

extern "C" void __gxx_personality_v0(void) {}

#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <string.h>

static NSMutableArray<NSString *> *gTrace;
static IMP gOrigVDA = NULL;
static BOOL gReported = NO;

static void ShowReport(void);

static void HookedVDA(id self, SEL _cmd, BOOL animated) {
    if (!gTrace) gTrace = [NSMutableArray array];
    NSString *cls = NSStringFromClass([self class]);
    if (gTrace.count < 200) [gTrace addObject:cls];

    if (gOrigVDA) ((void (*)(id, SEL, BOOL))gOrigVDA)(self, _cmd, animated);

    // 一旦出现插件自己的页面，2 秒后把追踪结果弹出来
    if (!gReported &&
        ([cls containsString:@"Naiwa"] || [cls containsString:@"Setting"] ||
         [cls containsString:@"Config"] || [cls containsString:@"Panel"] ||
         [cls containsString:@"License"] || [cls containsString:@"Auth"])) {
        gReported = YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ ShowReport(); });
    }
}

static NSString *BuildReport(void) {
    NSMutableString *s = [NSMutableString string];
    [s appendString:@"=== viewDidAppear trace ===\n"];
    if (!gTrace.count) {
        [s appendString:@"(none)\n"];
    } else {
        NSInteger start = MAX(0, (NSInteger)gTrace.count - 60);
        for (NSInteger i = start; i < (NSInteger)gTrace.count; i++) {
            [s appendFormat:@"%ld  %@\n", (long)i, gTrace[i]];
        }
    }
    [s appendString:@"\n=== end ===\n"];
    return s;
}

static void ShowReport(void) {
    NSString *report = BuildReport();
    [UIPasteboard generalPasteboard].string = report;

    UIWindow *win = nil;
    for (UIWindow *w in [UIApplication sharedApplication].windows) {
        if (w.isKeyWindow) { win = w; break; }
    }
    if (!win) win = [UIApplication sharedApplication].windows.firstObject;
    UIViewController *root = win.rootViewController;
    if (!root) return;

    UIAlertController *a = [UIAlertController
        alertControllerWithTitle:@"页面追踪"
                         message:[NSString stringWithFormat:@"已记录 %lu 个页面\n完整列表已复制到剪贴板", (unsigned long)gTrace.count]
                  preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [root presentViewController:a animated:YES completion:nil];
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
                   dispatch_get_main_queue(), ^{
        @autoreleasepool {
            Install();
        }
    });
}
