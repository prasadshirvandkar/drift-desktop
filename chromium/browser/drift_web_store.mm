// Drift.installFromWebStore on the engine (GitHub #203, from CEF's freezing-vote patch): installs a
// Chrome Web Store item in the page's profile the way the store's "Add to Chrome" does.
// WebstoreInstaller fetches the signed CRX from the store's update service and CrxInstaller checks
// the store's signature: it lands from the Web Store, updates and is verified like any store
// install, which an unpacked copy (Arc's, Dia's, Chrome's) never is. No prompt: Drift asks only
// for extensions the person chose to bring over.

#include "drift/browser/drift_web_store.h"

#include <memory>
#include <string>
#include <utility>

#include "base/functional/bind.h"
#include "base/functional/callback_helpers.h"
#include "base/logging.h"
#include "base/memory/ref_counted.h"
#include "base/scoped_observation.h"
#include "base/task/sequenced_task_runner.h"
#include "chrome/browser/profiles/profile.h"
#include "chrome/browser/profiles/profile_observer.h"
#include "components/crx_file/id_util.h"
#include "content/public/browser/web_contents.h"
#include "extensions/browser/extension_registry.h"
#include "extensions/browser/install_approval.h"
#include "extensions/browser/webstore_installer.h"
#include "extensions/common/extension.h"
#include "extensions/common/mojom/manifest.mojom-shared.h"

namespace drift {

namespace {

// The page that downloads the store's CRX: never shown, so the download stays out of every
// window's UI. It lives until the install is over, or until its profile goes (a quit mid-install
// destroyed the profile with the page open, GitHub #227); the installer holds it weakly, and a
// cut-off install never replies, so Drift asks again on the next launch.
struct InstallPage : public base::RefCountedThreadSafe<InstallPage>, public ProfileObserver {
  explicit InstallPage(Profile* profile)
      : contents(content::WebContents::Create(content::WebContents::CreateParams(profile))) {
    observation.Observe(profile);
  }
  void OnProfileWillBeDestroyed(Profile*) override {
    observation.Reset();
    contents.reset();
  }

  std::unique_ptr<content::WebContents> contents;
  base::ScopedObservation<Profile, ProfileObserver> observation{this};

 private:
  friend class base::RefCountedThreadSafe<InstallPage>;
  ~InstallPage() override = default;
};

}  // namespace

void InstallFromWebStore(content::WebContents* contents,
                         const base::DictValue* params,
                         base::OnceCallback<void(base::DictValue result, std::string error)> done) {
  auto fail = [&](const std::string& error) {
    base::SequencedTaskRunner::GetCurrentDefault()->PostTask(
        FROM_HERE, base::BindOnce(std::move(done), base::DictValue(), error));
  };
  const std::string* id = params ? params->FindString("id") : nullptr;
  const base::DictValue* manifest = params ? params->FindDict("manifest") : nullptr;
  if (!id || !crx_file::id_util::IdIsValid(*id) || !manifest) {
    return fail("needs a valid extension id and its manifest");
  }
  Profile* profile = Profile::FromBrowserContext(contents->GetBrowserContext());
  if (!profile || profile->IsOffTheRecord()) {
    return fail("not in an off-the-record profile");
  }
  const extensions::Extension* installed = extensions::ExtensionRegistry::Get(profile)->GetInstalledExtension(*id);
  if (installed && installed->location() == extensions::mojom::ManifestLocation::kInternal &&
      installed->from_webstore()) {
    base::DictValue result;
    result.Set("installed", true);
    result.Set("already", true);
    base::SequencedTaskRunner::GetCurrentDefault()->PostTask(
        FROM_HERE, base::BindOnce(std::move(done), std::move(result), std::string()));
    return;
  }
  // The copy the person picked: the store's version may not ask for more (a loose check).
  std::unique_ptr<extensions::InstallApproval> approval = extensions::InstallApproval::CreateWithNoInstallPrompt(
      profile, *id, manifest->Clone(), /*strict_manifest_check=*/false);
  approval->skip_post_install_ui = true;
  approval->use_app_installed_bubble = false;
  auto page = base::MakeRefCounted<InstallPage>(profile);
  auto split = base::SplitOnceCallback(std::move(done));
  auto installer = base::MakeRefCounted<extensions::WebstoreInstaller>(
      profile,
      base::BindOnce(
          [](scoped_refptr<InstallPage>, base::OnceCallback<void(base::DictValue, std::string)> reply,
             const std::string&) {
            base::DictValue result;
            result.Set("installed", true);
            std::move(reply).Run(std::move(result), std::string());
          },
          page, std::move(split.first)),
      base::BindOnce(
          [](scoped_refptr<InstallPage>, base::OnceCallback<void(base::DictValue, std::string)> reply,
             const std::string& id, const std::string& error, extensions::WebstoreInstaller::FailureReason) {
            LOG(WARNING) << "Drift: Web Store install of " << id << " failed: " << error;
            std::move(reply).Run(base::DictValue(), error.empty() ? std::string("install failed") : error);
          },
          page, std::move(split.second)),
      page->contents.get(), *id, std::move(approval), extensions::WebstoreInstaller::INSTALL_SOURCE_OTHER);
  installer->Start();
}

}  // namespace drift
