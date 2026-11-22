// Drift's say over a page's navigations (drift_navigation.mm).

#ifndef DRIFT_BROWSER_DRIFT_NAVIGATION_H_
#define DRIFT_BROWSER_DRIFT_NAVIGATION_H_

namespace content {
class NavigationThrottleRegistry;
}

namespace drift {

// Called for each navigation (patches/0021): a Drift page's main frame gets Drift's throttle,
// which sends a clicked link to a Peek and a DRM service's page to WebKit.
void CreateNavigationThrottles(content::NavigationThrottleRegistry& registry);

}  // namespace drift

#endif  // DRIFT_BROWSER_DRIFT_NAVIGATION_H_
