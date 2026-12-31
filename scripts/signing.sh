# Shared by the scripts that deal with the code signing identity. Sourced, not run.
#
# macOS ties the privacy permissions of an app to its code signature. A self-signed identity keeps
# that signature the same from build to build and from update to update, so the permissions are
# granted once. It costs nothing and nobody else trusts it: it only gives the app a stable identity
# on this Mac.

# The name `make cert` and the installer give their identity, and the one `make app` looks for.
default_identity="TouchStrip Local Signing"

# Whether the keychains hold a code signing identity with exactly this name: a certificate together
# with its private key. A certificate alone, or one whose name merely contains this one, does not
# count. Untrusted identities are included, because a self-signed one is never trusted.
has_identity() {
    # grep reads to the end, so that the pipeline cannot fail on a closed pipe.
    security find-identity -p codesigning 2>/dev/null | grep -F "\"$1\"" >/dev/null
}

# Creates a self-signed code signing identity with this name in the login keychain. Says why on
# standard error and returns 1 when it cannot.
create_identity() (
    set -euo pipefail
    name="$1"
    keychain="$HOME/Library/Keychains/login.keychain-db"
    # The system's LibreSSL writes an archive that `security import` can read on every macOS version.
    openssl=/usr/bin/openssl

    # The name goes into an OpenSSL configuration file, where characters such as # and $ have a
    # meaning of their own and would silently change it.
    if [[ ! "$name" =~ ^[A-Za-z0-9][A-Za-z0-9\ ._-]*$ ]]; then
        echo "The certificate name may only contain letters, digits, spaces, dots, hyphens and underscores: \"$name\"" >&2
        exit 1
    fi
    if security find-certificate -c "$name" "$keychain" 2>/dev/null | grep -F "\"alis\"<blob>=\"$name\"" >/dev/null; then
        echo "A certificate named \"$name\" is in the login keychain, but its private key is not, so it cannot sign." >&2
        echo "Delete that certificate in Keychain Access and run this again." >&2
        exit 1
    fi

    # This runs in a subshell, so the trap cleans up without replacing a trap of the caller.
    work="$(mktemp -d)"
    trap 'rm -rf "$work"' EXIT

    cat > "$work/certificate.conf" <<CONF
[req]
distinguished_name = subject
x509_extensions = extensions
prompt = no
[subject]
CN = $name
[extensions]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CONF

    # OpenSSL reports its progress on standard error, which is only worth showing when it fails.
    if ! "$openssl" req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$work/certificate.conf" \
        -keyout "$work/key.pem" -out "$work/certificate.pem" 2>"$work/openssl.log"; then
        cat "$work/openssl.log" >&2
        exit 1
    fi

    # The archive only carries the key into the keychain and is deleted right after, together with
    # its one-time password.
    password="$("$openssl" rand -hex 16)"
    "$openssl" pkcs12 -export -name "$name" -inkey "$work/key.pem" -in "$work/certificate.pem" \
        -out "$work/identity.p12" -passout "pass:$password"
    security import "$work/identity.p12" -k "$keychain" -P "$password" -T /usr/bin/codesign >/dev/null

    if ! has_identity "$name"; then
        echo "The certificate was imported, but no signing identity named \"$name\" shows up." >&2
        exit 1
    fi
)
