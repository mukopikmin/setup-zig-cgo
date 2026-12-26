# Setup Zig CGO

## Overview

`mukopikmin/setup-zig-cgo` is a composite GitHub Action for cross-compiling Go
applications that use CGO. It configures Zig as the C and C++ compiler on a
GitHub-hosted Ubuntu x64 runner. Use `actions/setup-go` to install Go and run
your own build commands after this action.

## Features

- Target Linux with musl, Windows with the GNU ABI, and macOS.
- Install an exact Zig release or use a Zig executable already on `PATH`.
- Export the target environment to subsequent job steps or consume it as
  outputs in individual steps.
- Use separate compiler wrappers for each invocation, including multiple
  targets in the same job.

## Quick Start

This workflow builds a Windows x64 executable from the module at the root of
your repository. Adjust `./cmd/app` to point to the main package.
Use Go 1.27.3 to match the toolchain used in the verification matrix.

```yaml
name: Build Windows executable

on:
  push:

permissions:
  contents: read

jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
        with:
          persist-credentials: false
      - uses: actions/setup-go@d8cbb8045d7f43706b9177cceb36c1f91a6644d5 # v7.1.0
        with:
          go-version-file: go.mod
      - uses: mukopikmin/setup-zig-cgo@v1
        with:
          zig-version: '0.15.2'
          goos: windows
          goarch: amd64
      - run: go build -o app.exe ./cmd/app
```

Use `go -C tests/fixtures/basic build -o "$RUNNER_TEMP/app.exe" .` to build the
repository's minimal CGO fixture with the same Windows setup.
[Minimal CGO fixture](tests/fixtures/basic)

## Supported Targets

| `goos` | `goarch` | Zig target |
| --- | --- | --- |
| `linux` | `amd64` | `x86_64-linux-musl` |
| `linux` | `arm64` | `aarch64-linux-musl` |
| `windows` | `amd64` | `x86_64-windows-gnu` |
| `darwin` | `amd64` | `x86_64-macos` |
| `darwin` | `arm64` | `aarch64-macos` |

The CI matrix covers these targets with Go 1.27.3 and Zig 0.15.2 and 0.16.0.
It builds the basic and SQLite fixtures, verifies their
binary format and Go build metadata, and checks the format and architecture of
a C++17 object compiled using the C++ wrapper. The Linux x64 job runs both
binaries, including a SQLite write and read. Use the manual smoke workflow for
native Windows and macOS execution checks. [CI workflow](.github/workflows/ci.yml) ·
[Manual smoke workflow](.github/workflows/smoke-test.yml)

## Inputs

| Name | Required | Default | Description |
| --- | --- | --- | --- |
| `goos` | Yes | | Target operating system from the table above. |
| `goarch` | Yes | | Target architecture from the table above. |
| `zig-version` | No | `0.15.2` | Exact release to install in `major.minor.patch` form. Used when `install-zig` is `true`. |
| `install-zig` | No | `true` | Install Zig. Set to `'false'` to use Zig from `PATH`. |
| `set-env` | No | `true` | Export `GOOS`, `GOARCH`, `CGO_ENABLED=1`, `CC`, and `CXX` to subsequent job steps. Set to `'false'` to consume the outputs directly. |

Use lowercase `'true'` and `'false'` strings for the two switches.

## Outputs

| Name | Description |
| --- | --- |
| `cc` | Absolute path to the executable C compiler wrapper. |
| `cxx` | Absolute path to the executable C++ compiler wrapper. |
| `zig-target` | Resolved Zig target triple. |
| `zig-version` | Version reported by the selected Zig executable. |
| `goos` | Target `GOOS`. |
| `goarch` | Target `GOARCH`. |
| `cgo-enabled` | Target `CGO_ENABLED`, always `1`. |

## Matrix Build

This job builds a main package across all supported targets. Linux entries
explicitly request a static executable. macOS entries use Go's internal linker.

```yaml
jobs:
  build:
    runs-on: ubuntu-latest
    strategy:
      fail-fast: false
      matrix:
        include:
          - { goos: linux, goarch: amd64 }
          - { goos: linux, goarch: arm64 }
          - { goos: windows, goarch: amd64 }
          - { goos: darwin, goarch: amd64 }
          - { goos: darwin, goarch: arm64 }
    steps:
      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
        with:
          persist-credentials: false
      - uses: actions/setup-go@d8cbb8045d7f43706b9177cceb36c1f91a6644d5 # v7.1.0
        with:
          go-version-file: go.mod
      - uses: mukopikmin/setup-zig-cgo@v1
        with:
          goos: ${{ matrix.goos }}
          goarch: ${{ matrix.goarch }}
      - name: Build
        shell: bash
        run: |
          case "$GOOS" in
            linux) go build -ldflags="-linkmode=external -extldflags=-static" -o app ./cmd/app ;;
            windows) go build -o app.exe ./cmd/app ;;
            darwin) go build -ldflags="-linkmode=internal" -o app ./cmd/app ;;
          esac
```

Use the SQLite flags below for macOS if your application uses `go-sqlite3`.

## SQLite Example

The SQLite fixture uses the SQLite amalgamation bundled with
`github.com/mattn/go-sqlite3`. Given a new database path, it creates a table,
inserts a row, and reads the value back. [SQLite fixture](tests/fixtures/sqlite)

For macOS, use Go 1.27.3, select the internal linker, and disable loading external
SQLite extensions. This combination builds with Zig's bundled macOS stubs and
headers.

```yaml
- uses: mukopikmin/setup-zig-cgo@v1
  with:
    goos: darwin
    goarch: arm64
- name: Build the SQLite fixture
  run: >-
    go -C tests/fixtures/sqlite build -tags=sqlite_omit_load_extension
    -ldflags="-linkmode=internal" -o "$RUNNER_TEMP/sqlite" .
```

For Windows x64, the fixture uses the Quick Start build command with its own
package path. For Linux, use the static flags below. Pass the resulting
executable a fresh database filename on the target OS, for example
`./sqlite smoke.db`. The fixture prints `SQLite works`.

## Static Linking

For a standalone Linux binary with compatible dependencies, use Zig's musl
target and pass static-linking flags to `go build`.

```sh
go build -ldflags="-linkmode=external -extldflags=-static" -o app ./cmd/app
```

The linker mode and flags are caller choices. A dynamically linked musl binary
requires a compatible musl loader and any referenced shared libraries on the
target system.

## Using an Existing Zig Installation

Use `install-zig: 'false'` once Zig is available on `PATH`. The wrappers keep
using the executable selected by that invocation, even if another Zig is put
on `PATH` later.

```yaml
- uses: vercel-labs/setup-zig@83c1594f26b86da8a9a8ddd9b5ee5f3af0f96943 # v1.0.2
  with:
    version: '0.16.0'
- uses: mukopikmin/setup-zig-cgo@v1
  with:
    goos: linux
    goarch: arm64
    install-zig: 'false'
```

## Host and Target Builds

Choose `set-env: 'false'` to run host-side tools with the job's existing
environment. Set the output values on the target build step.

```yaml
- uses: mukopikmin/setup-zig-cgo@v1
  id: target
  with:
    goos: windows
    goarch: amd64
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

The `cc` and `cxx` outputs are raw executable paths. In Bash, invoke a wrapper
directly as `"$CC_WRAPPER" -c source.c` after passing the output through an
environment variable. When setting Go's `CC` or `CXX` manually on a runner with
spaces in the wrapper path, add literal quotes around that path for Go's
argument parser (for example, `export CC="'$CC_WRAPPER'"` for a path without an
apostrophe). With `set-env: 'true'`, the action handles this quoting.

## Limitations

- The supported host is a GitHub-hosted Ubuntu x64 runner.
- On macOS, SDK-free builds are limited to dependencies that can compile with
  Zig's bundled headers and stubs and link with Go's internal linker.
  Dependencies that use Apple SDK headers, Apple frameworks such as AppKit,
  or features that require external linking may need a native macOS build
  with Xcode.
- With Go 1.26.12, the macOS arm64 `runtime/cgo` depends on CoreFoundation,
  and the macOS x64 internal linker rejects relocations against dynamic symbols
  in the SQLite fixture. The SDK-free macOS examples use Go 1.27.3.
- CGO libraries with additional native dependencies need target-compatible
  headers and libraries. The compatibility matrix covers the included
  fixtures. The caller selects build tags and linker flags through
  `go build` or their existing `GOFLAGS`.

## Security

The action validates the target against an allowlist and uses the runner's
temporary directory for executable wrappers. It delegates Zig installation
and archive verification to a commit-pinned `vercel-labs/setup-zig`. Workflow
dependencies use full commit SHAs, with updates tracked by Dependabot. The
workflows request read-only repository contents access.

## License

The project uses the MIT License. Releases use Semantic Versioning with tags
such as `v1.0.0` and a moving major-version tag such as `v1`. [License](LICENSE)
