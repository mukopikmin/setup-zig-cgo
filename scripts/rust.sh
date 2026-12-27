#!/usr/bin/env bash
validate_rust() {
  install_cargo=${INPUT_INSTALL_CARGO_ZIGBUILD:-}
  [[ $install_cargo == true || $install_cargo == false ]] ||
    fail 'install-cargo-zigbuild must be true or false.'
  if [[ $install_cargo == true && ! ${INPUT_CARGO_ZIGBUILD_VERSION:-} =~ $release_pattern ]]; then
    fail 'cargo-zigbuild-version must be an exact release, such as 0.25.1.'
  fi
  if ! command -v rustup >/dev/null || ! command -v cargo >/dev/null; then
    fail 'Rust mode requires rustup and cargo on PATH.'
  fi
}

setup_rust() {
  local version
  version=$(cargo-zigbuild --version) || fail 'A working cargo-zigbuild is required on PATH.'
  [[ $version == 'cargo-zigbuild '* ]] || fail 'Unexpected cargo-zigbuild version output.'
  version=${version#cargo-zigbuild }
  [[ $version =~ $release_pattern ]] || fail 'Invalid cargo-zigbuild version.'
  if [[ $install_cargo == true && $version != "$INPUT_CARGO_ZIGBUILD_VERSION" ]]; then
    fail 'Installed cargo-zigbuild differs from cargo-zigbuild-version.'
  fi
  rustup target add "$rust_target"
  printf '%s\n' "rust-target=$rust_target" "cargo-zigbuild-version=$version" >>"$GITHUB_OUTPUT"
  if [[ $set_env == true ]]; then
    # cargo-zigbuild probes Python ziglang before the standalone Zig binary.
    printf '%s\n' "CARGO_ZIGBUILD_ZIG_PATH=$zig_path" 'CARGO_ZIGBUILD_PYTHON_PATH=/dev/null' >>"$GITHUB_ENV"
  fi
}
