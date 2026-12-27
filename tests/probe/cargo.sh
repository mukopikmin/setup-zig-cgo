#!/usr/bin/env bash
# Rehearse review of one new release. No updates to tracked files.
set -euo pipefail
umask 077
cd "$(mktemp -d "${RUNNER_TEMP:?}/verify-cargo.XXXXXXXX")"
archive=cargo-zigbuild-x86_64-unknown-linux-musl.tar.xz
repo=rust-cross/cargo-zigbuild
download() {
  curl -qfsSL --proto '=https' --retry 2 --max-time 60 "$1" -o "$2"
}
candidate() {
  local v=$1 sha digest asset
  [[ $v =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || return 1
  asset="https://github.com/$repo/releases/download/v$v/$archive"
  download "https://api.github.com/repos/$repo/releases/tags/v$v" release.json
  download "$asset.sha256" release.sha256
  download "$asset" "$archive"
  digest=$(jq -er --arg tag "v$v" --arg name "$archive" '
    select(.tag_name==$tag and .draft==false and .prerelease==false)
    | [.assets[] | select(.name==$name)] | select(length==1) | .[0].digest
  ' release.json)
  sha=$(awk 'NR==1 {print $1}' release.sha256)
  [[ $sha =~ ^[0-9a-f]{64}$ && $digest == "sha256:$sha" ]]
  printf '%s  %s\n' "$sha" "$archive" | sha256sum -c -
  printf '%s %s\n' "$v" "$sha" >candidate
}
append_pin() {
  local v=$1 sha=$2 existing
  [[ $v =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && $sha =~ ^[0-9a-f]{64}$ ]] || return 1
  existing=$(awk -v v="$v" '$1==v {print $2}' pins)
  if [[ -n $existing ]]; then
    [[ $sha == "$existing" ]] || return 1
  else
    printf '%s %s\n' "$v" "$sha" >>pins
  fi
}
# Independent reference from taiki-e/install-action at fa9a24974447b01f323a039fb99616ba813a2037.
old=f9cc0d0a3d055ff276f097bf5fe0c879c674f27f1bd815fced4bdb0937264cb8
new=20a4b392889ff06823585df5df214db0ba10d083763efe2aa52f097f3fbb6715
printf '0.25.0 %s\n' "$old" >pins
for version in 0.25.0 0.25.1; do
  candidate "$version"
  read -r tag sha <candidate
  [[ $tag == "$version" ]]
  case "$tag" in
    0.25.0) [[ $sha == "$old" ]] ;;
    0.25.1) [[ $sha == "$new" ]] ;;
  esac
  echo "Verified cargo-zigbuild $version against API, release checksum and independent pin"
  append_pin "$tag" "$sha"
  append_pin "$tag" "$sha"
done
[[ $(wc -l <pins) == 2 ]]
if append_pin 0.25.1 "$old"; then exit 1; fi
if append_pin '../bad' "$new"; then exit 1; fi
echo "Repeated update is idempotent; changed and invalid pins rejected"
cat pins
printf '%s  %s\n' "$(awk '$1=="0.25.1" {print $2}' pins)" "$archive" | sha256sum -c -
tar -xJf "$archive" --strip-components=1 cargo-zigbuild-x86_64-unknown-linux-musl/cargo-zigbuild
[[ $(./cargo-zigbuild --version) == "cargo-zigbuild 0.25.1" ]]
echo "Verified cargo-zigbuild --version"
