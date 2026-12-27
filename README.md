# Setup Zig Cross-Compilation

## Overview

Cross-compile Go applications with CGO, Rust crates, and C or C++ programs on
GitHub-hosted Ubuntu x64 runners. Choose a distribution target once per step.
The action translates it into toolchain-specific triples and configures the
compilers for your build.

Like `vercel-labs/setup-zig`, this action can install Zig and add it to PATH.
It also creates target-specific C and C++ wrappers. For Rust, it adds the
rustup target and installs cargo-zigbuild. Your workflow runs the build.

The composite action runs Bash directly, with no nested actions, Node.js
project, Docker container or administrator privileges.

## Features

- Use a specific Zig release or reuse the executable on PATH.
- Combine host tools and cross-builds with per-step outputs.
- Share one Zig installation across multiple targets and languages.

## Quick Start

This workflow builds a Windows x64 executable from `main.c` in your repository.

```yaml
name: Build
on: [push]
permissions:
  contents: read

jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
        with:
          persist-credentials: false
      - uses: mukopikmin/setup-zig-cross-compilation@v0.2.0
        with:
          language: c
          target: windows-x64
      - run: '"$CC" main.c -o app.exe'
```

The examples use the published `v0.2.0` interface. That tag still uses the
previous external installers. To use the Bash installers on this branch,
replace `v0.2.0` with the full commit SHA you reviewed.

## Supported Languages

| Language | Prerequisite | Default environment for later steps |
| --- | --- | --- |
| `go` | Go on PATH | `GOOS`, `GOARCH`, `CGO_ENABLED=1`, `CC`, `CXX` |
| `rust` | rustup, Cargo and an active Rust toolchain | Zig selection for cargo-zigbuild. Supply the target to each Cargo command. |
| `c` | C or C++ sources | `CC`, `CXX` |

## Supported Targets

| Target | Zig triple | Go | Rust | C / C++17 |
| --- | --- | --- | --- | --- |
| `linux-x64` | `x86_64-linux-musl` | `linux/amd64` | `x86_64-unknown-linux-musl` | Yes |
| `linux-arm64` | `aarch64-linux-musl` | `linux/arm64` | `aarch64-unknown-linux-musl` | Yes |
| `windows-x64` | `x86_64-windows-gnu` | `windows/amd64` | Unsupported | Yes |
| `darwin-x64` | `x86_64-macos` | `darwin/amd64` | `x86_64-apple-darwin` | Yes |
| `darwin-arm64` | `aarch64-macos` | `darwin/arm64` | `aarch64-apple-darwin` | Yes |

## Compatibility Matrix

| Fixtures | Toolchain | Zig versions | Checks |
| --- | --- | --- | --- |
| Go CGO and SQLite | Go 1.27.3, go-sqlite3 v1.14.55 | 0.15.2, 0.16.0 | Host `go run`, cross-link, Go build metadata, static musl on Linux |
| Rust and Rust with C | Runner Rust toolchain, cargo-zigbuild 0.25.1 | 0.15.2, 0.16.0 | Host `build.rs`, cc crate, cross-link |
| C and C++17 | Zig cc and c++ | 0.15.2, 0.16.0 | Compile objects and link executables |

CI checks binary formats and architectures on Ubuntu. It runs the Linux x64
executables, including a SQLite write and read. Linux arm64 gets build checks.
Run **Native smoke tests** manually for Windows and macOS execution checks.
[CI](.github/workflows/ci.yml) · [Smoke tests](.github/workflows/smoke-test.yml) · [Fixtures](tests/fixtures)

## Inputs

| Name | Default | Description |
| --- | --- | --- |
| `language` | Required | `go`, `rust` or `c` |
| `target` | Required | A distribution target from the table |
| `zig-version` | `0.15.2` | Exact Zig release to install |
| `install-zig` | `true` | Install Zig or use PATH with `'false'` |
| `set-env` | `true` | Write compiler settings to the job environment |
| `cargo-zigbuild-version` | `0.25.1` | Exact prebuilt release for Rust |
| `install-cargo-zigbuild` | `true` | Install cargo-zigbuild for Rust or use PATH with `'false'` |

Use lowercase `'true'` or `'false'` and exact `major.minor.patch` versions.
Versions apply to automatic installations. Rust options apply only in Rust mode.

## Outputs

| Name | Mode | Value |
| --- | --- | --- |
| `target` | All | Resolved distribution target |
| `zig-target` | All | Zig triple used by the wrappers |
| `zig-version` | All | Actual Zig version |
| `cc`, `cxx` | All | Absolute executable paths for C and C++ |
| `goos`, `goarch` | Go | Go target OS and architecture |
| `cgo-enabled` | Go | `1` |
| `rust-target` | Rust | Triple for `cargo zigbuild --target` |
| `cargo-zigbuild-version` | Rust | Actual cargo-zigbuild version |

Language-specific outputs are empty in other modes.

## Go Example

After checkout, select Go and build your main package.

```yaml
- uses: actions/setup-go@d8cbb8045d7f43706b9177cceb36c1f91a6644d5 # v7.1.0
  with:
    go-version: '1.27.3'
- uses: mukopikmin/setup-zig-cross-compilation@v0.2.0
  with:
    language: go
    target: windows-x64
    zig-version: '0.15.2'
- run: go build -o app.exe ./cmd/app
```

## Rust Example

Select the desired rustup toolchain before setup. The action runs
`rustup target add` for the active toolchain.

```yaml
- uses: mukopikmin/setup-zig-cross-compilation@v0.2.0
  id: cross
  with:
    language: rust
    target: darwin-arm64
    zig-version: '0.16.0'
    cargo-zigbuild-version: '0.25.1'
- name: Build Rust
  env:
    RUST_TARGET: ${{ steps.cross.outputs.rust-target }}
  run: cargo zigbuild --release --target "$RUST_TARGET"
```

Cargo-zigbuild configures the target-specific compiler and linker. This keeps
host build scripts and procedural macros on the host toolchain. The action
leaves `CC`, `CXX`, `RUSTFLAGS` and `CARGO_BUILD_TARGET` to the caller in Rust mode.
With `set-env: 'true'` it clears inherited `CARGO_ZIGBUILD_ZIG_COMMAND`,
`CARGO_ZIGBUILD_ZIG_COMMAND_ARGS` and `CARGO_ZIGBUILD_ZIG_VERSION` values.
It sets `CARGO_ZIGBUILD_ZIG_PATH` and points
`CARGO_ZIGBUILD_PYTHON_PATH` at `/dev/null` so a Python ziglang package cannot
take precedence over the selected Zig executable.

### Windows GNU alternative

Cargo-zigbuild 0.25.1 supports Linux and macOS targets. Rust mode rejects
`windows-x64` before installation. For Windows GNU, use a separate Ubuntu job
with MinGW-w64. This example uses the POSIX thread variant.
[Upstream caveats](https://github.com/rust-cross/cargo-zigbuild/tree/v0.25.1#caveats)

```yaml
- run: |
    rustup target add x86_64-pc-windows-gnu
    sudo apt-get update
    sudo apt-get install -y gcc-mingw-w64-x86-64-posix
- name: Build Windows GNU with MinGW-w64
  env:
    CC_x86_64_pc_windows_gnu: x86_64-w64-mingw32-gcc-posix
    CARGO_TARGET_X86_64_PC_WINDOWS_GNU_LINKER: x86_64-w64-mingw32-gcc-posix
  run: cargo build --release --target x86_64-pc-windows-gnu
```

## C / C++ Example

Both wrappers preserve argument boundaries and point to the Zig selected
during setup. Quote each wrapper path in shell commands.

```yaml
- uses: mukopikmin/setup-zig-cross-compilation@v0.2.0
  with:
    language: c
    target: linux-arm64
- run: |
    "$CC" main.c -o app-c
    "$CXX" -std=c++17 main.cpp -o app-cpp
```

## Matrix Build

Each target gets a separate Ubuntu job. This example assumes a C project
with `main.c` in the repository root.

```yaml
jobs:
  build:
    runs-on: ubuntu-latest
    permissions:
      contents: read
    strategy:
      fail-fast: false
      matrix:
        target: [linux-x64, linux-arm64, windows-x64, darwin-x64, darwin-arm64]
    steps:
      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
        with:
          persist-credentials: false
      - uses: mukopikmin/setup-zig-cross-compilation@v0.2.0
        with:
          language: c
          target: ${{ matrix.target }}
      - run: '"$CC" main.c -o app'
```

## SQLite Example

With Go 1.27.3, build the bundled SQLite amalgamation for macOS using Go's
internal linker and disable loadable SQLite extensions. Run the following steps
after checking out this repository and setting up Go. In your project, replace
`-C tests/fixtures/go/sqlite` with `-C path/to/your/module`.

```yaml
- uses: mukopikmin/setup-zig-cross-compilation@v0.2.0
  with:
    language: go
    target: darwin-arm64
- run: >-
    go -C tests/fixtures/go/sqlite build -tags=sqlite_omit_load_extension
    -ldflags="-linkmode=internal" -o "$RUNNER_TEMP/sqlite" .
```

On the target machine, pass the fixture a new database path. It creates a table,
inserts a row, reads it back and prints `SQLite works`.

## Static Linking

For a static Go executable, choose `linux-x64` or `linux-arm64` and supply
linker flags to the build command. The action preserves `GOFLAGS`.

```sh
go build -ldflags="-linkmode=external -extldflags=-static" -o app ./cmd/app
```

Dynamic musl binaries need a compatible loader and shared libraries at runtime.

## Host and Target Builds

Use `set-env: 'false'` to keep compiler settings local to a build step. Each
call creates independent wrappers in `RUNNER_TEMP`. Installer PATH updates and
rustup target installation still apply. Earlier job environment settings stay
in effect, so use this option from the first invocation when mixing languages.

```yaml
- uses: mukopikmin/setup-zig-cross-compilation@v0.2.0
  id: target
  with:
    language: go
    target: windows-x64
    set-env: 'false'
- run: go run ./cmd/generate
- name: Build for Windows
  env:
    GOOS: ${{ steps.target.outputs.goos }}
    GOARCH: ${{ steps.target.outputs.goarch }}
    CGO_ENABLED: ${{ steps.target.outputs.cgo-enabled }}
    CC: ${{ steps.target.outputs.cc }}
    CXX: ${{ steps.target.outputs.cxx }}
  run: go build -o app.exe ./cmd/app
```

The compiler outputs are raw paths. Go splits compiler commands into arguments.
For a path containing spaces, include literal quotes when assigning outputs
manually, for example `export CC="'$CC_WRAPPER'"` for a path without an apostrophe.
Go mode handles this quoting automatically with `set-env: 'true'`.

## Using Existing Toolchains

With both installers disabled, the action uses the versions on PATH. Check
the outputs if the project requires particular versions.

```yaml
- uses: mukopikmin/setup-zig-cross-compilation@v0.2.0
  with:
    language: rust
    target: linux-x64
    install-zig: 'false'
    install-cargo-zigbuild: 'false'
- run: cargo zigbuild --release --target x86_64-unknown-linux-musl
```

## macOS SDK

The fixtures build with Zig's bundled headers and stubs on Ubuntu. Rust may
warn that it could not locate an SDK using `xcrun`. Apple frameworks such as
CoreFoundation, SDK-specific headers or additional system libraries can require
a matching SDK or a native macOS build.

Provide your SDK separately and set `SDKROOT` on the build step. For Rust,
set `MACOSX_DEPLOYMENT_TARGET` explicitly when you need a minimum macOS version.
The action preserves both variables. Go users select `-ldflags="-linkmode=internal"`
for the SDK-free examples.

## Limitations

- The supported host is GitHub-hosted Ubuntu x64. Target libraries, headers,
  build tags, packaging and runtime testing depend on your application.
- Go 1.26.12 requires CoreFoundation in `runtime/cgo` on macOS arm64 and its
  internal linker rejects dynamic symbol relocations in the macOS x64 SQLite
  fixture. Use Go 1.27.3 to match the tested examples.
- Automatic cargo-zigbuild installation supports the Linux x64 archives in
  [the checksum list](checksums/cargo-zigbuild.sha256). For other versions,
  provide the tool on PATH and set `install-cargo-zigbuild: 'false'`.

## Security

The action validates inputs before downloading anything. It uses the Ubuntu
runner's Bash, curl, jq, GNU tar and standard utilities. Automatic installation
requires HTTPS access to GitHub Releases and, for Zig, ziglang.org.

- The [Zig release index](https://ziglang.org/download/index.json) supplies
  the archive size and SHA-256. The installer also checks the Minisign
  signature with Zig's pinned public key and matches the signed filename to
  the requested version and host architecture.
- [Minisign](checksums/minisign.sha256) and cargo-zigbuild archives must
  match SHA-256 values pinned in this repository before extraction.
- Downloads stay under `RUNNER_TEMP` for the job. The download cache must be
  owned by the runner user with mode `0700`. Each invocation verifies
  cached files in a private directory before extraction. If verification
  fails, the next invocation fetches fresh copies. To reuse
  installed binaries directly, use the [PATH options](#using-existing-toolchains).
  You are responsible for verifying tools you provide on PATH.

CI uses read-only repository access. Its external actions are pinned to
full commit SHAs and tracked by Dependabot.

### Maintaining the checksums

The initial cargo-zigbuild hashes come from the [previous installer's Linux
x64 manifest](https://github.com/taiki-e/install-action/blob/fa9a24974447b01f323a039fb99616ba813a2037/manifests/cargo-zigbuild.json).
For a new `.tar.xz` release, run `bash scripts/check-cargo-release.sh 0.25.1`
with the desired version. The script compares the archive, GitHub asset
digest, published checksum and any existing pin. It prints a candidate row.
Since the release metadata shares the distribution channel, independently
review the release before adding the row in a pull request. Keep existing
pins unchanged. The third column identifies the archive layout (`gz` or `xz`).

For Minisign updates, verify the upstream Linux archive's signature with a
trusted verifier and the project's independently obtained public key before
updating the version and SHA-256 in `checksums/minisign.sha256`.

## License

[MIT](LICENSE). Releases follow Semantic Versioning with exact tags such as
`v1.0.0` and a moving major tag such as `v1` for stable releases.
