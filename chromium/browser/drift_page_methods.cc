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
#include "content/public/browser/navigation_controller.h"
#include "content/public/browser/navigation_entry.h"
#include "content/public/browser/render_frame_host.h"
#include "content/public/browser/render_process_host.h"
#include "content/public/browser/restore_type.h"
#include "content/public/browser/web_contents.h"
#include "content/public/common/content_features.h"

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
  } else {
    return false;
  }
  return true;
}

}  // namespace drift
