#!/bin/bash
# Run by Xcode as a build phase. Builds MediaRemoteAdapter.framework from the vendored
# source in ../MediaRemoteAdapter (github.com/ungive/mediaremote-adapter, BSD 3-Clause)
# and puts it, with its Perl launcher script, inside Isla.app.
#
# If anything here fails, the build still succeeds: Isla then reads Spotify and Music
# directly instead of every app. Xcode shows the reason as a yellow warning.

SRC="${SRCROOT}/MediaRemoteAdapter"
FRAMEWORK="${TARGET_BUILD_DIR}/${FRAMEWORKS_FOLDER_PATH}/MediaRemoteAdapter.framework"
RESOURCES="${TARGET_BUILD_DIR}/${UNLOCALIZED_RESOURCES_FOLDER_PATH}"
WORK="${DERIVED_FILE_DIR:-${TMPDIR:-/tmp}}/MediaRemoteAdapterBuild"
IDENTITY="${EXPANDED_CODE_SIGN_IDENTITY:-}"
if [ -z "$IDENTITY" ]; then
  IDENTITY="-"
fi
DEPLOYMENT="${MACOSX_DEPLOYMENT_TARGET:-14.0}"
# Build for the same Macs as the app. /usr/bin/perl loads it, and it runs natively.
ARCH_FLAGS=()
for arch in ${ARCHS:-$(uname -m)}; do
  ARCH_FLAGS+=(-arch "$arch")
done

warn() {
  echo "warning: Isla: $1. Isla will read Spotify and Music directly instead of every app."
  exit 0
}

mkdir -p "$RESOURCES" || warn "couldn't create the Resources folder"
# The licenses of the open source work Isla builds on travel with the app.
cp -X "${SRCROOT}/THIRD-PARTY-NOTICES.md" "$RESOURCES/THIRD-PARTY-NOTICES.md" || warn "couldn't copy the licenses"
xattr -c "$RESOURCES/THIRD-PARTY-NOTICES.md" 2>/dev/null
cp -X "$SRC/bin/mediaremote-adapter.pl" "$RESOURCES/mediaremote-adapter.pl" || warn "couldn't copy the helper script"
# Downloaded files carry a quarantine tag. Strip extended attributes so signing stays happy.
xattr -c "$RESOURCES/mediaremote-adapter.pl" 2>/dev/null

rm -rf "$WORK"
mkdir -p "$WORK" || warn "couldn't create a temporary folder"

SDK="${SDKROOT:-$(xcrun --sdk macosx --show-sdk-path)}"

xcrun --sdk macosx clang \
  -dynamiclib \
  -fobjc-arc \
  -fvisibility=default \
  -O2 \
  -w \
  "${ARCH_FLAGS[@]}" \
  -mmacosx-version-min="$DEPLOYMENT" \
  -isysroot "$SDK" \
  -I "$SRC/include" \
  -I "$SRC/src" \
  -framework Foundation \
  -framework AppKit \
  -framework UniformTypeIdentifiers \
  -framework ImageIO \
  -install_name "@rpath/MediaRemoteAdapter.framework/Versions/A/MediaRemoteAdapter" \
  "$SRC"/src/adapter/*.m \
  "$SRC"/src/private/MediaRemote.m \
  "$SRC"/src/utility/*.m \
  -o "$WORK/MediaRemoteAdapter" || warn "building the MediaRemote helper failed"

# From here on, a half-made framework must not stay in the app: Xcode would refuse to
# sign the app around an unsigned framework.
fail_framework() {
  rm -rf "$FRAMEWORK"
  warn "$1"
}

# A standard versioned framework bundle, so code signing accepts it.
rm -rf "$FRAMEWORK"
mkdir -p "$FRAMEWORK/Versions/A/Resources" || fail_framework "couldn't create the framework folder"
cp "$WORK/MediaRemoteAdapter" "$FRAMEWORK/Versions/A/MediaRemoteAdapter" || fail_framework "couldn't copy the helper"
cat > "$FRAMEWORK/Versions/A/Resources/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleDevelopmentRegion</key>
	<string>en</string>
	<key>CFBundleExecutable</key>
	<string>MediaRemoteAdapter</string>
	<key>CFBundleIdentifier</key>
	<string>io.github.0xpjus.Isla.MediaRemoteAdapter</string>
	<key>CFBundleInfoDictionaryVersion</key>
	<string>6.0</string>
	<key>CFBundleName</key>
	<string>MediaRemoteAdapter</string>
	<key>CFBundlePackageType</key>
	<string>FMWK</string>
	<key>CFBundleShortVersionString</key>
	<string>0.1</string>
	<key>CFBundleVersion</key>
	<string>0.1.0</string>
</dict>
</plist>
PLIST
ln -sfh A "$FRAMEWORK/Versions/Current" || fail_framework "couldn't link the framework"
ln -sfh Versions/Current/MediaRemoteAdapter "$FRAMEWORK/MediaRemoteAdapter" || fail_framework "couldn't link the framework"
ln -sfh Versions/Current/Resources "$FRAMEWORK/Resources" || fail_framework "couldn't link the framework"

xattr -cr "$FRAMEWORK" 2>/dev/null

# Sign it before Xcode signs the app around it.
codesign --force --sign "$IDENTITY" --timestamp=none "$FRAMEWORK" || fail_framework "signing the MediaRemote helper failed"

echo "Isla: built MediaRemoteAdapter.framework (${ARCHS:-$(uname -m)})"
exit 0
