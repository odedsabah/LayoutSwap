#!/bin/zsh
# Builds LayoutSwap.app (Universal: Apple Silicon + Intel), and optionally:
#   ./build.sh install   -> copies it to ~/Applications and launches it
#   ./build.sh dmg       -> creates dist/LayoutSwap.dmg and dist/LayoutSwap.zip to share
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

for arch in arm64 x86_64; do
  swiftc $VFS -O -swift-version 5 -target $arch-apple-macos13.0 main.swift -o build/tmp/LayoutSwap-$arch \
    -framework Cocoa -framework Carbon -framework ServiceManagement
done
lipo -create build/tmp/LayoutSwap-arm64 build/tmp/LayoutSwap-x86_64 -output $APP/Contents/MacOS/LayoutSwap

swiftc $VFS make_icon.swift -o build/tmp/make_icon
build/tmp/make_icon build/tmp/AppIcon.iconset
iconutil -c icns build/tmp/AppIcon.iconset -o $APP/Contents/Resources/AppIcon.icns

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
  install)
    pkill -x LayoutSwap || true
    mkdir -p ~/Applications && rm -rf ~/Applications/LayoutSwap.app && cp -R $APP ~/Applications/
    open ~/Applications/LayoutSwap.app
    echo "Installed to ~/Applications/LayoutSwap.app" ;;
  dmg)
    rm -rf dist build/dmg && mkdir -p dist build/dmg
    cp -R $APP build/dmg/ && ln -s /Applications build/dmg/Applications
    cp "Install Instructions.txt" build/dmg/
    hdiutil create -volname LayoutSwap -srcfolder build/dmg -ov -format UDZO dist/LayoutSwap.dmg >/dev/null
    (cd build && ditto -c -k --keepParent LayoutSwap.app ../dist/LayoutSwap.zip)
    echo "Created dist/LayoutSwap.dmg and dist/LayoutSwap.zip" ;;
esac
