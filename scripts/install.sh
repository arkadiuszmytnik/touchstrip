#!/usr/bin/env bash
# Installs TouchStrip into ~/Applications and gives it a stable identity on this Mac.
#
# It looks around to find out how it was started:
#   1. Next to TouchStrip.app, in an unpacked release: it installs that app.
#   2. In a checkout of the source: it builds the app and installs it.
#   3. On its own, for example piped from curl: it downloads the latest release, checks it against
#      the checksum published with it, unpacks it and runs the installer that came inside.
# The app carries this script too and runs it, the third way, to update itself.
#
# What it changes on this Mac, and nothing else:
#   - ~/Applications/TouchStrip.app is replaced.
#   - Once, a self-signed certificate "TouchStrip Local Signing" with its key is added to your login
#     keychain. The app is signed with it, so that macOS keeps its two privacy permissions across
#     updates. scripts/signing.sh says more.
#   - A running TouchStrip is told to quit, and the new one is opened.
# It does not use sudo and does not ask for a password. macOS itself may ask whether codesign may
# use the new key.
#
# TOUCHSTRIP_REPO            the GitHub repository to download from, as owner/name
# TOUCHSTRIP_URL             the address of the release archive, in place of that repository's
#                            latest release
# TOUCHSTRIP_EXPECT_VERSION  the version the app must have, or nothing is installed
# TOUCHSTRIP_INSTALL_DIR     the folder the app goes into, in place of ~/Applications
# SIGN_IDENTITY              the name of the signing identity, in place of the one above. "-" signs
#                            ad hoc: macOS then asks for the permissions again after every update.
# TOUCHSTRIP_OPEN_ONLY_IF_RUNNING
#                            set by the app when it updates itself: the new app is opened only if
#                            TouchStrip was running when it was replaced, so that one the user has
#                            quit in the meantime stays closed
set -euo pipefail

repo="${TOUCHSTRIP_REPO:-arkadiuszmytnik/touchstrip}"
bundle_id="io.github.arkadiuszmytnik.TouchStrip"
install_dir="${TOUCHSTRIP_INSTALL_DIR:-$HOME/Applications}"
installed="$install_dir/TouchStrip.app"

# Empty when the script is read from a pipe: then there is nothing around it to look at.
here=""
if [[ -n "${BASH_SOURCE[0]:-}" && -f "${BASH_SOURCE[0]}" ]]; then
    here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fi

# Named in full, because a bare mktemp on macOS does not look at TMPDIR.
temporary="${TMPDIR:-/tmp}"
work="$(mktemp -d "${temporary%/}/TouchStrip-install.XXXXXX")"
# A folder next to the installed app, made by install_app: the new app waits there, and for the
# moment of the exchange so does the old one.
swap=""
# Set when a running TouchStrip was asked to quit, and cleared when the new app is in its place.
asked_to_quit=""
# Runs whenever the installer ends, also after a failure or an interruption, and undoes what
# that left half done.
cleanup() {
    rm -rf "$work"
    if [[ -n "$swap" ]]; then
        # Between moving the old app aside and moving the new one in: put the old one back.
        if [[ -e "$swap/previous.app" && ! -e "$installed" ]]; then
            mv "$swap/previous.app" "$installed" 2>/dev/null || true
        fi
        if [[ -e "$swap/previous.app" && ! -e "$installed" ]]; then
            # It could not be put back. Better kept in an odd place than removed.
            echo "TouchStrip installer: the app that was installed before is now $swap/previous.app" >&2
        else
            rm -rf "$swap"
        fi
    fi
    # The app that ran was asked to quit and nothing took its place: start it again, once it has
    # gone. One that is still there after two seconds is left as it is.
    if [[ -n "$asked_to_quit" && -e "$installed" ]]; then
        local tries=0
        while is_running && (( tries++ < 20 )); do sleep 0.1; done
        is_running || open "$installed" 2>/dev/null || true
    fi
}
trap cleanup EXIT
# Ending through exit, so that the clean-up above also runs when the installer is interrupted.
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

fail() {
    echo "TouchStrip installer: $*" >&2
    exit 1
}

# Whether TouchStrip runs, for this user. With -a, because pgrep and pkill of macOS otherwise leave
# out the ancestors of whoever asks, and an app that updates itself is the one that started this.
is_running() {
    pgrep -a -u "$(id -u)" -x TouchStrip >/dev/null 2>&1
}

# Case 3. The checksum comes from the same place as the archive, so it catches a broken or cut-off
# download and nothing more.
download_and_run() {
    local url="${TOUCHSTRIP_URL:-https://github.com/$repo/releases/latest/download/TouchStrip.zip}"
    local protocols="=https"
    # A file address is for trying the installer against an archive on this Mac.
    [[ "$url" == file://* ]] && protocols="=file"

    echo "Downloading $url"
    # A connection that goes quiet for a minute is given up, so that nothing waits on it for ever.
    local fetch=(curl --fail --location --silent --show-error --proto "$protocols" --proto-redir "=https"
                 --connect-timeout 30 --speed-limit 1 --speed-time 60)
    "${fetch[@]}" --output "$work/TouchStrip.zip" "$url" \
        || fail "could not download the release. Is there one yet? See https://github.com/$repo/releases"
    "${fetch[@]}" --output "$work/TouchStrip.zip.sha256" "$url.sha256" \
        || fail "could not download the checksum of the release. Nothing was installed."
    local expected actual
    expected="$(awk '{ print $1; exit }' "$work/TouchStrip.zip.sha256")"
    actual="$(shasum -a 256 "$work/TouchStrip.zip" | awk '{ print $1 }')"
    [[ -n "$expected" && "$expected" == "$actual" ]] \
        || fail "the download does not match its checksum. Nothing was installed."
    ditto -x -k "$work/TouchStrip.zip" "$work/release"
    [[ -f "$work/release/TouchStrip/install.sh" && -d "$work/release/TouchStrip/TouchStrip.app" ]] \
        || fail "the archive does not look like a TouchStrip release. Nothing was installed."
    # Not exec: this shell still has the download to clean up.
    bash "$work/release/TouchStrip/install.sh"
}

# Cases 1 and 2: signs a copy of the app at $1 and puts it in place. Everything that can fail for
# a reason of its own (a wrong app, no key, no space, no permission, an app that will not quit)
# comes before the first change to the installed app. The exchange itself is two renames, and
# cleanup undoes the first when the second fails or the installer is interrupted in between.
install_app() {
    local source="$1"
    local found
    found="$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$source/Contents/Info.plist" 2>/dev/null || true)"
    [[ "$found" == "$bundle_id" ]] || fail "$source is not TouchStrip. Nothing was installed."
    codesign --verify --strict "$source" 2>/dev/null \
        || fail "$source is damaged: its contents do not match its signature. Nothing was installed."
    if [[ -n "${TOUCHSTRIP_EXPECT_VERSION:-}" ]]; then
        found="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$source/Contents/Info.plist" 2>/dev/null || true)"
        [[ "$found" == "$TOUCHSTRIP_EXPECT_VERSION" ]] \
            || fail "the release holds version ${found:-unknown}, not $TOUCHSTRIP_EXPECT_VERSION. Nothing was installed."
    fi
    mkdir -p "$install_dir" 2>/dev/null || true
    [[ -d "$install_dir" && -w "$install_dir" ]] \
        || fail "cannot write to $install_dir. Nothing was installed."

    # shellcheck source=scripts/signing.sh
    source "$here/signing.sh"
    local identity="${SIGN_IDENTITY:-$default_identity}"
    if [[ "$identity" == "-" ]]; then
        echo "Signing ad hoc, as asked: macOS will ask for the permissions again after every update."
    elif ! has_identity "$identity"; then
        echo "Creating the signing identity \"$identity\" in your login keychain."
        # Not followed by ||: bash would then ignore errors inside the function. A failure says why
        # and ends the installer here, before anything is replaced.
        create_identity "$identity"
    fi

    # The copy is signed, not the original, which stays as it came.
    local staged="$work/TouchStrip.app"
    ditto "$source" "$staged"
    [[ "$identity" == "-" ]] \
        || echo "Signing with \"$identity\". macOS may ask whether codesign may use the key."
    # The hardened runtime keeps other programs from loading code of their own into the app, and
    # with it from using the permissions that were given to TouchStrip.
    codesign --force --options runtime --sign "$identity" "$staged" \
        || fail "could not sign the app. Nothing was installed."

    swap="$(mktemp -d "$install_dir/.TouchStrip-install.XXXXXX")" \
        || fail "cannot write to $install_dir. Nothing was installed."
    ditto "$staged" "$swap/TouchStrip.app" \
        || fail "could not copy the app into $install_dir. Nothing was installed."

    local was_running=""
    if is_running; then
        was_running=yes
        echo "Quitting the running TouchStrip."
        asked_to_quit=yes
        pkill -a -u "$(id -u)" -x TouchStrip || true
        local tries=0
        while is_running && (( tries++ < 50 )); do sleep 0.1; done
        # Replacing an app that still runs would leave the old one running in the place of the new.
        ! is_running \
            || fail "TouchStrip is still running and did not quit. Quit it and run this again. Nothing was installed."
    fi

    # A failure from here on leaves it to cleanup to put the old app back and to start it again.
    if [[ -e "$installed" ]]; then
        mv "$installed" "$swap/previous.app" \
            || fail "could not move the installed app aside. Nothing was installed."
    fi
    mv "$swap/TouchStrip.app" "$installed" \
        || fail "could not put the new app in place. Nothing was installed."
    asked_to_quit=""
    rm -rf "$swap"
    swap=""
    echo
    echo "TouchStrip is in $installed."

    if [[ -n "${TOUCHSTRIP_OPEN_ONLY_IF_RUNNING:-}" && -z "$was_running" ]]; then
        echo "It was not running, so it was left closed."
        return 0
    fi

    # A copy that came through a browser carries the quarantine mark of macOS, and the installer
    # leaves it there: whether to open an app that is not notarized is for the user to decide.
    local quarantined=""
    xattr -p com.apple.quarantine "$installed" >/dev/null 2>&1 && quarantined=yes
    # The first attempt is what makes macOS offer Open Anyway, so it is made either way.
    if open "$installed" 2>/dev/null && [[ -z "$quarantined" ]]; then
        echo "It is running: look for the hand on a strip in the menu bar."
    elif [[ -n "$quarantined" ]]; then
        cat <<QUARANTINE
This copy came through a browser, so macOS marked it as quarantined. TouchStrip is not notarized,
which would need a paid developer account, so macOS will not open it until you allow it under
System Settings > Privacy & Security > Open Anyway.
QUARANTINE
    else
        echo "macOS did not open it. Open it from the Applications folder of your account."
    fi

    cat <<DONE

It needs two permissions, once, under System Settings > Privacy & Security:
Accessibility and Input Monitoring. While one is missing, the TouchStrip menu starts with an item
that opens the right pane. After granting Input Monitoring choose "Granted it? Restart TouchStrip"
in that menu.
DONE
}

if [[ -n "$here" && -d "$here/TouchStrip.app" ]]; then
    install_app "$here/TouchStrip.app"
elif [[ -n "$here" && -f "$here/../Package.swift" && -f "$here/bundle.sh" ]]; then
    # Signed ad hoc here, because install_app signs the copy it installs.
    SIGN_IDENTITY=- bash "$here/bundle.sh" >/dev/null
    install_app "$here/../build/TouchStrip.app"
else
    download_and_run
fi
