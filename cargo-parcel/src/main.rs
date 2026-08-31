//! `cargo parcel` — packaging Rust projects with Parcel.
//!
//! This program knows about Cargo: workspaces, targets, profiles and
//! `Cargo.toml` metadata. It knows nothing about macOS packaging, which is
//! Parcel's job. All it does is translate one into the other.

mod build;
mod config;
mod error;
mod metadata;
mod options;
mod parcel;

use error::{Error, Result};
use metadata::Metadata;
use options::{help_text, Action};

fn main() {
    let arguments: Vec<String> = std::env::args().skip(1).collect();

    match run(&arguments) {
        Ok(code) => std::process::exit(code),
        Err(error) => {
            eprintln!("{error}");
            std::process::exit(1);
        }
    }
}

fn run(arguments: &[String]) -> Result<i32> {
    let options = options::parse(arguments)?;

    if options.help {
        print!("{}", help_text());
        return Ok(0);
    }
    if options.version {
        println!("cargo-parcel {}", env!("CARGO_PKG_VERSION"));
        return Ok(0);
    }

    let metadata = Metadata::load(options.manifest_path.as_deref())?;
    let package = metadata.select_package(options.package.as_deref())?;

    // Cleaning and checking do not need a compiled binary, but every other
    // command packages one, so the project is built first.
    let needs_binary = !matches!(options.action, Action::Clean);
    let output = if needs_binary {
        Some(build::build(&metadata, package, &options)?)
    } else {
        None
    };

    match (&options.config, output) {
        // An explicit configuration stays in charge; Cargo only supplies values.
        (Some(path), Some(output)) => {
            if !path.exists() {
                return Err(Error::new(format!(
                    "No configuration file at {}.",
                    path.display()
                )));
            }
            let variables = parcel::variables(&metadata, package, &output, &options);
            parcel::run(
                options.action.parcel_command(),
                path,
                &options.forwarded,
                &variables,
            )
        }

        (Some(path), None) => parcel::run(
            options.action.parcel_command(),
            path,
            &options.forwarded,
            &[],
        ),

        // No configuration: derive one from what Cargo knows.
        (None, Some(output)) => {
            let generated = config::generate(&metadata, package, &output, &options)?;
            let path = config::write(&generated)?;
            let variables = parcel::variables(&metadata, package, &output, &options);
            parcel::run(
                options.action.parcel_command(),
                path,
                &options.forwarded,
                &variables,
            )
        }

        (None, None) => Err(Error::new(
            "There is nothing to clean without a configuration.",
        )
        .with_hint("Name a .parcel file, or run 'cargo clean'.")),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn drops_the_subcommand_name_cargo_passes() {
        let parsed = options::parse(&["parcel".into(), "pkg".into()]).unwrap();
        assert_eq!(parsed.action, Action::Pkg);
    }

    #[test]
    fn works_when_invoked_directly() {
        let parsed = options::parse(&["dmg".into()]).unwrap();
        assert_eq!(parsed.action, Action::Dmg);
    }

    #[test]
    fn builds_release_by_default() {
        let parsed = options::Options::default();
        assert!(parsed.release);
        assert_eq!(parsed.profile_directory(), "release");
        assert_eq!(parsed.profile_name(), "release");
    }

    #[test]
    fn debug_opts_out_of_release() {
        let parsed = options::parse(&["--debug".into()]).unwrap();
        assert!(!parsed.release);
        assert_eq!(parsed.profile_directory(), "debug");
    }

    #[test]
    fn named_profiles_use_their_own_directory() {
        let parsed = options::parse(&["--profile".into(), "dist".into()]).unwrap();
        assert_eq!(parsed.profile_directory(), "dist");
        assert_eq!(parsed.profile_name(), "dist");
    }

    #[test]
    fn recognises_an_explicit_configuration() {
        let parsed = options::parse(&["packaging/macos.parcel".into()]).unwrap();
        assert_eq!(
            parsed.config.as_deref(),
            Some(std::path::Path::new("packaging/macos.parcel"))
        );
        assert_eq!(parsed.action, Action::Build);
    }

    #[test]
    fn selects_a_workspace_member() {
        let parsed = options::parse(&["-p".into(), "my-cli".into(), "pkg".into()]).unwrap();
        assert_eq!(parsed.package.as_deref(), Some("my-cli"));
        assert_eq!(parsed.action, Action::Pkg);
    }

    #[test]
    fn forwards_parcel_options() {
        let parsed = options::parse(&[
            "pkg".into(),
            "--dry-run".into(),
            "-o".into(),
            "/tmp/out".into(),
        ])
        .unwrap();
        assert_eq!(parsed.forwarded, vec!["--dry-run", "--output", "/tmp/out"]);
    }

    #[test]
    fn forwards_everything_after_a_double_dash() {
        let parsed =
            options::parse(&["pkg".into(), "--".into(), "--verbose".into(), "--all".into()])
                .unwrap();
        assert_eq!(parsed.forwarded, vec!["--verbose", "--all"]);
    }

    #[test]
    fn rejects_unknown_options_and_arguments() {
        assert!(options::parse(&["--wat".into()]).is_err());
        assert!(options::parse(&["frobnicate".into()]).is_err());
    }

    #[test]
    fn maps_actions_to_parcel_commands() {
        assert_eq!(Action::Pkg.parcel_command(), "build");
        assert_eq!(Action::Dmg.parcel_command(), "build");
        assert_eq!(Action::Check.parcel_command(), "check");
        assert_eq!(Action::Clean.parcel_command(), "clean");
    }
}
