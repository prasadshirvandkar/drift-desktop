// Drift's ad and tracker blocking on the engine (drift_content_blocker.h).

#include "drift/browser/drift_content_blocker.h"

#include <string>
#include <utility>

#include "content/public/browser/global_routing_id.h"
#include "content/public/browser/render_frame_host.h"
#include "drift/engine/DriftContentBlocker.h"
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

// Owns itself: it goes when the last of its receivers disconnects.
class BlockingFactory : public network::mojom::URLLoaderFactory {
 public:
  BlockingFactory(content::GlobalRenderFrameHostId frame,
                  mojo::PendingReceiver<network::mojom::URLLoaderFactory> receiver,
                  mojo::PendingRemote<network::mojom::URLLoaderFactory> target)
      : frame_(frame), target_(std::move(target)) {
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
    content::RenderFrameHost* frame = content::RenderFrameHost::FromID(frame_);
    if (!frame) {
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
  mojo::ReceiverSet<network::mojom::URLLoaderFactory> receivers_;
  mojo::Remote<network::mojom::URLLoaderFactory> target_;
};

}  // namespace

void AddContentBlocker(content::RenderFrameHost* frame, network::URLLoaderFactoryBuilder& factory_builder) {
  if (!frame) {
    return;
  }
  auto [receiver, target] = factory_builder.Append();
  new BlockingFactory(frame->GetGlobalId(), std::move(receiver), std::move(target));
}

}  // namespace drift
