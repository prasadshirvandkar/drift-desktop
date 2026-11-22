// Drift.installFromWebStore on the engine (drift_web_store.mm).

#ifndef DRIFT_BROWSER_DRIFT_WEB_STORE_H_
#define DRIFT_BROWSER_DRIFT_WEB_STORE_H_

#include <string>

#include "base/functional/callback.h"
#include "base/values.h"

namespace content {
class WebContents;
}

namespace drift {

// {"id": extension id, "manifest": {...}}: installs it from the Chrome Web Store in `contents`'s
// profile; `done` gets {"installed": true} (and "already" when it was), or an error, once over.
void InstallFromWebStore(content::WebContents* contents,
                         const base::DictValue* params,
                         base::OnceCallback<void(base::DictValue result, std::string error)> done);

}  // namespace drift

#endif  // DRIFT_BROWSER_DRIFT_WEB_STORE_H_
