// Drift's own DevTools methods on the engine (drift_page_methods.h).

#include "drift/browser/drift_page_methods.h"

#include <algorithm>
#include <limits>
#include <memory>
#include <vector>

#include "base/base64.h"
#include "base/feature_list.h"
#include "base/functional/callback_helpers.h"
#include "base/pickle.h"
#include "base/supports_user_data.h"
#include "components/performance_manager/freezing/freezing_policy.h"
#include "components/performance_manager/public/freezing/freezing.h"
#include "components/performance_manager/public/graph/page_node.h"
#include "components/performance_manager/public/performance_manager.h"
#include "components/sessions/content/content_serialized_navigation_builder.h"
#include "components/sessions/core/serialized_navigation_entry.h"
#include "components/sessions/core/session_constants.h"
#include "content/public/browser/drift_live_connection.h"
#include "content/public/browser/navigation_controller.h"
#include "content/public/browser/navigation_entry.h"
#include "content/public/browser/render_frame_host.h"
#include "content/public/browser/render_process_host.h"
#include "content/public/browser/restore_type.h"
#include "content/public/browser/web_contents.h"
#include "content/public/common/content_features.h"
#include "chrome/browser/picture_in_picture/auto_picture_in_picture_tab_helper.h"
#include "chrome/browser/picture_in_picture/picture_in_picture_window_manager.h"
#include "chrome/browser/translate/chrome_translate_client.h"
#include "components/translate/core/browser/language_state.h"
#include "components/translate/core/browser/translate_download_manager.h"
#include "components/translate/core/browser/translate_manager.h"
#include "components/translate/core/browser/translate_prefs.h"
#include "content/browser/media/session/media_session_impl.h"
#include "content/public/browser/media_session.h"
#include "services/media_session/public/mojom/media_session.mojom.h"

namespace drift {

namespace {

// As a session command holds an entry's page state (scroll position, form contents).
constexpr size_t kMaxHistoryEntrySize = std::numeric_limits<uint16_t>::max() - 1024;

// "getHistory": the last committed entry and up to gMaxPersistNavigationCount entries on each side
// of it, pickled and base64ed: {"history", "index" (the current one's position), "url"}.
void GetHistory(content::WebContents* contents, base::DictValue* result) {
  content::NavigationController& controller = contents->GetController();
  const int current = controller.GetLastCommittedEntryIndex();
  content::NavigationEntry* current_entry = controller.GetLastCommittedEntry();
  std::vector<sessions::SerializedNavigationEntry> navigations;
  int index = 0;
  if (current >= 0 && current_entry && !current_entry->IsInitialEntry()) {
    const int first = std::max(current - sessions::gMaxPersistNavigationCount, 0);
    const int last = std::min(current + sessions::gMaxPersistNavigationCount, controller.GetEntryCount() - 1);
    for (int i = first; i <= last; ++i) {
      content::NavigationEntry* entry = controller.GetEntryAtIndex(i);
      if (!entry || entry->IsInitialEntry()) {
        continue;
      }
      if (i == current) {
        index = static_cast<int>(navigations.size());
      }
      navigations.push_back(sessions::ContentSerializedNavigationBuilder::FromNavigationEntry(i, entry));
    }
  }
  std::string history;
  if (!navigations.empty()) {
    base::Pickle pickle;
    pickle.WriteInt(static_cast<int>(navigations.size()));
    for (const auto& navigation : navigations) {
      navigation.WriteToPickle(kMaxHistoryEntrySize, &pickle);
    }
    history = base::Base64Encode(pickle.AsBytes());
  }
  result->Set("history", history);
  result->Set("index", index);
  result->Set("url", navigations.empty() ? std::string() : navigations[index].virtual_url().spec());
}

// "restoreHistory" {"history", "index"}: puts such a list into a page that hasn't navigated yet,
// as Chrome's session restore does, and loads entry `index`. {"restored": count}.
void RestoreHistory(content::WebContents* contents,
                    const base::DictValue* params,
                    base::DictValue* result,
                    std::string* error) {
  const std::string* encoded = params ? params->FindString("history") : nullptr;
  std::optional<int> index = params ? params->FindInt("index") : std::nullopt;
  std::string bytes;
  if (!encoded || !index || !base::Base64Decode(*encoded, &bytes)) {
    *error = "needs history (base64) and index";
    return;
  }
  base::Pickle pickle = base::Pickle::WithUnownedBuffer(base::as_byte_span(bytes));
  base::PickleIterator iterator(pickle);
  int count = 0;
  if (!iterator.ReadInt(&count) || count <= 0 || count > 2 * sessions::gMaxPersistNavigationCount + 1 ||
      *index < 0 || *index >= count) {
    *error = "unreadable history";
    return;
  }
  std::vector<sessions::SerializedNavigationEntry> navigations(count);
  for (int i = 0; i < count; ++i) {
    if (!navigations[i].ReadFromPickle(&iterator)) {
      *error = "unreadable history";
      return;
    }
    navigations[i].set_index(i);
  }
  content::NavigationController& controller = contents->GetController();
  content::NavigationEntry* committed = controller.GetLastCommittedEntry();
  if (controller.GetEntryCount() > 1 || controller.GetPendingEntry() || (committed && !committed->IsInitialEntry())) {
    *error = "the page has navigated already";
    return;
  }
  std::vector<std::unique_ptr<content::NavigationEntry>> entries =
      sessions::ContentSerializedNavigationBuilder::ToNavigationEntries(navigations, contents->GetBrowserContext());
  controller.Restore(*index, content::RestoreType::kRestored, &entries);
  controller.LoadIfNecessary();
  result->Set("restored", count);
}

// A page's freezing vote, held while Drift asks for it, like Arc's freeze token. Chromium freezes
// the page only while no CannotFreezeReason applies (audible, capturing, Web Locks, WebRTC, ...).
const char kFreezingVoteKey[] = "drift-freezing-vote";

struct FreezingVoteData : public base::SupportsUserData::Data {
  explicit FreezingVoteData(content::WebContents* contents) : vote(contents) {}
  performance_manager::freezing::FreezingVote vote;
};

base::ListValue ReasonList(const performance_manager::freezing::CannotFreezeReasonSet& reasons) {
  base::ListValue list;
  for (auto reason : reasons) {
    list.Append(performance_manager::freezing::CannotFreezeReasonToString(reason));
  }
  return list;
}

bool FreezingAvailable(content::WebContents* contents) {
  auto* graph = performance_manager::PerformanceManager::GetGraph();
  return performance_manager::PerformanceManager::GetPrimaryPageNodeForWebContents(contents) && graph &&
         graph->GetRegisteredObjectAs<performance_manager::FreezingPolicy>();
}

// "getFreezingState": whether the page has Drift's vote, is frozen, and why the policy won't.
void GetFreezingState(content::WebContents* contents, base::DictValue* result) {
  result->Set("vote", !!contents->GetUserData(kFreezingVoteKey));
  // A WebSocket or WebTransport connection keeps the page from freezing (patches/0035).
  result->Set("liveConnection", content::DriftPageHasOpenedLiveConnection(contents));
  if (!FreezingAvailable(contents)) {
    return;
  }
  const performance_manager::PageNode* page =
      performance_manager::PerformanceManager::GetPrimaryPageNodeForWebContents(contents).get();
  result->Set("frozen", page->GetLifecycleState() == performance_manager::mojom::LifecycleState::kFrozen);
  auto details = performance_manager::freezing::GetCanFreezeDetailsForPageNode(page);
  result->Set("reasons", ReasonList(details.cannot_freeze_reasons));
  result->Set("connectedReasons", ReasonList(details.cannot_freeze_reasons_connected_pages));
}

// "setFreezingVote" {"vote": bool}: sets or drops the vote.
void SetFreezingVote(content::WebContents* contents, const base::DictValue* params, std::string* error) {
  if (!(params && params->FindBool("vote").value_or(false))) {
    contents->RemoveUserData(kFreezingVoteKey);
    return;
  }
  if (contents->GetUserData(kFreezingVoteKey)) {
    return;
  }
  // FreezingVote CHECKs both.
  if (!FreezingAvailable(contents)) {
    *error = "freezing is not available for this page";
    return;
  }
  contents->SetUserData(kFreezingVoteKey, std::make_unique<FreezingVoteData>(contents));
}

// "discard": the page's renderer goes, the WebContents keeps its back and forward list, and
// showing it loads the page again (Chrome's TabLifecycleUnit with WebContentsDiscard).
void Discard(content::WebContents* contents, base::DictValue* result, std::string* error) {
  if (!base::FeatureList::IsEnabled(features::kWebContentsDiscard)) {
    *error = "discarding needs the WebContentsDiscard feature";
    return;
  }
  if (!contents->WasDiscarded()) {
    content::RenderFrameHost* main_frame = contents->GetPrimaryMainFrame();
    result->Set("processEnded",
                main_frame && main_frame->GetProcess()->FastShutdownIfPossible(
                                  1u, /*skip_unload_handlers=*/false, /*ignore_workers=*/false,
                                  /*ignore_keep_alive=*/false, /*ignore_pending_reuse=*/false,
                                  /*use_outermost_main_frame_check=*/true));
    contents->Discard(base::DoNothing());
  }
  result->Set("discarded", contents->WasDiscarded());
}

}  // namespace

// The page's media session as Chromium routes it (the frame whose navigator.mediaSession handlers
// answer), like Arc's media actions (CEF's freezing-vote patch). No params: {"actions":[names],
// "pictureInPicture":bool}; {"action":name}: runs the page's handler, "handled" false when it has
// none.
struct MediaActionName {
  media_session::mojom::MediaSessionAction action;
  const char* name;
};
constexpr MediaActionName kMediaActions[] = {
    {media_session::mojom::MediaSessionAction::kPlay, "play"},
    {media_session::mojom::MediaSessionAction::kPause, "pause"},
    {media_session::mojom::MediaSessionAction::kPreviousTrack, "previoustrack"},
    {media_session::mojom::MediaSessionAction::kNextTrack, "nexttrack"},
    {media_session::mojom::MediaSessionAction::kSeekBackward, "seekbackward"},
    {media_session::mojom::MediaSessionAction::kSeekForward, "seekforward"},
    {media_session::mojom::MediaSessionAction::kSkipAd, "skipad"},
    {media_session::mojom::MediaSessionAction::kStop, "stop"},
    {media_session::mojom::MediaSessionAction::kToggleMicrophone, "togglemicrophone"},
    {media_session::mojom::MediaSessionAction::kToggleCamera, "togglecamera"},
    {media_session::mojom::MediaSessionAction::kHangUp, "hangup"},
    {media_session::mojom::MediaSessionAction::kPreviousSlide, "previousslide"},
    {media_session::mojom::MediaSessionAction::kNextSlide, "nextslide"},
};

void MediaSession(content::WebContents* contents,
                  const base::DictValue* params,
                  base::DictValue* result,
                  std::string* error) {
  auto* session = static_cast<content::MediaSessionImpl*>(content::MediaSession::GetIfExists(contents));
  result->Set("pictureInPicture", PictureInPictureWindowManager::GetInstance()->GetWebContents() == contents);
  const std::string* name = params ? params->FindString("action") : nullptr;
  if (!name) {
    base::ListValue actions;
    for (const auto& entry : kMediaActions) {
      if (session && session->ShouldRouteAction(entry.action)) {
        actions.Append(entry.name);
      }
    }
    result->Set("actions", std::move(actions));
    return;
  }
  const MediaActionName* found = nullptr;
  for (const auto& entry : kMediaActions) {
    if (*name == entry.name) {
      found = &entry;
    }
  }
  if (!found) {
    *error = "unknown media session action";
    return;
  }
  const bool routed = session && session->ShouldRouteAction(found->action);
  if (routed) {
    session->DidReceiveAction(found->action);
  }
  result->Set("handled", routed);
}

// Chrome's automatic Picture in Picture (AutoPictureInPictureTabHelper, patches/0019), which Drift
// drives as its tabs hide and show: {"tab":"hidden"} asks a page in a call to open its window
// ({"asked":bool}); {"tab":"shown"} closes the window it opened.
void AutoPictureInPicture(content::WebContents* contents,
                          const base::DictValue* params,
                          base::DictValue* result,
                          std::string* error) {
  auto* helper = AutoPictureInPictureTabHelper::FromWebContents(contents);
  const std::string* tab = params ? params->FindString("tab") : nullptr;
  if (!helper) {
    *error = "no automatic Picture in Picture for this page";
    return;
  }
  if (tab && *tab == "shown") {
    helper->OnTabBecameActive();
    return;
  }
  if (!tab || *tab != "hidden") {
    *error = "tab must be hidden or shown";
    return;
  }
  result->Set("pictureInPicture", PictureInPictureWindowManager::GetInstance()->GetWebContents() == contents);
  result->Set("asked", helper->DriftOnTabHidden());
}

// Arc's translate UI, which Drift draws (patches/0020): each method replies with the page's state;
// getTranslateState adds the languages Chrome translates to; translatePage translates to
// params.target or the language Chrome picks; neverTranslateSite puts the site on Chrome's
// never-translate list, or takes it off with params.never false.
void Translate(content::WebContents* contents,
               const std::string& method,
               const base::DictValue* params,
               base::DictValue* result,
               std::string* error) {
  ChromeTranslateClient* client = ChromeTranslateClient::FromWebContents(contents);
  translate::TranslateManager* manager = client ? client->GetTranslateManager() : nullptr;
  if (!manager) {
    *error = "the page has no translate client";
    return;
  }
  if (method == "translatePage") {
    const std::string* target = params ? params->FindString("target") : nullptr;
    std::optional<std::string> target_code;
    if (target && !target->empty()) {
      target_code = *target;
    }
    manager->ShowTranslateUI(std::nullopt, target_code, /*auto_translate=*/true, /*triggered_from_menu=*/true);
  } else if (method == "revertTranslation") {
    if (client->GetLanguageState().IsPageTranslated()) {
      manager->RevertTranslation();
    }
  } else if (method == "neverTranslateSite") {
    const GURL& url = contents->GetLastCommittedURL();
    if (!url.has_host()) {
      *error = "the page has no site";
      return;
    }
    std::optional<bool> never = params ? params->FindBool("never") : std::nullopt;
    std::unique_ptr<translate::TranslatePrefs> prefs = client->GetTranslatePrefs();
    if (never.value_or(true)) {
      prefs->AddSiteToNeverPromptList(url.host());
    } else {
      prefs->RemoveSiteFromNeverPromptList(url.host());
    }
  }
  *result = client->DriftTranslateState();
  if (method == "getTranslateState") {
    std::vector<std::string> codes;
    translate::TranslateDownloadManager::GetSupportedLanguages(/*translate_allowed=*/true, &codes);
    base::ListValue languages;
    for (const std::string& code : codes) {
      languages.Append(code);
    }
    result->Set("languages", std::move(languages));
  }
}

bool HandlePageMethod(content::WebContents* contents,
                      const std::string& method,
                      const base::DictValue* params,
                      base::DictValue* result,
                      std::string* error) {
  if (method == "getHistory") {
    GetHistory(contents, result);
  } else if (method == "restoreHistory") {
    RestoreHistory(contents, params, result, error);
  } else if (method == "load") {
    // Does nothing unless the page was discarded and hasn't loaded since.
    contents->GetController().LoadIfNecessary();
  } else if (method == "discard") {
    Discard(contents, result, error);
  } else if (method == "setFreezingVote") {
    SetFreezingVote(contents, params, error);
  } else if (method == "getFreezingState") {
    GetFreezingState(contents, result);
  } else if (method == "mediaSession") {
    MediaSession(contents, params, result, error);
  } else if (method == "autoPictureInPicture") {
    AutoPictureInPicture(contents, params, result, error);
  } else if (method == "getTranslateState" || method == "translatePage" || method == "revertTranslation" ||
             method == "neverTranslateSite") {
    Translate(contents, method, params, result, error);
  } else {
    return false;
  }
  return true;
}

}  // namespace drift
