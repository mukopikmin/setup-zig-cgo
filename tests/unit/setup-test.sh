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

export INPUT_INSTALL_ZIG=false INPUT_SET_ENV=false
export INPUT_ZIG_VERSION=unused INSTALLED_ZIG_PATH="$work_dir/missing"
printf 'GOOS=host\nGOFLAGS=-trimpath\n' >"$GITHUB_ENV"
cp "$GITHUB_ENV" "$work_dir/original-env"

output() {
  sed -n "s/^$1=//p" "$GITHUB_OUTPUT"
}

previous_cc=
while read -r target triple; do
  export INPUT_GOOS=${target%/*} INPUT_GOARCH=${target#*/}
  : >"$GITHUB_OUTPUT"
  bash "$setup"
  cc=$(output cc)
  cxx=$(output cxx)
  [[ $(output zig-target) == "$triple" ]]
  [[ $(output zig-version) == 0.16.0 ]]
  [[ $(output goos) == "$INPUT_GOOS" && $(output goarch) == "$INPUT_GOARCH" ]]
  [[ $(output cgo-enabled) == 1 ]]
  [[ $cc == "$RUNNER_TEMP"/setup-zig-cgo.*/cc && -x $cc ]]
  [[ $cxx == "${cc%/*}/cxx" && -x $cxx ]]
  [[ $cc != "$previous_cc" ]]
  previous_cc=$cc
  cmp "$GITHUB_ENV" "$work_dir/original-env"

  args=(-c 'file with space.c' '' '*?[]' "\$HOME" $'line\nbreak' '"quoted"')
  "$cc" "${args[@]}"
  cmp "$ZIG_ARGS" <(printf '%s\0' cc -target "$triple" "${args[@]}")
  "$cxx" "${args[@]}"
  cmp "$ZIG_ARGS" <(printf '%s\0' c++ -target "$triple" "${args[@]}")
done <<'TARGETS'
linux/amd64 x86_64-linux-musl
linux/arm64 aarch64-linux-musl
windows/amd64 x86_64-windows-gnu
darwin/amd64 x86_64-macos
darwin/arm64 aarch64-macos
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

expect_failure 'Supported targets: linux/amd64, linux/arm64, windows/amd64, darwin/amd64, darwin/arm64.' INPUT_GOOS=windows INPUT_GOARCH=arm64
expect_failure 'Unsupported target' "INPUT_GOOS=\$(touch '$work_dir/injected')" INPUT_GOARCH=amd64
test ! -e "$work_dir/injected"
expect_failure 'Unsupported target' INPUT_GOARCH=
expect_failure 'install-zig must be true or false.' INPUT_INSTALL_ZIG=True
expect_failure 'set-env must be true or false.' INPUT_SET_ENV=
expect_failure 'zig-version must be an exact release' INPUT_INSTALL_ZIG=true $'INPUT_ZIG_VERSION=0.16.0\nCC=bad'
expect_failure 'requires a Linux x64 runner' RUNNER_ARCH=ARM64
expect_failure 'no Zig executable was found on PATH' PATH="$work_dir"
expect_failure 'invalid version' $'MOCK_ZIG_VERSION=0.16.0\nCC=bad'
expect_failure 'differs from zig-version' INPUT_INSTALL_ZIG=true INPUT_ZIG_VERSION=0.15.2 "INSTALLED_ZIG_PATH=$tool_dir/zig"

[[ -z $(ls -A -- "$caller_dir") ]]
printf 'Unit tests passed.\n'
