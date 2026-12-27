#!/usr/bin/env bash
set -euo pipefail
root=$(cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
cd "$tmp"
mkdir scripts checksums
cp "$root/scripts/check-cargo-release.sh" scripts/
# Serve a fixed release entirely offline, before and after adding a pin.
export PATH="$tmp:$PATH" ASSETS="$tmp"
cat >curl <<'MOCK'
#!/bin/bash
set -eu
while [[ $1 != -o ]]; do shift; done
cp "$ASSETS/$2" "$2"
MOCK
chmod +x curl
asset=cargo-zigbuild-x86_64-unknown-linux-musl.tar.xz
printf 'fixture' >"$asset"
sha=$(sha256sum <"$asset")
sha=${sha%% *}
printf '{"tag_name":"v0.25.1","draft":false,"prerelease":false,"assets":[{"name":"%s","digest":"sha256:%s"}]}\n' \
  "$asset" "$sha" >release.json
printf '%s *%s\n' "$sha" "$asset" >checksum
pins=checksums/cargo-zigbuild.sha256
: >"$pins"
check() { bash scripts/check-cargo-release.sh 0.25.1; }
[[ $(check) == "0.25.1 $sha xz" && ! -s $pins ]]
printf '0.25.1 %s xz\n' "$sha" >"$pins"
[[ $(check) == "0.25.1 $sha xz" ]]
reject() {
  if check >result 2>error; then exit 1; fi
  [[ ! -s result ]]
}
printf '%s *other.tar.xz\n' "$sha" >checksum
reject
printf '%s  %s\n' "$sha" "$asset" >checksum
printf 'changed' >>"$asset"
reject
printf 'fixture' >"$asset"
printf '0.25.1 %064d xz\n' 0 >"$pins"
reject
echo 'Release checks passed.'
