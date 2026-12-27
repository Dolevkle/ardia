#import <AppKit/AppKit.h>
int main(int argc, char **argv) {
  @autoreleasepool {
    NSString *what = @(argv[1]);
    pid_t pid = argc > 2 ? atoi(argv[2]) : 0;
    NSRunningApplication *app = pid ? [NSRunningApplication runningApplicationWithProcessIdentifier:pid] : nil;
    if ([what isEqual:@"quit"]) { printf("%s\n", [app terminate] ? "asked" : "refused"); return 0; }
    if ([what isEqual:@"front"]) {
      printf("%s\n", NSWorkspace.sharedWorkspace.frontmostApplication.localizedName.UTF8String ?: "none");
      return 0;
    }
    NSArray *all = CFBridgingRelease(CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements, kCGNullWindowID));
    int at = 0;
    for (NSDictionary *one in all) {
      CGRect box; CGRectMakeWithDictionaryRepresentation((__bridge CFDictionaryRef)one[(id)kCGWindowBounds], &box);
      int layer = [one[(id)kCGWindowLayer] intValue];
      if (layer >= 20 || layer < 0 || box.size.width < 40 || box.size.height < 40) continue;
      printf("  %d. %s layer %d at %d,%d size %dx%d\n", ++at, [one[(id)kCGWindowOwnerName] UTF8String], layer, (int)box.origin.x, (int)box.origin.y, (int)box.size.width, (int)box.size.height);
    }
  }
}
