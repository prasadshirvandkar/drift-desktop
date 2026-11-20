// Drift's part in Chrome's start-up (docs/chromium-engine.md).

#ifndef DRIFT_BROWSER_DRIFT_BROWSER_MAIN_EXTRA_PARTS_H_
#define DRIFT_BROWSER_DRIFT_BROWSER_MAIN_EXTRA_PARTS_H_

#include <memory>
#include <string>
#include <vector>

#include "base/memory/raw_ptr.h"
#include "chrome/browser/chrome_browser_main_extra_parts.h"

class Profile;

namespace content {
class WebContents;
}

namespace drift {

// Phase 1: with --drift-test-page=<url>, a plain window shows a page as a plain NSView, the
// WebContents' own, with no Chrome window behind it. --drift-test-pages=<n> makes n pages of it,
// the first shown and the rest hidden, as Drift's tabs are, for the memory comparison with CEF.
// Run with --no-startup-window so Chrome opens no window of its own.
class DriftBrowserMainExtraParts : public ChromeBrowserMainExtraParts {
 public:
  DriftBrowserMainExtraParts();
  DriftBrowserMainExtraParts(const DriftBrowserMainExtraParts&) = delete;
  DriftBrowserMainExtraParts& operator=(const DriftBrowserMainExtraParts&) = delete;
  ~DriftBrowserMainExtraParts() override;

  // ChromeBrowserMainExtraParts:
  void PostProfileInit(Profile* profile, bool is_initial_profile) override;
  void PostBrowserStart() override;
  void PostMainMessageLoopRun() override;

 private:
  struct TestWindow;
  void TestBrowser(const std::string& urls);

  raw_ptr<Profile> profile_ = nullptr;
  std::vector<std::unique_ptr<content::WebContents>> pages_;
  std::unique_ptr<TestWindow> window_;
};

}  // namespace drift

#endif  // DRIFT_BROWSER_DRIFT_BROWSER_MAIN_EXTRA_PARTS_H_
