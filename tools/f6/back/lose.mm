#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#import <WebKit/WebKit.h>
#import <objc/runtime.h>
#include <string>
#include <thread>
static std::string at;
static NSString* __strong loss;
static double answerAfter;
static int lost, asked;
static WKBackForwardListItem* __strong target;
static WKBackForwardListItem* __strong shownEntry;
static NSString* Name(WKBackForwardListItem* item) { return item ? item.URL.absoluteString.lastPathComponent : @"-"; }
static NSString* List(WKWebView* web) { NSMutableArray* all = [NSMutableArray new]; for (WKBackForwardListItem* one in web.backForwardList.backList) [all addObject:Name(one)]; [all addObject:[NSString stringWithFormat:@"[%@]", Name(web.backForwardList.currentItem)]]; for (WKBackForwardListItem* one in web.backForwardList.forwardList) [all addObject:Name(one)]; return [all componentsJoinedByString:@" "]; }
static NSMutableArray* __strong trace;
static CFTimeInterval began;
static void Saw(NSString* what) { if (trace.count < 80) [trace addObject:[NSString stringWithFormat:@"%.0f %@", (CACurrentMediaTime() - began) * 1000, what]]; }
static NSString* Tag(id one) { return [NSString stringWithFormat:@"%03lx", ((uintptr_t)(__bridge void*)one >> 4) & 0xfff]; }
static void Note(Class in, SEL name, NSString* said, int arguments) {
  Method method = class_getInstanceMethod(in, name);
  if (!method) return;
  IMP was = method_getImplementation(method);
  IMP now = nullptr;
  if (arguments == 1) now = imp_implementationWithBlock(^(id self, id a) { Saw(said); ((void (*)(id, SEL, id))was)(self, name, a); });
  if (arguments == 2) now = imp_implementationWithBlock(^(id self, id a, id b) { Saw([NSString stringWithFormat:@"%@ %@", said, Tag(b)]); ((void (*)(id, SEL, id, id))was)(self, name, a, b); });
  if (arguments == 3) now = imp_implementationWithBlock(^(id self, id a, id b, id c) { Saw([NSString stringWithFormat:@"%@ %@", said, Tag(b)]); ((void (*)(id, SEL, id, id, id))was)(self, name, a, b, c); });
  if (arguments == 4) now = imp_implementationWithBlock(^(id self, id a, id b, BOOL kept) { Saw([NSString stringWithFormat:@"%@ %@ kept=%d", said, Tag(b), kept]); ((void (*)(id, SEL, id, id, BOOL))was)(self, name, a, b, kept); });
  if (arguments == 5) now = imp_implementationWithBlock(^id(id self, id a) { id made = ((id (*)(id, SEL, id))was)(self, name, a); Saw([NSString stringWithFormat:@"%@ -> %@", said, Tag(made)]); return made; });
  method_setImplementation(method, now);
}
static WKWebView* In(NSView* in) { if (!in) return nil; if ([in isKindOfClass:WKWebView.class] && !in.hiddenOrHasHiddenAncestor) return (WKWebView*)in; for (NSView* sub in in.subviews) if (WKWebView* one = In(sub)) return one; return nil; }
static WKWebView* Shown() { for (NSWindow* window in NSApp.windows) if (window.visible) if (WKWebView* one = In(window.contentView.superview ?: window.contentView)) return one; return nil; }
static void Lose() {
  if ([loss isEqual:@"memory"]) CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFSTR("org.WebKit.lowMemory"), nullptr, nullptr, true);
  if ([loss isEqual:@"clear"]) [Shown().configuration.websiteDataStore removeDataOfTypes:WKWebsiteDataStore.allWebsiteDataTypes modifiedSince:NSDate.distantPast completionHandler:^{}];
}
static bool Hook() {
  static bool done;
  if (done) return true;
  Method method = class_getInstanceMethod(objc_getClass("ArdiaGpuiWebKitPage"), @selector(webView:decidePolicyForNavigationAction:preferences:decisionHandler:));
  if (!method) return false;
  Class page = objc_getClass("ArdiaGpuiWebKitPage");
  Note(page, NSSelectorFromString(@"_webView:willGoToBackForwardListItem:inPageCache:"), @"heading", 4);
  Note(page, @selector(webView:didStartProvisionalNavigation:), @"start", 2);
  Note(page, @selector(webView:didCommitNavigation:), @"commit", 2);
  Note(page, @selector(webView:didFinishNavigation:), @"finish", 2);
  Note(page, @selector(webView:didFailProvisionalNavigation:withError:), @"fail", 3);
  Note(page, @selector(webView:decidePolicyForNavigationResponse:decisionHandler:), @"response", 3);
  Note(page, @selector(webViewWebContentProcessDidTerminate:), @"process gone", 1);
  Note(WKWebView.class, @selector(goToBackForwardListItem:), @"goes to entry", 5);
  typedef void (^Answer)(WKNavigationActionPolicy, WKWebpagePreferences*);
  IMP was = method_getImplementation(method);
  method_setImplementation(method, imp_implementationWithBlock(^(id self, WKWebView* web, WKNavigationAction* action, WKWebpagePreferences* preferences, Answer answer) {
    void (^go)(void) = ^{ ((void (*)(id, SEL, WKWebView*, WKNavigationAction*, WKWebpagePreferences*, Answer))was)(self, @selector(webView:decidePolicyForNavigationAction:preferences:decisionHandler:), web, action, preferences, answer); };
    if (action.navigationType != WKNavigationTypeBackForward || !action.targetFrame.mainFrame) return go();
    ++asked; Saw(@"question");
    if (!loss) return go();
    ++lost; Lose(); Saw(@"lost"); loss = nil;
    if (answerAfter > 0) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(answerAfter * NSEC_PER_SEC)), dispatch_get_main_queue(), go); else go();
  }));
  return done = true;
}
static void Serve() {
  for (;;) @autoreleasepool {
    NSData* data = [NSData dataWithContentsOfFile:@((at + "-do").c_str())];
    if (!data) { usleep(2000); continue; }
    [NSFileManager.defaultManager removeItemAtPath:@((at + "-do").c_str()) error:nil];
    NSDictionary* what = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    NSString* act = what[@"act"];
    __block NSMutableDictionary* out = [@{@"id" : what[@"id"]} mutableCopy];
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    dispatch_async(dispatch_get_main_queue(), ^{
      WKWebView* web = Shown();
      out[@"web"] = web ? NSStringFromClass(web.class) : @"none";
      if ([act isEqual:@"arm"]) {
        out[@"hook"] = @(Hook()); loss = [what[@"loss"] isEqual:@"none"] ? nil : what[@"loss"]; answerAfter = [what[@"after"] doubleValue]; lost = asked = 0; trace = [NSMutableArray new]; began = CACurrentMediaTime();
        shownEntry = web.backForwardList.currentItem;
        target = [what[@"way"] isEqual:@"back"] ? web.backForwardList.backItem : web.backForwardList.forwardItem;
      }
      if ([act isEqual:@"again"]) [web goToBackForwardListItem:target];
      if ([act isEqual:@"shown"]) [web goToBackForwardListItem:shownEntry];
      if ([act isEqual:@"js"]) [web evaluateJavaScript:what[@"code"] inFrame:nil inContentWorld:WKContentWorld.pageWorld completionHandler:nil];
      out[@"list"] = web ? List(web) : @"";
      if ([act isEqual:@"lose"]) { loss = what[@"loss"]; Lose(); loss = nil; }
      if ([act isEqual:@"front"]) { [NSApp activateIgnoringOtherApps:YES]; [web.window makeKeyAndOrderFront:nil]; [web.window setFrame:NSMakeRect(20, 60, 980, 660) display:YES]; }
      out[@"frame"] = web ? @[ @(web.window.frame.origin.x), @(NSMaxY(NSScreen.screens.firstObject.frame) - NSMaxY(web.window.frame)), @(NSWidth(web.window.frame)), @(NSHeight(web.window.frame)) ] : @[];
      out[@"url"] = web.URL.absoluteString ?: @""; out[@"loading"] = @(web.loading); out[@"progress"] = @(web.estimatedProgress);
      out[@"back"] = @(web.backForwardList.backList.count); out[@"forward"] = @(web.backForwardList.forwardList.count); out[@"lost"] = @(lost); out[@"asked"] = @(asked); out[@"trace"] = [trace copy] ?: @[];
      if (!web) return (void)dispatch_semaphore_signal(done);
      [web evaluateJavaScript:@"location.href+'|'+(window.mark||'no mark')" inFrame:nil inContentWorld:WKContentWorld.pageWorld completionHandler:^(id value, NSError* error) { NSArray* parts = [[value description] componentsSeparatedByString:@"|"]; out[@"page"] = error ? @"no answer" : parts[0]; out[@"mark"] = error ? @"" : parts.lastObject; dispatch_semaphore_signal(done); }];
    });
    dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC));
    [[NSJSONSerialization dataWithJSONObject:[out copy] options:0 error:nil] writeToFile:@((at + "-did").c_str()) atomically:YES];
  }
}
__attribute__((constructor)) static void Start() { unsetenv("DYLD_INSERT_LIBRARIES"); if (const char* path = getenv("F6_SLIDE")) { at = path; std::thread(Serve).detach(); } }
