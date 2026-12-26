# Homebrew Cask for NotchDrawer.
#
# How to publish/update one-line Homebrew installs once NotchDrawer-1.0.0.dmg
# is attached to the v1.0.0 release on github.com/ahhtharv/NotchDrawer:
#   1. Rename/create public GitHub repo: homebrew-notchdrawer
#   2. Place this file at: Casks/notchdrawer.rb
#   3. Anyone can then install NotchDrawer with:
#        brew install --cask ahhtharv/notchdrawer/notchdrawer

cask "notchdrawer" do
  version "1.0.0"
  sha256 "c6a632524e7b6d755f2eb7963a0dd1df2d1fb485143fead79831d02b54cdabae"

  url "https://github.com/ahhtharv/NotchDrawer/releases/download/v#{version}/NotchDrawer-#{version}.dmg"
  name "NotchDrawer"
  desc "Ephemeral file drawer tucked into your MacBook notch"
  homepage "https://github.com/ahhtharv/NotchDrawer"

  depends_on macos: ">= :sonoma"

  app "NotchDrawer.app"

  uninstall quit: "com.notchdrawer.app"

  # Clears macOS's download warning automatically for free, open-source builds.
  postflight do
    system_command "/usr/bin/xattr", args: ["-cr", "#{appdir}/NotchDrawer.app"]
  end

  zap trash: [
    "~/Library/Preferences/com.notchdrawer.app.plist",
  ]
end
