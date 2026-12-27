#!/usr/bin/env bash
# Isolated CI experiment. No writes to the runner's tool cache or PATH.
set -euo pipefail
umask 077
cd "$(mktemp -d "${RUNNER_TEMP:?}/verify-zig.XXXXXXXX")"
uname -m
lsb_release -ds
command -v minisign || echo "No preinstalled minisign"
apt-cache policy minisign || true

download() {
  curl -qfsSL --proto '=https' --retry 2 --max-time 90 "$1" -o "$2"
}
check_hash() {
  printf '%s  %s\n' "$1" "$2" | sha256sum --check -
}
# The pin was independently verified with Debian's signed Minisign package.
bundle=minisign-2.0.1-linux.tar.gz
pin=a6e6f0eb5affcd13b730fcd04acc0537c9260ef03eee0b510af2c35255c4273d
download "https://github.com/jedisct1/minisign/releases/download/2.0.1/$bundle" "$bundle"
check_hash "$pin" "$bundle"
cp "$bundle" changed
printf 'X' >>changed
if check_hash "$pin" changed &>/dev/null; then exit 1; fi
echo "Rejected modified Minisign archive"
verifier=minisign-linux/x86_64/minisign
tar --warning=no-unknown-keyword -xzf "$bundle" "$verifier"
"$verifier" -v
key=RWSGOq2NVecA2UPNdBUZykf1CCb147pkmdtYxgb3Ti+JO/wCYvhbAb/U
verify_signature() {
  local comment
  comment=$("$verifier" -VHQ -P "$key" -m "$1" -x "$2") || return 1
  awk -F '\t' -v want="file:$3" '{
    for (i=1; i<=NF; i++) {
      if ($i ~ /^file:/) files++
      if ($i==want) correct++
      if ($i=="hashed") hashed++
    }
  } END {exit !(NR==1 && files==1 && correct==1 && hashed==1)}' <<<"$comment"
}
download https://ziglang.org/download/index.json index.json
for version in 0.15.2 0.16.0; do
  archive="zig-x86_64-linux-$version.tar.xz"
  url="https://ziglang.org/download/$version/$archive"
  metadata=$(jq -ec --arg v "$version" --arg u "$url" '.[$v]["x86_64-linux"] | select(.tarball==$u)' index.json)
  sha=$(jq -er '.shasum' <<<"$metadata")
  [[ $sha =~ ^[a-f0-9]{64}$ ]]
  download "$url" "$archive"
  download "$url.minisig" "$archive.minisig"
  [[ $(stat -c %s "$archive") == "$(jq -r '.size' <<<"$metadata")" ]]
  check_hash "$sha" "$archive"
  verify_signature "$archive" "$archive.minisig" "$archive"
  echo "Verified signed archive name and hash for $archive"
  if verify_signature "$archive" "$archive.minisig" zig-x86_64-linux-0.0.1.tar.xz; then exit 1; fi
  cp "$archive" changed
  printf 'X' >>changed
  if verify_signature changed "$archive.minisig" "$archive" &>/dev/null; then exit 1; fi
  echo "Rejected wrong version and modified archive for $version"
  tar -xJf "$archive"
  zig="$PWD/${archive%.tar.xz}/zig"
  [[ $("$zig" version) == "$version" ]]
  echo 'int main(void) { return 0; }' >program.c
  "$zig" cc -target x86_64-linux-musl program.c -o demo
  ./demo
  echo "Zig $version compiled and ran the Linux x64 fixture"
done
