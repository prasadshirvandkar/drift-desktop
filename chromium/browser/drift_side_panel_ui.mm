// Chrome's SidePanelUI for Drift's Browsers (docs/chromium-engine.md, phase 4b). Chrome's own one
// (SidePanelCoordinator) comes with BrowserView, so a Drift Browser had none, and Chrome code that
// asks for it unchecked crashed: its commands for Bookmarks, History, Reading List and the like,
// the Reading List toast. Drift shows only extensions' side panels, in its own panel: their
// entries go to Drift as patches/0016's requests do; Chrome's own panels aren't Drift's, and
// stay shut.

#include "drift/browser/drift_side_panel_ui.h"

#include <optional>
#include <string>

#include "base/callback_list.h"
#include "base/memory/raw_ptr.h"
#include "chrome/browser/ui/browser.h"
#include "chrome/browser/ui/side_panel/side_panel_ui.h"
#include "chrome/browser/ui/tabs/tab_strip_model.h"
#include "content/public/browser/web_contents.h"
#include "drift/browser/drift_extension_events.h"
#include "ui/base/unowned_user_data/scoped_unowned_user_data.h"

namespace drift {

namespace {

using Request = extensions::side_panel_util::DriftSidePanelRequest;

class DriftSidePanelUI : public SidePanelUI {
 public:
  explicit DriftSidePanelUI(Browser* browser)
      : browser_(browser), registration_(browser->GetUnownedUserDataHost(), *this) {}

  void Show(SidePanelEntryId entry_id, std::optional<SidePanelOpenTrigger>, bool) override {
    Show(SidePanelEntryKey(entry_id), std::nullopt, false);
  }

  void Show(SidePanelEntryKey entry_key, std::optional<SidePanelOpenTrigger>, bool) override {
    if (Send(entry_key, Request::kOpen)) {
      current_ = entry_key;
      shown_.Notify();
    }
  }

  void ShowFrom(SidePanelEntryKey entry_key, gfx::Rect) override { Show(entry_key, std::nullopt, false); }

  void Close(SidePanelEntryHideReason, bool) override {
    if (current_) {
      Send(*current_, Request::kClose);
      current_.reset();
    }
  }

  void Toggle(SidePanelEntryKey key, SidePanelOpenTrigger) override {
    if (!Send(key, Request::kToggle)) {
      return;
    }
    if (current_ == key) {
      current_.reset();
    } else {
      current_ = key;
      shown_.Notify();
    }
  }

  std::optional<SidePanelEntryId> GetCurrentEntryId() const override {
    return current_ ? std::optional<SidePanelEntryId>(current_->id()) : std::nullopt;
  }
  int GetCurrentEntryDefaultContentWidth() const override { return 0; }
  // Only narrow Android windows defer side panels.
  bool CanShow() const override { return true; }
  bool IsSidePanelShowing() const override { return current_.has_value(); }
  bool IsSidePanelEntryShowing(const SidePanelEntryKey& entry_key) const override { return current_ == entry_key; }
  bool IsSidePanelEntryShowing(const SidePanelEntryKey& entry_key, bool) const override {
    return current_ == entry_key;
  }

  base::CallbackListSubscription RegisterSidePanelShown(ShownCallback callback) override {
    return shown_.Add(std::move(callback));
  }

  // Drift's panel follows its own tabs.
  void OnActiveTabChanged(content::WebContents*, content::WebContents*, bool) override {}

  content::WebContents* GetWebContentsForTest(SidePanelEntryId) override { return nullptr; }
  void DisableAnimationsForTesting() override {}
  void SetNoDelaysForTesting(bool) override {}
  void OverrideContentsWidth(int) override {}
  void ResetContentsWidthOverride() override {}

 private:
  // An extension's entry, for the window's active tab, to Drift; anything else is Chrome's own.
  bool Send(const SidePanelEntryKey& key, Request request) {
    std::optional<extensions::ExtensionId> extension = key.extension_id();
    content::WebContents* tab = browser_->GetTabStripModel()->GetActiveWebContents();
    return extension && tab && RequestExtensionSidePanel(tab, *extension, request);
  }

  raw_ptr<Browser> browser_;
  std::optional<SidePanelEntryKey> current_;
  base::RepeatingClosureList shown_;
  ui::ScopedUnownedUserData<SidePanelUI> registration_;
};

}  // namespace

std::unique_ptr<SidePanelUI> MakeSidePanelUI(Browser* browser) {
  return std::make_unique<DriftSidePanelUI>(browser);
}

}  // namespace drift
