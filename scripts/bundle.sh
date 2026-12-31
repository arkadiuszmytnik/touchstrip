#!/usr/bin/env bash
# Builds the release binary, assembles build/TouchStrip.app and signs it.
#
# SIGN_IDENTITY selects the code signing identity. Without it, the identity made by `make cert`
# is used when it exists, and otherwise "-" (ad hoc), which works everywhere but makes macOS forget
# the granted privacy permissions after every rebuild. The choice is made anew on every run, so
# pass SIGN_IDENTITY to every make target that builds, or export it.
#
# SWIFT_BUILD_FLAGS adds flags to the build, such as "--arch arm64 --arch x86_64" for a release that
# runs on both kinds of Mac.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"
source "$root/scripts/signing.sh"

# Split into words on purpose: the variable holds several flags.
read -r -a build_flags <<< "${SWIFT_BUILD_FLAGS:-}"
# What the build says goes to standard error, where a caller that only wants the path of the app
# from standard output still shows it: some toolchains print compiler errors on standard output.
swift build -c release ${build_flags[@]+"${build_flags[@]}"} >&2
bin_dir="$(swift build -c release ${build_flags[@]+"${build_flags[@]}"} --show-bin-path)"

app="$root/build/TouchStrip.app"
# Start from an empty bundle so files left by an earlier build cannot end up under the signature.
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$bin_dir/TouchStrip" "$app/Contents/MacOS/TouchStrip"
cp "$root/packaging/Info.plist" "$app/Contents/Info.plist"
# The translations. The binary finds them through the bundle and falls back to English without them.
cp -R "$root/packaging/Resources" "$app/Contents/Resources"
# The installer, which the app runs to update itself.
cp "$root/scripts/install.sh" "$app/Contents/Resources/install.sh"

identity="${SIGN_IDENTITY:-}"
if [[ -z "$identity" ]]; then
    identity="-"
    if has_identity "$default_identity"; then
        identity="$default_identity"
    fi
fi
# The hardened runtime keeps other programs from loading code of their own into the app, and with
# it from using the permissions that were given to TouchStrip.
codesign --force --options runtime --sign "$identity" "$app"

if [[ "$identity" != "-" ]]; then
    echo "Signed with \"$identity\"." >&2
elif [[ -z "${SIGN_IDENTITY:-}" ]]; then
    # Not said to a caller that asked for the ad hoc signature, such as the installer, which signs
    # the copy it installs.
    echo "Signed ad hoc: macOS will ask for the privacy permissions again after the next build." >&2
fi
echo "$app"
