#!/usr/bin/env bash
# Run on an APFS checkout. Produces a signed, notarized DMG without publishing it.
set -euo pipefail
cd "$(dirname "$0")/.."
case "${1:-}" in
  arm64) arch=arm64 ;;
  x64) arch=x86_64 ;;
  *) echo 'Usage: scripts/package_macos.sh arm64|x64 [--plan]' >&2; exit 2 ;;
esac
[[ $# == 1 || ( $# == 2 && $2 == --plan ) ]] || exit 2
version_build=$(awk '/^version:/{ print $2; exit }' pubspec.yaml)
[[ $version_build =~ ^[0-9]+\.[0-9]+\.[0-9]+\+[0-9]+$ ]] || exit 2
version=${version_build%+*}
build=${version_build#*+}
name=CreatorDistill_${version}_macos_$1.dmg
out="${RELEASE_DIR:-$PWD/artifacts}/$name"
echo "博主蒸馏 $version ($build) $arch -> $out"
[[ ${2:-} != --plan ]] || exit 0
: "${DEVELOPER_ID_APPLICATION:?Set Developer ID Application signing identity}"
: "${NOTARY_PROFILE:?Set the Keychain notarytool profile name}"
[[ ! -e "$out" ]] || { echo "Installer already exists: $out" >&2; exit 1; }
mkdir -p "$(dirname "$out")"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/creator-release.XXXXXXXX")
cleanup() {
  local status=$?
  if mount | grep -Fq " on $tmp/verify ("; then hdiutil detach "$tmp/verify" || return; fi
  if [[ $status != 0 && -f "$tmp/$name" ]]; then
    echo "DMG retained for verification or notarization recovery: $tmp/$name" >&2
    return
  fi
  rm -rf "$tmp"
}
trap cleanup EXIT
check_app() {
  local plist="$1/Contents/Info.plist"
  [[ $(plutil -extract CFBundleIdentifier raw "$plist") == cn.qkfintech.zhiban.roundtable ]]
  [[ $(plutil -extract CFBundleShortVersionString raw "$plist") == "$version" ]]
  [[ $(plutil -extract CFBundleVersion raw "$plist") == "$build" ]]
  [[ $(lipo -archs "$1/Contents/MacOS/$(plutil -extract CFBundleExecutable raw "$plist")") == "$arch" ]]
}
# Sign the staged copy with Developer ID below. Building it must not require
# a separate Apple Development identity or change Xcode's project settings.
cat > "$tmp/arch.xcconfig" <<EOF
ARCHS = $arch
ONLY_ACTIVE_ARCH = NO
CODE_SIGNING_ALLOWED = NO
CODE_SIGNING_REQUIRED = NO
EOF
XCODE_XCCONFIG_FILE="$tmp/arch.xcconfig" bash scripts/build_macos.sh --release
mkdir "$tmp/image" "$tmp/verify"
app="$tmp/image/博主蒸馏.app"
ditto --norsrc "build/macos/Build/Products/Release/博主蒸馏.app" "$app"
check_app "$app"
sed 's/$(PRODUCT_BUNDLE_IDENTIFIER)/cn.qkfintech.zhiban.roundtable/g' macos/Runner/Release.entitlements > "$tmp/entitlements.plist"
sign=(codesign --force --timestamp --options runtime --sign "$DEVELOPER_ID_APPLICATION")
# Sparkle embeds XPC services and a standalone Autoupdate binary. Preserve
# their signed entitlements and sign in the SDK's required order.
team=$(security find-certificate -c "$DEVELOPER_ID_APPLICATION" -p | openssl x509 -noout -subject -nameopt sep_multiline | sed -n 's/^ *OU=//p')
ACTION=install TARGET_BUILD_DIR="$tmp/image" WRAPPER_NAME="博主蒸馏.app" \
  EXPANDED_CODE_SIGN_IDENTITY="$DEVELOPER_ID_APPLICATION" DEVELOPMENT_TEAM="$team" \
  bash macos/SparkleSigning/sign_nested_code.sh
while IFS= read -r -d '' nested; do
  [[ "$nested" == */Sparkle.framework || "$nested" == */Sparkle.framework/* ]] && continue
  "${sign[@]}" "$nested"
done < <(find "$app/Contents" -depth \( -type f -name '*.dylib' -o -type d \( -name '*.framework' -o -name '*.app' -o -name '*.xpc' -o -name '*.appex' \) \) -print0)
"${sign[@]}" --entitlements "$tmp/entitlements.plist" "$app"
codesign --verify --deep --strict "$app"
ln -s /Applications "$tmp/image/Applications"
hdiutil create -format ULMO -fs HFS+ -volname 博主蒸馏 -srcfolder "$tmp/image" "$tmp/$name"
codesign --force --timestamp --sign "$DEVELOPER_ID_APPLICATION" "$tmp/$name"
xcrun notarytool submit "$tmp/$name" --keychain-profile "$NOTARY_PROFILE" --no-s3-acceleration --wait --timeout 60m
xcrun stapler staple "$tmp/$name"
xcrun stapler validate "$tmp/$name"
spctl --assess --type open --context context:primary-signature "$tmp/$name"
hdiutil attach -readonly -nobrowse -mountpoint "$tmp/verify" "$tmp/$name"
check_app "$tmp/verify/博主蒸馏.app"
codesign --verify --deep --strict "$tmp/verify/博主蒸馏.app"
spctl --assess --type execute "$tmp/verify/博主蒸馏.app"
hdiutil detach "$tmp/verify"
mv -n "$tmp/$name" "$out"
[[ ! -e "$tmp/$name" ]]
shasum -a 256 "$out"
