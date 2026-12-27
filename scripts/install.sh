#!/usr/bin/env bash

# Take cached files out of circulation until this invocation verifies them.
# A failed check leaves the suspect file isolated and a retry downloads it again.
download() {
  local url=$1 dest=$2 limit=$3 cached="$download_cache/${2##*/}"
  if [[ -f $cached && ! -L $cached ]]; then
    mv -T -- "$cached" "$dest"
  else
    curl -qfsSL --proto '=https' --connect-timeout 15 --max-time 300 --retry 2 \
      --max-filesize "$limit" --output "$dest" "$url" || fail "Could not download $url"
  fi
  [[ $(stat -c %s "$dest") -le $limit ]] || fail "Size limit exceeded for ${dest##*/}."
}

check_sha256() {
  local actual
  actual=$(sha256sum <"$1")
  [[ ${actual%% *} == "$2" ]] || fail "SHA-256 mismatch for ${1##*/}."
}

# This key is pinned independently of the Zig release index and archive.
verify_zig() {
  local file=$1 verifier=$2 comment
  local key=RWSGOq2NVecA2UPNdBUZykf1CCb147pkmdtYxgb3Ti+JO/wCYvhbAb/U
  comment=$("$verifier" -VHQ -P "$key" -m "$file" -x "$file.minisig") ||
    fail "Invalid Minisign signature for ${file##*/}."
  # A valid signature alone would also accept another signed Zig release.
  awk -F '\t' -v expected="file:${file##*/}" '
    {
      for (i = 1; i <= NF; i++) {
        if ($i ~ /^file:/) files++
        if ($i == expected) matches++
        if ($i == "hashed") hashed++
      }
    }
    END { exit !(NR == 1 && files == 1 && matches == 1 && hashed == 1) }
  ' <<<"$comment" || fail "Unexpected signed file name or format for ${file##*/}."
}

install_zig_release() {
  local version=$1 index="$downloads/zig-index.json" url metadata sha size name
  local mini_version mini_sha bundle verifier="$wrapper_dir/minisign"
  download https://ziglang.org/download/index.json "$index" $((2 * 1024 * 1024))
  metadata=$(jq -er --arg v "$version" '
    .[$v] | select(.version == null or .version == $v)
    | .["x86_64-linux"] | [.tarball,.shasum,.size] | @tsv
  ' "$index") || fail "Invalid Zig release index for $version."
  read -r url sha size <<<"$metadata"
  name=${url##*/}
  # Older releases put the OS before the architecture.
  [[ $name == "zig-x86_64-linux-$version.tar.xz" || $name == "zig-linux-x86_64-$version.tar.xz" ]] &&
    [[ $url == "https://ziglang.org/download/$version/$name" && $sha =~ ^[a-f0-9]{64}$ ]] &&
    [[ $size =~ ^[1-9][0-9]{0,9}$ && $size -le $((1024 * 1024 * 1024)) ]] ||
    fail "Missing or invalid Zig $version release for Linux x64."

  read -r mini_version mini_sha <"$script_dir/../checksums/minisign.sha256"
  [[ $mini_version =~ $release_pattern && $mini_sha =~ ^[a-f0-9]{64}$ ]] || fail 'Invalid Minisign pin.'
  bundle="minisign-$mini_version-linux.tar.gz"
  download "https://github.com/jedisct1/minisign/releases/download/$mini_version/$bundle" "$downloads/$bundle" $((8 * 1024 * 1024))
  check_sha256 "$downloads/$bundle" "$mini_sha"
  tar --warning=no-unknown-keyword -xOf "$downloads/$bundle" minisign-linux/x86_64/minisign >"$verifier"
  chmod 700 "$verifier"

  download "$url" "$downloads/$name" "$size"
  download "$url.minisig" "$downloads/$name.minisig" $((16 * 1024))
  [[ $(stat -c %s "$downloads/$name") == "$size" ]] || fail "Size mismatch for $name."
  check_sha256 "$downloads/$name" "$sha"
  verify_zig "$downloads/$name" "$verifier"
  mkdir "$wrapper_dir/zig"
  tar -xf "$downloads/$name" -C "$wrapper_dir/zig" --strip-components=1
  mv -t "$download_cache" -- "$index" "$downloads/$bundle" "$downloads/$name" "$downloads/$name.minisig"
  zig_path="$wrapper_dir/zig/zig"
}

install_cargo_release() {
  local version=$1 name member archive
  if [[ $cargo_format == gz ]]; then
    name="cargo-zigbuild-v$version.x86_64-unknown-linux-musl.tar.gz"
    member=cargo-zigbuild
  else
    name=cargo-zigbuild-x86_64-unknown-linux-musl.tar.xz
    member=${name%.tar.xz}/cargo-zigbuild
  fi
  archive="$downloads/$version-$name"
  download "https://github.com/rust-cross/cargo-zigbuild/releases/download/v$version/$name" "$archive" $((64 * 1024 * 1024))
  check_sha256 "$archive" "$cargo_sha"
  mkdir "$wrapper_dir/bin"
  cargo_tool="$wrapper_dir/bin/cargo-zigbuild"
  tar -xOf "$archive" "$member" >"$cargo_tool"
  chmod 700 "$cargo_tool"
  mv -T -- "$archive" "$download_cache/${archive##*/}"
}
