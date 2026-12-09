cask "layoutswap" do
  version "1.4"
  sha256 "52cd98cd4917ee33e25a14e08a11096541d5c09c210bc9d1262bfd0ede2d116c"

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
