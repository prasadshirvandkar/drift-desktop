// Copyright 2012 The Chromium Authors
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

#include "drift/browser/drift_browser_window.h"

#import <Cocoa/Cocoa.h>

#include <set>
#include <utility>

#include "base/no_destructor.h"

#include "base/feature_list.h"
#include "base/values.h"
#include "build/build_config.h"
#include "chrome/browser/ui/browser_init_state.h"
#include "chrome/browser/ui/browser_window/public/browser_window_features.h"
#include "chrome/browser/ui/browser_window/public/browser_window_interface.h"
#include "chrome/browser/ui/browser_window/public/create_browser_window.h"
#include "chrome/browser/ui/browser_window/public/global_browser_collection.h"
#include "chrome/browser/ui/find_bar/find_bar.h"
#include "chrome/browser/ui/user_education/browser_user_education_interface.h"
#include "chrome/browser/ui/views/bubble_anchor_util_views.h"
#include "components/sharing_message/sharing_dialog_data.h"
#include "components/user_education/common/new_badge/new_badge_controller.h"
#include "content/public/browser/keyboard_event_processing_result.h"
#include "content/public/browser/web_contents.h"
#include "ui/base/mojom/window_show_state.mojom.h"
#include "ui/color/color_provider_key.h"
#include "ui/color/color_provider_manager.h"
#include "ui/gfx/geometry/rect.h"

// DriftBrowserWindow::DriftLocationBar -----------------------------------------

OmniboxView* DriftBrowserWindow::DriftLocationBar::GetOmniboxView() {
  return nullptr;
}

OmniboxPopupView* DriftBrowserWindow::DriftLocationBar::GetOmniboxPopupView() {
  return nullptr;
}

OmniboxController* DriftBrowserWindow::DriftLocationBar::GetOmniboxController() {
  return nullptr;
}

bool DriftBrowserWindow::DriftLocationBar::ShouldCloseOmniboxPopup(
    ui::MouseEvent* event) {
  return false;
}

ChipController* DriftBrowserWindow::DriftLocationBar::GetChipController() {
  return nullptr;
}

LocationBarTesting*
DriftBrowserWindow::DriftLocationBar::GetLocationBarForTesting() {
  return nullptr;
}

LocationBarModel* DriftBrowserWindow::DriftLocationBar::GetLocationBarModel() {
  return nullptr;
}

content::WebContents* DriftBrowserWindow::DriftLocationBar::GetWebContents() {
  return nullptr;
}

std::optional<bubble_anchor_util::AnchorConfiguration>
DriftBrowserWindow::DriftLocationBar::GetChipAnchor() {
  return {};
}

ui::TrackedElement* DriftBrowserWindow::DriftLocationBar::GetAnchorOrNull() {
  return nullptr;
}

BrowserWindowInterface* DriftBrowserWindow::DriftLocationBar::GetBrowser() {
  return nullptr;
}

Profile* DriftBrowserWindow::DriftLocationBar::GetProfile() {
  return nullptr;
}

bool DriftBrowserWindow::DriftLocationBar::IsInitialized() const {
  return true;
}

bool DriftBrowserWindow::DriftLocationBar::IsVisible() const {
  return true;
}

bool DriftBrowserWindow::DriftLocationBar::IsDrawn() const {
  return true;
}

bool DriftBrowserWindow::DriftLocationBar::IsFullscreen() const {
  return false;
}

bool DriftBrowserWindow::DriftLocationBar::IsEditingOrEmpty() const {
  return false;
}

bool DriftBrowserWindow::DriftLocationBar::IsMouseHovered() const {
  return false;
}

bool DriftBrowserWindow::DriftLocationBar::IsFocusWithin() const {
  return false;
}

gfx::Rect DriftBrowserWindow::DriftLocationBar::Bounds() const {
  return gfx::Rect();
}

gfx::Rect DriftBrowserWindow::DriftLocationBar::BoundsInScreen() const {
  return gfx::Rect();
}

gfx::Size DriftBrowserWindow::DriftLocationBar::MinimumSize() const {
  return gfx::Size();
}

gfx::Size DriftBrowserWindow::DriftLocationBar::PreferredSize() const {
  return gfx::Size();
}

bool DriftBrowserWindow::DriftLocationBar::HasSecurityStateChanged() {
  return false;
}

// DriftBrowserWindow ----------------------------------------------------------

namespace {
std::set<const ui::BaseWindow*>& DriftWindows() {
  static base::NoDestructor<std::set<const ui::BaseWindow*>> windows;
  return *windows;
}
}  // namespace

// static
bool DriftBrowserWindow::IsDriftWindow(const ui::BaseWindow* window) {
  return DriftWindows().count(window) > 0;
}

DriftBrowserWindow::DriftBrowserWindow() {
  DriftWindows().insert(this);
  // DriftBrowserWindow will always be instantiated before its Browser.
  // TODO(crbug.com/413168662): This can be removed once Browser is updated to
  // always own its BrowserWindow.
  browser_collection_observation_.Observe(
      GlobalBrowserCollection::GetInstance());
}

DriftBrowserWindow::~DriftBrowserWindow() {
  DriftWindows().erase(this);
  if (browser_) {
    // BrowserWindow implementations are expected to call
    // TearDownPreBrowserWindowDestruction() before destruction.
    browser_->GetFeatures().TearDownPreBrowserWindowDestruction();
    browser_ = nullptr;
  }
}

void DriftBrowserWindow::Close() {
  if (close_callback_) {
    std::move(close_callback_).Run();
  }
  is_closed_ = true;
}

bool DriftBrowserWindow::IsActive() const {
  return native_window_.GetNativeNSWindow().isKeyWindow;
}

ui::ZOrderLevel DriftBrowserWindow::GetZOrderLevel() const {
  return ui::ZOrderLevel::kNormal;
}

gfx::NativeWindow DriftBrowserWindow::GetNativeWindow() const {
  return native_window_;
}

bool DriftBrowserWindow::IsOnCurrentWorkspace() const {
  return true;
}

bool DriftBrowserWindow::IsVisibleOnScreen() const {
  return true;
}

void DriftBrowserWindow::SetTopControlsShownRatio(
    content::WebContents* web_contents,
    float ratio) {}

bool DriftBrowserWindow::DoBrowserControlsShrinkRendererSize(
    const content::WebContents* contents) const {
  return false;
}

ui::NativeTheme* DriftBrowserWindow::GetNativeTheme() {
  return nullptr;
}

const ui::ThemeProvider* DriftBrowserWindow::GetThemeProvider() const {
  return nullptr;
}

const ui::ColorProvider* DriftBrowserWindow::GetColorProvider() const {
  return ui::ColorProviderManager::Get().GetColorProviderFor(
      ui::ColorProviderKey());
}

int DriftBrowserWindow::GetTopControlsHeight() const {
  return 0;
}

void DriftBrowserWindow::SetTopControlsGestureScrollInProgress(
    bool in_progress) {}

std::vector<StatusBubble*> DriftBrowserWindow::GetStatusBubbles() {
  return {};
}

gfx::Rect DriftBrowserWindow::GetRestoredBounds() const {
  return GetBounds();
}

ui::mojom::WindowShowState DriftBrowserWindow::GetRestoredState() const {
  return ui::mojom::WindowShowState::kDefault;
}

// In Chrome's screen coordinates: top-left origin on the primary display.
gfx::Rect DriftBrowserWindow::GetBounds() const {
  NSWindow* window = native_window_.GetNativeNSWindow();
  NSScreen* primary = NSScreen.screens.firstObject;
  if (!window || !primary) {
    return gfx::Rect();
  }
  NSRect f = window.frame;
  return gfx::Rect(NSMinX(f), NSMaxY(primary.frame) - NSMaxY(f), NSWidth(f), NSHeight(f));
}

gfx::Size DriftBrowserWindow::GetContentsSize() const {
  return gfx::Size();
}

void DriftBrowserWindow::SetContentsSize(const gfx::Size& size) {}

bool DriftBrowserWindow::IsMaximized() const {
  return false;
}

bool DriftBrowserWindow::IsMinimized() const {
  return native_window_.GetNativeNSWindow().isMiniaturized;
}

bool DriftBrowserWindow::GetCanResize() {
  return false;
}

ui::mojom::WindowShowState DriftBrowserWindow::GetWindowShowState() const {
  return ui::mojom::WindowShowState::kDefault;
}

bool DriftBrowserWindow::IsFullscreen() const {
  return false;
}

bool DriftBrowserWindow::UpdateToolbarSecurityState() {
  return false;
}

bool DriftBrowserWindow::IsVisible() const {
  return native_window_.GetNativeNSWindow().isVisible;
}

LocationBar* DriftBrowserWindow::GetLocationBar() const {
  return const_cast<DriftLocationBar*>(&location_bar_);
}

ui::AcceleratorProvider* DriftBrowserWindow::GetAcceleratorProvider() {
  return nullptr;
}

PinnedToolbarActions* DriftBrowserWindow::GetPinnedToolbarActions() {
  return nullptr;
}

autofill::AutofillBubbleHandler* DriftBrowserWindow::GetAutofillBubbleHandler() {
  return nullptr;
}

content::KeyboardEventProcessingResult
DriftBrowserWindow::PreHandleKeyboardEvent(
    const input::NativeWebKeyboardEvent& event) {
  return content::KeyboardEventProcessingResult::NOT_HANDLED;
}

bool DriftBrowserWindow::HandleKeyboardEvent(
    const input::NativeWebKeyboardEvent& event) {
  return false;
}

// Drift's sidebar edits tabs; extensions may too (chrome.tabs.create, move, remove).
bool DriftBrowserWindow::IsTabStripEditable() const {
  return true;
}

void DriftBrowserWindow::DisableTabStripEditingForTesting() {
  is_tab_strip_editable_ = false;
}

bool DriftBrowserWindow::IsToolbarVisible() const {
  return false;
}

bool DriftBrowserWindow::IsToolbarShowing() const {
  return false;
}

bool DriftBrowserWindow::IsLocationBarVisible() const {
  return false;
}

bool DriftBrowserWindow::IsUnframedModeEnabled() const {
  return false;
}

BrowserView* DriftBrowserWindow::AsBrowserView() {
  return nullptr;
}

void DriftBrowserWindow::DeleteBrowserWindow() {
  delete this;
}

ShowTranslateBubbleResult DriftBrowserWindow::ShowTranslateBubble(
    content::WebContents* contents,
    translate::TranslateStep step,
    const std::string& source_language,
    const std::string& target_language,
    translate::TranslateErrors error_type,
    bool is_user_gesture) {
  return ShowTranslateBubbleResult::kSuccess;
}

#if BUILDFLAG(IS_CHROMEOS)
void DriftBrowserWindow::ToggleMultitaskMenu() {
  return;
}
#endif  // BUILDFLAG(IS_CHROMEOS)

DownloadBubbleUIController* DriftBrowserWindow::GetDownloadBubbleUIController() {
  return nullptr;
}

std::unique_ptr<FindBar> DriftBrowserWindow::CreateFindBar() {
  return nullptr;
}

web_modal::WebContentsModalDialogHost*
DriftBrowserWindow::GetWebContentsModalDialogHost() {
  return nullptr;
}

web_modal::WebContentsModalDialogHost*
DriftBrowserWindow::GetWebContentsModalDialogHostFor(
    content::WebContents* web_contents) {
  return nullptr;
}

ExclusiveAccessContext* DriftBrowserWindow::GetExclusiveAccessContext() {
  return nullptr;
}

std::string DriftBrowserWindow::GetWorkspace() const {
  return workspace_;
}

bool DriftBrowserWindow::IsVisibleOnAllWorkspaces() const {
  return visible_on_all_workspaces_;
}

std::unique_ptr<content::EyeDropper> DriftBrowserWindow::OpenEyeDropper(
    content::RenderFrameHost* frame,
    content::EyeDropperListener* listener) {
  return nullptr;
}

void DriftBrowserWindow::SetNativeWindow(gfx::NativeWindow window) {
  native_window_ = window;
}

void DriftBrowserWindow::SetCloseCallback(base::OnceClosure close_callback) {
  close_callback_ = std::move(close_callback);
}

void DriftBrowserWindow::OnBrowserCreated(BrowserWindowInterface* browser) {
  if (BrowserInitState::From(browser)->create_params().window == this) {
    browser_ = browser;
    browser_collection_observation_.Reset();
  }
}
