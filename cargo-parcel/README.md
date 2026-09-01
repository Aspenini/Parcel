# cargo-parcel

A Cargo subcommand that packages Rust projects as native macOS releases using
[Parcel](../README.md).

```bash
cargo install parcel-cargo
cargo parcel pkg
```

`cargo-parcel` knows about Cargo — workspaces, targets, profiles, `Cargo.toml`
metadata. It knows nothing about macOS packaging, which stays Parcel's job. All
it does is translate one into the other, so the core of Parcel never becomes
Rust-specific.

## Commands

```bash
cargo parcel              # build whatever the project's configuration asks for
cargo parcel pkg          # build an installer package
cargo parcel dmg          # build a disk image
cargo parcel check        # validate without building
cargo parcel clean        # remove build intermediates
```

Release is the default profile — these artifacts are meant to be distributed.
Use `--debug` or `--profile <name>` for anything else.

Options: `-p/--package`, `--bin`, `--manifest-path`, `--app`, `--no-build`.
Parcel's own options (`--dry-run`, `--verbose`, `--output`, `--define`,
`--no-notarize`) are passed straight through, as is everything after `--`.

## Zero configuration

For a normal Rust command-line project, this is enough:

```bash
cargo parcel pkg
```

Cargo supplies the package name, version, binary and target directory. The
reverse-DNS identifier is derived from the project's `repository` or `homepage`
when it can be; otherwise `cargo-parcel` asks for one and shows the line to add.

```
quark/
├── Cargo.toml
└── src/main.rs

→ dist/quark-1.2.0.pkg   installing /usr/local/bin/quark
```

`cargo parcel dmg` on a project with no application bundle produces the
installer wrapped in a disk image, since there is nothing to drag into
/Applications.

## Cargo.toml metadata

Anything Cargo cannot know goes in `Cargo.toml`:

```toml
[package.metadata.parcel]
identifier = "com.example.quark"
output = "dist"
sign = true
notarize = true
team-id = "ABCDE12345"
profile = "parcel-release"        # the notarization keychain profile
install-path = "/usr/local/bin"

[package.metadata.parcel.pkg]
enabled = true

[package.metadata.parcel.dmg]
enabled = false
volume-name = "Quark Downloader"
```

Then `cargo parcel` is enough.

The generated configuration is written to `target/parcel/<package>.parcel`. It
is a normal `.parcel` file, so it can be read to see exactly what was built.

## Using a real .parcel file

Cargo integration does not replace Parcel configurations. Advanced projects use
both:

```bash
cargo parcel packaging/macos.parcel
```

`cargo-parcel` builds the right Cargo target, exposes Cargo's metadata, and hands
the configuration to Parcel. The metadata arrives as variables:

```ini
[Package]
Name={CargoPackageName}
Version={CargoPackageVersion}
Identifier=com.example.quark

[Files]
Source={CargoBinary}
Destination=/usr/local/bin/{CargoPackageName}
Mode=755
Sign=true
```

Available variables: `{CargoPackageName}`, `{CargoPackageVersion}`,
`{CargoBinary}`, `{CargoTargetDir}`, `{CargoProfileDir}`, `{CargoProfile}` and
`{CargoManifestDir}`.

## Workspaces

```bash
cargo parcel -p my-cli pkg
```

With more than one workspace member and no `-p`, `cargo-parcel` says which
members exist rather than guessing.

## Requirements

The `parcel` executable must be on `PATH`, or `PARCEL` must point at it.
