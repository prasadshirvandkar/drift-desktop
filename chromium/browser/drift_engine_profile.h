// The profile DriftBrowser pages open in (phase 2a: the start-up profile and its incognito one).

#ifndef DRIFT_BROWSER_DRIFT_ENGINE_PROFILE_H_
#define DRIFT_BROWSER_DRIFT_ENGINE_PROFILE_H_

class Profile;

namespace drift {

void SetEngineProfile(Profile* profile);
// The start-up profile, or its primary off-the-record one; null before start-up made it.
Profile* EngineProfile(bool incognito);

// Closes every DriftBrowser's page: Chrome's shutdown destroys the profiles, which must have no
// WebContents left by then (DriftBrowserMainExtraParts::PostMainMessageLoopRun).
void CloseAllPages();

}  // namespace drift

namespace content {
class WebContents;
}
namespace download {
class DownloadItem;
}
#ifdef __OBJC__
@class DriftBrowser;
namespace drift {
// The DriftBrowser showing `contents`, nil when none does.
DriftBrowser* BrowserForContents(content::WebContents* contents);
}  // namespace drift
#endif

namespace drift {
download::DownloadItem* FindDownload(unsigned int identifier);

// Pages' blocked pop-ups go to their DriftBrowser's delegate (didChangeBlockedPopups:ids:urls:).
void WatchBlockedPopups();

// Drift's settings held for profiles that load later (drift_settings.mm), applied to `profile`.
void ApplySettings(Profile* profile);

// How many of Drift's pages have a WebContents.
long LivePageCount();

// A page's translate state changes go to its delegate (didChangeTranslateState:).
void WatchTranslateStates();

// An MCP client's windowless page (no ad blocking, prompts or menus).
bool IsAgentPage(content::WebContents* contents);

}  // namespace drift

#endif  // DRIFT_BROWSER_DRIFT_ENGINE_PROFILE_H_
