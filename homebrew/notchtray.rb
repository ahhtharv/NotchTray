# Ready-to-publish Homebrew Cask for NotchTray.
#
# How to turn on one-line Homebrew installs once NotchTray-1.0.0.dmg is attached
# to the v1.0.0-beta.1 release on github.com/ahhtharv/NotchTray:
#   1. Create a public GitHub repo named: homebrew-notchtray
#   2. Add this file to that repo at: Casks/notchtray.rb
#   3. Anyone can then install NotchTray with:
#        brew install --cask ahhtharv/notchtray/notchtray

cask "notchtray" do
  version "1.0.0-beta.1"
  sha256 "7ee377bb669f524c747e814d4faa2eb06e11428e690afbe80102b55b66296119"

  url "https://github.com/ahhtharv/NotchTray/releases/download/v#{version}/NotchTray-1.0.0.dmg"
  name "NotchTray"
  desc "Ephemeral file shelf tucked into your MacBook notch"
  homepage "https://github.com/ahhtharv/NotchTray"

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
