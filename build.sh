#!/bin/bash
# Builds Isla.app into ./build. Needs Xcode 26 or newer.
#
#   ./build.sh            build only
#   ./build.sh install    build, copy to /Applications and open it
set -euo pipefail
cd "$(dirname "$0")"

NAME="Isla"
APP="build/Release/$NAME.app"

rm -rf build
# Signed for running locally, so no Apple account is needed.
xcodebuild -project "$NAME.xcodeproj" -target "$NAME" -configuration Release \
  SYMROOT="$PWD/build" OBJROOT="$PWD/build/obj" \
  ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="-" DEVELOPMENT_TEAM="" \
  -quiet build
echo "Built $APP"

if [ "${1:-}" = "install" ]; then
  osascript -e "quit app \"$NAME\"" >/dev/null 2>&1 || true
  rm -rf "/Applications/$NAME.app"
  ditto "$APP" "/Applications/$NAME.app"
  open "/Applications/$NAME.app"
  echo "Installed in /Applications."
fi
