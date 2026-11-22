# Drift's Homebrew cask (docs/release.md, "Homebrew"). It belongs in a tap repository,
# prasadshirvandkar/homebrew-tap, as Casks/drift.rb; this copy is the source of truth.
# Each release: set `version` and `sha256` from the release's SHA256SUMS.txt (Drift.dmg).
cask "drift" do
  version "0.1.0"
  sha256 "0000000000000000000000000000000000000000000000000000000000000000"

  url "https://github.com/prasadshirvandkar/drift-desktop/releases/download/v#{version}/Drift.dmg"
  name "Drift"
  desc "Lightweight browser on Chromium's engine"
  homepage "https://github.com/prasadshirvandkar/drift-desktop"

  livecheck do
    url :url
    strategy :github_latest
  end

  # Apple silicon only (docs/release.md); macOS 14 or later.
  depends_on arch: :arm64
  depends_on macos: ">= :sonoma"

  app "Drift.app"

  zap trash: [
    "~/Library/Application Support/Drift",
    "~/Library/Application Support/Drift Native",
    "~/Library/Caches/dev.drift.native",
    "~/Library/Preferences/dev.drift.native.plist",
    "~/Library/Saved Application State/dev.drift.native.savedState",
  ]
end
