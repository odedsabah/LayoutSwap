cask "layoutswap" do
  version "1.3.1"
  sha256 "6352ffac30fa5a514622d866e4807e3acf88ae7585db9e36ccf7e03f37af7bc4"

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
