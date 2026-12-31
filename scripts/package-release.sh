#!/usr/bin/env bash
# Builds the app and packs what a release carries into build/TouchStrip.zip, with its checksum in
# build/TouchStrip.zip.sha256: the app, the installer, and the script the installer needs.
#
# The app in the archive is signed ad hoc unless SIGN_IDENTITY says otherwise. The installer signs
# the copy it installs with an identity of the Mac it runs on. SWIFT_BUILD_FLAGS is passed on to
# scripts/bundle.sh.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"

SIGN_IDENTITY="${SIGN_IDENTITY:--}" bash scripts/bundle.sh >/dev/null

stage="$root/build/release/TouchStrip"
rm -rf "$root/build/release" "$root/build/TouchStrip.zip" "$root/build/TouchStrip.zip.sha256"
mkdir -p "$stage"
ditto "$root/build/TouchStrip.app" "$stage/TouchStrip.app"
cp scripts/install.sh scripts/signing.sh "$stage/"
cat > "$stage/README.txt" <<'TEXT'
TouchStrip: touch, brightness and a larger picture for the Corsair Xeneon Edge on macOS.

To install, open Terminal, type "bash" and a space, drag install.sh into the window and press
Return. It copies the app to the Applications folder of your account, gives it a stable identity on
this Mac so that macOS keeps its permissions across updates, and opens it. The first lines of
install.sh say exactly what it changes.

Documentation, source and uninstalling: https://github.com/arkadiuszmytnik/touchstrip

Xeneon and Corsair are trademarks of their owner. TouchStrip is an independent project and is not
affiliated with, endorsed by or supported by that company.
TEXT

cd "$root/build"
# ditto keeps the bundle as it is, symbolic links and all, which zip does not promise. Extended
# attributes are left out: the signature does not need them, and in an archive they turn into
# extra files that break it for anyone who unpacks with a tool other than ditto.
ditto -c -k --keepParent --norsrc --noextattr --noqtn release/TouchStrip TouchStrip.zip
shasum -a 256 TouchStrip.zip > TouchStrip.zip.sha256
echo "$root/build/TouchStrip.zip"
