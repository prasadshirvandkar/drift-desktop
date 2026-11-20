// Drift's own DevTools methods ("Drift.*", or "Cra.*" as the CEF patches name them), answered by
// the engine instead of a page agent: a tab's back and forward list, discarding and loading.
// Ported from scripts/cef-patches/freezing-vote.patch (docs/chromium-engine.md, phase 3).

#ifndef DRIFT_BROWSER_DRIFT_PAGE_METHODS_H_
#define DRIFT_BROWSER_DRIFT_PAGE_METHODS_H_

#include <string>

#include "base/values.h"

namespace content {
class WebContents;
}

namespace drift {

// `method` without its domain ("getHistory"). False when the engine doesn't answer that method
// yet; otherwise `result` or `error` is set.
bool HandlePageMethod(content::WebContents* contents,
                      const std::string& method,
                      const base::DictValue* params,
                      base::DictValue* result,
                      std::string* error);

}  // namespace drift

#endif  // DRIFT_BROWSER_DRIFT_PAGE_METHODS_H_
