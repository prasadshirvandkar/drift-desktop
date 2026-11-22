// +[DriftCEFRuntime fetchURL:...] on the engine: a GET by the browser itself with the profile's
// cookies, as a page of that profile would make it (Arc's and Dia's live folders reading
// github.com with the user's session). fetchPluginURL stops at a redirect, as CEF's bridge did.

#import "drift/engine/DriftCEF.h"

#include <memory>
#include <string>

#include "base/files/file_path.h"
#include "base/strings/sys_string_conversions.h"
#include "chrome/browser/profiles/profile.h"
#include "content/public/browser/storage_partition.h"
#include "drift/browser/drift_engine_profile.h"
#include "net/base/load_flags.h"
#include "net/cookies/site_for_cookies.h"
#include "net/http/http_response_headers.h"
#include "net/traffic_annotation/network_traffic_annotation.h"
#include "services/network/public/cpp/resource_request.h"
#include "services/network/public/cpp/simple_url_loader.h"
#include "services/network/public/mojom/url_response_head.mojom.h"
#include "url/origin.h"

// The class's methods are spread over the engine's files by design.
#pragma clang diagnostic ignored "-Wincomplete-implementation"
#pragma clang diagnostic ignored "-Wobjc-protocol-method-implementation"

namespace {

void Fetch(NSString* url,
           NSDictionary<NSString*, NSString*>* headers,
           NSString* profilePath,
           BOOL stopAtRedirect,
           void (^completion)(NSInteger, NSString*, NSString*, NSString*)) {
  void (^done)(NSInteger, NSString*, NSString*, NSString*) = [completion copy];
  // A space's own profile is still to come on this engine: only the start-up profile fetches.
  Profile* profile = drift::LoadedProfile(base::FilePath(base::SysNSStringToUTF8(profilePath ?: @"")));
  GURL gurl(base::SysNSStringToUTF8(url));
  if (!profile || !gurl.is_valid()) {
    dispatch_async(dispatch_get_main_queue(), ^{
      done(0, url, @"", @"");
    });
    return;
  }
  auto request = std::make_unique<network::ResourceRequest>();
  request->url = gurl;
  request->method = "GET";
  request->credentials_mode = network::mojom::CredentialsMode::kInclude;
  request->site_for_cookies = net::SiteForCookies::FromUrl(gurl);
  request->trusted_params = network::ResourceRequest::TrustedParams();
  request->trusted_params->isolation_info = net::IsolationInfo::CreateForInternalRequest(url::Origin::Create(gurl));
  request->load_flags = net::LOAD_BYPASS_CACHE;
  if (stopAtRedirect) {
    request->redirect_mode = network::mojom::RedirectMode::kManual;
  }
  for (NSString* name in headers) {
    request->headers.SetHeader(base::SysNSStringToUTF8(name), base::SysNSStringToUTF8(headers[name]));
  }
  std::shared_ptr<network::SimpleURLLoader> loader =
      network::SimpleURLLoader::Create(std::move(request), MISSING_TRAFFIC_ANNOTATION);
  loader->DownloadToString(
      profile->GetDefaultStoragePartition()->GetURLLoaderFactoryForBrowserProcess().get(),
      base::BindOnce(
          [](std::shared_ptr<network::SimpleURLLoader> loader, void (^done)(NSInteger, NSString*, NSString*, NSString*),
             std::optional<std::string> body) {
            const network::mojom::URLResponseHead* head = loader->ResponseInfo();
            NSInteger status = head && head->headers ? head->headers->response_code() : 0;
            NSString* final = base::SysUTF8ToNSString(loader->GetFinalURL().spec());
            NSString* mime = head ? base::SysUTF8ToNSString(head->mime_type) : @"";
            NSString* text = body ? (base::SysUTF8ToNSString(*body) ?: @"") : @"";
            dispatch_async(dispatch_get_main_queue(), ^{
              done(status, final, mime, text);
            });
          },
          loader, done),
      10 * 1024 * 1024);
}

}  // namespace

@interface DriftCEFRuntime (DriftEngineFetch)
@end

@implementation DriftCEFRuntime (DriftEngineFetch)

+ (void)fetchURL:(NSString*)url
         headers:(NSDictionary<NSString*, NSString*>*)headers
     profilePath:(NSString*)profilePath
      completion:(void (^)(NSInteger, NSString*, NSString*, NSString*))completion {
  Fetch(url, headers, profilePath, NO, completion);
}

+ (void)fetchPluginURL:(NSString*)url
               headers:(NSDictionary<NSString*, NSString*>*)headers
           profilePath:(NSString*)profilePath
            completion:(void (^)(NSInteger, NSString*, NSString*, NSString*))completion {
  Fetch(url, headers, profilePath, YES, completion);
}

@end
