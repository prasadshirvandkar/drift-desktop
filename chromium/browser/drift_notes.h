// Drift's Notes page (https://notes.drift/), served by Drift itself on the engine, as CEF's bridge
// did: nothing goes to the network. drift_content_blocker.cc's factory answers its requests.

#ifndef DRIFT_BROWSER_DRIFT_NOTES_H_
#define DRIFT_BROWSER_DRIFT_NOTES_H_

#include <string>

class GURL;

namespace drift {

struct NotesResponse {
  int status = 404;
  std::string mime_type = "text/plain";
  std::string body;
};

// Whether `url` is the Notes page or one of its requests (once Drift has set the page).
bool IsNotesURL(const GURL& url);

// GET / is the page with the saved text in it, GET /text the text alone, POST /save writes it,
// POST /settings the page's look. Reading and saving need the page's token (X-Drift-Notes), made
// at launch and only in the page, so another site can't read or overwrite the notes.
NotesResponse ServeNotes(const std::string& method,
                         const std::string& path,
                         const std::string& token,
                         const std::string& body);

}  // namespace drift

#endif  // DRIFT_BROWSER_DRIFT_NOTES_H_
