// Drift's AppDelegate, which DriftApplication keeps beside Chrome's AppController (drift_runtime.mm).

#ifndef DRIFT_BROWSER_DRIFT_RUNTIME_H_
#define DRIFT_BROWSER_DRIFT_RUNTIME_H_

#import <AppKit/AppKit.h>

namespace drift {

id<NSApplicationDelegate> EmbedderAppDelegate();

// Keeps Chromium running with no Chrome window open: Drift's windows aren't Chrome's, so closing
// the last Chrome window (a DevTools one) would otherwise quit. Held from the first profile until
// Drift quits.
// The last click or Return, if it landed in `page` (a page's view): its modifier keys and how long
// ago, for an Option-clicked link's download (#298). ForgetLastPress: it opened a pane.
bool TakeLastPressIn(NSView* page, NSUInteger* modifiers, NSTimeInterval* age);
void ForgetLastPress();

void HoldKeepAlive();
void ReleaseKeepAlive();

}  // namespace drift

#endif  // DRIFT_BROWSER_DRIFT_RUNTIME_H_
