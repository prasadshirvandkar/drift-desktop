// Extensions' live action state and side panel requests on the engine (docs/chromium-engine.md,
// phase 4), as CEF's extensions-action-updates and extension-side-panels patches gave them to
// Drift: Extensions.setActionUpdatesEnabled on the browser-level channel turns on
// Extensions.actionUpdated (an extension's own icon, title and badge, for every tab or one, #106)
// and Extensions.sidePanelRequested (a side panel to show in Drift's panel, patches/0016).

#include "drift/browser/drift_extension_events.h"

#import <Foundation/Foundation.h>

#include <map>
#include <memory>
#include <optional>
#include <string>
#include <vector>

#include "base/base64.h"
#include "base/memory/raw_ptr.h"
#include "base/no_destructor.h"
#include "base/strings/stringprintf.h"
#include "base/strings/sys_string_conversions.h"
#include "chrome/browser/extensions/api/side_panel/side_panel_service.h"
#include "chrome/browser/extensions/extension_action_dispatcher.h"
#include "chrome/browser/extensions/extension_tab_util.h"
#include "chrome/browser/profiles/profile.h"
#include "chrome/browser/ui/extensions/extension_side_panel_utils.h"
#include "content/public/browser/devtools_agent_host.h"
#include "content/public/browser/web_contents.h"
#include "drift/browser/drift_devtools_events.h"
#include "drift/browser/drift_engine_profile.h"
#include "extensions/browser/extension_action.h"
#include "extensions/browser/extension_action_manager.h"
#include "extensions/browser/extension_registry.h"
#include "third_party/skia/include/core/SkColor.h"
#include "ui/gfx/codec/png_codec.h"
#include "ui/gfx/image/image.h"
#include "ui/gfx/image/image_skia.h"
#include "ui/gfx/image/image_skia_rep.h"

namespace drift {

namespace {

// `image` as a PNG data: URL from its largest scale, empty when it has none.
std::string PngDataUrl(const gfx::Image& image) {
  if (image.IsEmpty()) {
    return std::string();
  }
  const std::vector<gfx::ImageSkiaRep> reps = image.AsImageSkia().image_reps();
  const gfx::ImageSkiaRep* best = nullptr;
  for (const gfx::ImageSkiaRep& rep : reps) {
    if (!best || rep.scale() > best->scale()) {
      best = &rep;
    }
  }
  if (!best || best->GetBitmap().drawsNothing()) {
    return std::string();
  }
  std::optional<std::vector<uint8_t>> png =
      gfx::PNGCodec::EncodeBGRASkBitmap(best->GetBitmap(), /*discard_transparency=*/false);
  return png ? "data:image/png;base64," + base::Base64Encode(*png) : std::string();
}

std::string Hex(SkColor color) {
  return base::StringPrintf("#%02X%02X%02X%02X", SkColorGetR(color), SkColorGetG(color), SkColorGetB(color),
                            SkColorGetA(color));
}

std::string ProfileName(content::BrowserContext* context) {
  return Profile::FromBrowserContext(context)->GetOriginalProfile()->GetBaseName().AsUTF8Unsafe();
}

// What was last reported for each profile/extension/target, so only changes go out.
std::map<std::string, std::string>& Reported() {
  static base::NoDestructor<std::map<std::string, std::string>> reported;
  return *reported;
}

// What the extension set for a tab (that tab's own values only), or with no `web_contents` its
// values for every tab.
void ReportAction(const extensions::ExtensionAction& action,
                  content::WebContents* web_contents,
                  content::BrowserContext* context) {
  if (!context) {
    return;
  }
  const std::string profile = ProfileName(context);
  int tab_id = extensions::ExtensionAction::kDefaultTabId;
  std::string target_id;
  if (web_contents) {
    // Drift knows a tab by its page target: one DevTools never listed has none, and a page being
    // destroyed (its values cleared) can't get one now.
    if (web_contents->IsBeingDestroyed() || !content::DevToolsAgentHost::HasFor(web_contents)) {
      if (content::DevToolsAgentHost::HasFor(web_contents)) {
        Reported().erase(profile + "/" + action.extension_id() + "/" +
                         content::DevToolsAgentHost::GetOrCreateFor(web_contents)->GetId());
      }
      return;
    }
    target_id = content::DevToolsAgentHost::GetOrCreateFor(web_contents)->GetId();
    tab_id = extensions::ExtensionTabUtil::GetTabId(web_contents);
  }
  const std::string key = profile + "/" + action.extension_id() + "/" + target_id;
  const bool for_tab = !target_id.empty();
  const std::string icon = PngDataUrl(!for_tab || action.HasIcon(tab_id) ? action.GetExplicitlySetIcon(tab_id)
                                                                         : action.GetDeclarativeIcon(tab_id));
  const std::string title = !for_tab || action.HasTitle(tab_id) ? action.GetTitle(tab_id) : "";
  // A tab's badge is its own text, else the declarativeNetRequest count when the extension asked.
  const std::string badge_text = !for_tab ? action.GetExplicitlySetBadgeText(tab_id)
                                 : action.HasBadgeText(tab_id) || action.HasDNRActionCount(tab_id)
                                     ? action.GetDisplayBadgeText(tab_id)
                                     : "";
  const std::string badge_color =
      !for_tab || action.HasBadgeBackgroundColor(tab_id) ? Hex(action.GetBadgeBackgroundColor(tab_id)) : "";
  const std::string badge_text_color =
      !for_tab || action.HasBadgeTextColor(tab_id) ? Hex(action.GetBadgeTextColor(tab_id)) : "";
  const std::string state = icon + "\n" + title + "\n" + badge_text + "\n" + badge_color + "\n" + badge_text_color;
  const bool empty = icon.empty() && title.empty() && badge_text.empty() && badge_color.empty() &&
                     badge_text_color.empty();
  auto it = Reported().find(key);
  if (it == Reported().end() ? (empty && for_tab) : it->second == state) {
    return;
  }
  if (empty) {
    Reported().erase(key);
  } else {
    Reported()[key] = state;
  }
  NSMutableDictionary* params = [@{
    @"id" : base::SysUTF8ToNSString(action.extension_id()),
    @"profile" : base::SysUTF8ToNSString(profile),
    @"icon" : base::SysUTF8ToNSString(icon),
    @"title" : base::SysUTF8ToNSString(title),
    @"badgeText" : base::SysUTF8ToNSString(badge_text),
    @"badgeColor" : base::SysUTF8ToNSString(badge_color),
    @"badgeTextColor" : base::SysUTF8ToNSString(badge_text_color),
  } mutableCopy];
  if (for_tab) {
    params[@"targetId"] = base::SysUTF8ToNSString(target_id);
  }
  EmitBrowserEvent(@"Extensions.actionUpdated", params);
}

class ActionWatch : public extensions::ExtensionActionDispatcher::Observer {
 public:
  explicit ActionWatch(extensions::ExtensionActionDispatcher* dispatcher) : dispatcher_(dispatcher) {
    dispatcher_->AddObserver(this);
  }
  ~ActionWatch() override {
    if (dispatcher_) {
      dispatcher_->RemoveObserver(this);
    }
  }
  bool Watches(extensions::ExtensionActionDispatcher* dispatcher) const { return dispatcher_ == dispatcher; }

  void OnExtensionActionUpdated(extensions::ExtensionAction* action,
                                content::WebContents* web_contents,
                                content::BrowserContext* context) override {
    ReportAction(*action, web_contents, context);
  }
  void OnShuttingDown() override {
    dispatcher_->RemoveObserver(this);
    dispatcher_ = nullptr;
  }

 private:
  raw_ptr<extensions::ExtensionActionDispatcher> dispatcher_;
};

std::vector<std::unique_ptr<ActionWatch>>& Watches() {
  static base::NoDestructor<std::vector<std::unique_ptr<ActionWatch>>> watches;
  return *watches;
}

bool g_enabled = false;

// Watches `profile`'s actions and reports each extension's values for every tab so far.
void WatchProfile(Profile* profile) {
  extensions::ExtensionActionDispatcher* dispatcher = extensions::ExtensionActionDispatcher::Get(profile);
  if (!dispatcher) {
    return;
  }
  for (const auto& watch : Watches()) {
    if (watch->Watches(dispatcher)) {
      return;
    }
  }
  Watches().push_back(std::make_unique<ActionWatch>(dispatcher));
  extensions::ExtensionActionManager* manager = extensions::ExtensionActionManager::Get(profile);
  extensions::ExtensionRegistry* registry = extensions::ExtensionRegistry::Get(profile);
  if (!manager || !registry) {
    return;
  }
  for (const auto& extension : registry->enabled_extensions()) {
    if (extensions::ExtensionAction* action = manager->GetExtensionAction(*extension)) {
      ReportAction(*action, nullptr, profile);
    }
  }
}

// A side panel request (patches/0016), with the panel's page for that tab; false (Chrome keeps it)
// when the extension has no panel there.
bool SidePanelRequested(content::WebContents* web_contents,
                        const extensions::ExtensionId& extension_id,
                        extensions::side_panel_util::DriftSidePanelRequest request) {
  using Request = extensions::side_panel_util::DriftSidePanelRequest;
  if (!g_enabled || !web_contents) {
    return false;
  }
  content::BrowserContext* context = web_contents->GetBrowserContext();
  const extensions::Extension* extension =
      extensions::ExtensionRegistry::Get(context)->enabled_extensions().GetByID(extension_id);
  if (!extension) {
    return false;
  }
  std::string url;
  if (request != Request::kClose) {
    extensions::SidePanelService* service = extensions::SidePanelService::Get(context);
    if (!service) {
      return false;
    }
    extensions::api::side_panel::PanelOptions options =
        service->GetOptions(*extension, extensions::ExtensionTabUtil::GetTabId(web_contents));
    if (!options.path || options.path->empty() || (options.enabled.has_value() && !*options.enabled)) {
      return false;
    }
    url = extension->ResolveExtensionURL(*options.path).spec();
  }
  NSString* kind = request == Request::kToggle ? @"toggle" : request == Request::kOpen ? @"open" : @"close";
  EmitBrowserEvent(@"Extensions.sidePanelRequested", @{
    @"id" : base::SysUTF8ToNSString(extension_id),
    @"profile" : base::SysUTF8ToNSString(ProfileName(context)),
    @"request" : kind,
    @"url" : base::SysUTF8ToNSString(url),
    @"targetId" : base::SysUTF8ToNSString(content::DevToolsAgentHost::GetOrCreateFor(web_contents)->GetId()),
  });
  return true;
}

}  // namespace

bool RequestExtensionSidePanel(content::WebContents* web_contents,
                               const std::string& extension_id,
                               extensions::side_panel_util::DriftSidePanelRequest request) {
  return SidePanelRequested(web_contents, extension_id, request);
}

void SetActionUpdatesEnabled(bool enabled) {
  g_enabled = enabled;
  if (!enabled) {
    Watches().clear();
    Reported().clear();
    extensions::side_panel_util::SetDriftSidePanelHandler(nullptr);
    return;
  }
  extensions::side_panel_util::SetDriftSidePanelHandler(&SidePanelRequested);
  for (Profile* profile : LoadedProfiles()) {
    WatchProfile(profile);
  }
}

void WatchActionsInProfile(Profile* profile) {
  if (g_enabled) {
    WatchProfile(profile);
  }
}

void StopExtensionEvents() {
  SetActionUpdatesEnabled(false);
}

}  // namespace drift
