// Drift's Notes page on the engine (drift_notes.h), as CEF's bridge served it (DriftCEF.mm).

#include "drift/browser/drift_notes.h"

#import "drift/engine/DriftCEF.h"

#include <mutex>

#include "base/no_destructor.h"
#include "url/gurl.h"

// The class's methods are spread over the engine's files by design.
#pragma clang diagnostic ignored "-Wincomplete-implementation"
#pragma clang diagnostic ignored "-Wobjc-protocol-method-implementation"

namespace drift {

namespace {
NSString* g_page;
NSString* g_path;
NSString* g_token;
std::mutex& Lock() {
  static base::NoDestructor<std::mutex> lock;
  return *lock;
}

// The page's look (notes-settings.json beside the notes), as JSON safe in a <script>.
NSString* SettingsJSON() {
  NSString* path = [g_path.stringByDeletingLastPathComponent stringByAppendingPathComponent:@"notes-settings.json"];
  NSData* data = [NSData dataWithContentsOfFile:path];
  id object = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
  if (![object isKindOfClass:NSDictionary.class]) {
    return @"{}";
  }
  NSData* clean = [NSJSONSerialization dataWithJSONObject:object options:0 error:nil];
  NSString* json = clean ? [[NSString alloc] initWithData:clean encoding:NSUTF8StringEncoding] : nil;
  return [json stringByReplacingOccurrencesOfString:@"<" withString:@"\\u003c"] ?: @"{}";
}

NSString* Text() {
  std::lock_guard<std::mutex> guard(Lock());
  return [NSString stringWithContentsOfFile:g_path encoding:NSUTF8StringEncoding error:nil] ?: @"";
}
}  // namespace

bool IsNotesURL(const GURL& url) {
  return g_page && url.SchemeIs("https") && url.host() == "notes.drift";
}

NotesResponse ServeNotes(const std::string& method,
                         const std::string& path,
                         const std::string& token,
                         const std::string& body) {
  NotesResponse r;
  bool trusted = g_token && token == g_token.UTF8String;
  if (method == "GET" && (path == "/" || path.empty())) {
    NSString* text = [[[Text() stringByReplacingOccurrencesOfString:@"&" withString:@"&amp;"]
        stringByReplacingOccurrencesOfString:@"<"
                                  withString:@"&lt;"] stringByReplacingOccurrencesOfString:@">" withString:@"&gt;"];
    NSString* html = [[[g_page stringByReplacingOccurrencesOfString:@"{{TOKEN}}" withString:g_token]
        stringByReplacingOccurrencesOfString:@"{{SETTINGS}}"
                                  withString:SettingsJSON()] stringByReplacingOccurrencesOfString:@"{{TEXT}}"
                                                                                       withString:text];
    r = {200, "text/html; charset=utf-8", html.UTF8String};
  } else if (method == "GET" && path == "/text" && trusted) {
    r = {200, "text/plain; charset=utf-8", Text().UTF8String};
  } else if (method == "POST" && (path == "/save" || path == "/settings") && trusted) {
    BOOL saved = NO;
    if (path == "/settings") {
      // Only a small JSON object is kept.
      NSData* data = [NSData dataWithBytes:body.data() length:body.size()];
      id object = body.size() < 16384 ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
      if ([object isKindOfClass:NSDictionary.class]) {
        std::lock_guard<std::mutex> guard(Lock());
        NSString* file = [g_path.stringByDeletingLastPathComponent stringByAppendingPathComponent:@"notes-settings.json"];
        saved = [data writeToFile:file atomically:YES];
      }
    } else if (NSString* text = [[NSString alloc] initWithBytes:body.data()
                                                         length:body.size()
                                                       encoding:NSUTF8StringEncoding]) {
      std::lock_guard<std::mutex> guard(Lock());
      [NSFileManager.defaultManager createDirectoryAtPath:g_path.stringByDeletingLastPathComponent
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:nil];
      saved = [text writeToFile:g_path atomically:YES encoding:NSUTF8StringEncoding error:nil];
    }
    r = {saved ? 200 : 500, "text/plain", saved ? "saved" : "not saved"};
  }
  return r;
}

}  // namespace drift

@interface DriftCEFRuntime (DriftEngineNotes)
@end

@implementation DriftCEFRuntime (DriftEngineNotes)

+ (void)setNotesPage:(NSString*)html file:(NSString*)path {
  drift::g_token = NSUUID.UUID.UUIDString;
  drift::g_path = [path copy];
  drift::g_page = [html copy];
}

+ (NSString*)notesURL {
  return @"https://notes.drift/";
}

@end
