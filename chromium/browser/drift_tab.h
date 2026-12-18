// A tab for each of Drift's pages (Chrome's tabs::TabInterface), so Chrome's tab helpers, which
// Chrome 158 makes for a tab rather than a WebContents, work on them: the pop-up blocker first.
// Drift's tabs live in Drift's sidebar, not a Chrome window: no window, collection or features.

#ifndef DRIFT_BROWSER_DRIFT_TAB_H_
#define DRIFT_BROWSER_DRIFT_TAB_H_

#include <memory>
#include <optional>
#include <string>

#include "base/callback_list.h"
#include "base/memory/raw_ptr.h"
#include "base/memory/weak_ptr.h"
#include "components/tabs/public/tab_interface.h"
#include "ui/base/unowned_user_data/unowned_user_data_host.h"

namespace blocked_content {
class PopupBlockerTabHelper;
}

namespace drift {

class DriftTab : public tabs::TabInterface {
 public:
  explicit DriftTab(content::WebContents* contents);
  DriftTab(const DriftTab&) = delete;
  DriftTab& operator=(const DriftTab&) = delete;
  ~DriftTab() override;

  // Runs `callback` with a page's WebContents whenever its blocked pop-ups change.
  static void SetBlockedPopupsChangedCallback(base::RepeatingCallback<void(content::WebContents*)> callback);

  // tabs::TabInterface:
  base::WeakPtr<TabInterface> GetWeakPtr() override;
  content::WebContents* GetContents() const override;
  void LoadIfNeeded() override;
  std::u16string GetTitle() const override;
  GURL GetURL() const override;
  base::Time GetLastActiveTime() const override;
  Profile* GetProfile() const override;
  void Close() override;
  base::CallbackListSubscription RegisterWillDiscardContents(WillDiscardContentsCallback callback) override;
  bool IsActivated() const override;
  base::CallbackListSubscription RegisterDidActivate(DidActivateCallback callback) override;
  base::CallbackListSubscription RegisterWillDeactivate(WillDeactivateCallback callback) override;
  bool IsVisible() const override;
  bool IsSelected() const override;
  base::CallbackListSubscription RegisterDidBecomeVisible(DidBecomeVisibleCallback callback) override;
  base::CallbackListSubscription RegisterWillBecomeHidden(WillBecomeHiddenCallback callback) override;
  base::CallbackListSubscription RegisterWillDetach(WillDetach callback) override;
  base::CallbackListSubscription RegisterDidInsert(DidInsertCallback callback) override;
  base::CallbackListSubscription RegisterPinnedStateChanged(PinnedStateChangedCallback callback) override;
  base::CallbackListSubscription RegisterGroupChanged(GroupChangedCallback callback) override;
  base::CallbackListSubscription RegisterBlockedStateChanged(BlockedStateChangedCallback callback) override;
  base::CallbackListSubscription RegisterSplitChanged(SplitChangedCallback callback) override;
  bool CanShowModalUI() const override;
  std::unique_ptr<tabs::ScopedTabModalUI> ShowModalUI() override;
  base::CallbackListSubscription RegisterModalUIChanged(TabInterfaceCallback callback) override;
  bool IsInNormalWindow() const override;
  BrowserWindowInterface* GetBrowserWindowInterface() override;
  const BrowserWindowInterface* GetBrowserWindowInterface() const override;
  tabs::TabFeatures* GetTabFeatures() override;
  const tabs::TabFeatures* GetTabFeatures() const override;
  bool IsPinned() const override;
  bool IsBlocked() const override;
  bool IsSplit() const override;
  std::optional<tab_groups::TabGroupId> GetGroup() const override;
  std::optional<split_tabs::SplitTabId> GetSplit() const override;
  tabs::TabCollection* GetParentCollection(base::PassKey<tabs::TabCollection>) const override;
  const tabs::TabCollection* GetParentCollection() const override;
  void OnReparented(tabs::TabCollection* parent, base::PassKey<tabs::TabCollection>) override;
  void OnAncestorChanged(base::PassKey<tabs::TabCollection>) override;
  ui::UnownedUserDataHost& GetUnownedUserDataHost() override;
  const ui::UnownedUserDataHost& GetUnownedUserDataHost() const override;

 private:
  raw_ptr<content::WebContents> contents_;
  ui::UnownedUserDataHost user_data_host_;
  base::RepeatingCallbackList<void(TabInterface*, content::WebContents*, content::WebContents*)> will_discard_;
  base::RepeatingCallbackList<void(TabInterface*)> did_activate_;
  base::RepeatingCallbackList<void(TabInterface*)> will_deactivate_;
  base::RepeatingCallbackList<void(TabInterface*)> did_become_visible_;
  base::RepeatingCallbackList<void(TabInterface*)> will_become_hidden_;
  base::RepeatingCallbackList<void(TabInterface*, DetachReason)> will_detach_;
  base::RepeatingCallbackList<void(TabInterface*)> did_insert_;
  base::RepeatingCallbackList<void(TabInterface*, bool)> pinned_changed_;
  base::RepeatingCallbackList<void(TabInterface*, std::optional<tab_groups::TabGroupId>)> group_changed_;
  base::RepeatingCallbackList<void(TabInterface*, bool)> blocked_changed_;
  base::RepeatingCallbackList<void(TabInterface*, std::optional<split_tabs::SplitTabId>)> split_changed_;
  base::RepeatingCallbackList<void(TabInterface*)> modal_changed_;
  std::unique_ptr<blocked_content::PopupBlockerTabHelper> popup_blocker_;
  base::WeakPtrFactory<DriftTab> weak_factory_{this};
};

}  // namespace drift

#endif  // DRIFT_BROWSER_DRIFT_TAB_H_
