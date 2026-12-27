#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <string>
#include <thread>
static std::string at;
static NSString* Colour(CGColorRef c) { if (!c) return @"-"; NSColor* s = [[NSColor colorWithCGColor:c] colorUsingColorSpace:NSColorSpace.sRGBColorSpace]; return s ? [NSString stringWithFormat:@"%.2f,%.2f,%.2f,%.2f", s.redComponent, s.greenComponent, s.blueComponent, s.alphaComponent] : @"?"; }
static NSWindow* Main() { for (NSWindow* w in NSApp.orderedWindows) if (w.visible && w.frame.size.width > 500 && w.alphaValue > 0) return w; return nil; }
static void Layers(CALayer* layer, CALayer* root, NSMutableArray* out, int depth) {
  if (!layer || layer.hidden || layer.opacity <= 0 || depth > 40 || out.count > 60) return;
  CGRect f = [layer convertRect:layer.bounds toLayer:root];
  const bool thin = f.size.width > 0 && f.size.width <= 16 && f.size.height >= 250, white = layer.backgroundColor && CGColorGetAlpha(layer.backgroundColor) > 0.05 && f.size.height >= 250;
  if (thin || white) [out addObject:[NSString stringWithFormat:@"%s [%.1f %.1f %.1f %.1f] bg %@ border %.1f contents %d%s", object_getClassName(layer), f.origin.x, f.origin.y, f.size.width, f.size.height, Colour(layer.backgroundColor), layer.borderWidth, layer.contents != nil, thin ? " THIN" : ""]];
  for (CALayer* sub in layer.sublayers) Layers(sub, root, out, depth + 1);
}
static NSDictionary* Look() {
  NSMutableArray* all = [NSMutableArray new];
  for (NSWindow* w in NSApp.windows) {
    if (!w.visible) continue;
    NSMutableArray* layers = [NSMutableArray new];
    CALayer* root = (w.contentView.superview ?: w.contentView).layer;
    Layers(root, root, layers, 0);
    [all addObject:@{ @"class" : @(object_getClassName(w)), @"n" : @(w.windowNumber), @"frame" : NSStringFromRect(w.frame), @"level" : @(w.level), @"alpha" : @(w.alphaValue), @"opaque" : @(w.opaque), @"bg" : Colour(w.backgroundColor.CGColor), @"full" : @((w.styleMask & NSWindowStyleMaskFullScreen) != 0), @"layers" : layers }];
  }
  return @{ @"windows" : all, @"screen" : NSStringFromRect(NSScreen.screens.firstObject.frame), @"scale" : @(NSScreen.screens.firstObject.backingScaleFactor), @"active" : @(NSApp.active) };
}
static void Mouse(CGEventType type, CGPoint point) { CGEventRef e = CGEventCreateMouseEvent(nullptr, type, point, kCGMouseButtonLeft); CGEventPost(kCGHIDEventTap, e); CFRelease(e); }
static void Serve() {
  for (;;) @autoreleasepool {
    NSString* from = @((at + "-do").c_str());
    NSData* data = [NSData dataWithContentsOfFile:from];
    if (!data) { usleep(3000); continue; }
    [NSFileManager.defaultManager removeItemAtPath:from error:nil];
    NSDictionary* what = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    NSString* act = what[@"act"];
    __block CGPoint point = CGPointZero;
    dispatch_sync(dispatch_get_main_queue(), ^{
      if ([act isEqual:@"front"]) { [NSApp activateIgnoringOtherApps:YES]; [Main() makeKeyAndOrderFront:nil]; }
      const NSRect f = Main().frame, screen = NSScreen.screens.firstObject.frame;
      point = CGPointMake(f.origin.x + f.size.width * [what[@"x"] doubleValue], NSMaxY(screen) - NSMaxY(f) + f.size.height * [what[@"y"] doubleValue]);
    });
    if ([act isEqual:@"move"] || [act isEqual:@"press"]) {
      CGEventRef now = CGEventCreate(nullptr); const CGPoint was = CGEventGetLocation(now); CFRelease(now);
      for (int i = 1; i <= 15; i++) { Mouse(kCGEventMouseMoved, CGPointMake(was.x + (point.x - was.x) * i / 15, was.y + (point.y - was.y) * i / 15)); usleep(12000); }
      if ([act isEqual:@"press"]) { usleep(120000); Mouse(kCGEventLeftMouseDown, point); usleep(70000); Mouse(kCGEventLeftMouseUp, point); }
    }
    if ([act isEqual:@"key"]) for (bool down : {true, false}) { CGEventRef e = CGEventCreateKeyboardEvent(nullptr, (CGKeyCode)[what[@"code"] intValue], down); CGEventPost(kCGHIDEventTap, e); CFRelease(e); usleep(60000); }
    __block NSMutableDictionary* out;
    dispatch_sync(dispatch_get_main_queue(), ^{ out = [Look() mutableCopy]; });
    out[@"id"] = what[@"id"];
    [[NSJSONSerialization dataWithJSONObject:out options:0 error:nil] writeToFile:@((at + "-did").c_str()) atomically:YES];
  }
}
__attribute__((constructor)) static void Start() { unsetenv("DYLD_INSERT_LIBRARIES"); const char* path = getenv("F6_SLIDE"); if (!path) return; at = path; std::thread(Serve).detach(); }
