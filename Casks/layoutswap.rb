cask "layoutswap" do
  version "1.4.1"
  sha256 "f2707868deb7364f08651715b64d6b49281e526f727e8e09f416d6438da018ee"

  url "https://github.com/odedsabah/LayoutSwap/releases/download/v#{version}/LayoutSwap.zip"
  name "LayoutSwap"
  desc "Fix text typed in the wrong keyboard layout, and translate it in place"
  homepage "https://github.com/odedsabah/LayoutSwap"

  livecheck do
    url :url
    strategy :github_latest
  end

  auto_updates true
  depends_on macos: :ventura

  app "LayoutSwap.app"

  uninstall quit: "app.layoutswap.LayoutSwap"

  zap trash: [
    "~/Library/Logs/LayoutSwap.log",
    "~/Library/Preferences/app.layoutswap.LayoutSwap.plist",
  ]

  caveats <<~EOS
    LayoutSwap is not notarized by Apple, so macOS blocks it the first time:
      1. Open LayoutSwap once (macOS says it cannot be opened).
      2. Go to System Settings > Privacy & Security and click "Open Anyway".
    Then allow Accessibility access when the app asks for it.
    Later versions install from inside the app (Settings > About), or with
    `brew upgrade --cask layoutswap`.
  EOS
end
