#!/usr/bin/env bash
set -euo pipefail

root=$(cd -- "$(dirname -- "$0")/../.." && pwd)
# shellcheck source=scripts/install.sh
source "$root/scripts/install.sh"
verifier=$(realpath -- "$1")
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
cd "$tmp"

fail() {
  echo "$*" >&2
  exit 1
}

# Use the same Ed25519 format as the Zig release key. Keep both keys ephemeral.
for id in release other; do
  "$verifier" -GEW -s "$id.key" -p "$id.pub" >/dev/null
done
key=$(tail -n 1 release.pub)
file=zig-x86_64-linux-0.16.0.tar.xz
printf 'test archive\n' >"$file"
sign() {
  "$verifier" -S -s "$1.key" -m "$file" -x "$file.minisig" -t "file:$2"$'\thashed'
}
reject() {
  if (verify_zig "$file" "$verifier" "$key") 2>error; then
    fail "Expected rejection: $1"
  fi
  grep -F "$1" error
}

sign release "$file"
verify_zig "$file" "$verifier" "$key"
printf 'changed\n' >>"$file"
reject 'Invalid Minisign signature'
sign other "$file"
reject 'Invalid Minisign signature'
sign release zig-x86_64-linux-0.15.2.tar.xz
reject 'Unexpected signed file name'
echo 'Minisign tests passed.'
