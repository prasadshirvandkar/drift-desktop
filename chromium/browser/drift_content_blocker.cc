// Drift's ad and tracker blocking on the engine (drift_content_blocker.h).

#include "drift/browser/drift_content_blocker.h"

#include "content/public/browser/web_contents.h"
#include "drift/browser/drift_engine_profile.h"

#include <algorithm>
#include <string>
#include <utility>

#include "base/strings/string_number_conversions.h"
#include "content/public/browser/global_routing_id.h"
#include "content/public/browser/render_frame_host.h"
#include "drift/browser/drift_notes.h"
#include "drift/engine/DriftContentBlocker.h"
#include "mojo/public/cpp/system/data_pipe.h"
#include "net/http/http_response_headers.h"
#include "net/http/http_util.h"
#include "services/network/public/cpp/data_element.h"
#include "services/network/public/cpp/resource_request_body.h"
#include "services/network/public/mojom/url_response_head.mojom.h"
#include "mojo/public/cpp/bindings/receiver_set.h"
#include "mojo/public/cpp/bindings/remote.h"
#include "net/base/net_errors.h"
#include "services/network/public/cpp/resource_request.h"
#include "services/network/public/cpp/url_loader_completion_status.h"
#include "services/network/public/cpp/url_loader_factory_builder.h"
#include "services/network/public/mojom/url_loader.mojom.h"
#include "services/network/public/mojom/url_loader_factory.mojom.h"

namespace drift {

namespace {

// Answers a request from Drift itself: a response head and the body through a data pipe.
void Respond(mojo::PendingRemote<network::mojom::URLLoaderClient> pending_client, const NotesResponse& response) {
  mojo::Remote<network::mojom::URLLoaderClient> client(std::move(pending_client));
  auto head = network::mojom::URLResponseHead::New();
  std::string status = "HTTP/1.1 " + base::NumberToString(response.status) +
                       (response.status == 200 ? " OK" : response.status == 404 ? " Not Found" : " Error");
  head->headers = base::MakeRefCounted<net::HttpResponseHeaders>(net::HttpUtil::AssembleRawHeaders(status));
  head->headers->SetHeader("Content-Type", response.mime_type);
  head->headers->SetHeader("Cache-Control", "no-store");
  std::string mime = response.mime_type.substr(0, response.mime_type.find(';'));
  head->mime_type = mime;
  head->charset = "utf-8";
  head->content_length = static_cast<int64_t>(response.body.size());
  mojo::ScopedDataPipeProducerHandle producer;
  mojo::ScopedDataPipeConsumerHandle consumer;
  if (mojo::CreateDataPipe(std::max<size_t>(response.body.size(), 1), producer, consumer) != MOJO_RESULT_OK) {
    client->OnComplete(network::URLLoaderCompletionStatus(net::ERR_INSUFFICIENT_RESOURCES));
    return;
  }
  if (!response.body.empty()) {
    producer->WriteAllData(base::as_byte_span(response.body));
  }
  producer.reset();
  client->OnReceiveResponse(std::move(head), std::move(consumer), std::nullopt);
  client->OnComplete(network::URLLoaderCompletionStatus(net::OK));
}

// A request's body, its bytes elements joined (what Notes' POSTs send).
std::string Body(const network::ResourceRequest& request) {
  std::string body;
  if (request.request_body) {
    for (const network::DataElement& element : *request.request_body->elements()) {
      if (element.type() == network::DataElement::Tag::kBytes) {
        body.append(element.As<network::DataElementBytes>().AsStringPiece());
      }
    }
  }
  return body;
}

// Owns itself: it goes when the last of its receivers disconnects.
class BlockingFactory : public network::mojom::URLLoaderFactory {
 public:
  BlockingFactory(content::GlobalRenderFrameHostId frame,
                  bool navigation,
                  mojo::PendingReceiver<network::mojom::URLLoaderFactory> receiver,
                  mojo::PendingRemote<network::mojom::URLLoaderFactory> target)
      : frame_(frame), navigation_(navigation), target_(std::move(target)) {
    receivers_.Add(this, std::move(receiver));
    receivers_.set_disconnect_handler(base::BindRepeating(&BlockingFactory::OnDisconnect, base::Unretained(this)));
  }

  // network::mojom::URLLoaderFactory:
  void CreateLoaderAndStart(mojo::PendingReceiver<network::mojom::URLLoader> loader,
                            int32_t request_id,
                            uint32_t options,
                            const network::ResourceRequest& request,
                            mojo::PendingRemote<network::mojom::URLLoaderClient> client,
                            const net::MutableNetworkTrafficAnnotationTag& traffic_annotation) override {
    // Drift's Notes page and its requests are answered here: nothing goes to the network.
    if (IsNotesURL(request.url)) {
      std::string token = request.headers.GetHeader("X-Drift-Notes").value_or("");
      Respond(std::move(client), ServeNotes(request.method, std::string(request.url.path()), token, Body(request)));
      return;
    }
    if (ShouldBlock(request)) {
      mojo::Remote<network::mojom::URLLoaderClient>(std::move(client))
          ->OnComplete(network::URLLoaderCompletionStatus(net::ERR_BLOCKED_BY_CLIENT));
      return;
    }
    target_->CreateLoaderAndStart(std::move(loader), request_id, options, request, std::move(client),
                                  traffic_annotation);
  }

  void Clone(mojo::PendingReceiver<network::mojom::URLLoaderFactory> receiver) override {
    receivers_.Add(this, std::move(receiver));
  }

 private:
  // The tab's top-level page decides what's third-party, as in CEF's bridge.
  bool ShouldBlock(const network::ResourceRequest& request) const {
    if (!drift_blocker::Enabled().load(std::memory_order_relaxed)) {
      return false;
    }
    // A page's own load never; a subframe's, as CEF's bridge did.
    if (navigation_ && request.is_outermost_main_frame) {
      return false;
    }
    content::RenderFrameHost* frame = content::RenderFrameHost::FromID(frame_);
    if (!frame) {
      return false;
    }
    // An MCP client's page loads what the site loads, as CEF's bridge left it.
    content::WebContents* contents = content::WebContents::FromRenderFrameHost(frame);
    if (contents && IsAgentPage(contents)) {
      return false;
    }
    std::string page = drift_blocker::WebHost(frame->GetOutermostMainFrame()->GetLastCommittedURL().spec());
    return drift_blocker::ShouldBlock(drift_blocker::WebHost(request.url.spec()), page);
  }

  void OnDisconnect() {
    if (receivers_.empty()) {
      delete this;
    }
  }

  content::GlobalRenderFrameHostId frame_;
  bool navigation_;
  mojo::ReceiverSet<network::mojom::URLLoaderFactory> receivers_;
  mojo::Remote<network::mojom::URLLoaderFactory> target_;
};

}  // namespace

void AddContentBlocker(content::RenderFrameHost* frame,
                       bool navigation,
                       network::URLLoaderFactoryBuilder& factory_builder) {
  auto [receiver, target] = factory_builder.Append();
  new BlockingFactory(frame ? frame->GetGlobalId() : content::GlobalRenderFrameHostId(), navigation,
                      std::move(receiver), std::move(target));
}

}  // namespace drift
