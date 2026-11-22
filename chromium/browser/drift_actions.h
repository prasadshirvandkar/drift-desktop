// Extensions' toolbar actions on the engine (drift_actions.mm).

#ifndef DRIFT_BROWSER_DRIFT_ACTIONS_H_
#define DRIFT_BROWSER_DRIFT_ACTIONS_H_

#ifdef __OBJC__
#import <Foundation/Foundation.h>

@class DriftBrowser;
namespace content {
class WebContents;
}

NS_ASSUME_NONNULL_BEGIN

namespace drift {

// The identifier of the window an action's popup shows in, for Drift to find and frame.
extern NSString* const kExtensionPopupWindowIdentifier;

// Extensions.triggerAction ({"id": extension, "targetId": tab target}) on the browser-level
// channel: the action runs on the tab, and its popup, if any, shows.
void TriggerAction(NSString* params, void (^completion)(NSString* _Nullable result, NSString* _Nullable error));

// The tab whose action's popup `contents` is (its downloads are that tab's), nil for any other page.
DriftBrowser* _Nullable TabForPopup(content::WebContents* contents);

}  // namespace drift

NS_ASSUME_NONNULL_END
#endif

namespace drift {

// From start-up on: chrome.action.openPopup() in a Drift window shows its popup over the tab.
void WatchOpenPopup();

// At shutdown: the open popup goes.
void ClosePopup();

}  // namespace drift

#endif  // DRIFT_BROWSER_DRIFT_ACTIONS_H_
