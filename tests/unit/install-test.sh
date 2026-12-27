#!/usr/bin/env bash
set -euo pipefail
root=$(cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
cd "$tmp"
cp -R "$root/scripts" "$root/checksums" .
export RUNNER_TEMP="$tmp/runner's temp" RUNNER_OS=Linux RUNNER_ARCH=X64
export GITHUB_PATH="$tmp/path" GITHUB_ENV="$tmp/env" GITHUB_OUTPUT="$tmp/output"
export INPUT_LANGUAGE=rust INPUT_TARGET=linux-arm64 INPUT_SET_ENV=false
export INPUT_INSTALL_ZIG=true INPUT_ZIG_VERSION=0.16.0
export INPUT_INSTALL_CARGO_ZIGBUILD=true INPUT_CARGO_ZIGBUILD_VERSION=0.25.1
export PATH="$tmp/bin:$PATH"
mkdir -p bin "$RUNNER_TEMP" minisign-linux/x86_64 zig cargo-zigbuild-x86_64-unknown-linux-musl
ln -s /bin/true bin/cargo
ln -s /bin/true bin/rustup
ln -s /bin/false bin/cargo-zigbuild
ln -s /bin/false bin/zig
cat >bin/curl <<'MOCK'
#!/bin/bash
set -eu
while [[ $1 != --output ]]; do shift; done
echo "$3" >>requests
cp "${3##*/}" "$2"
MOCK
chmod +x bin/curl

# Replace trust anchors only in the temporary copy. CI also exercises the
# genuine verifier, keys and release archives on the hosted runner.
mini=minisign-2.0.1-linux.tar.gz
cat >minisign-linux/x86_64/minisign <<'MOCK'
#!/bin/bash
[[ $1 == -VHQ && $2 == -P && $4 == -m && $6 == -x ]] || exit 1
[[ -s $7 ]] || exit 1
cat "$7"
MOCK
tar czf "$mini" minisign-linux
hash() { sha256sum "$1" | cut -d' ' -f1; }
printf '2.0.1 %s\n' "$(hash "$mini")" >checksums/minisign.sha256
zig='zig-x86_64-linux-0.16.0.tar.xz'
cat >zig/zig <<'MOCK'
#!/bin/bash
echo "${MOCK_VERSION:-0.16.0}"
MOCK
chmod +x zig/zig
tar cJf "$zig" zig
printf 'timestamp:0\tfile:%s\thashed\n' "$zig" >"$zig.minisig"
printf '{"0.16.0":{"x86_64-linux":{"tarball":"https://ziglang.org/download/0.16.0/%s","shasum":"%s","size":"%s"}}}\n' \
  "$zig" "$(hash "$zig")" "$(stat -c %s "$zig")" >index.json
cargo='cargo-zigbuild-x86_64-unknown-linux-musl.tar.xz'
cat >cargo-zigbuild <<'MOCK'
#!/bin/bash
echo "cargo-zigbuild ${MOCK_CARGO_VERSION:-0.25.1}"
MOCK
cp cargo-zigbuild "${cargo%.tar.xz}/"
tar cJf "$cargo" "${cargo%.tar.xz}"
old='cargo-zigbuild-v0.21.4.x86_64-unknown-linux-musl.tar.gz'
tar czf "$old" cargo-zigbuild
printf '0.25.1 %s xz\n0.21.4 %s gz\n' "$(hash "$cargo")" "$(hash "$old")" >checksums/cargo-zigbuild.sha256

cache="$RUNNER_TEMP/setup-zig-cross-downloads"
(
  umask 022
  bash scripts/setup.sh
)
[[ $(stat -c '%u:%a' "$cache") == "$EUID:700" ]]
[[ $(wc -l <requests) == 5 && ! -s $GITHUB_ENV ]]
mapfile -t dirs <"$GITHUB_PATH"
[[ $("${dirs[0]}/zig" version) == 0.16.0 ]]
[[ $("${dirs[1]}/cargo-zigbuild" --version) == 'cargo-zigbuild 0.25.1' ]]
bash scripts/setup.sh
[[ $(wc -l <requests) == 5 ]]
INPUT_CARGO_ZIGBUILD_VERSION=0.21.4 MOCK_CARGO_VERSION=0.21.4 bash scripts/setup.sh
[[ $(wc -l <requests) == 6 ]]
expect_failure() {
  local message=$1
  shift
  : >"$GITHUB_PATH"
  : >"$GITHUB_OUTPUT"
  if env "$@" bash scripts/setup.sh >error 2>&1; then
    echo "Expected failure: $message" >&2
    exit 1
  fi
  grep -F "$message" error
  [[ ! -s $GITHUB_PATH && ! -s $GITHUB_OUTPUT && ! -s $GITHUB_ENV ]]
}
chmod 755 "$cache"
expect_failure 'owned by the runner user with mode 0700'
[[ $(stat -c %a "$cache") == 755 ]]
chmod 700 "$cache"
# Simulate a foreign owner without requiring elevated privileges.
cat >bin/stat <<'MOCK'
#!/bin/bash
if [[ $2 == '%u:%a' ]]; then
  echo "$((EUID + 1)):700"
else
  exec /usr/bin/stat "$@"
fi
MOCK
chmod +x bin/stat
expect_failure 'owned by the runner user with mode 0700'
unlink bin/stat
mv "$cache" "$cache.saved"
ln -s "$cache.saved" "$cache"
expect_failure 'must not be a symbolic link'
unlink "$cache"
mv "$cache.saved" "$cache"
[[ $(wc -l <requests) == 6 ]]
expect_failure 'differs from zig-version' MOCK_VERSION=0.16.1
expect_failure 'Installed cargo-zigbuild differs' MOCK_CARGO_VERSION=0.25.0
expect_failure 'Missing or invalid' INPUT_ZIG_VERSION=0.99.0
# A clean retry must work after every rejected download.
reject_and_retry() {
  expect_failure "$1"
  bash scripts/setup.sh
}

echo X >>"$cache/0.25.1-$cargo"
reject_and_retry 'SHA-256 mismatch'
cmp "$cargo" "$cache/0.25.1-$cargo"
: >"$cache/$zig.minisig"
reject_and_retry 'Invalid Minisign signature'
printf 'file:other\thashed\n' >"$cache/$zig.minisig"
reject_and_retry 'Unexpected signed file'
printf 'file:%s\tfile:other\thashed\n' "$zig" >"$cache/$zig.minisig"
reject_and_retry 'Unexpected signed file'
printf X | dd of="$cache/$zig" conv=notrunc status=none
reject_and_retry 'SHA-256 mismatch'
truncate -s 16 "$cache/$zig"
reject_and_retry 'Size mismatch'
echo X >>"$cache/$zig"
reject_and_retry 'Size limit exceeded'
truncate -s 16385 "$cache/$zig.minisig"
reject_and_retry 'Size limit exceeded'
echo X >>"$cache/$mini"
reject_and_retry 'SHA-256 mismatch'
jq '."0.16.0".version = "0.15.2"' index.json >"$cache/zig-index.json"
reject_and_retry 'Invalid Zig release index'
jq '."0.16.0"."x86_64-linux".tarball |= sub("ziglang.org"; "example.org")' index.json >"$cache/zig-index.json"
reject_and_retry 'Missing or invalid'
jq '."0.16.0"."x86_64-linux".size = "0"' index.json >"$cache/zig-index.json"
reject_and_retry 'Missing or invalid'
echo "Installer tests passed."
