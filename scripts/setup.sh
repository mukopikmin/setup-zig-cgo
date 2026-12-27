#!/usr/bin/env bash
set -euo pipefail

fail() {
  printf 'setup-zig-cross-compilation: %s\n' "$*" >&2
  exit 1
}

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/targets.sh
source "$script_dir/targets.sh"
# shellcheck source=scripts/rust.sh
source "$script_dir/rust.sh"
# shellcheck source=scripts/install.sh
source "$script_dir/install.sh"
resolve_target
install_cargo=false
install_zig=${INPUT_INSTALL_ZIG:-}
set_env=${INPUT_SET_ENV:-}

[[ ${RUNNER_OS:-} == Linux && ${RUNNER_ARCH:-} == X64 ]] ||
  fail 'This action requires a Linux x64 runner. Use a GitHub-hosted Ubuntu x64 runner.'

[[ $install_zig == true || $install_zig == false ]] || fail 'install-zig must be true or false.'
[[ $set_env == true || $set_env == false ]] || fail 'set-env must be true or false.'

release_pattern='^[0-9]+\.[0-9]+\.[0-9]+$'
if [[ $install_zig == true && ! ${INPUT_ZIG_VERSION:-} =~ $release_pattern ]]; then
  fail 'zig-version must be an exact release, such as 0.15.2.'
fi

if [[ $language == rust ]]; then
  validate_rust
fi

: "${RUNNER_TEMP:?}" "${GITHUB_OUTPUT:?}"
[[ $RUNNER_TEMP == /* && $RUNNER_TEMP != *$'\n'* && $RUNNER_TEMP != *$'\r'* ]] ||
  fail 'RUNNER_TEMP must be an absolute path on one line.'

if [[ $install_zig == false ]]; then
  zig_path=$(type -P zig) || fail 'install-zig is false, but no Zig executable was found on PATH.'
fi

wrapper_dir=$(mktemp -d -- "$RUNNER_TEMP/setup-zig-cross.XXXXXXXX")
if [[ $install_zig == true || $install_cargo == true ]]; then
  : "${GITHUB_PATH:?}"
  download_cache="$RUNNER_TEMP/setup-zig-cross-downloads"
  [[ ! -L $download_cache ]] || fail 'Download cache must not be a symbolic link.'
  if [[ ! -d $download_cache ]]; then
    mkdir -m 700 -- "$download_cache"
  fi
  [[ $(stat -c '%u:%a' -- "$download_cache") == "$EUID:700" ]] ||
    fail 'Download cache must be owned by the runner user with mode 0700.'
  downloads="$wrapper_dir/downloads"
  mkdir -- "$downloads"
fi
if [[ $install_zig == true ]]; then
  install_zig_release "$INPUT_ZIG_VERSION"
fi
[[ -f $zig_path && -x $zig_path ]] || fail 'The selected Zig executable is missing or is not executable.'
# Make relative PATH entries independent of the wrapper caller's directory.
# Keep the invocation name for version-manager shims that use it to select Zig.
if [[ $zig_path != /* ]]; then
  zig_path=$PWD/$zig_path
fi
[[ $zig_path != *$'\n'* && $zig_path != *$'\r'* ]] || fail 'Zig path must fit on one line.'
zig_version=$("$zig_path" version) || fail 'Could not run zig version.'
[[ $zig_version =~ ^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9A-Za-z.+-]+)?$ ]] ||
  fail 'The Zig executable returned an invalid version.'
if [[ $install_zig == true && $zig_version != "$INPUT_ZIG_VERSION" ]]; then
  fail 'The installed Zig version differs from zig-version.'
fi

# Go splits CC and CXX into arguments. Enclose a path containing spaces or tabs
# in a kind of quote absent from the path.
go_compiler_path() {
  case "$1" in
    *' '* | *$'\t'*)
      if [[ $1 != *"'"* ]]; then
        printf "'%s'" "$1"
      elif [[ $1 != *'"'* ]]; then
        printf '"%s"' "$1"
      else
        fail 'Go cannot parse a compiler path containing whitespace and both kinds of quotes.'
      fi
      ;;
    *) printf '%s' "$1" ;;
  esac
}

cc=$wrapper_dir/cc
cxx=$wrapper_dir/cxx
if [[ $set_env == true ]]; then
  : "${GITHUB_ENV:?}"
fi

# Keep using this Zig executable if a later step changes PATH.
# shellcheck disable=SC2016
printf '#!/bin/bash\nexec %q cc -target %s "$@"\n' "$zig_path" "$zig_target" >"$cc"
# shellcheck disable=SC2016
printf '#!/bin/bash\nexec %q c++ -target %s "$@"\n' "$zig_path" "$zig_target" >"$cxx"
chmod +x -- "$cc" "$cxx"

case "$language" in
  go)
    if [[ $set_env == true ]]; then
      env_cc=$(go_compiler_path "$cc")
      env_cxx=$(go_compiler_path "$cxx")
      printf '%s\n' "GOOS=$goos" "GOARCH=$goarch" 'CGO_ENABLED=1' "CC=$env_cc" "CXX=$env_cxx" >>"$GITHUB_ENV"
    fi
    printf '%s\n' "goos=$goos" "goarch=$goarch" 'cgo-enabled=1' >>"$GITHUB_OUTPUT"
    ;;
  c)
    if [[ $set_env == true ]]; then
      printf '%s\n' "CC=$cc" "CXX=$cxx" >>"$GITHUB_ENV"
    fi
    ;;
  rust) setup_rust ;;
esac

# Publish tools only after validating both installed versions.
if [[ $install_zig == true ]]; then
  printf '%s\n' "${zig_path%/*}" >>"$GITHUB_PATH"
fi
if [[ $install_cargo == true ]]; then
  printf '%s\n' "${cargo_tool%/*}" >>"$GITHUB_PATH"
fi

printf '%s\n' "target=$target" "zig-target=$zig_target" "zig-version=$zig_version" \
  "cc=$cc" "cxx=$cxx" >>"$GITHUB_OUTPUT"
