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

#endif  // DRIFT_BROWSER_DRIFT_ENGINE_PROFILE_H_
