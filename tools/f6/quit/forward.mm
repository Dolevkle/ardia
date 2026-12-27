#import <AppKit/AppKit.h>
#include <signal.h>
static NSString *way;
static void Ask(NSWindow *parent) {
  NSAlert *alert = [NSAlert new];
  alert.messageText = @"Quit?";
  [alert addButtonWithTitle:@"Quit"];
  [alert addButtonWithTitle:@"Cancel"];
  if ([way containsString:@"ignoring"]) [NSApp activateIgnoringOtherApps:YES];
  if ([way containsString:@"new"]) [NSApp activate];
  if ([way containsString:@"sheet"]) {
    [parent makeKeyAndOrderFront:nil];
    if ([way containsString:@"regardless"]) [parent orderFrontRegardless];
    [alert beginSheetModalForWindow:parent completionHandler:^(NSModalResponse) {}];
    return;
  }
  if ([way containsString:@"regardless"])
    CFRunLoopPerformBlock(CFRunLoopGetMain(), kCFRunLoopCommonModes, ^{ [alert.window orderFrontRegardless]; });
  CFRunLoopPerformBlock(CFRunLoopGetMain(), kCFRunLoopCommonModes, ^{ [alert runModal]; });
  CFRunLoopWakeUp(CFRunLoopGetMain());
}
@interface Own : NSObject <NSApplicationDelegate>
@property NSWindow *window;
@end
@implementation Own
- (void)applicationDidFinishLaunching:(NSNotification *)note {
  self.window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 60, 1000, 620) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
  self.window.title = @"Asker";
  [self.window makeKeyAndOrderFront:nil];
  [NSApp activateIgnoringOtherApps:YES];
  signal(SIGUSR1, SIG_IGN);
  static dispatch_source_t poke;
  poke = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, SIGUSR1, 0, dispatch_get_main_queue());
  dispatch_source_set_event_handler(poke, ^{ Ask(self.window); });
  dispatch_resume(poke);
}
- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)app {
  Ask(self.window);
  return NSTerminateLater;
}
@end
int main(int argc, char **argv) {
  way = @(getenv("WAY") ?: "none");
  NSApplication *app = NSApplication.sharedApplication;
  app.activationPolicy = NSApplicationActivationPolicyRegular;
  static Own *own;
  own = [Own new];
  app.delegate = own;
  [app run];
}
