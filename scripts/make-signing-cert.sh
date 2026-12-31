#!/usr/bin/env bash
# Creates a self-signed code signing identity in the login keychain, see scripts/signing.sh for why.
#
# SIGN_IDENTITY names it. Pass the same name to every make target that builds (`make app`,
# `make install`, `make run`), or export it.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$root/scripts/signing.sh"

name="${SIGN_IDENTITY:-$default_identity}"
if has_identity "$name"; then
    echo "A signing identity named \"$name\" is already in the keychain."
    exit 0
fi
create_identity "$name"
echo "Created the signing identity \"$name\"."
echo "A build that uses it may ask whether codesign may use the key. See README.md for the choice."
