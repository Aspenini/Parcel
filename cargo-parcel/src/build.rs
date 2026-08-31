//! Building the Rust project, and locating what came out of it.

use std::path::{Path, PathBuf};
use std::process::Command;

use crate::error::{Error, Result};
use crate::metadata::{Metadata, Package, Target};
use crate::options::Options;

/// Where a build's output lives, and what it produced.
pub struct BuildOutput {
    pub binary: PathBuf,
    pub binary_name: String,
    pub profile_directory: PathBuf,
}

/// `cargo build` for the selected package, unless the caller asked to skip it.
pub fn build(metadata: &Metadata, package: &Package, options: &Options) -> Result<BuildOutput> {
    let target = select_binary_target(package, options.bin.as_deref())?;
    let binary_name = target.name.clone();

    if !options.no_build {
        run_cargo_build(package, options, &binary_name)?;
    }

    let profile_directory = metadata.target_directory.join(options.profile_directory());
    let binary = profile_directory.join(&binary_name);

    if !binary.exists() {
        return Err(Error::new(format!(
            "No binary at {}.",
            binary.display()
        ))
        .with_hint(if options.no_build {
            "Remove --no-build, or build the project first.".to_string()
        } else {
            format!("Cargo reported success but produced no '{binary_name}'.")
        }));
    }

    Ok(BuildOutput {
        binary,
        binary_name,
        profile_directory,
    })
}

fn run_cargo_build(package: &Package, options: &Options, binary_name: &str) -> Result<()> {
    let cargo = std::env::var("CARGO").unwrap_or_else(|_| "cargo".to_string());
    let mut command = Command::new(cargo);
    command.arg("build");

    match options.profile.as_deref() {
        Some("release") | None if options.release => {
            command.arg("--release");
        }
        Some("dev") | None => {}
        Some(profile) => {
            command.args(["--profile", profile]);
        }
    }

    command.args(["--package", &package.name]);
    command.args(["--bin", binary_name]);
    if let Some(path) = &options.manifest_path {
        command.arg("--manifest-path").arg(path);
    }

    println!("Building {} with Cargo", package.name);
    let status = command
        .status()
        .map_err(|error| Error::new(format!("Could not run cargo build: {error}")))?;

    if !status.success() {
        return Err(Error::new("cargo build failed."));
    }
    Ok(())
}

fn select_binary_target<'a>(package: &'a Package, requested: Option<&str>) -> Result<&'a Target> {
    let binaries = package.binary_targets();

    if let Some(name) = requested {
        return binaries
            .into_iter()
            .find(|target| target.name == name)
            .ok_or_else(|| {
                Error::new(format!("'{}' has no binary target named '{name}'.", package.name))
            });
    }

    match binaries.len() {
        1 => Ok(binaries[0]),
        0 => Err(Error::new(format!(
            "'{}' has no binary targets to package.",
            package.name
        ))
        .with_hint("Parcel packages compiled programs; a library alone has nothing to install.")),
        _ => Err(Error::new(format!(
            "'{}' has more than one binary target.",
            package.name
        ))
        .with_hint(format!(
            "Choose one with --bin, for example: cargo parcel --bin {}",
            binaries[0].name
        ))),
    }
}

/// Finds an application bundle produced by a bundling tool such as
/// `cargo-bundle`, which writes into the profile directory.
pub fn find_application_bundle(profile_directory: &Path) -> Option<PathBuf> {
    let candidates = [
        profile_directory.join("bundle/osx"),
        profile_directory.join("bundle/macos"),
        profile_directory.to_path_buf(),
    ];

    for directory in candidates {
        let Ok(entries) = std::fs::read_dir(&directory) else {
            continue;
        };
        let mut bundles: Vec<PathBuf> = entries
            .filter_map(|entry| entry.ok())
            .map(|entry| entry.path())
            .filter(|path| path.extension().is_some_and(|ext| ext == "app"))
            .collect();
        bundles.sort();
        if let Some(bundle) = bundles.into_iter().next() {
            return Some(bundle);
        }
    }
    None
}
