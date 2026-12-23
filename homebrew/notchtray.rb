# Ready-to-publish Homebrew Cask template for NotchTray.
#
# How to turn on one-line Homebrew installs once you upload NotchTray-1.0.0.dmg to GitHub Releases:
#   1. Create a public GitHub repo named: homebrew-notchtray
#   2. Put this file at: Casks/notchtray.rb
#   3. Replace YOUR_GITHUB_USERNAME and REPLACE_WITH_DMG_SHA256 below
#      (scripts/build_dmg.sh prints the exact SHA256 for you).
#   4. Anyone can then install NotchTray with:
#        brew install --cask YOUR_GITHUB_USERNAME/notchtray/notchtray

cask "notchtray" do
  version "1.0.0"
  sha256 "REPLACE_WITH_DMG_SHA256"

  url "https://github.com/YOUR_GITHUB_USERNAME/NotchTray/releases/download/v#{version}/NotchTray-#{version}.dmg"
  name "NotchTray"
  desc "Ephemeral file shelf tucked into your MacBook notch"
  homepage "https://github.com/YOUR_GITHUB_USERNAME/NotchTray"

  depends_on macos: ">= :sonoma"

  app "NotchTray.app"

  uninstall quit: "com.notchtray.app"

  # Clears macOS's download warning automatically for free, open-source builds.
  postflight do
    system_command "/usr/bin/xattr", args: ["-cr", "#{appdir}/NotchTray.app"]
  end

  zap trash: [
    "~/Library/Preferences/com.notchtray.app.plist",
  ]
end
