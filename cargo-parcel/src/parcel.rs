//! Invoking the Parcel executable.
//!
//! cargo-parcel translates Cargo's world into something Parcel understands and
//! then gets out of the way; it never reimplements any part of packaging.

use std::path::{Path, PathBuf};
use std::process::Command;

use crate::build::BuildOutput;
use crate::error::{Error, Result};
use crate::metadata::{Metadata, Package};
use crate::options::Options;

/// Locates the `parcel` executable, honouring a `PARCEL` override.
pub fn executable() -> Result<PathBuf> {
    if let Ok(path) = std::env::var("PARCEL") {
        let path = PathBuf::from(path);
        if path.exists() {
            return Ok(path);
        }
        return Err(Error::new(format!(
            "PARCEL points at {}, which does not exist.",
            path.display()
        )));
    }

    let search = std::env::var("PATH").unwrap_or_default();
    for directory in search.split(':').filter(|part| !part.is_empty()) {
        let candidate = Path::new(directory).join("parcel");
        if candidate.is_file() {
            return Ok(candidate);
        }
    }

    Err(Error::new("The 'parcel' executable was not found.").with_hint(
        "Install Parcel and make sure it is on your PATH, or set PARCEL to its location.",
    ))
}

/// The Cargo values a hand-written `.parcel` file can refer to as `{Variable}`.
pub fn variables(
    metadata: &Metadata,
    package: &Package,
    output: &BuildOutput,
    options: &Options,
) -> Vec<(String, String)> {
    vec![
        ("CargoPackageName".into(), package.name.clone()),
        ("CargoPackageVersion".into(), package.version.clone()),
        (
            "CargoTargetDir".into(),
            metadata.target_directory.display().to_string(),
        ),
        ("CargoProfile".into(), options.profile_name().to_string()),
        ("CargoBinary".into(), output.binary.display().to_string()),
        (
            "CargoManifestDir".into(),
            package.manifest_directory().display().to_string(),
        ),
        (
            "CargoProfileDir".into(),
            output.profile_directory.display().to_string(),
        ),
    ]
}

/// Runs Parcel, with Cargo's metadata exported for the configuration to use.
pub fn run(
    command: &str,
    configuration: &Path,
    forwarded: &[String],
    variables: &[(String, String)],
) -> Result<i32> {
    let executable = executable()?;

    let mut process = Command::new(&executable);
    process.arg(command).arg(configuration).args(forwarded);

    for (name, value) in variables {
        process.env(format!("PARCEL_VAR_{name}"), value);
    }

    let status = process.status().map_err(|error| {
        Error::new(format!(
            "Could not run {}: {error}",
            executable.display()
        ))
    })?;

    Ok(status.code().unwrap_or(1))
}
