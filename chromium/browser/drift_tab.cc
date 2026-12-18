// A tab for each of Drift's pages (drift_tab.h).

#include "drift/browser/drift_tab.h"

#include "base/time/time.h"
#include "chrome/browser/profiles/profile.h"
#include "components/blocked_content/popup_blocker_tab_helper.h"
#include "components/performance_manager/embedder/performance_manager_registry.h"
#include "components/performance_manager/public/graph/page_node.h"
#include "components/performance_manager/public/performance_manager.h"
#include "components/split_tabs/split_tab_id.h"
#include "content/public/browser/navigation_controller.h"
#include "content/public/browser/visibility.h"
#include "content/public/browser/web_contents.h"

namespace drift {

DriftTab::DriftTab(content::WebContents* contents) : contents_(contents) {
  tabs::TabLookupFromWebContents::CreateForWebContents(contents, this);
  popup_blocker_ = std::make_unique<blocked_content::PopupBlockerTabHelper>(*this, contents);
  // A tab to Chrome's performance manager, as Chrome's TabFeatures makes it: its tab decorator,
  // discarding and freezing count on that.
  auto* registry = performance_manager::PerformanceManagerRegistry::GetInstance();
  base::WeakPtr<performance_manager::PageNode> page =
      performance_manager::PerformanceManager::GetPrimaryPageNodeForWebContents(contents);
  if (registry && page && page->GetType() != performance_manager::PageType::kTab) {
    registry->SetPageType(contents, performance_manager::PageType::kTab);
  }
}

DriftTab::~DriftTab() {
  popup_blocker_.reset();
  contents_->RemoveUserData(tabs::TabLookupFromWebContents::UserDataKey());
}

// static
void DriftTab::SetBlockedPopupsChangedCallback(base::RepeatingCallback<void(content::WebContents*)> callback) {
  blocked_content::PopupBlockerTabHelper::SetDriftListChangedCallback(std::move(callback));
}

base::WeakPtr<tabs::TabInterface> DriftTab::GetWeakPtr() {
  return weak_factory_.GetWeakPtr();
}
content::WebContents* DriftTab::GetContents() const {
  return contents_;
}
void DriftTab::LoadIfNeeded() {
  contents_->GetController().LoadIfNecessary();
}
std::u16string DriftTab::GetTitle() const {
  return contents_->GetTitle();
}
GURL DriftTab::GetURL() const {
  return contents_->GetLastCommittedURL();
}
base::Time DriftTab::GetLastActiveTime() const {
  return base::Time::Now();
}
Profile* DriftTab::GetProfile() const {
  return Profile::FromBrowserContext(contents_->GetBrowserContext());
}
// Drift closes its tabs itself.
void DriftTab::Close() {}

base::CallbackListSubscription DriftTab::RegisterWillDiscardContents(WillDiscardContentsCallback callback) {
  return will_discard_.Add(std::move(callback));
}
bool DriftTab::IsActivated() const {
  return IsVisible();
}
base::CallbackListSubscription DriftTab::RegisterDidActivate(DidActivateCallback callback) {
  return did_activate_.Add(std::move(callback));
}
base::CallbackListSubscription DriftTab::RegisterWillDeactivate(WillDeactivateCallback callback) {
  return will_deactivate_.Add(std::move(callback));
}
bool DriftTab::IsVisible() const {
  return contents_->GetVisibility() == content::Visibility::VISIBLE;
}
bool DriftTab::IsSelected() const {
  return IsVisible();
}
base::CallbackListSubscription DriftTab::RegisterDidBecomeVisible(DidBecomeVisibleCallback callback) {
  return did_become_visible_.Add(std::move(callback));
}
base::CallbackListSubscription DriftTab::RegisterWillBecomeHidden(WillBecomeHiddenCallback callback) {
  return will_become_hidden_.Add(std::move(callback));
}
base::CallbackListSubscription DriftTab::RegisterWillDetach(WillDetach callback) {
  return will_detach_.Add(std::move(callback));
}
base::CallbackListSubscription DriftTab::RegisterDidInsert(DidInsertCallback callback) {
  return did_insert_.Add(std::move(callback));
}
base::CallbackListSubscription DriftTab::RegisterPinnedStateChanged(PinnedStateChangedCallback callback) {
  return pinned_changed_.Add(std::move(callback));
}
base::CallbackListSubscription DriftTab::RegisterGroupChanged(GroupChangedCallback callback) {
  return group_changed_.Add(std::move(callback));
}
base::CallbackListSubscription DriftTab::RegisterBlockedStateChanged(BlockedStateChangedCallback callback) {
  return blocked_changed_.Add(std::move(callback));
}
// Drift's tabs are never in one of Chrome's splits (GetSplit), so this never fires.
base::CallbackListSubscription DriftTab::RegisterSplitChanged(SplitChangedCallback callback) {
  return split_changed_.Add(std::move(callback));
}
// Chrome's tab-modal UI hangs off its browser window, which Drift's tabs don't have.
bool DriftTab::CanShowModalUI() const {
  return false;
}
std::unique_ptr<tabs::ScopedTabModalUI> DriftTab::ShowModalUI() {
  return nullptr;
}
base::CallbackListSubscription DriftTab::RegisterModalUIChanged(TabInterfaceCallback callback) {
  return modal_changed_.Add(std::move(callback));
}
bool DriftTab::IsInNormalWindow() const {
  return true;
}
BrowserWindowInterface* DriftTab::GetBrowserWindowInterface() {
  return nullptr;
}
const BrowserWindowInterface* DriftTab::GetBrowserWindowInterface() const {
  return nullptr;
}
tabs::TabFeatures* DriftTab::GetTabFeatures() {
  return nullptr;
}
const tabs::TabFeatures* DriftTab::GetTabFeatures() const {
  return nullptr;
}
bool DriftTab::IsPinned() const {
  return false;
}
bool DriftTab::IsBlocked() const {
  return false;
}
bool DriftTab::IsSplit() const {
  return false;
}
std::optional<tab_groups::TabGroupId> DriftTab::GetGroup() const {
  return std::nullopt;
}
std::optional<split_tabs::SplitTabId> DriftTab::GetSplit() const {
  return std::nullopt;
}
tabs::TabCollection* DriftTab::GetParentCollection(base::PassKey<tabs::TabCollection>) const {
  return nullptr;
}
const tabs::TabCollection* DriftTab::GetParentCollection() const {
  return nullptr;
}
void DriftTab::OnReparented(tabs::TabCollection*, base::PassKey<tabs::TabCollection>) {}
void DriftTab::OnAncestorChanged(base::PassKey<tabs::TabCollection>) {}
ui::UnownedUserDataHost& DriftTab::GetUnownedUserDataHost() {
  return user_data_host_;
}
const ui::UnownedUserDataHost& DriftTab::GetUnownedUserDataHost() const {
  return user_data_host_;
}

}  // namespace drift
