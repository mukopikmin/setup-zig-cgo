#!/usr/bin/env bash
set -euo pipefail

fixtures=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/fixtures" && pwd)
: "${GOOS:?}" "${GOARCH:?}" "${CXX_WRAPPER:?}"
out_dir=$1
mkdir -p -- "$out_dir"
out_dir=$(realpath -- "$out_dir")
work_dir=$(mktemp -d)
trap 'rm -rf -- "$work_dir"' EXIT
# Compiler probes can leave intermediate objects in the build directory.
cp -R -- "$fixtures/." "$work_dir"

suffix=
sqlite_tags=()
link_flags=()
case "$GOOS" in
  linux) link_flags=(-ldflags='-linkmode=external -extldflags=-static') ;;
  windows) suffix=.exe ;;
  darwin)
    link_flags=(-ldflags=-linkmode=internal)
    sqlite_tags=(-tags=sqlite_omit_load_extension)
    ;;
esac

case "$GOOS/$GOARCH" in
  linux/amd64)
    binary_pattern='ELF 64-bit*x86-64*statically linked*'
    object_pattern='ELF 64-bit*relocatable*x86-64*'
    ;;
  linux/arm64)
    binary_pattern='ELF 64-bit*ARM aarch64*statically linked*'
    object_pattern='ELF 64-bit*relocatable*ARM aarch64*'
    ;;
  windows/amd64)
    binary_pattern='PE32+*x86-64*'
    object_pattern='x86-64 COFF object file*'
    ;;
  darwin/amd64)
    binary_pattern='Mach-O 64-bit x86_64 executable*'
    object_pattern='Mach-O 64-bit x86_64 object*'
    ;;
  darwin/arm64)
    binary_pattern='Mach-O 64-bit arm64 executable*'
    object_pattern='Mach-O 64-bit arm64 object*'
    ;;
  *)
    printf 'Unsupported integration target %s/%s\n' "$GOOS" "$GOARCH" >&2
    exit 1
    ;;
esac

basic="$out_dir/basic$suffix"
sqlite="$out_dir/sqlite$suffix"
go -C "$work_dir/basic" build -buildvcs=false "${link_flags[@]}" -o "$basic" .
go -C "$work_dir/sqlite" build -buildvcs=false "${link_flags[@]}" "${sqlite_tags[@]}" -o "$sqlite" .

for binary in "$basic" "$sqlite"; do
  format=$(LC_ALL=C file -b -- "$binary")
  printf '%s: %s\n' "$binary" "$format"
  # Match the target-specific glob against file's description.
  # shellcheck disable=SC2053
  [[ $format == $binary_pattern ]]
  metadata=$(go version -m "$binary")
  printf '%s\n' "$metadata"
  for setting in "GOOS=$GOOS" "GOARCH=$GOARCH" 'CGO_ENABLED=1'; do
    grep -Fxq $'\tbuild\t'"$setting" <<<"$metadata"
  done
done

"$CXX_WRAPPER" -std=c++17 -x c++ -c - -o "$work_dir/cxx.o" <<'CPP'
template <typename T> constexpr T answer() { return 42; }
static_assert(answer<int>() == 42);
int cxx_answer() { return answer<int>(); }
CPP
object_format=$(LC_ALL=C file -b -- "$work_dir/cxx.o")
printf 'C++ object: %s\n' "$object_format"
# shellcheck disable=SC2053
[[ $object_format == $object_pattern ]]

if [[ "$(go env GOHOSTOS)/$(go env GOHOSTARCH)" == "$GOOS/$GOARCH" ]]; then
  basic_result=$("$basic")
  sqlite_result=$("$sqlite" "$work_dir/smoke.db")
  [[ $basic_result == 42 && $sqlite_result == 'SQLite works' ]]
  test -s "$work_dir/smoke.db"
  printf 'Native CGO and SQLite execution passed.\n'
fi
