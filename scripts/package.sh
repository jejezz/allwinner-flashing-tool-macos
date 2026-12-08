#!/usr/bin/env bash
#
# Build this OS's release package on this machine and upload it to the GitHub
# release. Run it once on each OS the app ships: a Mac, a Windows PC (Git
# Bash), a Linux machine. From jejezz/application-release-templates desktop/ @
# conventions-v1 (conventions/workflow.md).
#
#   scripts/package.sh                    build into dist/ only (build check)
#   scripts/package.sh --upload vX.Y.Z    build, then upload to release vX.Y.Z
#   scripts/package.sh --check            list what this machine is missing
#
# The checkout must be the tagged commit. If the release does not exist yet it
# is created as a DRAFT: publish it once every OS has uploaded.
#
#   macOS    dist/<FileName>-<version>-macos-<MACOS_ARCH>.dmg (signed, notarized)
#            needs: create-dmg, a "Developer ID Application" certificate in the
#            keychain, and notarytool credentials stored once with
#              xcrun notarytool store-credentials daylight-notary \
#                --apple-id <Apple ID> --team-id <Team ID>
#            (SIGN_IDENTITY and NOTARY_PROFILE override the defaults)
#   Windows  dist/<FileName>-<version>-windows-x64-setup.exe
#            needs: Inno Setup 6 (ISCC env var overrides the location)
#   Linux    dist/<FileName>-<version>-linux-x64.tar.gz
#
# A Flutter app in a subfolder (gui/ beside a Rust crate) is found by its
# pubspec.yaml; installer/windows/app.iss needs the same path edits as for CI.
#
# The other way to release is CI (.github/workflows/release-ci.yml, runs on tag
# push). An app uses one of the two; --upload refuses when the CI one is there.

set -euo pipefail

# --- this app ---------------------------------------------------------------
# An app changes only this block, so the rest stays the template's and can be
# replaced by a newer copy of it.

# Pinned (conventions/workflow.md §3; an app on the CI way pins the same
# version in release-ci.yml). Bump it in a PR.
FLUTTER_VERSION="3.47.1"
# The OSes this app ships. Running on another one stops.
PLATFORMS="macos windows linux"
# The DMG's architecture: universal (Flutter's default), or arm64 when a native
# dependency is Apple Silicon only (conventions/packaging.md §1).
MACOS_ARCH=arm64
# The Linux .desktop entry. With MIME types the app is offered under "Open
# with" and gets the files (%F).
DESKTOP_CATEGORIES="Utility;Development;"
DESKTOP_MIME_TYPES=""
# Extra `flutter build` arguments (dart-defines); app_before_build can add more.
BUILD_ARGS=()

# What else this machine needs, with need_command / need_brew / need_apt
# (defined below). $TARGET_OS is macos, windows or linux.
app_tools() {
  need_command cargo "see https://rustup.rs"
  if [ "$TARGET_OS" = linux ]; then need_apt libusb-1.0-0-dev; fi
}
# Runs in the Flutter app folder before `flutter build` (Rust, helper binaries).
app_before_build() {
  # aw-tool, the Rust CLI helper at the repository root, ships inside the app.
  # macOS and Windows link a vendored libusb; Linux uses the distro's.
  if [ "$TARGET_OS" = linux ]; then (cd "$ROOT" && cargo build --release)
  else (cd "$ROOT" && cargo build --release --features vendored); fi
}
# Runs in the Flutter app folder after `flutter build`, before signing and
# packaging. $BUNDLE is what gets packaged: the .app (macOS), the Release folder
# (Windows) or the bundle folder (Linux); files copied into it ship.
app_after_build() {
  case "$TARGET_OS" in
    macos)
      # The DMG is arm64 only (gui/macos/Runner/Configs/Release.xcconfig).
      [ "$(lipo -archs "$ROOT/target/release/aw-tool")" = arm64 ] || die "aw-tool is not arm64"
      cp "$ROOT/target/release/aw-tool" "$BUNDLE/Contents/Resources/aw-tool"
      # Sign the helper on its own first: --deep on the app alone has left it
      # without a secure timestamp, which notarization rejects.
      codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" \
        "$BUNDLE/Contents/Resources/aw-tool" ;;
    windows) cp "$ROOT/target/release/aw-tool.exe" "$BUNDLE/aw-tool.exe" ;;
    linux) cp "$ROOT/target/release/aw-tool" "$BUNDLE/aw-tool" ;;
  esac
}

# --- end of this app --------------------------------------------------------

die() { echo "error: $*" >&2; exit 1; }
step() { printf '\n==> %s\n' "$*"; }
usage() { grep '^#   scripts/package.sh' "$0" | sed 's/^# *//'; exit 1; }

TAG=
CHECK=
case "${1:-}" in
  --check) [ $# -eq 1 ] || usage; CHECK=yes ;;
  "") [ $# -eq 0 ] || usage ;;
  --upload) [ $# -eq 2 ] || usage; TAG="$2" ;;
  *) usage ;;
esac

cd "$(git rev-parse --show-toplevel)"
ROOT=$PWD
# pubspec.yaml at the root, or exactly one level down (same as bump-version.sh).
APP=.
if [ ! -f pubspec.yaml ]; then
  candidates=$(ls -1 */pubspec.yaml 2>/dev/null || true)
  [ "$(printf '%s' "$candidates" | grep -c .)" = 1 ] || die "no pubspec.yaml at the root or in exactly one subfolder"
  APP=$(dirname "$candidates")
fi
# GUI apps start without a locale, which CocoaPods rejects.
export LANG="${LANG:-en_US.UTF-8}"
# Windows Python prints in the console code page (cp949) otherwise.
export PYTHONUTF8=1

case "$(uname -s)" in
  Darwin) TARGET_OS=macos ;;
  MINGW* | MSYS* | CYGWIN*) TARGET_OS=windows ;;
  Linux) TARGET_OS=linux ;;
  *) die "unsupported OS" ;;
esac
case " $PLATFORMS " in *" $TARGET_OS "*) ;; *) die "this app ships for $PLATFORMS, not $TARGET_OS" ;; esac
[ -d "$APP/$TARGET_OS" ] || die "this app has no $TARGET_OS platform folder"

# --- what this machine needs ------------------------------------------------

# One line per item, read by --check and by Daylight Taskbench:
#   [ok|missing|warn] <id> | <command that fixes it>
MISSING=0
item() {
  printf '[%s] %s%s\n' "$1" "$2" "${3:+ | $3}"
  if [ "$1" = missing ]; then MISSING=$((MISSING + 1)); fi
}
# For app_tools: need_command <command> [command that installs it]
need_command() {
  if command -v "$1" >/dev/null; then item ok "$1"; else item missing "$1" "${2:-}"; fi
}
# need_brew <formula>... (macOS), need_apt <package>... (Linux)
need_brew() {
  local f
  for f in "$@"; do
    if brew list --versions "$f" >/dev/null 2>&1; then item ok "$f"; else item missing "$f" "brew install $f"; fi
  done
}
need_apt() {
  local p
  for p in "$@"; do
    if dpkg -s "$p" >/dev/null 2>&1; then item ok "$p"; else item missing "$p" "sudo apt-get install -y $p"; fi
  done
}

# $1 = yes when the package will be uploaded (needs gh).
check_tools() {
  case "$TARGET_OS" in macos) GH_INSTALL="brew install gh" ;; linux) GH_INSTALL="sudo apt-get install -y gh" ;; *) GH_INSTALL="winget install GitHub.cli" ;; esac

  if command -v flutter >/dev/null; then item ok flutter; else item missing flutter; fi
  if [ "$1" = yes ]; then
    if ! command -v gh >/dev/null; then item missing gh "$GH_INSTALL"
    elif ! gh auth status >/dev/null 2>&1; then item missing gh-auth "gh auth login"
    else item ok gh; fi
  fi
  if [ -f tool/readme/check_readme.py ]; then
    # Windows has `python3`/`python` stubs that only open the Store: take the
    # first one that runs.
    PYTHON=
    for candidate in python3 python; do
      if command -v "$candidate" >/dev/null && "$candidate" -c '' >/dev/null 2>&1; then PYTHON=$candidate; break; fi
    done
    [ -n "$PYTHON" ] || item warn python
  fi

  if [ "$TARGET_OS" = macos ]; then
    if xcodebuild -version >/dev/null 2>&1; then item ok xcode
    else item missing xcode "sudo xcode-select -s /Applications/Xcode.app && sudo xcodebuild -license accept"; fi
    if [ -f "$APP"/macos/Podfile ]; then
      if command -v pod >/dev/null; then item ok cocoapods; else item missing cocoapods "brew install cocoapods"; fi
    fi
    if command -v create-dmg >/dev/null; then item ok create-dmg; else item missing create-dmg "brew install create-dmg"; fi
    SIGN_IDENTITY="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning \
      | grep -m1 "Developer ID Application" | sed -E 's/.*"(.*)"/\1/' || true)}"
    if [ -n "$SIGN_IDENTITY" ]; then item ok developer-id; else item missing developer-id; fi
    NOTARY_PROFILE="${NOTARY_PROFILE:-daylight-notary}"
    if xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null 2>&1; then item ok notary
    else item missing notary "xcrun notarytool store-credentials $NOTARY_PROFILE --apple-id <Apple ID> --team-id <Team ID>"; fi
  elif [ "$TARGET_OS" = linux ]; then
    if command -v clang >/dev/null && command -v cmake >/dev/null && command -v ninja >/dev/null \
      && pkg-config --exists gtk+-3.0 liblzma 2>/dev/null; then
      item ok linux-tools
    else
      item missing linux-tools "sudo apt-get install -y clang cmake ninja-build pkg-config libgtk-3-dev liblzma-dev"
    fi
  else
    VSWHERE="/c/Program Files (x86)/Microsoft Visual Studio/Installer/vswhere.exe"
    if [ -f "$VSWHERE" ] && [ -n "$("$VSWHERE" -latest -products '*' \
      -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath)" ]; then
      item ok visual-studio
    else
      item missing visual-studio 'winget install Microsoft.VisualStudio.2022.Community --override "--add Microsoft.VisualStudio.Workload.NativeDesktop --includeRecommended"'
    fi
    if [ -z "${ISCC:-}" ]; then
      for candidate in \
        "/c/Program Files (x86)/Inno Setup 6/ISCC.exe" \
        "/c/Program Files/Inno Setup 6/ISCC.exe" \
        "$(cygpath -u "${LOCALAPPDATA:-}" 2>/dev/null || true)/Programs/Inno Setup 6/ISCC.exe"; do
        [ -f "$candidate" ] && ISCC="$candidate" && break
      done
    fi
    if [ -n "${ISCC:-}" ]; then item ok inno-setup; else item missing inno-setup "winget install JRSoftware.InnoSetup"; fi
  fi
  app_tools
}

if [ -n "$CHECK" ]; then
  check_tools yes
  [ "$MISSING" -eq 0 ] || exit 1
  exit 0
fi

# --- version and names (same rules as the workflow's check job) -----------

VERSION=$(grep -m1 '^version:' "$APP/pubspec.yaml" | tr -d '\r' | sed -E 's/^version:[[:space:]]*([^+[:space:]]+).*/\1/')
[ -n "$VERSION" ] || die "no version in pubspec.yaml"
XCCONFIG="$APP/macos/Runner/Configs/AppInfo.xcconfig"
if [ -f "$XCCONFIG" ]; then
  DISPLAY_NAME=$(grep -m1 '^PRODUCT_NAME' "$XCCONFIG" | tr -d '\r' | sed -E 's/^PRODUCT_NAME[[:space:]]*=[[:space:]]*//')
  [ -n "$DISPLAY_NAME" ] || die "no PRODUCT_NAME in AppInfo.xcconfig"
  if [ -f "$APP/lib/app_identity.dart" ] && ! grep -qF "displayName = '$DISPLAY_NAME'" "$APP/lib/app_identity.dart"; then
    die "lib/app_identity.dart displayName does not match PRODUCT_NAME \"$DISPLAY_NAME\""
  fi
else
  # No macOS folder (a Windows-only app): lib/app_identity.dart is the source.
  DISPLAY_NAME=$(grep -m1 "displayName = '" "$APP/lib/app_identity.dart" 2>/dev/null | tr -d '\r' | sed -E "s/.*displayName = '([^']*)'.*/\1/" || true)
  [ -n "$DISPLAY_NAME" ] || die "no displayName in lib/app_identity.dart"
fi
FILE_NAME=$(printf '%s' "$DISPLAY_NAME" | tr -cd '[:alnum:]')
case "$VERSION" in *-*) PRERELEASE=true ;; *) PRERELEASE=false ;; esac
if [ -f Cargo.toml ]; then
  CARGO_VERSION=$(grep -m1 -E '^version[[:space:]]*=' Cargo.toml | tr -d '\r' | sed -E 's/.*"(.*)".*/\1/')
  [ "$CARGO_VERSION" = "$VERSION" ] || die "Cargo.toml version $CARGO_VERSION does not match pubspec.yaml version $VERSION"
fi

# --- release checks, before the long build ---------------------------------

step "Checking this machine"
check_tools "${TAG:+yes}"
[ "$MISSING" -eq 0 ] || die "$MISSING item(s) missing — see the [missing] lines above"

if [ -n "$TAG" ]; then
  [ "$TAG" = "v$VERSION" ] || die "tag $TAG does not match pubspec.yaml version $VERSION — switch to the tagged commit: git switch --detach $TAG"
  git rev-parse -q --verify "refs/tags/$TAG" >/dev/null || git fetch -q origin "refs/tags/$TAG:refs/tags/$TAG" \
    || die "tag $TAG does not exist"
  [ "$(git rev-parse 'HEAD^{tree}')" = "$(git rev-parse "$TAG^{tree}")" ] \
    || die "the checkout differs from $TAG — switch to it: git switch --detach $TAG"
  [ -z "$(git status --porcelain --untracked-files=no)" ] || die "tracked files have uncommitted changes"
  for workflow in .github/workflows/release-ci.yml .github/workflows/release.yml; do
    if [ -f "$workflow" ] && grep -A1 -E '^[[:space:]]+push:' "$workflow" | grep -qE '^[[:space:]]+tags:'; then
      die "$workflow releases on tag push — use CI, or delete that file to release locally (conventions/workflow.md)"
    fi
  done
  [ -n "$(git ls-remote --tags origin "refs/tags/$TAG")" ] || die "tag $TAG is not pushed to origin"
fi

ACTUAL=$(flutter --version 2>/dev/null | sed -n -E '1s/^Flutter ([^[:space:]]+).*/\1/p' || true)
if [ -n "$ACTUAL" ] && [ "$ACTUAL" != "$FLUTTER_VERSION" ]; then
  echo "warning: building with Flutter $ACTUAL; this script pins $FLUTTER_VERSION" >&2
fi

step "Checking README and translations"
if [ -f tool/readme/check_readme.py ]; then
  if [ -z "${PYTHON:-}" ]; then
    echo "warning: no Python — README check skipped" >&2
  elif [ "$PRERELEASE" = true ]; then
    "$PYTHON" tool/readme/check_readme.py --stage bootstrap
  else
    "$PYTHON" tool/readme/check_readme.py
  fi
fi

cd "$APP"
flutter pub get
if [ -f l10n.yaml ]; then
  mkdir -p build
  flutter gen-l10n
  if [ -s build/untranslated.json ] && [ "$(tr -d '[:space:]' < build/untranslated.json)" != "{}" ]; then
    cat build/untranslated.json >&2
    die "untranslated messages"
  fi
fi

# --- build and package ------------------------------------------------------

step "Building $DISPLAY_NAME $VERSION for $TARGET_OS"
app_before_build
flutter build "$TARGET_OS" --release "--dart-define=APP_VERSION=$VERSION" ${BUILD_ARGS[@]+"${BUILD_ARGS[@]}"}
mkdir -p "$ROOT/dist"

case "$TARGET_OS" in
  macos) BUNDLE="build/macos/Build/Products/Release/$DISPLAY_NAME.app" ;;
  windows) BUNDLE=build/windows/x64/runner/Release ;;
  linux) BUNDLE=build/linux/x64/release/bundle ;;
esac
[ -d "$BUNDLE" ] || die "$BUNDLE was not built"
app_after_build

if [ "$TARGET_OS" = macos ]; then
  APP_PATH="$BUNDLE"

  step "Signing with $SIGN_IDENTITY"
  codesign --force --deep --options runtime --timestamp \
    --entitlements macos/Runner/Release.entitlements \
    --sign "$SIGN_IDENTITY" "$APP_PATH"
  codesign --verify --deep --strict "$APP_PATH"

  step "Packaging DMG"
  ASSET="$ROOT/dist/$FILE_NAME-$VERSION-macos-$MACOS_ARCH.dmg"
  rm -f "$ASSET"
  # create-dmg can exit non-zero over warnings after writing a working DMG.
  create-dmg --volname "$DISPLAY_NAME" --window-size 500 300 --icon-size 100 \
    --app-drop-link 380 120 "$ASSET" "$APP_PATH" || true
  [ -f "$ASSET" ] || die "create-dmg did not produce $ASSET"

  step "Notarizing (this can take several minutes)"
  xcrun notarytool submit "$ASSET" --keychain-profile "$NOTARY_PROFILE" --wait
  # Fails when notarization was rejected: there is no ticket to staple.
  xcrun stapler staple "$ASSET"
elif [ "$TARGET_OS" = windows ]; then
  BINARY_NAME=$(grep -oE 'set\(BINARY_NAME "[^"]+"\)' windows/CMakeLists.txt | sed -E 's/.*"(.*)".*/\1/' | tr -d '\r')
  [ -n "$BINARY_NAME" ] || die "no BINARY_NAME in windows/CMakeLists.txt"

  step "Packaging installer"
  ASSET="$ROOT/dist/$FILE_NAME-$VERSION-windows-x64-setup.exe"
  rm -f "$ASSET"
  cd "$ROOT"
  # Keep Git Bash from rewriting ISCC's /D switches into Windows paths.
  MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL='*' "$ISCC" \
    "/DMyAppName=$DISPLAY_NAME" \
    "/DMyFileName=$FILE_NAME" \
    "/DMyAppVersion=$VERSION" \
    "/DMyAppNumericVersion=${VERSION%%-*}" \
    "/DMyAppExeName=$BINARY_NAME.exe" \
    installer/windows/app.iss
  [ -f "$ASSET" ] || die "Inno Setup did not produce $ASSET"
else
  # conventions/packaging.md §4: the bundle plus an icon, a .desktop entry and
  # linux/install.sh. Same layout as the workflow's build-linux job.
  BINARY_NAME=$(grep -oE 'set\(BINARY_NAME "[^"]+"\)' linux/CMakeLists.txt | sed -E 's/.*"(.*)".*/\1/')
  APP_ID=$(grep -oE 'set\(APPLICATION_ID "[^"]+"\)' linux/CMakeLists.txt | sed -E 's/.*"(.*)".*/\1/')
  [ -n "$BINARY_NAME" ] && [ -n "$APP_ID" ] || die "no BINARY_NAME / APPLICATION_ID in linux/CMakeLists.txt"
  case "$APP_ID" in com.example.*) die "linux/CMakeLists.txt APPLICATION_ID is still $APP_ID" ;; esac
  ICON=linux/runner/resources/app_icon.png
  [ -f "$ICON" ] || die "$ICON missing — run tool/icon/generate_icons.py"

  step "Packaging tarball"
  STAGE_ROOT=$(mktemp -d)
  STAGE="$STAGE_ROOT/$FILE_NAME"
  cp -r "$BUNDLE" "$STAGE"
  mkdir -p "$STAGE/share/icons/hicolor/512x512/apps" "$STAGE/share/applications"
  cp "$ICON" "$STAGE/share/icons/hicolor/512x512/apps/$APP_ID.png"
  EXEC="\"@INSTALL_DIR@/$BINARY_NAME\""
  [ -z "$DESKTOP_MIME_TYPES" ] || EXEC="$EXEC %F"
  {
    printf '%s\n' '[Desktop Entry]' 'Type=Application' "Name=$DISPLAY_NAME" \
      "Exec=$EXEC" "Icon=$APP_ID" "StartupWMClass=$APP_ID" \
      'Terminal=false' "Categories=$DESKTOP_CATEGORIES"
    [ -z "$DESKTOP_MIME_TYPES" ] || printf 'MimeType=%s\n' "$DESKTOP_MIME_TYPES"
  } > "$STAGE/share/applications/$APP_ID.desktop"
  sed -e "s|@FILE_NAME@|$FILE_NAME|g" -e "s|@APP_ID@|$APP_ID|g" linux/install.sh > "$STAGE/install.sh"
  chmod +x "$STAGE/install.sh"
  ASSET="$ROOT/dist/$FILE_NAME-$VERSION-linux-x64.tar.gz"
  tar czf "$ASSET" -C "$STAGE_ROOT" "$FILE_NAME"
  rm -rf "$STAGE_ROOT"
fi

cd "$ROOT"
echo "Package: $ASSET"
[ -n "$TAG" ] || exit 0

# --- upload -----------------------------------------------------------------

step "Uploading to release $TAG"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

if ! gh release view "$TAG" >/dev/null 2>&1; then
  REPO=$(gh repo view --json nameWithOwner --jq .nameWithOwner)
  gh api -X POST "repos/$REPO/releases/generate-notes" -f tag_name="$TAG" --jq .body > "$TMP/notes.md"
  if [ -f .github/release-notes-header.md ]; then
    printf '\n\n---\n\n' >> "$TMP/notes.md"
    cat .github/release-notes-header.md >> "$TMP/notes.md"
  fi
  ARGS=(--draft --verify-tag --title "$DISPLAY_NAME $TAG" --notes-file "$TMP/notes.md")
  [ "$PRERELEASE" = true ] && ARGS+=(--prerelease)
  gh release create "$TAG" "${ARGS[@]}"
fi

gh release upload "$TAG" "$ASSET" --clobber

# One SHA256SUMS.txt for all OSes: replace only this package's line.
NAME=$(basename "$ASSET")
if command -v sha256sum >/dev/null; then
  HASH=$(sha256sum "$ASSET" | awk '{print $1}')
else
  HASH=$(shasum -a 256 "$ASSET" | awk '{print $1}')
fi
ASSETS=$(gh release view "$TAG" --json assets --jq '.assets[].name' | tr -d '\r')
: > "$TMP/old"
if printf '%s\n' "$ASSETS" | grep -qx 'SHA256SUMS.txt'; then
  # A failed download must stop here, or the other OS's line would be lost.
  gh release download "$TAG" --pattern SHA256SUMS.txt --dir "$TMP"
  tr -d '\r' < "$TMP/SHA256SUMS.txt" > "$TMP/old"
fi
{
  awk -v name="$NAME" '{ file = $2; sub(/^\*/, "", file) } NF == 2 && file != name' "$TMP/old"
  printf '%s  %s\n' "$HASH" "$NAME"
} | sort -k2 > "$TMP/SHA256SUMS.txt"
gh release upload "$TAG" "$TMP/SHA256SUMS.txt" --clobber

step "Uploaded $NAME"
cat "$TMP/SHA256SUMS.txt"
if [ "$(gh release view "$TAG" --json isDraft --jq .isDraft | tr -d '\r')" = true ]; then
  echo "The release is still a draft. Publish it when every OS has uploaded."
fi
