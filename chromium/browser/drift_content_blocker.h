// Drift's ad and tracker blocking on the engine: a URLLoaderFactory in front of each document's
// subresource requests (chromium/patches/0006, in ChromeContentBrowserClient), which cancels
// third-party requests to listed domains as CEF's bridge did (engine/DriftContentBlocker.h).

#ifndef DRIFT_BROWSER_DRIFT_CONTENT_BLOCKER_H_
#define DRIFT_BROWSER_DRIFT_CONTENT_BLOCKER_H_

namespace content {
class RenderFrameHost;
}

namespace network {
class URLLoaderFactoryBuilder;
}

namespace drift {

// Puts Drift's blocker in front of `frame`'s subresource requests.
void AddContentBlocker(content::RenderFrameHost* frame, network::URLLoaderFactoryBuilder& factory_builder);

}  // namespace drift

#endif  // DRIFT_BROWSER_DRIFT_CONTENT_BLOCKER_H_
