// A second launch of Drift while it runs (drift_runtime.mm, patches/0012).

#ifndef DRIFT_BROWSER_DRIFT_RELAUNCH_H_
#define DRIFT_BROWSER_DRIFT_RELAUNCH_H_

namespace base {
class CommandLine;
}

namespace drift {

// Hands the launch's addresses to Drift's relaunch handler. False when Drift set none, so Chrome
// handles the launch itself.
bool HandleRelaunch(const base::CommandLine& command_line);

}  // namespace drift

#endif  // DRIFT_BROWSER_DRIFT_RELAUNCH_H_
