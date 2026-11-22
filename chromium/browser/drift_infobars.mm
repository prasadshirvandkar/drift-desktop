// Chrome's infobars on Drift's pages (docs/chromium-engine.md, phase 4b): chrome.debugger's
// "<extension> started debugging this browser" with its Cancel, and the rest Chrome adds to a
// tab's infobar manager. Chrome draws them in its BrowserView's infobar container, which Drift's
// Browsers don't have, so nothing showed and the user never heard an extension was debugging.
// The engine draws each confirm bar at the top of the page's container, as Chrome drew it in
// CEF's page windows, and the page's view sits below them: message, link, buttons, ✕.

#include "drift/browser/drift_infobars.h"

#include <algorithm>
#include <utility>
#include <vector>

#include "base/memory/raw_ptr.h"
#include "base/strings/sys_string_conversions.h"
#include "components/infobars/content/content_infobar_manager.h"
#include "components/infobars/core/confirm_infobar_delegate.h"
#include "components/infobars/core/infobar.h"
#include "components/infobars/core/infobar_delegate.h"
#include "components/infobars/core/infobar_manager.h"
#include "content/public/browser/web_contents.h"
#include "ui/base/window_open_disposition.h"

namespace {
constexpr CGFloat kBarHeight = 36;
}  // namespace

// One bar: Chrome's own colours for an infobar, from the system's.
@interface DriftInfoBarView : NSView
@property(nonatomic, copy) void (^onButton)(NSInteger which);
@end

@implementation DriftInfoBarView
@synthesize onButton = _onButton;
- (BOOL)wantsUpdateLayer {
  return YES;
}
- (void)updateLayer {
  self.layer.backgroundColor = NSColor.windowBackgroundColor.CGColor;
  self.layer.borderColor = NSColor.separatorColor.CGColor;
}
- (BOOL)acceptsFirstMouse:(NSEvent*)event {
  return YES;
}
- (void)pressed:(NSButton*)sender {
  if (self.onButton) {
    self.onButton(sender.tag);
  }
}
@end

// The bars' column, the first bar on top.
@interface DriftInfoBarsView : NSView
@end

@implementation DriftInfoBarsView
@end

namespace drift {

namespace {

enum Button : NSInteger { kOK = 1, kCancel = 2, kLink = 3, kClose = 4 };

NSButton* MakeButton(NSString* title, NSInteger tag, DriftInfoBarView* target) {
  NSButton* button = [NSButton buttonWithTitle:title target:target action:@selector(pressed:)];
  button.tag = tag;
  button.controlSize = NSControlSizeSmall;
  button.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize];
  [button sizeToFit];
  return button;
}

class Bars : public PageInfoBars, public infobars::InfoBarManager::Observer {
 public:
  Bars(content::WebContents* contents, NSView* container) : container_(container) {
    infobars::ContentInfoBarManager::CreateForWebContents(contents);
    manager_ = infobars::ContentInfoBarManager::FromWebContents(contents);
    page_ = contents->GetNativeView().GetNativeNSView();
    column_ = [[DriftInfoBarsView alloc] initWithFrame:NSZeroRect];
    column_.autoresizingMask = NSViewWidthSizable | NSViewMinYMargin;
    column_.identifier = @"DriftInfoBars";
    [container_ addSubview:column_ positioned:NSWindowAbove relativeTo:nil];
    if (manager_) {
      manager_->AddObserver(this);
    }
    Rebuild();
  }

  ~Bars() override {
    if (manager_) {
      manager_->RemoveObserver(this);
    }
    [column_ removeFromSuperview];
    Place(0);
  }

  // InfoBarManager::Observer:
  void OnInfoBarAdded(infobars::InfoBar*) override { Rebuild(); }
  void OnInfoBarRemoved(infobars::InfoBar*, bool) override { Rebuild(); }
  void OnInfoBarReplaced(infobars::InfoBar*, infobars::InfoBar*) override { Rebuild(); }
  void OnManagerWillBeDestroyed(infobars::InfoBarManager* manager) override {
    manager->RemoveObserver(this);
    manager_ = nullptr;
    Rebuild();
  }

 private:
  // The bars Drift can draw: Chrome's confirm bars (the others are Chrome's own views).
  std::vector<infobars::InfoBar*> Shown() const {
    std::vector<infobars::InfoBar*> shown;
    if (manager_) {
      for (infobars::InfoBar* bar : manager_->infobars()) {
        if (bar->delegate() && bar->delegate()->AsConfirmInfoBarDelegate()) {
          shown.push_back(bar);
        }
      }
    }
    return shown;
  }

  bool StillThere(infobars::InfoBar* bar) const {
    if (!manager_) {
      return false;
    }
    for (infobars::InfoBar* b : manager_->infobars()) {
      if (b == bar) {
        return true;
      }
    }
    return false;
  }

  void Rebuild() {
    for (NSView* v in [column_.subviews copy]) {
      [v removeFromSuperview];
    }
    std::vector<infobars::InfoBar*> shown = Shown();
    CGFloat width = container_.bounds.size.width;
    CGFloat height = kBarHeight * shown.size();
    Place(height);
    CGFloat y = height;
    for (infobars::InfoBar* bar : shown) {
      y -= kBarHeight;
      NSView* view = MakeBar(bar, width);
      view.frame = NSMakeRect(0, y, width, kBarHeight);
      [column_ addSubview:view];
    }
  }

  // The column at the container's top, `height` tall; the page below it.
  void Place(CGFloat height) {
    NSRect bounds = container_.bounds;
    column_.frame = NSMakeRect(0, NSMaxY(bounds) - height, bounds.size.width, height);
    NSRect page = bounds;
    page.size.height = std::max<CGFloat>(0, bounds.size.height - height);
    if (page_.superview == container_ && !NSEqualRects(page_.frame, page)) {
      page_.frame = page;
    }
  }

  NSView* MakeBar(infobars::InfoBar* bar, CGFloat width) {
    infobars::InfoBarDelegate* delegate = bar->delegate();
    ConfirmInfoBarDelegate* confirm = delegate->AsConfirmInfoBarDelegate();
    DriftInfoBarView* view = [[DriftInfoBarView alloc] initWithFrame:NSMakeRect(0, 0, width, kBarHeight)];
    view.wantsLayer = YES;
    view.layer.borderWidth = 0.5;
    view.autoresizingMask = NSViewWidthSizable;
    view.identifier = @"DriftInfoBar";
    view.accessibilityRole = NSAccessibilityGroupRole;
    view.accessibilityLabel = base::SysUTF16ToNSString(confirm->GetMessageText());

    CGFloat right = width - 8;
    auto addRight = [&](NSView* control) {
      NSRect f = control.frame;
      f.origin = NSMakePoint(right - f.size.width, (kBarHeight - f.size.height) / 2);
      control.frame = f;
      control.autoresizingMask = NSViewMinXMargin;
      [view addSubview:control];
      right = f.origin.x - 6;
    };
    if (delegate->IsCloseable()) {
      NSButton* close = MakeButton(@"", kClose, view);
      close.image = [NSImage imageWithSystemSymbolName:@"xmark" accessibilityDescription:@"Close"];
      close.bordered = NO;
      close.frame = NSMakeRect(0, 0, 22, 22);
      addRight(close);
    }
    int buttons = confirm->GetButtons();
    if (buttons & ConfirmInfoBarDelegate::BUTTON_CANCEL) {
      addRight(MakeButton(base::SysUTF16ToNSString(confirm->GetButtonLabel(ConfirmInfoBarDelegate::BUTTON_CANCEL)),
                          kCancel, view));
    }
    if (buttons & ConfirmInfoBarDelegate::BUTTON_OK) {
      NSButton* ok = MakeButton(base::SysUTF16ToNSString(confirm->GetButtonLabel(ConfirmInfoBarDelegate::BUTTON_OK)),
                                kOK, view);
      ok.keyEquivalent = @"";
      ok.bezelColor = NSColor.controlAccentColor;
      addRight(ok);
    }
    std::u16string link = delegate->GetLinkText();
    if (!link.empty()) {
      NSButton* button = MakeButton(base::SysUTF16ToNSString(link), kLink, view);
      button.bordered = NO;
      button.contentTintColor = NSColor.linkColor;
      addRight(button);
    }

    NSImageView* icon = [NSImageView imageViewWithImage:[NSImage imageWithSystemSymbolName:@"info.circle"
                                                                   accessibilityDescription:nil]];
    icon.frame = NSMakeRect(10, (kBarHeight - 16) / 2, 16, 16);
    icon.contentTintColor = NSColor.secondaryLabelColor;
    [view addSubview:icon];
    NSTextField* message = [NSTextField labelWithString:view.accessibilityLabel];
    message.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize];
    message.lineBreakMode = NSLineBreakByTruncatingTail;
    message.cell.truncatesLastVisibleLine = YES;
    [message sizeToFit];
    CGFloat left = 34;
    message.frame = NSMakeRect(left, (kBarHeight - message.frame.size.height) / 2,
                               std::max<CGFloat>(0, right - left), message.frame.size.height);
    message.autoresizingMask = NSViewWidthSizable;
    [view addSubview:message];

    // What Chrome's ConfirmInfoBar does with a press: the delegate says whether the bar goes.
    infobars::InfoBar* target = bar;
    Bars* owner = this;
    view.onButton = ^(NSInteger which) {
      infobars::InfoBar* b = target;
      if (!owner->StillThere(b)) {
        return;
      }
      ConfirmInfoBarDelegate* d = b->delegate()->AsConfirmInfoBarDelegate();
      bool remove = false;
      switch (which) {
        case kOK:
          remove = d->Accept();
          break;
        case kCancel:
          remove = d->Cancel();
          break;
        case kLink:
          remove = d->LinkClicked(WindowOpenDisposition::kNewForegroundTab);
          break;
        case kClose:
          d->InfoBarDismissed();
          remove = true;
          break;
      }
      if (remove && owner->StillThere(b)) {
        b->RemoveSelf();
      }
    };
    return view;
  }

  NSView* __strong container_;
  NSView* __strong page_;
  DriftInfoBarsView* __strong column_;
  raw_ptr<infobars::ContentInfoBarManager> manager_ = nullptr;
};

}  // namespace

PageInfoBars::~PageInfoBars() = default;

std::unique_ptr<PageInfoBars> ShowPageInfoBars(content::WebContents* contents, NSView* container) {
  return std::make_unique<Bars>(contents, container);
}

}  // namespace drift
