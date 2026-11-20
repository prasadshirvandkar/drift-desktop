// Drift's AppDelegate, which DriftApplication keeps beside Chrome's AppController (drift_runtime.mm).

#ifndef DRIFT_BROWSER_DRIFT_RUNTIME_H_
#define DRIFT_BROWSER_DRIFT_RUNTIME_H_

#import <AppKit/AppKit.h>

namespace drift {

id<NSApplicationDelegate> EmbedderAppDelegate();

}  // namespace drift

#endif  // DRIFT_BROWSER_DRIFT_RUNTIME_H_
