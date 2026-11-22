// Chrome's tab-modal dialogs on Drift's pages (docs/chromium-engine.md, phase 4b): passkeys
// (choosing a passkey, a security key or a phone), a site's sign-in for HTTP authentication and
// the rest of Chrome's web-modal dialogs. In Chrome they hang from its BrowserView, which Drift's
// windows don't have; here they hang from the page's own view in Drift's card, centred at its top,
// as CEF's Alloy pages had them.

#include "drift/browser/drift_modal_dialogs.h"

#import <Cocoa/Cocoa.h>

#include <memory>

#include "components/web_modal/web_contents_modal_dialog_manager.h"

namespace drift {

PageDialogHost::PageDialogHost(content::WebContents* contents, NSView* view) : contents_(contents), view_(view) {
  view.postsFrameChangedNotifications = YES;
  frame_observer_ = [NSNotificationCenter.defaultCenter addObserverForName:NSViewFrameDidChangeNotification
                                                                    object:view
                                                                     queue:nil
                                                                usingBlock:^(NSNotification*) {
                                                                  NotifyPositionRequiresUpdate();
                                                                }];
}

PageDialogHost::~PageDialogHost() {
  [NSNotificationCenter.defaultCenter removeObserver:frame_observer_];
  for (web_modal::ModalDialogHostObserver& observer : observers_) {
    observer.OnHostDestroying();
  }
}

gfx::NativeView PageDialogHost::GetHostView() const {
  return gfx::NativeView(view_);
}

// Centred at the top of the page, as Chrome hangs them under its toolbar.
gfx::Point PageDialogHost::GetDialogPosition(const gfx::Size& size) {
  return gfx::Point(std::max(0, (int)NSWidth(view_.bounds) - size.width()) / 2, 0);
}

void PageDialogHost::AddObserver(web_modal::ModalDialogHostObserver* observer) {
  observers_.AddObserver(observer);
}

void PageDialogHost::RemoveObserver(web_modal::ModalDialogHostObserver* observer) {
  observers_.RemoveObserver(observer);
}

void PageDialogHost::NotifyPositionRequiresUpdate() {
  for (web_modal::ModalDialogHostObserver& observer : observers_) {
    observer.OnPositionRequiresUpdate();
  }
}

gfx::Size PageDialogHost::GetMaximumDialogSize() {
  return gfx::Size(NSWidth(view_.bounds), NSHeight(view_.bounds));
}

web_modal::WebContentsModalDialogHost* PageDialogHost::GetWebContentsModalDialogHost(content::WebContents*) {
  return this;
}

bool PageDialogHost::IsWebContentsVisible(content::WebContents* contents) {
  return contents->GetVisibility() != content::Visibility::HIDDEN;
}

std::unique_ptr<PageDialogHost> HostPageDialogs(content::WebContents* contents, NSView* view) {
  web_modal::WebContentsModalDialogManager::CreateForWebContents(contents);
  auto host = std::make_unique<PageDialogHost>(contents, view);
  web_modal::WebContentsModalDialogManager::FromWebContents(contents)->SetDelegate(host.get());
  return host;
}

void ReattachPageDialogs(content::WebContents* contents, PageDialogHost* host) {
  if (auto* manager = web_modal::WebContentsModalDialogManager::FromWebContents(contents)) {
    manager->SetDelegate(host);
  }
}

}  // namespace drift
