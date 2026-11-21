// A page's right-click menu on the engine: Chrome's own, as in Chrome and Arc, with Drift's changes
// (CEF's MakeArcMenu and OnContextMenuCommand): Drift's Open Link in New Tab, Split View and Little
// Window, Capture Image…, the image search item, no QR code, and Chrome's window, view source and
// Inspect items going to Drift's. patches/0010 gives the hooks into Chrome's RenderViewContextMenu.

#import "drift/engine/DriftCEF.h"

#include <array>
#include <memory>
#include <optional>
#include <string>

#include "base/functional/bind.h"
#include "base/logging.h"
#include "base/strings/sys_string_conversions.h"
#include "chrome/app/chrome_command_ids.h"
#include "chrome/browser/renderer_context_menu/render_view_context_menu.h"
#include "content/public/browser/context_menu_params.h"
#include "content/public/browser/render_frame_host.h"
#include "content/public/browser/web_contents.h"
#include "drift/browser/drift_engine_profile.h"
#include "drift/browser/drift_menu.h"
#include "third_party/blink/public/mojom/context_menu/context_menu.mojom.h"
#include "ui/menus/simple_menu_model.h"

// The class's methods are spread over the engine's files by design.
#pragma clang diagnostic ignored "-Wincomplete-implementation"
#pragma clang diagnostic ignored "-Wobjc-protocol-method-implementation"

namespace drift {

namespace {

// Drift's own items (RenderViewContextMenu::kDriftCommandFirst on).
constexpr int kOpenLinkNewTab = RenderViewContextMenu::kDriftCommandFirst;
constexpr int kOpenLinkSplitView = kOpenLinkNewTab + 1;
constexpr int kOpenLinkLittleWindow = kOpenLinkNewTab + 2;
constexpr int kCaptureImage = kOpenLinkNewTab + 3;

NSString* __strong g_link_title = @"Open Link in New Tab";
BOOL g_link_background = YES;
NSString* _Nullable (^__strong g_image_search_title)(NSString*);
void (^__strong g_view_source_handler)(DriftBrowser*, NSString*);
int g_next_command = -1;

std::u16string U16(NSString* s) {
  return base::SysNSStringToUTF16(s);
}

// No separator first, last or twice in a row, counting only the items that show.
void TidySeparators(ui::SimpleMenuModel* model) {
  bool separator_after = true;  // walking back from the end, which counts as one
  for (size_t i = model->GetItemCount(); i-- > 0;) {
    if (model->GetTypeAt(i) != ui::MenuModel::TYPE_SEPARATOR) {
      if (model->IsVisibleAt(i)) {
        separator_after = false;
      }
    } else if (separator_after) {
      model->RemoveItemAt(i);
    } else {
      separator_after = true;
    }
  }
  for (size_t i = 0; i < model->GetItemCount();) {
    if (model->GetTypeAt(i) == ui::MenuModel::TYPE_SEPARATOR) {
      model->RemoveItemAt(i);
    } else if (model->IsVisibleAt(i)) {
      break;
    } else {
      i++;
    }
  }
}

void RemoveAll(ui::SimpleMenuModel* model, int command) {
  while (std::optional<size_t> i = model->GetIndexOfCommandId(command)) {
    model->RemoveItemAt(*i);
  }
}

DriftBrowser* BrowserOf(RenderViewContextMenu* menu) {
  content::WebContents* contents = menu->GetWebContents();
  return contents ? BrowserForContents(contents) : nil;
}

// Arc's page menus are Chrome's with a few changes (CEF's MakeArcMenu has the details, #276).
void MenuBuilt(RenderViewContextMenu* menu) {
  DriftBrowser* browser = BrowserOf(menu);
  if (!browser) {
    return;  // a page that isn't Drift's (DevTools)
  }
  ui::SimpleMenuModel* model = menu->drift_menu_model();
  const content::ContextMenuParams& params = menu->params();
  id<DriftBrowserDelegate> delegate = browser.delegate;
  if (std::optional<size_t> new_tab = model->GetIndexOfCommandId(IDC_CONTENT_CONTEXT_OPENLINKNEWTAB)) {
    model->RemoveItemAt(*new_tab);
    model->InsertItemAt(*new_tab, kOpenLinkNewTab, U16(g_link_title));
  }
  if (std::optional<size_t> new_window = model->GetIndexOfCommandId(IDC_CONTENT_CONTEXT_OPENLINKNEWWINDOW)) {
    size_t at = *new_window + 1;
    if ([delegate respondsToSelector:@selector(browser:requestsSplitPaneWithURL:)]) {
      model->InsertItemAt(at++, kOpenLinkSplitView, u"Open Link in Split View");
    }
    // Little Windows load in the normal profile: none from an incognito page.
    if (!browser.isIncognito) {
      model->InsertItemAt(at, kOpenLinkLittleWindow, u"Open Link in Little Window");
    }
  }
  for (int command : std::array<int, 6>{IDC_CONTENT_CONTEXT_GENERATE_QR_CODE, IDC_CONTENT_CONTEXT_OPENLINKINPROFILE,
                                        IDC_CONTENT_CONTEXT_OPENLINKSPLITVIEW, IDC_CONTENT_CONTEXT_OPENLINKBOOKMARKAPP,
                                        IDC_CONTENT_CONTEXT_SEARCHLENSFORVIDEOFRAME,
                                        IDC_CONTENT_CONTEXT_SEARCHWEBFORVIDEOFRAME}) {
    RemoveAll(model, command);
  }
  TidySeparators(model);
  // Translate sits with Save As…, Print… and Cast…: no separator before it.
  if (std::optional<size_t> translate = model->GetIndexOfCommandId(IDC_CONTENT_CONTEXT_TRANSLATE); translate && *translate > 0) {
    size_t before = *translate - 1;
    while (before > 0 && model->GetTypeAt(before) != ui::MenuModel::TYPE_SEPARATOR && !model->IsVisibleAt(before)) {
      before--;
    }
    if (model->GetTypeAt(before) == ui::MenuModel::TYPE_SEPARATOR) {
      model->RemoveItemAt(before);
    }
  }
  // Selected text: Search <engine> for "…" before Copy.
  std::optional<size_t> search = model->GetIndexOfCommandId(IDC_CONTENT_CONTEXT_SEARCHWEBFOR);
  std::optional<size_t> copy = model->GetIndexOfCommandId(IDC_CONTENT_CONTEXT_COPY);
  if (params.link_url.is_empty() && !params.is_editable && search && copy && *search > *copy) {
    std::u16string label = model->GetLabelAt(*search);
    model->RemoveItemAt(*search);
    model->InsertItemAt(*copy, IDC_CONTENT_CONTEXT_SEARCHWEBFOR, label);
  }
  // "Search Image with Google" → "Search Google for Image", Chrome's own item for it.
  if (std::optional<size_t> lens = model->GetIndexOfCommandId(IDC_CONTENT_CONTEXT_SEARCHLENSFORIMAGE)) {
    NSString* title = g_image_search_title ? g_image_search_title(base::SysUTF16ToNSString(model->GetLabelAt(*lens))) : nil;
    if (title) {
      model->RemoveItemAt(*lens);
      model->InsertItemAt(*lens, IDC_CONTENT_CONTEXT_SEARCHWEBFORIMAGE, U16(title));
    }
  }
  if (std::optional<size_t> save_image = model->GetIndexOfCommandId(IDC_CONTENT_CONTEXT_SAVEIMAGEAS);
      save_image && params.media_type == blink::mojom::ContextMenuDataMediaType::kImage &&
      [delegate respondsToSelector:@selector(browser:requestsCaptureOfImageAt:)]) {
    model->InsertItemAt(*save_image + 1, kCaptureImage, u"Capture Image…");
  }
  TidySeparators(model);
}

bool MenuCommand(RenderViewContextMenu* menu, int command, int) {
  DriftBrowser* browser = BrowserOf(menu);
  if (!browser) {
    return false;
  }
  const content::ContextMenuParams& params = menu->params();
  id<DriftBrowserDelegate> delegate = browser.delegate;
  NSString* link = base::SysUTF8ToNSString(params.link_url.spec());
  switch (command) {
    case kOpenLinkNewTab:
      [delegate browser:browser requestsNewTabWithURL:link inBackground:g_link_background];
      return true;
    case kOpenLinkSplitView:
      if ([delegate respondsToSelector:@selector(browser:requestsSplitPaneWithURL:)]) {
        [delegate browser:browser requestsSplitPaneWithURL:link];
      }
      return true;
    // Chrome's New Window and Incognito Window items would open Chrome windows: Drift's own.
    case IDC_CONTENT_CONTEXT_OPENLINKNEWWINDOW:
    case IDC_CONTENT_CONTEXT_OPENLINKOFFTHERECORD:
    case kOpenLinkLittleWindow: {
      if (![delegate respondsToSelector:@selector(browser:requestsWindowWithURL:kind:)]) {
        [delegate browser:browser requestsNewTabWithURL:link inBackground:NO];
        return true;
      }
      DriftLinkWindow kind = command == kOpenLinkLittleWindow                   ? DriftLinkWindowLittle
                             : command == IDC_CONTENT_CONTEXT_OPENLINKOFFTHERECORD ? DriftLinkWindowIncognito
                                                                                 : DriftLinkWindowNew;
      [delegate browser:browser requestsWindowWithURL:link kind:kind];
      return true;
    }
    case kCaptureImage:
      if ([delegate respondsToSelector:@selector(browser:requestsCaptureOfImageAt:)]) {
        [delegate browser:browser requestsCaptureOfImageAt:NSMakePoint(params.x, params.y)];
      }
      return true;
    // View Page Source and View Frame Source go where ⌥⌘U goes, a view-source: tab in front (#348).
    case IDC_VIEW_SOURCE:
    case IDC_CONTENT_CONTEXT_VIEWFRAMESOURCE:
      if (!g_view_source_handler) {
        return false;
      }
      g_view_source_handler(browser, base::SysUTF8ToNSString(command == IDC_VIEW_SOURCE ? params.page_url.spec()
                                                                                       : params.frame_url.spec()));
      return true;
    // Chrome's Inspect: Drift's DevTools on that element.
    case IDC_CONTENT_CONTEXT_INSPECTELEMENT:
      [browser showDevToolsInspectingPoint:NSMakePoint(params.x, params.y)];
      return true;
    default:
      return false;
  }
}

struct NamedCommand {
  const char* name;
  int command;
};
constexpr auto kNamedCommands = std::to_array<NamedCommand>({
    {"IDC_VIEW_SOURCE", IDC_VIEW_SOURCE},
    {"IDC_CONTENT_CONTEXT_VIEWFRAMESOURCE", IDC_CONTENT_CONTEXT_VIEWFRAMESOURCE},
    {"IDC_CONTENT_CONTEXT_INSPECTELEMENT", IDC_CONTENT_CONTEXT_INSPECTELEMENT},
    {"IDC_CONTENT_CONTEXT_OPENLINKNEWTAB", kOpenLinkNewTab},
    {"IDC_CONTENT_CONTEXT_OPENLINKNEWWINDOW", IDC_CONTENT_CONTEXT_OPENLINKNEWWINDOW},
    {"IDC_CONTENT_CONTEXT_COPYLINKLOCATION", IDC_CONTENT_CONTEXT_COPYLINKLOCATION},
    {"IDC_CONTENT_CONTEXT_COPY", IDC_CONTENT_CONTEXT_COPY},
    {"IDC_CONTENT_CONTEXT_SAVEIMAGEAS", IDC_CONTENT_CONTEXT_SAVEIMAGEAS},
    {"IDC_CONTENT_CONTEXT_COPYIMAGE", IDC_CONTENT_CONTEXT_COPYIMAGE},
    {"IDC_PRINT", IDC_PRINT},
});

// The page's menu, built but never shown: the test hook runs one of its items.
class UnshownMenu : public RenderViewContextMenu {
 public:
  UnshownMenu(content::RenderFrameHost& frame, const content::ContextMenuParams& params)
      : RenderViewContextMenu(frame, params, /*is_paste_enabled=*/false,
                              /*is_paste_and_match_style_enabled=*/false) {}
  void Show() override {}
};

}  // namespace

void SetUpPageMenus() {
  RenderViewContextMenu::SetDriftCallbacks(base::BindRepeating(&MenuBuilt), base::BindRepeating(&MenuCommand));
}

bool RunPageMenuInstead(content::RenderFrameHost& frame, const content::ContextMenuParams& params) {
  if (g_next_command < 0) {
    return false;
  }
  int command = g_next_command;
  g_next_command = -1;
  NSLog(@"Drift page menu runs command %d", command);
  UnshownMenu menu(frame, params);
  menu.Init();
  menu.ExecuteCommand(command, 0);
  return true;
}

}  // namespace drift

@interface DriftCEFRuntime (DriftEngineMenus)
@end

@implementation DriftCEFRuntime (DriftEngineMenus)

+ (void)setLinkMenuTitle:(NSString*)title opensInBackground:(BOOL)background {
  drift::g_link_title = [title copy];
  drift::g_link_background = background;
}

+ (void)setImageSearchTitle:(NSString* _Nullable (^)(NSString*))block {
  drift::g_image_search_title = [block copy];
}

+ (void)setViewSourceHandler:(void (^)(DriftBrowser*, NSString*))handler {
  drift::g_view_source_handler = [handler copy];
}

+ (BOOL)runNextPageMenuCommand:(NSString*)name {
  std::string wanted = base::SysNSStringToUTF8(name);
  for (const drift::NamedCommand& c : drift::kNamedCommands) {
    if (wanted == c.name) {
      drift::g_next_command = c.command;
      return YES;
    }
  }
  return NO;
}

@end
