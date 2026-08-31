//! Command-line parsing for the `cargo parcel` subcommand.

use std::path::PathBuf;

use crate::error::{Error, Result};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Action {
    /// Build an installer package.
    Pkg,
    /// Build a disk image.
    Dmg,
    /// Build whatever the configuration asks for.
    Build,
    /// Validate without building.
    Check,
    /// Remove build intermediates.
    Clean,
}

impl Action {
    /// The Parcel command this maps to.
    pub fn parcel_command(self) -> &'static str {
        match self {
            Action::Check => "check",
            Action::Clean => "clean",
            _ => "build",
        }
    }
}

#[derive(Debug)]
pub struct Options {
    pub action: Action,
    pub config: Option<PathBuf>,
    pub package: Option<String>,
    pub bin: Option<String>,
    pub manifest_path: Option<PathBuf>,
    /// Release is the default: these artifacts are meant to be distributed.
    pub release: bool,
    pub profile: Option<String>,
    pub app: Option<PathBuf>,
    pub no_build: bool,
    /// Options passed straight through to Parcel.
    pub forwarded: Vec<String>,
    pub help: bool,
    pub version: bool,
}

impl Default for Options {
    fn default() -> Options {
        Options {
            action: Action::Build,
            config: None,
            package: None,
            bin: None,
            manifest_path: None,
            release: true,
            profile: None,
            app: None,
            no_build: false,
            forwarded: Vec::new(),
            help: false,
            version: false,
        }
    }
}

impl Options {
    /// The directory Cargo writes this profile's output into.
    pub fn profile_directory(&self) -> &str {
        match self.profile.as_deref() {
            Some("dev") | Some("test") => "debug",
            Some(profile) => profile,
            None if self.release => "release",
            None => "debug",
        }
    }

    pub fn profile_name(&self) -> &str {
        match self.profile.as_deref() {
            Some(profile) => profile,
            None if self.release => "release",
            None => "dev",
        }
    }
}

/// Parses the arguments Cargo hands a subcommand. Invoked as `cargo parcel`,
/// the first argument is the literal word "parcel", which is dropped.
pub fn parse(arguments: &[String]) -> Result<Options> {
    let arguments: &[String] = match arguments.first() {
        Some(first) if first == "parcel" => &arguments[1..],
        _ => arguments,
    };

    let mut options = Options::default();
    let mut index = 0;
    let mut positionals: Vec<String> = Vec::new();

    let next = |index: &mut usize, flag: &str| -> Result<String> {
        *index += 1;
        arguments
            .get(*index)
            .cloned()
            .ok_or_else(|| Error::new(format!("{flag} needs a value.")))
    };

    while index < arguments.len() {
        let argument = &arguments[index];

        match argument.as_str() {
            "--" => {
                options
                    .forwarded
                    .extend(arguments[index + 1..].iter().cloned());
                break;
            }
            "--release" => options.release = true,
            "--debug" | "--dev" => options.release = false,
            "--no-build" => options.no_build = true,
            "--help" | "-h" => options.help = true,
            "--version" | "-V" => options.version = true,
            "--profile" => {
                let value = next(&mut index, "--profile")?;
                options.release = value == "release";
                options.profile = Some(value);
            }
            "--package" | "-p" => options.package = Some(next(&mut index, "--package")?),
            "--bin" => options.bin = Some(next(&mut index, "--bin")?),
            "--manifest-path" => {
                options.manifest_path = Some(PathBuf::from(next(&mut index, "--manifest-path")?))
            }
            "--app" => options.app = Some(PathBuf::from(next(&mut index, "--app")?)),

            // Passed through to Parcel unchanged.
            "--dry-run" | "-n" | "--verbose" | "-v" | "--quiet" | "-q" | "--no-notarize"
            | "--keep-intermediates" | "--no-color" | "--all" => {
                options.forwarded.push(argument.clone())
            }
            "--output" | "-o" => {
                options.forwarded.push("--output".to_string());
                options.forwarded.push(next(&mut index, "--output")?);
            }
            "--define" | "-D" => {
                options.forwarded.push("--define".to_string());
                options.forwarded.push(next(&mut index, "--define")?);
            }

            other if other.starts_with('-') => {
                return Err(Error::new(format!("Unknown option '{other}'."))
                    .with_hint("Run 'cargo parcel --help' to see the available options."));
            }
            other => positionals.push(other.to_string()),
        }
        index += 1;
    }

    for positional in positionals {
        match positional.as_str() {
            "pkg" | "package" => options.action = Action::Pkg,
            "dmg" | "image" => options.action = Action::Dmg,
            "build" => options.action = Action::Build,
            "check" => options.action = Action::Check,
            "clean" => options.action = Action::Clean,
            path if path.ends_with(".parcel") => options.config = Some(PathBuf::from(path)),
            other => {
                return Err(Error::new(format!("Unknown argument '{other}'.")).with_hint(
                    "Expected pkg, dmg, build, check, clean, or a path to a .parcel file.",
                ));
            }
        }
    }

    Ok(options)
}

pub fn help_text() -> &'static str {
    "\
cargo parcel — package a Rust project as a native macOS release

Usage
  cargo parcel [command] [configuration.parcel] [options]

Commands
  build            Build whatever the project's configuration asks for (default)
  pkg              Build an installer package
  dmg              Build a disk image
  check            Validate without building
  clean            Remove build intermediates

Options
  -p, --package <name>    Workspace member to package
      --bin <name>        Binary target to package
      --manifest-path <p> Path to Cargo.toml
      --release           Build with the release profile (the default)
      --debug             Build with the dev profile instead
      --profile <name>    Build with a named profile
      --app <path>        Application bundle to put in the disk image
      --no-build          Package what is already built
      --app, -o, -D, -n, -v, -q and --no-notarize are passed to Parcel
  --                      Pass everything after this to Parcel unchanged

Configuration
  Cargo supplies the package name, version, binary and target directory.
  Anything Cargo cannot know goes in Cargo.toml:

    [package.metadata.parcel]
    identifier = \"com.example.quark\"
    team-id = \"ABCDE12345\"
    sign = true
    notarize = true
    profile = \"parcel-release\"

  A project may also use a .parcel file directly, in which case Cargo's values
  arrive as {CargoPackageName}, {CargoPackageVersion}, {CargoBinary},
  {CargoTargetDir}, {CargoProfile} and {CargoManifestDir}:

    cargo parcel packaging/macos.parcel
"
}
