// Drift's say over a page's navigations before their requests go out (CEF's OnBeforeBrowse):
// a link the user clicked may open in a Peek instead (Arc's Peek), and a page Drift shows in the
// other engine (ProtectedMediaSites: WebKit for DRM services) is handed over, cancelled here so a
// sign-in's one-time code isn't spent. patches/0021 adds this throttle to each navigation.

#include "drift/browser/drift_navigation.h"

#import "drift/engine/DriftCEF.h"

#include <memory>

#include "base/strings/sys_string_conversions.h"
#include "content/public/browser/navigation_handle.h"
#include "content/public/browser/navigation_throttle.h"
#include "content/public/browser/navigation_throttle_registry.h"
#include "content/public/browser/web_contents.h"
#include "drift/browser/drift_engine_profile.h"
#include "ui/base/page_transition_types.h"

namespace drift {

namespace {

class DriftNavigationThrottle : public content::NavigationThrottle {
 public:
  using content::NavigationThrottle::NavigationThrottle;

  ThrottleCheckResult WillStartRequest() override {
    DriftBrowser* page = Page();
    if (!page) {
      return PROCEED;
    }
    content::NavigationHandle& handle = *navigation_handle();
    NSString* url = base::SysUTF8ToNSString(handle.GetURL().spec());
    id<DriftBrowserDelegate> delegate = page.delegate;
    // A link the user clicked, not a redirect or history: maybe a Peek, the page staying put.
    ui::PageTransition transition = handle.GetPageTransition();
    if (handle.HasUserGesture() && ui::PageTransitionCoreTypeIs(transition, ui::PAGE_TRANSITION_LINK) &&
        !(transition & ui::PAGE_TRANSITION_FORWARD_BACK) &&
        [delegate respondsToSelector:@selector(browser:opensPeekForURL:shiftClick:newTab:)] &&
        [delegate browser:page opensPeekForURL:url shiftClick:NO newTab:NO]) {
      return CANCEL_AND_IGNORE;
    }
    return HandsOff(page, url);
  }

  ThrottleCheckResult WillRedirectRequest() override {
    DriftBrowser* page = Page();
    return page ? HandsOff(page, base::SysUTF8ToNSString(navigation_handle()->GetURL().spec())) : PROCEED;
  }

  const char* GetNameForLogging() override { return "DriftNavigationThrottle"; }

 private:
  DriftBrowser* Page() { return BrowserForContents(navigation_handle()->GetWebContents()); }

  ThrottleCheckResult HandsOff(DriftBrowser* page, NSString* url) {
    id<DriftBrowserDelegate> delegate = page.delegate;
    NSString* method = navigation_handle()->IsPost() ? @"POST" : @"GET";
    if ([delegate respondsToSelector:@selector(browser:handsOffNavigationToURL:method:)] &&
        [delegate browser:page handsOffNavigationToURL:url method:method]) {
      return CANCEL_AND_IGNORE;
    }
    return PROCEED;
  }
};

}  // namespace

void CreateNavigationThrottles(content::NavigationThrottleRegistry& registry) {
  content::NavigationHandle& handle = registry.GetNavigationHandle();
  if (handle.IsInPrimaryMainFrame() && BrowserForContents(handle.GetWebContents())) {
    registry.AddThrottle(std::make_unique<DriftNavigationThrottle>(registry));
  }
}

}  // namespace drift
