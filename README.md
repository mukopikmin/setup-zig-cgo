# Setup Zig Cross-Compilation

GitHub Action for cross-compiling Go (CGO), Rust, C, and C++ with Zig on
GitHub-hosted Ubuntu x64 runners.

Add these steps to an `ubuntu-latest` job to build a Windows x64 executable from
`main.c`.

```yaml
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

The examples use the published `v0.2.0` interface. To use the standalone Bash
installers on the main branch, pin the action to a reviewed commit SHA.

## Inputs

| Input | Default | Description |
| --- | --- | --- |
| `language` | Required | `go`, `rust`, or `c` for C and C++. |
| `target` | Required | A target from the [supported targets](#supported-targets) table. |
| `zig-version` | `0.15.2` | Exact Zig release to install. |
| `install-zig` | `true` | Set to `'false'` to use Zig from `PATH`. |
| `set-env` | `true` | Export compiler settings to later job steps. Set to `'false'` to consume outputs explicitly. Installer `PATH` updates and Rust target installation still apply. |
| `cargo-zigbuild-version` | `0.25.1` | Exact prebuilt cargo-zigbuild release to install in Rust mode. |
| `install-cargo-zigbuild` | `true` | Set to `'false'` in Rust mode to use cargo-zigbuild from `PATH`. |

Use quoted lowercase booleans and exact `major.minor.patch` versions. Version
inputs apply only to automatic installations. For Go and C/C++, `set-env` exports
`CC` and `CXX`. Go also gets `GOOS`, `GOARCH`, and `CGO_ENABLED=1`. Rust uses
`CARGO_ZIGBUILD_ZIG_PATH` and `CARGO_ZIGBUILD_PYTHON_PATH` to select Zig. For a
cargo-zigbuild version outside the [Linux x64 checksum list](checksums/cargo-zigbuild.sha256),
install it separately and use `install-cargo-zigbuild: 'false'`.

## Outputs

Set an `id` on the action step to use its outputs. Language-specific outputs are
empty in other modes.

| Output | Mode | Description |
| --- | --- | --- |
| `target` | All | Resolved target name. |
| `zig-target` | All | Zig target triple used by the compiler wrappers. |
| `zig-version` | All | Actual Zig version. |
| `cc`, `cxx` | All | Absolute paths to the Zig C and C++ compiler wrappers. |
| `goos`, `goarch` | Go | Target OS and architecture. |
| `cgo-enabled` | Go | `1`. |
| `rust-target` | Rust | Target triple for `cargo zigbuild --target`. |
| `cargo-zigbuild-version` | Rust | Actual cargo-zigbuild version. |

## Supported targets

| Target | Zig triple | Go | Rust |
| --- | --- | --- | --- |
| `linux-x64` | `x86_64-linux-musl` | `linux/amd64` | `x86_64-unknown-linux-musl` |
| `linux-arm64` | `aarch64-linux-musl` | `linux/arm64` | `aarch64-unknown-linux-musl` |
| `windows-x64` | `x86_64-windows-gnu` | `windows/amd64` | Unsupported |
| `darwin-x64` | `x86_64-macos` | `darwin/amd64` | `x86_64-apple-darwin` |
| `darwin-arm64` | `aarch64-macos` | `darwin/arm64` | `aarch64-apple-darwin` |

C and C++17 are tested on all five targets. A Rust Windows GNU build can use
MinGW-w64 in a separate Ubuntu job.
[Cargo-zigbuild caveats](https://github.com/rust-cross/cargo-zigbuild/tree/v0.25.1#caveats)

## Examples

Add these steps after checkout.

### Go with CGO

```yaml
- uses: actions/setup-go@d8cbb8045d7f43706b9177cceb36c1f91a6644d5 # v7.1.0
  with:
    go-version: '1.27.3'
- uses: mukopikmin/setup-zig-cross-compilation@v0.2.0
  with:
    language: go
    target: windows-x64
- run: go build -o app.exe ./cmd/app
```

### Rust

Select a Rust toolchain with rustup before this step. The action installs
cargo-zigbuild by default and adds the Rust target to the active toolchain.

```yaml
- uses: mukopikmin/setup-zig-cross-compilation@v0.2.0
  id: cross
  with:
    language: rust
    target: linux-arm64
    zig-version: '0.16.0'
- name: Build Rust
  env:
    RUST_TARGET: ${{ steps.cross.outputs.rust-target }}
  run: cargo zigbuild --release --target "$RUST_TARGET"
```

### C++

Use `"$CC"` for C as shown above and `"$CXX"` for C++.

```yaml
- uses: mukopikmin/setup-zig-cross-compilation@v0.2.0
  with:
    language: c
    target: linux-arm64
- run: '"$CXX" -std=c++17 main.cpp -o app'
```

### Host and target builds in one job

Use `set-env: 'false'` from the first invocation to scope the cross-compilation
settings to the build step.

```yaml
- uses: mukopikmin/setup-zig-cross-compilation@v0.2.0
  id: cross
  with:
    language: go
    target: windows-x64
    set-env: 'false'
- run: go run ./cmd/generate
- name: Build for Windows
  env:
    GOOS: ${{ steps.cross.outputs.goos }}
    GOARCH: ${{ steps.cross.outputs.goarch }}
    CGO_ENABLED: ${{ steps.cross.outputs.cgo-enabled }}
    CC: ${{ steps.cross.outputs.cc }}
    CXX: ${{ steps.cross.outputs.cxx }}
  run: go build -o app.exe ./cmd/app
```

When assigning the raw `cc` and `cxx` outputs to Go manually, paths containing
spaces need literal quotes, for example `export CC="'$CC_WRAPPER'"` for a path
without an apostrophe. The default `set-env` behavior handles quoting in Go mode.

## Compatibility

CI covers Zig 0.15.2 and 0.16.0, Go 1.27.3 with CGO and SQLite, Rust with and
without C dependencies, and C/C++17. CI runs the Linux x64 binaries. The manual
smoke tests run the Windows and macOS binaries.
[CI matrix](.github/workflows/ci.yml) · [Native smoke tests](.github/workflows/smoke-test.yml) · [Build recipes](tests/integration/build.sh)

- For static Go builds on Linux, pass `-ldflags="-linkmode=external -extldflags=-static"` to `go build`.
- For macOS projects that need Apple frameworks or SDK-specific headers, provide
  a matching SDK with `SDKROOT`. For Rust, set `MACOSX_DEPLOYMENT_TARGET` when you need
  to specify the minimum macOS version.
- Go 1.27.3 builds the macOS SQLite fixture using
  `-tags=sqlite_omit_load_extension -ldflags="-linkmode=internal"`.
  [SQLite fixture](tests/fixtures/go/sqlite)

<details>
<summary>Installer security and checksum maintenance</summary>

The action validates inputs before downloading anything. It uses the Ubuntu
runner's Bash, curl, jq, GNU tar and standard utilities. Automatic installation
requires HTTPS access to GitHub Releases and, for Zig, ziglang.org.

- The [Zig release index](https://ziglang.org/download/index.json) supplies
  the archive size and SHA-256. The installer also checks the Minisign
  signature with Zig's pinned public key and matches the signed filename to
  the requested version and host architecture.
- [Minisign](checksums/minisign.sha256) and cargo-zigbuild archives must
  match SHA-256 values pinned in this repository before extraction.
- Downloads stay under `RUNNER_TEMP` for the job. Each invocation verifies
  cached files in a private directory before extraction. If verification
  fails, the next invocation fetches fresh copies. To reuse
  installed binaries directly, use the [PATH options](#inputs).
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

</details>

## License

[MIT](LICENSE).
