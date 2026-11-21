// A page's JavaScript dialogs on the engine (drift_dialogs.mm).

#ifndef DRIFT_BROWSER_DRIFT_DIALOGS_H_
#define DRIFT_BROWSER_DRIFT_DIALOGS_H_

namespace content {
class JavaScriptDialogManager;
}

namespace drift {

// Shows a normal page's alert(), confirm(), prompt() and "Leave site?" as a sheet on its window.
content::JavaScriptDialogManager* PageDialogs();

}  // namespace drift

#endif  // DRIFT_BROWSER_DRIFT_DIALOGS_H_
