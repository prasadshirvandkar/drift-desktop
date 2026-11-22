// Events of the engine's own on the browser-level DevTools channel (drift_devtools.mm).

#ifndef DRIFT_BROWSER_DRIFT_DEVTOOLS_EVENTS_H_
#define DRIFT_BROWSER_DRIFT_DEVTOOLS_EVENTS_H_

#ifdef __OBJC__
#import <Foundation/Foundation.h>

namespace drift {

// Sends `method` with `params` to Drift's browser-level event handler, as Chrome's own events go.
void EmitBrowserEvent(NSString* method, NSDictionary* params);

}  // namespace drift
#endif

#endif  // DRIFT_BROWSER_DRIFT_DEVTOOLS_EVENTS_H_
