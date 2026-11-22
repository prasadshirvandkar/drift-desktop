// Chrome's tab-modal dialogs on Drift's pages (drift_modal_dialogs.mm).

#ifndef DRIFT_BROWSER_DRIFT_MODAL_DIALOGS_H_
#define DRIFT_BROWSER_DRIFT_MODAL_DIALOGS_H_

#include <algorithm>
#include <memory>

#ifdef __OBJC__
#import <Cocoa/Cocoa.h>

#include "base/memory/raw_ptr.h"
#include "base/observer_list.h"
#include "components/web_modal/modal_dialog_host.h"
#include "components/web_modal/web_contents_modal_dialog_host.h"
#include "components/web_modal/web_contents_modal_dialog_manager_delegate.h"
#include "content/public/browser/visibility.h"
#include "content/public/browser/web_contents.h"
#include "ui/gfx/geometry/point.h"
#include "ui/gfx/geometry/size.h"
#include "ui/gfx/native_ui_types.h"

namespace drift {

// The page's view, where Chrome's web-modal dialogs for it hang.
class PageDialogHost : public web_modal::WebContentsModalDialogHost,
                       public web_modal::WebContentsModalDialogManagerDelegate {
 public:
  PageDialogHost(content::WebContents* contents, NSView* view);
  ~PageDialogHost() override;

  // ModalDialogHost:
  gfx::NativeView GetHostView() const override;
  gfx::Point GetDialogPosition(const gfx::Size& size) override;
  void AddObserver(web_modal::ModalDialogHostObserver* observer) override;
  void RemoveObserver(web_modal::ModalDialogHostObserver* observer) override;
  void NotifyPositionRequiresUpdate() override;

  // WebContentsModalDialogHost:
  gfx::Size GetMaximumDialogSize() override;

  // WebContentsModalDialogManagerDelegate:
  web_modal::WebContentsModalDialogHost* GetWebContentsModalDialogHost(content::WebContents*) override;
  bool IsWebContentsVisible(content::WebContents* contents) override;

 private:
  raw_ptr<content::WebContents> contents_;
  NSView* __strong view_;
  id __strong frame_observer_ = nil;
  base::ObserverList<web_modal::ModalDialogHostObserver> observers_;
};


// Chrome's web-modal dialogs for `contents` (passkeys, HTTP sign-in) hang from `view`, the page's
// view in Drift's card. The page keeps the host for as long as it has `contents`.
std::unique_ptr<PageDialogHost> HostPageDialogs(content::WebContents* contents, NSView* view);

// The page joined or left a tab strip, whose Browser made itself the dialog manager's delegate.
void ReattachPageDialogs(content::WebContents* contents, PageDialogHost* host);

}  // namespace drift
#endif

#endif  // DRIFT_BROWSER_DRIFT_MODAL_DIALOGS_H_
