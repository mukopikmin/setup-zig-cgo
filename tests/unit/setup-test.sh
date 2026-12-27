#!/usr/bin/env bash
set -euo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
setup=$root/scripts/setup.sh
work_dir=$(mktemp -d)
trap 'rm -rf -- "$work_dir"' EXIT

export RUNNER_OS=Linux RUNNER_ARCH=X64
export RUNNER_TEMP="$work_dir/runner's temp"
export GITHUB_ENV="$work_dir/env" GITHUB_OUTPUT="$work_dir/outputs"
export ZIG_ARGS="$work_dir/args"
tool_dir="$work_dir/zig toolchain"
caller_dir="$work_dir/caller workspace"
mkdir -p "$tool_dir" "$RUNNER_TEMP" "$caller_dir"
cd -- "$caller_dir"
cat >"$tool_dir/zig-shim" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
# Version managers may dispatch on the name used to invoke a shim.
[[ ${0##*/} == zig ]]
if [[ $1 == version ]]; then
  printf '%s\n' "${MOCK_ZIG_VERSION:-0.16.0}"
else
  printf '%s\0' "$@" > "$ZIG_ARGS"
fi
MOCK
chmod +x "$tool_dir/zig-shim"
ln -s zig-shim "$tool_dir/zig"
export PATH="../zig toolchain:$PATH"

export INPUT_LANGUAGE=go INPUT_TARGET='' INPUT_GOOS='' INPUT_GOARCH=
export INPUT_INSTALL_CARGO_ZIGBUILD=ignored INPUT_CARGO_ZIGBUILD_VERSION=ignored
export INPUT_INSTALL_ZIG=false INPUT_SET_ENV=false
export INPUT_ZIG_VERSION=unused INSTALLED_ZIG_PATH="$work_dir/missing"
printf '%s\n' 'GOOS=host' 'GOFLAGS=-trimpath' 'SDKROOT=/opt/SDK with spaces' \
  'MACOSX_DEPLOYMENT_TARGET=11.0' 'RUSTFLAGS=-Cdebuginfo=1' 'CARGO_BUILD_TARGET=host' >"$GITHUB_ENV"
cp "$GITHUB_ENV" "$work_dir/original-env"

output() {
  sed -n "s/^$1=//p" "$GITHUB_OUTPUT"
}

export RUSTUP_LOG="$work_dir/rustup"
cat >"$tool_dir/rustup" <<'MOCK'
#!/usr/bin/env bash
printf '%s\n' "$*" >"$RUSTUP_LOG"
MOCK
cat >"$tool_dir/cargo-zigbuild" <<'MOCK'
#!/usr/bin/env bash
[[ $1 == --version ]] || exit 1
printf 'cargo-zigbuild %s\n' "${MOCK_CARGO_VERSION:-0.25.1}"
MOCK
ln -s /bin/true "$tool_dir/cargo"
ln -s /usr/bin/dirname "$work_dir/dirname"
chmod +x "$tool_dir/rustup" "$tool_dir/cargo-zigbuild"

previous_cc=
while read -r name platform triple rust; do
  INPUT_TARGET=$name
  : >"$GITHUB_OUTPUT"
  bash "$setup"
  cc=$(output cc)
  cxx=$(output cxx)
  [[ $(output zig-target) == "$triple" ]]
  [[ $(output zig-version) == 0.16.0 ]]
  [[ $(output target) == "$name" && $(output goos)/$(output goarch) == "$platform" ]]
  [[ -z $(output rust-target) && -z $(output cargo-zigbuild-version) ]]
  [[ $(output cgo-enabled) == 1 ]]
  [[ $cc == "$RUNNER_TEMP"/setup-zig-cross.*/cc && -x $cc ]]
  [[ $cxx == "${cc%/*}/cxx" && -x $cxx ]]
  [[ $cc != "$previous_cc" ]]
  previous_cc=$cc
  cmp "$GITHUB_ENV" "$work_dir/original-env"

  args=(-c 'file with space.c' '' '*?[]' "\$HOME" $'line\nbreak' '"quoted"')
  "$cc" "${args[@]}"
  cmp "$ZIG_ARGS" <(printf '%s\0' cc -target "$triple" "${args[@]}")
  "$cxx" "${args[@]}"
  cmp "$ZIG_ARGS" <(printf '%s\0' c++ -target "$triple" "${args[@]}")
  : >"$GITHUB_OUTPUT"
  INPUT_LANGUAGE='' INPUT_TARGET='' INPUT_GOOS=${platform%/*} INPUT_GOARCH=${platform#*/} bash "$setup"
  [[ $(output target) == "$name" && $(output zig-target) == "$triple" ]]
  if [[ $rust != - ]]; then
    : >"$GITHUB_OUTPUT"
    INPUT_LANGUAGE=rust INPUT_INSTALL_CARGO_ZIGBUILD=false bash "$setup"
    [[ $(output rust-target) == "$rust" && $(output cargo-zigbuild-version) == 0.25.1 ]]
    [[ -z $(output goos) && -z $(output goarch) && -z $(output cgo-enabled) ]]
    [[ $(cat "$work_dir/rustup") == "target add $rust" ]]
  fi
  cmp "$GITHUB_ENV" "$work_dir/original-env"
done <<'TARGETS'
linux-x64 linux/amd64 x86_64-linux-musl x86_64-unknown-linux-musl
linux-arm64 linux/arm64 aarch64-linux-musl aarch64-unknown-linux-musl
windows-x64 windows/amd64 x86_64-windows-gnu -
darwin-x64 darwin/amd64 x86_64-macos x86_64-apple-darwin
darwin-arm64 darwin/arm64 aarch64-macos aarch64-apple-darwin
TARGETS

: >"$GITHUB_OUTPUT"
INPUT_SET_ENV=true bash "$setup"
[[ $(output cc) != "$previous_cc" ]]
{
  printf 'GOOS=darwin\nGOARCH=arm64\nCGO_ENABLED=1\n'
  printf 'CC="%s"\nCXX="%s"\n' "$(output cc)" "$(output cxx)"
} >"$work_dir/expected-env"
cmp "$GITHUB_ENV" <(cat "$work_dir/original-env" "$work_dir/expected-env")

# Earlier wrappers still use the originally selected executable and target.
mkdir "$work_dir/other-tools"
printf '#!/bin/bash\nexit 1\n' >"$work_dir/other-tools/zig"
chmod +x "$work_dir/other-tools/zig"
(
  cd -- "$work_dir"
  PATH="$work_dir/other-tools:$PATH" "$previous_cc" -v
)
cmp "$ZIG_ARGS" <(printf '%s\0' cc -target aarch64-macos -v)

expect_failure() {
  local message=$1
  shift
  : >"$GITHUB_OUTPUT"
  cp "$GITHUB_ENV" "$work_dir/env-before-failure"
  if env "$@" /bin/bash "$setup" >"$work_dir/error" 2>&1; then
    printf 'Expected an error containing %s\n' "$message" >&2
    return 1
  fi
  grep -F -- "$message" "$work_dir/error"
  test ! -s "$GITHUB_OUTPUT"
  cmp "$GITHUB_ENV" "$work_dir/env-before-failure"
}

# Compare the entire environment file to detect leaks across modes.
cp "$GITHUB_ENV" "$work_dir/before-c"
: >"$GITHUB_OUTPUT"
INPUT_LANGUAGE=c INPUT_SET_ENV=true bash "$setup"
[[ -z $(output goos) && -z $(output rust-target) && -z $(output cgo-enabled) ]]
printf 'CC=%s\nCXX=%s\n' "$(output cc)" "$(output cxx)" >>"$work_dir/before-c"
cmp "$GITHUB_ENV" "$work_dir/before-c"
: >"$GITHUB_OUTPUT"
INPUT_LANGUAGE=rust INPUT_INSTALL_CARGO_ZIGBUILD=false INPUT_SET_ENV=true bash "$setup"
printf 'CARGO_ZIGBUILD_ZIG_PATH=%s\nCARGO_ZIGBUILD_PYTHON_PATH=/dev/null\n' "$caller_dir/../zig toolchain/zig" >>"$work_dir/before-c"
cmp "$GITHUB_ENV" "$work_dir/before-c"

expect_failure 'Supported targets: linux-x64, linux-arm64, windows-x64, darwin-x64, darwin-arm64.' INPUT_TARGET=windows-arm64
expect_failure 'language must be' INPUT_LANGUAGE=python
expect_failure 'language must be' INPUT_LANGUAGE=
expect_failure 'legacy' INPUT_GOOS=linux INPUT_GOARCH=amd64
expect_failure 'legacy' INPUT_LANGUAGE='' INPUT_TARGET='' INPUT_GOOS=linux
expect_failure 'MinGW-w64' INPUT_LANGUAGE=rust INPUT_TARGET=windows-x64
expect_failure 'install-cargo-zigbuild must' INPUT_LANGUAGE=rust
expect_failure 'cargo-zigbuild-version must' INPUT_LANGUAGE=rust INPUT_INSTALL_CARGO_ZIGBUILD=true 'INPUT_CARGO_ZIGBUILD_VERSION=0.25.1,other'
expect_failure 'Installed cargo-zigbuild differs' INPUT_LANGUAGE=rust INPUT_INSTALL_CARGO_ZIGBUILD=true INPUT_CARGO_ZIGBUILD_VERSION=0.24.0
expect_failure 'Invalid cargo-zigbuild version' INPUT_LANGUAGE=rust INPUT_INSTALL_CARGO_ZIGBUILD=false $'MOCK_CARGO_VERSION=0.25.1\nCC=bad'

expect_failure 'Unsupported target' "INPUT_TARGET=\$(touch '$work_dir/injected')"
test ! -e "$work_dir/injected"
expect_failure 'Unsupported target' INPUT_TARGET=
expect_failure 'install-zig must be true or false.' INPUT_INSTALL_ZIG=True
expect_failure 'set-env must be true or false.' INPUT_SET_ENV=
expect_failure 'zig-version must be an exact release' INPUT_INSTALL_ZIG=true $'INPUT_ZIG_VERSION=0.16.0\nCC=bad'
expect_failure 'requires a Linux x64 runner' RUNNER_ARCH=ARM64
expect_failure 'no Zig executable was found on PATH' PATH="$work_dir"
expect_failure 'invalid version' $'MOCK_ZIG_VERSION=0.16.0\nCC=bad'
expect_failure 'differs from zig-version' INPUT_INSTALL_ZIG=true INPUT_ZIG_VERSION=0.15.2 "INSTALLED_ZIG_PATH=$tool_dir/zig"

[[ -z $(ls -A -- "$caller_dir") ]]
printf 'Unit tests passed.\n'
