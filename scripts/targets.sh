#!/usr/bin/env bash
# Resolve both the current API and the original Go input pair from one table.
resolve_target() {
  language=${INPUT_LANGUAGE:-}
  local requested=${INPUT_TARGET:-} legacy_goos=${INPUT_GOOS:-} legacy_goarch=${INPUT_GOARCH:-}
  if [[ -n $legacy_goos || -n $legacy_goarch ]]; then
    [[ -z $requested && -z $language && -n $legacy_goos && -n $legacy_goarch ]] ||
      fail 'Use language and target together, or use the legacy goos and goarch pair alone.'
    language=go
  fi
  case "$language" in
    go | rust | c) ;;
    *) fail 'language must be go, rust or c.' ;;
  esac

  local supported='' selection
  while read -r target goos goarch zig_target rust_target; do
    if [[ $language == rust && $target == windows-x64 ]]; then
      [[ $requested != "$target" ]] ||
        fail 'cargo-zigbuild does not support windows-x64. Use MinGW-w64 with cargo build --target x86_64-pc-windows-gnu.'
      continue
    fi
    supported+="${supported:+, }$target"
    if [[ $requested == "$target" || ($legacy_goos == "$goos" && $legacy_goarch == "$goarch") ]]; then
      return 0
    fi
  done <<'TARGETS'
linux-x64     linux   amd64 x86_64-linux-musl  x86_64-unknown-linux-musl
linux-arm64   linux   arm64 aarch64-linux-musl aarch64-unknown-linux-musl
windows-x64   windows amd64 x86_64-windows-gnu x86_64-pc-windows-gnu
darwin-x64    darwin  amd64 x86_64-macos       x86_64-apple-darwin
darwin-arm64  darwin  arm64 aarch64-macos      aarch64-apple-darwin
TARGETS
  printf -v selection '%q' "${requested:-$legacy_goos/$legacy_goarch}"
  fail "Unsupported target $selection for $language. Supported targets: $supported."
}
