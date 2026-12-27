#!/usr/bin/env bash
set -euo pipefail

fixtures=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../fixtures" && pwd)
language=$1
target=$2
mkdir -p -- "$3"
out_dir=$(realpath -- "$3")
work_dir=$(mktemp -d)
trap 'rm -rf -- "$work_dir"' EXIT

suffix=
case "$target" in
  linux-x64)
    binary_pattern='ELF 64-bit*executable*x86-64*'
    object_pattern='ELF 64-bit*relocatable*x86-64*'
    ;;
  linux-arm64)
    binary_pattern='ELF 64-bit*executable*ARM aarch64*'
    object_pattern='ELF 64-bit*relocatable*ARM aarch64*'
    ;;
  windows-x64)
    suffix=.exe
    binary_pattern='PE32+*x86-64*'
    object_pattern='x86-64 COFF object file*'
    ;;
  darwin-x64)
    binary_pattern='Mach-O 64-bit x86_64 executable*'
    object_pattern='Mach-O 64-bit x86_64 object*'
    ;;
  darwin-arm64)
    binary_pattern='Mach-O 64-bit arm64 executable*'
    object_pattern='Mach-O 64-bit arm64 object*'
    ;;
  *) exit 1 ;;
esac

check_format() {
  local format
  format=$(LC_ALL=C file -b -- "$1")
  printf '%s: %s\n' "$1" "$format"
  # Match file's description against the expected glob.
  # shellcheck disable=SC2053
  [[ $format == $2 ]]
}

build_go() {
  local flags=() tags=() metadata setting name binary
  case "$GOOS" in
    linux)
      flags=(-ldflags='-linkmode=external -extldflags=-static')
      binary_pattern+='statically linked*'
      ;;
    darwin)
      flags=(-ldflags=-linkmode=internal)
      tags=(-tags=sqlite_omit_load_extension)
      ;;
  esac
  # Compiler probes can leave intermediate objects in the build directory.
  cp -R -- "$fixtures/go/." "$work_dir"
  go -C "$work_dir/basic" build -buildvcs=false "${flags[@]}" -o "$out_dir/basic$suffix" .
  go -C "$work_dir/sqlite" build -buildvcs=false "${flags[@]}" "${tags[@]}" -o "$out_dir/sqlite$suffix" .
  for name in basic sqlite; do
    binary="$out_dir/$name$suffix"
    check_format "$binary" "$binary_pattern"
    metadata=$(go version -m "$binary")
    printf '%s\n' "$metadata"
    for setting in "GOOS=$GOOS" "GOARCH=$GOARCH" 'CGO_ENABLED=1'; do
      grep -Fxq $'\tbuild\t'"$setting" <<<"$metadata"
    done
  done
}

build_rust() {
  local name
  rustup target list --installed | grep -Fx "$RUST_TARGET"
  [[ $(cargo-zigbuild --version) == 'cargo-zigbuild 0.25.1' ]]
  cp -R -- "$fixtures/rust" "$work_dir/rust"
  cargo zigbuild --release --locked --workspace --manifest-path "$work_dir/rust/Cargo.toml" \
    --target "$RUST_TARGET" --target-dir "$work_dir/cargo"
  for name in basic native-dependency; do
    cp "$work_dir/cargo/$RUST_TARGET/release/$name" "$out_dir/rust-$name"
    check_format "$out_dir/rust-$name" "$binary_pattern"
  done
}

build_c() {
  "$CC" -c "$fixtures/c/main.c" -o "$work_dir/main.o"
  "$CXX" -std=c++17 -c "$fixtures/cpp/main.cpp" -o "$work_dir/main cpp.o"
  check_format "$work_dir/main.o" "$object_pattern"
  check_format "$work_dir/main cpp.o" "$object_pattern"
  "$CC" "$work_dir/main.o" -o "$out_dir/c$suffix"
  "$CXX" "$work_dir/main cpp.o" -o "$out_dir/cpp$suffix"
  check_format "$out_dir/c$suffix" "$binary_pattern"
  check_format "$out_dir/cpp$suffix" "$binary_pattern"
}

case "$language" in
  go) build_go ;;
  rust) build_rust ;;
  c) build_c ;;
  *) exit 1 ;;
esac
