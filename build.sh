#!/bin/zsh
# Builds LayoutSwap.app (Universal: Apple Silicon + Intel), and optionally:
#   ./build.sh install   -> copies it to ~/Applications and starts it in the background
#   ./build.sh dmg       -> creates dist/LayoutSwap.dmg and dist/LayoutSwap.zip to share,
#                           and writes the zip's version and checksum into Casks/layoutswap.rb
#   ./build.sh test      -> a TEST build in build/ that includes the test hooks (signal triggers,
#                           canned translation, background target app). It is not installed and
#                           must never be shared. Every other mode builds without them.
set -e
cd "$(dirname "$0")"
APP=build/LayoutSwap.app
ID=app.layoutswap.LayoutSwap
rm -rf build && mkdir -p $APP/Contents/MacOS $APP/Contents/Resources build/tmp
cp Info.plist $APP/Contents/

# Work around a Command Line Tools bug (duplicate SwiftBridging module map) if present.
VFS=()
STALE=/Library/Developer/CommandLineTools/usr/include/swift/module.modulemap
if [[ -f $STALE && -f ${STALE:h}/bridging.modulemap ]] && grep -q SwiftBridging $STALE; then
  : > build/tmp/empty.modulemap
  echo "{ \"version\": 0, \"case-sensitive\": \"false\", \"roots\": [ { \"type\": \"file\", \"name\": \"$STALE\", \"external-contents\": \"$PWD/build/tmp/empty.modulemap\" } ] }" > build/tmp/overlay.yaml
  VFS=(-vfsoverlay build/tmp/overlay.yaml -Xcc -ivfsoverlay -Xcc build/tmp/overlay.yaml)
fi

SRC=(*.swift)
DEFS=()
[[ "$1" == test ]] && DEFS=(-D DEBUG)
for arch in arm64 x86_64; do
  swiftc $VFS $DEFS -O -swift-version 5 -target $arch-apple-macos13.0 $SRC -o build/tmp/LayoutSwap-$arch \
    -framework Cocoa -framework Carbon -framework ServiceManagement -framework Speech -framework AVFoundation
done
lipo -create build/tmp/LayoutSwap-arm64 build/tmp/LayoutSwap-x86_64 -output $APP/Contents/MacOS/LayoutSwap

# A build that can be installed or shared must not carry the test hooks.
if [[ "$1" != test ]] && strings -a $APP/Contents/MacOS/LayoutSwap | grep -q "debugTargetBundle\|debugFakeTranslation\|debugSnapshotDir\|a background test never\|speech-test results"; then
  echo "error: test hooks found in a release build" >&2; exit 1
fi

# The app draws its own icon (it needs the orb code for it).
$APP/Contents/MacOS/LayoutSwap --icon build/tmp/AppIcon.iconset
iconutil -c icns build/tmp/AppIcon.iconset -o $APP/Contents/Resources/AppIcon.icns
cp THIRD-PARTY-NOTICES.md LICENSE $APP/Contents/Resources/        # licences travel with the app

# Ad-hoc signature with the default (code-hash) requirement. A looser requirement would let
# any app using this bundle id inherit LayoutSwap's Accessibility permission, so after each
# update macOS asks for the permission again. Sign with a Developer ID to avoid that.
# Sign with a stable local certificate when there is one ("LayoutSwap Local Signing" in the
# login keychain): macOS then keeps Accessibility access and the saved API keys across updates.
# Without it, sign ad hoc (each build is then a "new" app to macOS).
SIGN_ID="LayoutSwap Local Signing"
if security find-certificate -c "$SIGN_ID" >/dev/null 2>&1; then
  codesign --force -s "$SIGN_ID" --identifier $ID $APP
else
  codesign --force -s - --identifier $ID $APP
fi
echo "Built $APP"

case "$1" in
  test)
    echo "TEST build (with test hooks) at $APP - not installed, never share it" ;;
  install)
    pkill -x LayoutSwap || true
    mkdir -p ~/Applications && rm -rf ~/Applications/LayoutSwap.app && cp -R $APP ~/Applications/
    open -g ~/Applications/LayoutSwap.app --args --quiet     # in the background, without its Settings window
    echo "Installed to ~/Applications/LayoutSwap.app" ;;
  dmg)
    rm -rf dist build/dmg && mkdir -p dist build/dmg
    cp -R $APP build/dmg/ && ln -s /Applications build/dmg/Applications
    cp "Install Instructions.txt" THIRD-PARTY-NOTICES.md build/dmg/
    hdiutil create -volname LayoutSwap -srcfolder build/dmg -ov -format UDZO dist/LayoutSwap.dmg >/dev/null
    (cd build && ditto -c -k --keepParent LayoutSwap.app ../dist/LayoutSwap.zip)
    # The Homebrew cask must name exactly this zip: write its version and checksum into the cask.
    VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Info.plist)
    SHA=$(shasum -a 256 dist/LayoutSwap.zip | cut -d" " -f1)
    sed -i "" -e "s/^  version \".*\"/  version \"$VERSION\"/" -e "s/^  sha256 \".*\"/  sha256 \"$SHA\"/" Casks/layoutswap.rb
    echo "Created dist/LayoutSwap.dmg and dist/LayoutSwap.zip (version $VERSION); Casks/layoutswap.rb updated" ;;
esac
