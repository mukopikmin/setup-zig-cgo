#!/usr/bin/env bash
# Maintainer-only check for new Linux x64 releases. Never rewrite a pin.
set -euo pipefail
version=${1:-}
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || {
  echo 'Usage: bash scripts/check-cargo-release.sh MAJOR.MINOR.PATCH' >&2
  exit 1
}
pins=$(dirname -- "$0")/../checksums/cargo-zigbuild.sha256
old=$(awk -v v="$version" '$1 == v {print $2}' "$pins")
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
cd "$tmp"

repo=rust-cross/cargo-zigbuild
asset=cargo-zigbuild-x86_64-unknown-linux-musl.tar.xz
url="https://github.com/$repo/releases/download/v$version/$asset"
fetch() {
  curl -qfsSL --proto '=https' --retry 2 --max-time 60 "$1" -o "$2"
}
fetch "https://api.github.com/repos/$repo/releases/tags/v$version" release.json
digest=$(jq -er --arg tag "v$version" --arg name "$asset" '
  select(.tag_name == $tag and .draft == false and .prerelease == false)
  | [.assets[] | select(.name == $name)] | select(length == 1) | .[0].digest
' release.json)
fetch "$url.sha256" checksum
read -r sha filename <checksum
if [[ ${filename#\*} != "$asset" ]]; then
  echo 'Published checksum does not name the expected Linux x64 archive.' >&2
  exit 1
fi
if [[ ! $sha =~ ^[a-f0-9]{64}$ || $digest != "sha256:$sha" || (-n $old && $old != "$sha") ]]; then
  echo 'Release digest, checksum or existing pin disagrees. Review the release.' >&2
  exit 1
fi
fetch "$url" "$asset"
printf '%s  %s\n' "$sha" "$asset" | sha256sum --check --quiet - >&2
printf '%s %s xz\n' "$version" "$sha"
