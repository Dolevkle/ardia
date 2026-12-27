#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <atomic>
#include <chrono>
#include <cstdlib>
#include <dlfcn.h>
#include <string>
#include <thread>
using Clock = std::chrono::steady_clock;
static double Ms(Clock::time_point from) { return std::chrono::duration<double, std::milli>(Clock::now() - from).count(); }
static std::atomic<int> slow, cursorAsked, waited, asked, learnedMain, learnedWorker;
static std::atomic<double> longest;
static std::string at;
static std::atomic<long> front;
static std::atomic<int> bubbles, answered;
static std::atomic<bool> up;
@interface NSObject (Page)
- (void)mouseMoved:(NSEvent*)event;
@end
static bool FromEngine(void* where) { Dl_info in; return dladdr(where, &in) && in.dli_fname && strstr(in.dli_fname, "Chromium Framework"); }
static NSView* Page(NSView* in) {
  if (!in || in.hiddenOrHasHiddenAncestor) return nil;
  NSView* best = [in isKindOfClass:NSClassFromString(@"RenderWidgetHostViewCocoa")] ? in : nil;
  for (NSView* sub in in.subviews) { NSView* one = Page(sub); if (one && (!best || one.frame.size.width * one.frame.size.height > best.frame.size.width * best.frame.size.height)) best = one; }
  return best;
}
static NSView* Shown() {
  NSView* best = nil;
  for (NSWindow* window in NSApp.windows) { if (!window.visible) continue; NSView* one = Page(window.contentView.superview ?: window.contentView); if (one && (!best || one.frame.size.width * one.frame.size.height > best.frame.size.width * best.frame.size.height)) best = one; }
  return best;
}
static id Field(id object, const char* name) { Ivar field = class_getInstanceVariable([object class], name); return field ? object_getIvar(object, field) : nil; }
static void Press(NSString* key) {
  static NSDictionary* codes = @{@"a":@0,@"s":@1,@"d":@2,@"f":@3,@"h":@4,@"g":@5,@"z":@6,@"x":@7,@"c":@8,@"v":@9,@"b":@11,@"q":@12,@"w":@13,@"e":@14,@"r":@15,@"y":@16,@"t":@17,@"o":@31,@"u":@32,@"i":@34,@"p":@35,@"l":@37,@"j":@38,@"k":@40,@"n":@45,@"m":@46,@" ":@49,@"back":@51,@"esc":@53,@"left":@123,@"right":@124,@"return":@36,@"tab":@48,@".":@47};
  const bool undo = [key isEqual:@"undo"];
  NSDictionary* special = @{@"undo":@"z",@"back":@"\x7f",@"esc":@"\x1b",@"left":@"\uf702",@"right":@"\uf703",@"return":@"\r",@"tab":@"\t"};
  NSString* text = special[key] ?: key;
  if ([key isEqual:@"click"] || [key isEqual:@"mouse"] || [key isEqual:@"scroll"]) {
    NSWindow* window = [NSApp windowWithWindowNumber:front];
    const NSPoint at = NSMakePoint(NSWidth(window.frame) * 0.6, NSHeight(window.frame) * 0.7);
    const bool click = [key isEqual:@"click"];
    if ([key isEqual:@"scroll"]) { CGEventRef wheel = CGEventCreateScrollWheelEvent(nullptr, kCGScrollEventUnitPixel, 1, -20); CGEventSetLocation(wheel, CGPointMake(NSMinX(window.frame) + at.x, NSMaxY(NSScreen.screens.firstObject.frame) - NSMinY(window.frame) - at.y)); [NSApp postEvent:[NSEvent eventWithCGEvent:wheel] atStart:NO]; CFRelease(wheel); return; }
    for (NSEventType type : {click ? NSEventTypeLeftMouseDown : NSEventTypeMouseMoved, click ? NSEventTypeLeftMouseUp : NSEventTypeMouseMoved})
      [NSApp postEvent:[NSEvent mouseEventWithType:type location:at modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:front context:nil eventNumber:0 clickCount:click ? 1 : 0 pressure:click ? 1 : 0] atStart:NO];
    return;
  }
  for (NSEventType type : {NSEventTypeKeyDown, NSEventTypeKeyUp})
    [NSApp postEvent:[NSEvent keyEventWithType:type location:NSZeroPoint modifierFlags:undo ? NSEventModifierFlagCommand : 0 timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:front context:nil characters:text charactersIgnoringModifiers:text isARepeat:NO keyCode:[codes[undo ? @"z" : key] unsignedShortValue]] atStart:NO];
}
static void Seen(NSMenu* menu, NSString* how) {
  NSMutableArray* labels = [NSMutableArray new];
  for (NSMenuItem* item in menu.itemArray) if (!item.separatorItem) [labels addObject:item.title];
  [[NSJSONSerialization dataWithJSONObject:@{@"labels" : labels, @"how" : how} options:0 error:nil] writeToFile:@((at + "-menu").c_str()) atomically:YES];
}
static NSMutableDictionary* Do(NSDictionary* what) {
  NSMutableDictionary* out = [NSMutableDictionary new];
  NSString* act = what[@"act"];
  NSSpellChecker* checker = NSSpellChecker.sharedSpellChecker;
  NSView* page = Shown();
  if ([act isEqual:@"slow"]) slow = [what[@"ms"] intValue];
  if ([act isEqual:@"zero"]) { cursorAsked = waited = asked = learnedMain = learnedWorker = bubbles = answered = 0; longest = 0; }
  if ([act isEqual:@"learn"]) [checker learnWord:what[@"word"]];
  if ([act isEqual:@"unlearn"]) [checker unlearnWord:what[@"word"]];
  if ([act isEqual:@"learned"]) { const int was = slow; slow = 0; out[@"yes"] = @([checker hasLearnedWord:what[@"word"]]); slow = was; }
  if ([act isEqual:@"front"]) { [NSApp activateIgnoringOtherApps:YES]; [page.window makeKeyAndOrderFront:nil]; [page.window makeFirstResponder:page]; front = page.window.windowNumber; }
  if ([act isEqual:@"arrow"]) [NSCursor.arrowCursor set];
  if ([act isEqual:@"move"] && page) {
    const NSPoint in = [page convertPoint:NSMakePoint(NSWidth(page.bounds) * [what[@"x"] doubleValue], NSHeight(page.bounds) * [what[@"y"] doubleValue]) toView:nil];
    const NSPoint screen = [page.window convertPointToScreen:in];
    CGWarpMouseCursorPosition(CGPointMake(screen.x, NSMaxY(NSScreen.screens.firstObject.frame) - screen.y));
    NSEvent* event = [NSEvent mouseEventWithType:NSEventTypeMouseMoved location:in modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:page.window.windowNumber context:nil eventNumber:0 clickCount:0 pressure:0];
    [page mouseMoved:event];
  }
  NSCursor* wanted = Field(page, "_currentCursor");
  out[@"cursorRight"] = @(wanted && [NSCursor.currentCursor isEqual:wanted]);
  out[@"wantedIsArrow"] = @([wanted isEqual:NSCursor.arrowCursor]);
  out[@"cursorAsked"] = @(cursorAsked.load()); out[@"waited"] = @(waited.load()); out[@"asked"] = @(asked.load());
  out[@"learnedMain"] = @(learnedMain.load()); out[@"learnedWorker"] = @(learnedWorker.load()); out[@"longest"] = @(longest.load()); out[@"bubbles"] = @(bubbles.load()); out[@"up"] = @(up.load()); out[@"answered"] = @(answered.load());
  out[@"key"] = @(page.window.keyWindow); out[@"active"] = @(NSApp.active); out[@"full"] = @((page.window.styleMask & NSWindowStyleMaskFullScreen) != 0); out[@"page"] = @(page != nil);
  out[@"list"] = @(checker.userReplacementsDictionary.count); out[@"replaces"] = @(NSSpellChecker.automaticTextReplacementEnabled); out[@"focused"] = @(page.window.firstResponder == page);
  return out;
}
static void Swap(Class in, SEL name, id (^make)(IMP was)) { Method method = class_getInstanceMethod(in, name); method_setImplementation(method, imp_implementationWithBlock(make(method_getImplementation(method)))); }
__attribute__((constructor)) static void Begin() {
  const char* path = getenv("F6_THREE");
  if (!path) return;
  unsetenv("DYLD_INSERT_LIBRARIES");
  at = path;
  NSMutableDictionary* given = [[NSUserDefaults.standardUserDefaults volatileDomainForName:NSArgumentDomain] mutableCopy] ?: [NSMutableDictionary new];
  given[@"ApplePersistenceIgnoreState"] = @YES;
  given[@"NSUserDictionaryReplacementItems"] = @[ @{@"on" : @1, @"replace" : @"omw", @"with" : @"On my way!"}, @{@"on" : @1, @"replace" : @"brb", @"with" : @"be right back"} ];
  [NSUserDefaults.standardUserDefaults setVolatileDomain:given forName:NSArgumentDomain];
  Method cursor = class_getClassMethod(NSCursor.class, @selector(currentSystemCursor));
  IMP wasCursor = method_getImplementation(cursor);
  method_setImplementation(cursor, imp_implementationWithBlock(^NSCursor*(id self) { if (FromEngine(__builtin_return_address(0))) ++cursorAsked; return ((NSCursor * (*)(id, SEL)) wasCursor)(self, @selector(currentSystemCursor)); }));
  SEL check = @selector(checkString:range:types:options:inSpellDocumentWithTag:orthography:wordCount:);
  Swap(NSSpellChecker.class, check, ^id(IMP was) { return ^NSArray*(id self, NSString* s, NSRange r, NSTextCheckingTypes t, NSDictionary* o, NSInteger tag, NSOrthography* __autoreleasing* ort, NSInteger* words) {
    if (NSThread.isMainThread && FromEngine(__builtin_return_address(0))) { ++waited; if (slow) usleep(slow * 1000); }
    return ((NSArray * (*)(id, SEL, NSString*, NSRange, NSTextCheckingTypes, NSDictionary*, NSInteger, NSOrthography * __autoreleasing*, NSInteger*)) was)(self, check, s, r, t, o, tag, ort, words);
  }; });
  SEL request = @selector(requestCheckingOfString:range:types:options:inSpellDocumentWithTag:completionHandler:);
  Swap(NSSpellChecker.class, request, ^id(IMP was) { return ^NSInteger(id self, NSString* s, NSRange r, NSTextCheckingTypes t, NSDictionary* o, NSInteger tag, void (^done)(NSInteger, NSArray*, NSOrthography*, NSInteger)) {
    const bool ours = t == NSTextCheckingTypeReplacement && FromEngine(__builtin_return_address(0));
    if (ours) ++asked;
    const int late = ours ? slow.load() : 0;
    void (^after)(NSInteger, NSArray*, NSOrthography*, NSInteger) = late && done ? ^(NSInteger a, NSArray* b, NSOrthography* c, NSInteger d) { dispatch_after(dispatch_time(DISPATCH_TIME_NOW, late * NSEC_PER_MSEC), dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{ done(a, b, c, d); }); } : done;
    return ((NSInteger(*)(id, SEL, NSString*, NSRange, NSTextCheckingTypes, NSDictionary*, NSInteger, id))was)(self, request, s, r, t, o, tag, after);
  }; });
  SEL show = @selector(showCorrectionIndicatorOfType:primaryString:alternativeStrings:forStringInRect:view:completionHandler:);
  Swap(NSSpellChecker.class, show, ^id(IMP was) { return ^void(id self, NSCorrectionIndicatorType type, NSString* first, NSArray* others, NSRect rect, NSView* view, void (^given)(NSString*)) {
    ++bubbles;
    void (^done)(NSString*) = [given copy];
    void (^after)(NSString*) = [^(NSString* accepted) { ++answered; if (done) done(accepted); } copy];
    void (^open)(void) = ^{ up = true; ((void(*)(id, SEL, NSCorrectionIndicatorType, NSString*, NSArray*, NSRect, NSView*, id))was)(self, show, type, first, others, rect, view, after); up = false; };
    if (!getenv("F6_OWN_TURN")) return open();
    CFRunLoopPerformBlock(CFRunLoopGetMain(), kCFRunLoopCommonModes, open);
    CFRunLoopWakeUp(CFRunLoopGetMain());
  }; });
  SEL place = @selector(popUpMenuPositioningItem:atLocation:inView:);
  Swap(NSMenu.class, place, ^id(IMP was) { return ^BOOL(NSMenu* self, NSMenuItem* item, NSPoint point, NSView* view) { Seen(self, @"positioned"); return NO; }; });
  for (SEL one : {@selector(popUpContextMenu:withEvent:forView:), @selector(popUpContextMenu:withEvent:forView:withFont:)}) {
    Method popUp = class_getClassMethod(NSMenu.class, one);
    if (popUp) method_setImplementation(popUp, imp_implementationWithBlock(^(id self, NSMenu* menu, NSEvent* event, NSView* view) { Seen(menu, @"context"); }));
  }
  SEL learned = @selector(hasLearnedWord:);
  Swap(NSSpellChecker.class, learned, ^id(IMP was) { return ^BOOL(id self, NSString* word) {
    if (FromEngine(__builtin_return_address(0))) { NSThread.isMainThread ? ++learnedMain : ++learnedWorker; if (slow) usleep(slow * 1000); }
    return ((BOOL(*)(id, SEL, NSString*))was)(self, learned, word);
  }; });
  std::thread([] { for (;;) { auto from = Clock::now(); dispatch_semaphore_t seen = dispatch_semaphore_create(0); dispatch_async(dispatch_get_main_queue(), ^{ dispatch_semaphore_signal(seen); }); dispatch_semaphore_wait(seen, DISPATCH_TIME_FOREVER); const double took = Ms(from); if (took > longest) longest = took; usleep(2000); } }).detach();
  std::thread([] { for (;;) @autoreleasepool {
    NSString* from = @((at + "-do").c_str());
    NSData* data = [NSData dataWithContentsOfFile:from];
    if (!data) { usleep(2000); continue; }
    [NSFileManager.defaultManager removeItemAtPath:from error:nil];
    NSDictionary* what = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    __block NSMutableDictionary* out = [NSMutableDictionary new];
    if ([what[@"act"] isEqual:@"press"]) Press(what[@"key"]); else dispatch_sync(dispatch_get_main_queue(), ^{ out = Do(what); });
    out[@"id"] = what[@"id"];
    [[NSJSONSerialization dataWithJSONObject:out options:0 error:nil] writeToFile:@((at + "-did").c_str()) atomically:YES];
  } }).detach();
}
