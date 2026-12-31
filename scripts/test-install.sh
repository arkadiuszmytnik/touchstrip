#!/usr/bin/env bash
# Tries the installer from end to end without touching this Mac. Every run of the installer gets an
# environment of its own (a home folder, a temporary folder, nothing inherited), and stand-ins take
# the place of the commands that would change the keychain, sign with a real identity, quit a
# running app or open one.
#
# Usage: scripts/test-install.sh [--archive build/TouchStrip.zip]
# Without --archive it packs a release first (signed ad hoc), which builds the app.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"

archive=""
if [[ "${1:-}" == "--archive" ]]; then archive="$(cd "$(dirname "$2")" && pwd)/$(basename "$2")"; fi
if [[ -z "$archive" ]]; then
    SIGN_IDENTITY=- bash scripts/package-release.sh >/dev/null
    archive="$root/build/TouchStrip.zip"
fi
[[ -f "$archive" && -f "$archive.sha256" ]] || { echo "No archive with a checksum at $archive" >&2; exit 1; }

sandbox="$(mktemp -d)"
trap 'chmod -R u+w "$sandbox" 2>/dev/null; rm -rf "$sandbox"' EXIT
stand_ins="$sandbox/bin"
log="$sandbox/log"
home="$sandbox/home"
tmp="$sandbox/tmp"
mkdir -p "$stand_ins" "$home" "$tmp" "$sandbox/served"
touch "$log"

# What the installer must never see: the settings of whoever runs this test. They are set here on
# purpose, and a check at the end makes sure that none of them got through.
export TOUCHSTRIP_INSTALL_DIR="$sandbox/leaked"
export TOUCHSTRIP_EXPECT_VERSION="0.0.0"
export SIGN_IDENTITY="Leaked Identity"

# The stand-ins keep their state in files next to their folder: a file named after a condition
# switches it on.

# security: remembers one imported identity and never sees a keychain.
cat > "$stand_ins/security" <<'STUB'
#!/bin/bash
state="$(dirname "$0")/../identity"
case "$1" in
    find-identity) [[ -f "$state" ]] && echo "  1) 0123456789ABCDEF \"$(cat "$state")\" (CSSMERR_TP_NOT_TRUSTED)"; exit 0 ;;
    find-certificate) exit 44 ;;
    import)
        archive="$2"; password=""
        while [[ $# -gt 0 ]]; do [[ "$1" == "-P" ]] && password="$2"; shift; done
        name="$(/usr/bin/openssl pkcs12 -in "$archive" -passin "pass:$password" -nokeys 2>/dev/null \
            | /usr/bin/openssl x509 -noout -subject 2>/dev/null | sed 's/.*CN *= *//')"
        [[ -n "$name" ]] || exit 9
        echo "$name" > "$state"
        echo "security import" >> "$(dirname "$0")/../log" ;;
    *) exit 1 ;;
esac
STUB
# codesign: verifies for real. Where the installer signs, it notes the identity that was asked for
# and signs ad hoc with the same options. Fails to sign while ../sign-fails is there.
cat > "$stand_ins/codesign" <<'STUB'
#!/bin/bash
there="$(dirname "$0")/.."
arguments=()
identity=""
while [[ $# -gt 0 ]]; do
    if [[ "$1" == "--sign" ]]; then
        identity="$2"
        arguments+=(--sign -)
        shift 2
    else
        arguments+=("$1")
        shift
    fi
done
if [[ -n "$identity" ]]; then
    echo "codesign sign $identity" >> "$there/log"
    if [[ -e "$there/sign-fails" ]]; then echo "codesign: errSecInternalComponent" >&2; exit 1; fi
fi
exec /usr/bin/codesign "${arguments[@]}"
STUB
# open: fails while ../open-fails is there, as it does for an app macOS refuses to open.
cat > "$stand_ins/open" <<'STUB'
#!/bin/bash
echo "open $*" >> "$(dirname "$0")/../log"
[[ ! -e "$(dirname "$0")/../open-fails" ]]
STUB
# pgrep and pkill: TouchStrip runs while ../running is there, and quits when told to: at once, a
# moment later while ../quits-slowly is there, and not at all while ../never-quits is there. Like
# the real ones for an app that started the installer itself, they find it only when called with -a.
cat > "$stand_ins/pgrep" <<'STUB'
#!/bin/bash
[[ " $* " == *" -a "* && -e "$(dirname "$0")/../running" ]]
STUB
cat > "$stand_ins/pkill" <<'STUB'
#!/bin/bash
there="$(dirname "$0")/.."
[[ " $* " == *" -a "* ]] || exit 1
echo "pkill $*" >> "$there/log"
if [[ -e "$there/never-quits" ]]; then
    exit 0
elif [[ -e "$there/quits-slowly" ]]; then
    (sleep 0.7; rm -f "$there/running") >/dev/null 2>&1 &
else
    rm -f "$there/running"
fi
STUB
# ditto: the copy into the folder of the installed app fails while ../copy-fails is there.
cat > "$stand_ins/ditto" <<'STUB'
#!/bin/bash
if [[ -e "$(dirname "$0")/../copy-fails" && "${!#}" == */.TouchStrip-install.*/TouchStrip.app ]]; then
    echo "ditto: No space left on device" >&2
    exit 1
fi
exec /usr/bin/ditto "$@"
STUB
# mv: moving the new app into place fails while ../move-fails is there.
cat > "$stand_ins/mv" <<'STUB'
#!/bin/bash
if [[ -e "$(dirname "$0")/../move-fails" && "$1" == */.TouchStrip-install.*/TouchStrip.app ]]; then
    echo "mv: Permission denied" >&2
    exit 1
fi
exec /bin/mv "$@"
STUB
chmod +x "$stand_ins"/*

failures=0
check() {
    if eval "$2"; then echo "ok    $1"; else echo "FAIL  $1"; failures=$((failures + 1)); fi
}
# Runs a command the way the installer is run: with nothing of this shell's environment.
clean() {
    env -i HOME="$home" TMPDIR="$tmp/" PATH="$stand_ins:/usr/bin:/bin:/usr/sbin:/sbin" "$@"
}
# The installer as `curl ... | bash` runs it: read from a pipe, with nothing around it. $1 is the
# address of the archive, further arguments are settings for the installer.
piped() {
    local url="$1"
    shift
    clean TOUCHSTRIP_URL="$url" "$@" /bin/bash < scripts/install.sh
}
# Sets output and status from a run of the installer.
try() {
    output="$("$@" 2>&1)" && status=0 || status=$?
}
inode() {
    stat -f %i "$1" 2>/dev/null || echo none
}
leftovers() {
    [[ -n "$(find "$1" -maxdepth 1 -name ".TouchStrip-install.*")" ]]
}
installed="$home/Applications/TouchStrip.app"
served="file://$sandbox/served/TouchStrip.zip"
cp "$archive" "$archive.sha256" "$sandbox/served/"

# A first installation.
try piped "$served"
check "a piped installer downloads, unpacks and installs" '[[ $status -eq 0 && -x "$installed/Contents/MacOS/TouchStrip" ]]'
check "the installed app is intact" '/usr/bin/codesign --verify --strict "$installed" 2>/dev/null'
check "it carries the translations and the installer" \
    '[[ -f "$installed/Contents/Resources/pl.lproj/Localizable.strings" && -f "$installed/Contents/Resources/install.sh" ]]'
check "an identity is created once" '[[ "$(grep -c "security import" "$log")" == 1 ]]'
check "the app is signed with that identity" 'grep -q "codesign sign TouchStrip Local Signing" "$log"'
# Not through a pipe into grep -q, which would end codesign early and count as a failure.
check "and with the hardened runtime" '[[ "$(/usr/bin/codesign -dv "$installed" 2>&1)" == *"flags="*"runtime"* ]]'
check "the installed app is opened" 'grep -q "open $installed" "$log"'
check "it says what to do next" '[[ "$output" == *"It is running"* && "$output" == *"Input Monitoring"* ]]'
check "nothing is asked to quit when nothing runs" '! grep -q "^pkill" "$log"'

# A second one, over an app that is running.
before="$(inode "$installed")"
touch "$sandbox/running"
: > "$log"
try piped "$served"
check "installing again replaces the app" '[[ $status -eq 0 && "$(inode "$installed")" != "$before" ]]'
check "and keeps the identity it has" '! grep -q "security import" "$log"'
check "a running TouchStrip is asked to quit before the new one is opened" \
    'grep -q "^pkill" "$log" && [[ ! -e "$sandbox/running" && "$(grep -n "^pkill" "$log" | head -1 | cut -d: -f1)" -lt "$(grep -n "^open" "$log" | head -1 | cut -d: -f1)" ]]'
check "and the new one is opened once" '[[ "$(grep -c "^open" "$log")" == 1 ]]'

# An app that takes a moment to quit, as the real one does.
before="$(inode "$installed")"
touch "$sandbox/running" "$sandbox/quits-slowly"
try piped "$served"
check "an app that takes a moment to quit is waited for" \
    '[[ $status -eq 0 && "$(inode "$installed")" != "$before" && ! -e "$sandbox/running" ]]'
rm "$sandbox/quits-slowly"

# Failures. None of them may change the installed app or leave anything behind.
before="$(inode "$installed")"

touch "$sandbox/running" "$sandbox/never-quits"
: > "$log"
try piped "$served"
check "an app that does not quit is not replaced" \
    '[[ $status -ne 0 && "$output" == *"did not quit"* && "$(inode "$installed")" == "$before" ]] && ! grep -q "^open" "$log"'
rm "$sandbox/never-quits"

touch "$sandbox/copy-fails"
: > "$log"
try piped "$served"
check "a copy that fails is noticed before the running app is asked to quit" \
    '[[ $status -ne 0 && "$output" == *"could not copy"* && "$(inode "$installed")" == "$before" ]] && ! grep -q "^pkill" "$log"'
rm "$sandbox/copy-fails"

touch "$sandbox/sign-fails"
: > "$log"
try piped "$served"
check "a signature that fails is noticed before the running app is asked to quit" \
    '[[ $status -ne 0 && "$output" == *"could not sign"* && "$(inode "$installed")" == "$before" ]] && ! grep -q "^pkill" "$log"'
rm "$sandbox/sign-fails"

touch "$sandbox/move-fails"
: > "$log"
try piped "$served"
check "when the new app cannot be put in place, the old one is put back and opened again" \
    '[[ $status -ne 0 && "$output" == *"could not put the new app in place"* && "$(inode "$installed")" == "$before" ]] && grep -q "^open $installed" "$log"'
rm "$sandbox/move-fails"
rm -f "$sandbox/running"

# Interrupted after the app was asked to quit, as by closing the Terminal window. Run from an
# unpacked release, where one shell does all the work and gets the signal.
mkdir -p "$sandbox/plain" && /usr/bin/ditto -x -k "$archive" "$sandbox/plain"
touch "$sandbox/running" "$sandbox/quits-slowly"
: > "$log"
env -i HOME="$home" TMPDIR="$tmp/" PATH="$stand_ins:/usr/bin:/bin:/usr/sbin:/sbin" \
    /bin/bash "$sandbox/plain/TouchStrip/install.sh" >/dev/null 2>&1 &
installer=$!
tries=0
until grep -q "^pkill" "$log" || (( tries++ >= 400 )); do sleep 0.05; done
kill -HUP "$installer" 2>/dev/null || true
wait "$installer" && status=0 || status=$?
check "an installer that is interrupted after it asked the app to quit opens the app again" \
    '[[ $status -eq 129 && "$(inode "$installed")" == "$before" && ! -e "$sandbox/running" ]] && grep -q "^open $installed" "$log"'
rm -f "$sandbox/quits-slowly" "$sandbox/running"
check "the app that was put back is intact" '/usr/bin/codesign --verify --strict "$installed" 2>/dev/null'
check "no failure leaves a half-made copy next to the app" '! leftovers "$home/Applications"'

# The way the app updates itself: with the installer it carries, in the folder it lives in.
version="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$installed/Contents/Info.plist")"
elsewhere="$home/Elsewhere"
mkdir -p "$elsewhere" && /usr/bin/ditto "$installed" "$elsewhere/TouchStrip.app"
carried() {
    clean TOUCHSTRIP_URL="$served" TOUCHSTRIP_INSTALL_DIR="$1" TOUCHSTRIP_EXPECT_VERSION="$2" \
        TOUCHSTRIP_OPEN_ONLY_IF_RUNNING=1 /bin/bash "$elsewhere/TouchStrip.app/Contents/Resources/install.sh"
}
before="$(inode "$elsewhere/TouchStrip.app")"
kept="$(inode "$installed")"
touch "$sandbox/running"
: > "$log"
try carried "$elsewhere" "$version"
check "the installer the app carries replaces the app where it is" \
    '[[ $status -eq 0 && "$(inode "$elsewhere/TouchStrip.app")" != "$before" ]]'
check "it asks the app to quit and opens the new one" \
    'grep -q "^pkill" "$log" && grep -q "^open $elsewhere/TouchStrip.app" "$log" && [[ ! -e "$sandbox/running" ]]'
check "and leaves the copy in ~/Applications alone" '[[ "$(inode "$installed")" == "$kept" ]]'
check "the updated app is intact" '/usr/bin/codesign --verify --strict "$elsewhere/TouchStrip.app" 2>/dev/null'

before="$(inode "$elsewhere/TouchStrip.app")"
: > "$log"
try carried "$elsewhere" "$version"
check "an app that was quit while it updated itself is updated and left closed" \
    '[[ $status -eq 0 && "$(inode "$elsewhere/TouchStrip.app")" != "$before" && "$output" == *"left closed"* ]] && ! grep -q "^open" "$log"'

before="$(inode "$elsewhere/TouchStrip.app")"
try carried "$elsewhere" "99.0.0"
check "a release that holds another version than expected is refused" \
    '[[ $status -ne 0 && "$output" == *"holds version $version, not 99.0.0"* && "$(inode "$elsewhere/TouchStrip.app")" == "$before" ]]'

mkdir -p "$home/Locked" && chmod 555 "$home/Locked"
: > "$log"
try carried "$home/Locked" "$version"
check "a folder that cannot be written to is refused before anything is signed" \
    '[[ $status -ne 0 && "$output" == *"cannot write to"* ]] && ! grep -q "codesign sign" "$log"'
chmod 755 "$home/Locked"

# Signing ad hoc when asked to.
: > "$log"
try piped "$served" SIGN_IDENTITY=-
check "SIGN_IDENTITY=- installs with an ad hoc signature and creates no identity" \
    '[[ $status -eq 0 ]] && grep -q "^codesign sign -$" "$log" && ! grep -q "security import" "$log"'

# Downloads that must be refused.
rm -rf "$installed"
printf 'x' >> "$sandbox/served/TouchStrip.zip"
try piped "$served"
check "a download that does not match its checksum is refused" '[[ $status -ne 0 && "$output" == *"checksum"* ]]'
check "and installs nothing" '[[ ! -e "$installed" ]]'
cp "$archive" "$sandbox/served/TouchStrip.zip"

try piped "file://$sandbox/served/missing.zip"
check "a missing release is reported" '[[ $status -ne 0 && "$output" == *"could not download"* ]]'

# curl refuses the protocol by itself, before it connects to anything.
try piped "http://127.0.0.1:9/TouchStrip.zip"
check "an address that is not HTTPS is refused" '[[ $status -ne 0 && "$output" == *"disabled"* && ! -e "$installed" ]]'

# An archive that holds some other app.
mkdir -p "$sandbox/other" && /usr/bin/ditto -x -k "$archive" "$sandbox/other"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier com.example.other" "$sandbox/other/TouchStrip/TouchStrip.app/Contents/Info.plist"
/usr/bin/codesign --force --sign - "$sandbox/other/TouchStrip/TouchStrip.app" 2>/dev/null
try clean /bin/bash "$sandbox/other/TouchStrip/install.sh"
check "an app with another identifier is refused" '[[ $status -ne 0 && "$output" == *"is not TouchStrip"* && ! -e "$installed" ]]'

# An app that was changed after it was signed.
mkdir -p "$sandbox/damaged" && /usr/bin/ditto -x -k "$archive" "$sandbox/damaged"
echo "changed" >> "$sandbox/damaged/TouchStrip/TouchStrip.app/Contents/Resources/pl.lproj/Localizable.strings"
try clean /bin/bash "$sandbox/damaged/TouchStrip/install.sh"
check "an app changed after signing is refused" '[[ $status -ne 0 && "$output" == *"damaged"* && ! -e "$installed" ]]'

# A copy that came through a browser: quarantined, and macOS refuses to open it.
mkdir -p "$sandbox/browser" && /usr/bin/ditto -x -k "$archive" "$sandbox/browser"
xattr -w -r com.apple.quarantine "0081;00000000;Browser;" "$sandbox/browser/TouchStrip/TouchStrip.app"
touch "$sandbox/open-fails"
try clean /bin/bash "$sandbox/browser/TouchStrip/install.sh"
rm "$sandbox/open-fails"
check "a quarantined copy is installed with advice on opening it" '[[ $status -eq 0 && "$output" == *"Open Anyway"* && "$output" != *"It is running"* ]]'
check "and stays quarantined" 'xattr -p com.apple.quarantine "$installed" >/dev/null 2>&1'

# Nothing left behind, and nothing of the caller's settings got through.
check "the temporary folder is empty again" '[[ -z "$(ls -A "$tmp")" ]]'
check "no folder holds a half-made copy" '! leftovers "$home/Applications" && ! leftovers "$elsewhere"'
check "the settings of whoever runs this test did not reach the installer" \
    '[[ ! -e "$sandbox/leaked" ]] && ! grep -q "Leaked" "$log"'

[[ $failures -eq 0 ]] || { echo "$failures of the installer checks failed" >&2; exit 1; }
echo "All installer checks passed."
