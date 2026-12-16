// DriftCEF.h: child windows attach with AppKit's exceptions caught (crash-child-window-attach-exception).
// Unlike the rest of DriftCEF, this one is compiled into Drift itself; it keeps to Foundation and AppKit.

#import "DriftCEF.h"

typedef void (*DriftAttachIMP)(id, SEL, NSWindow *_Nullable, NSInteger);

NSString *DriftCallAttachChildWindow(IMP original, NSWindow *parent, NSWindow *child, NSInteger place) {
  @try {
    ((DriftAttachIMP)original)(parent, @selector(addChildWindow:ordered:), child, place);
    return nil;
  } @catch (NSException *exception) {
    return [NSString stringWithFormat:@"%@: %@", exception.name, exception.reason];
  }
}
