//! Reads what Cargo already knows about the project.
//!
//! Everything here comes from `cargo metadata`, so workspaces, custom target
//! directories and renamed binaries are handled by Cargo rather than guessed at.

use serde::Deserialize;
use std::path::{Path, PathBuf};
use std::process::Command;

use crate::error::{Error, Result};

#[derive(Debug, Deserialize)]
pub struct Metadata {
    pub packages: Vec<Package>,
    pub workspace_members: Vec<String>,
    pub target_directory: PathBuf,
    pub workspace_root: PathBuf,
    #[serde(default)]
    pub resolve: Option<Resolve>,
}

#[derive(Debug, Deserialize)]
pub struct Resolve {
    pub root: Option<String>,
}

#[derive(Debug, Deserialize, Clone)]
pub struct Package {
    pub id: String,
    pub name: String,
    pub version: String,
    pub manifest_path: PathBuf,
    pub targets: Vec<Target>,
    #[serde(default)]
    pub repository: Option<String>,
    #[serde(default)]
    pub homepage: Option<String>,
    #[serde(default)]
    pub metadata: serde_json::Value,
}

#[derive(Debug, Deserialize, Clone)]
pub struct Target {
    pub name: String,
    pub kind: Vec<String>,
}

impl Package {
    pub fn manifest_directory(&self) -> &Path {
        self.manifest_path
            .parent()
            .unwrap_or_else(|| Path::new("."))
    }

    pub fn binary_targets(&self) -> Vec<&Target> {
        self.targets
            .iter()
            .filter(|target| target.kind.iter().any(|kind| kind == "bin"))
            .collect()
    }

    /// The `[package.metadata.parcel]` table, if the project has one.
    pub fn parcel_metadata(&self) -> ParcelMetadata {
        self.metadata
            .get("parcel")
            .cloned()
            .and_then(|value| serde_json::from_value(value).ok())
            .unwrap_or_default()
    }

    /// A reverse-DNS identifier derived from the project's own repository or
    /// homepage, so the common case needs no configuration at all.
    pub fn derived_identifier(&self) -> Option<String> {
        let url = self.repository.as_ref().or(self.homepage.as_ref())?;
        let without_scheme = url.split("://").last()?;
        let mut segments = without_scheme.split('/').filter(|s| !s.is_empty());

        let host = segments.next()?;
        let owner = segments.next()?;

        let mut identifier: Vec<String> = host
            .split('.')
            .rev()
            .map(|part| sanitize_identifier_component(part))
            .collect();
        identifier.push(sanitize_identifier_component(owner));
        identifier.push(sanitize_identifier_component(&self.name));

        if identifier.iter().any(|part| part.is_empty()) {
            return None;
        }
        Some(identifier.join("."))
    }
}

fn sanitize_identifier_component(text: &str) -> String {
    let cleaned: String = text
        .trim_end_matches(".git")
        .chars()
        .map(|c| if c.is_ascii_alphanumeric() { c } else { '-' })
        .collect();
    cleaned.trim_matches('-').to_string()
}

/// `[package.metadata.parcel]`. Everything is optional; anything absent either
/// falls back to a Cargo value or is left out of the generated configuration.
#[derive(Debug, Default, Deserialize, Clone)]
#[serde(rename_all = "kebab-case", default)]
pub struct ParcelMetadata {
    pub identifier: Option<String>,
    pub name: Option<String>,
    pub output: Option<String>,
    pub sign: Option<bool>,
    pub notarize: Option<bool>,
    pub team_id: Option<String>,
    pub profile: Option<String>,
    pub install_path: Option<String>,
    pub config: Option<String>,
    pub pkg: Option<PkgMetadata>,
    pub dmg: Option<DmgMetadata>,
}

#[derive(Debug, Default, Deserialize, Clone)]
#[serde(rename_all = "kebab-case", default)]
pub struct PkgMetadata {
    pub enabled: Option<bool>,
    pub install_path: Option<String>,
}

#[derive(Debug, Default, Deserialize, Clone)]
#[serde(rename_all = "kebab-case", default)]
pub struct DmgMetadata {
    pub enabled: Option<bool>,
    pub volume_name: Option<String>,
    pub background: Option<String>,
    pub contents: Option<String>,
}

impl Metadata {
    pub fn load(manifest_path: Option<&Path>) -> Result<Metadata> {
        let cargo = std::env::var("CARGO").unwrap_or_else(|_| "cargo".to_string());
        let mut command = Command::new(cargo);
        command.args(["metadata", "--format-version", "1", "--no-deps"]);
        if let Some(path) = manifest_path {
            command.arg("--manifest-path").arg(path);
        }

        let output = command
            .output()
            .map_err(|error| Error::new(format!("Could not run cargo metadata: {error}")))?;

        if !output.status.success() {
            return Err(Error::new("cargo metadata failed.")
                .with_detail(String::from_utf8_lossy(&output.stderr).into_owned()));
        }

        serde_json::from_slice(&output.stdout)
            .map_err(|error| Error::new(format!("Could not read cargo metadata: {error}")))
    }

    /// Chooses the package to package. `-p` wins; otherwise the root package of
    /// a plain project, or the only member of a workspace.
    pub fn select_package(&self, requested: Option<&str>) -> Result<&Package> {
        if let Some(name) = requested {
            return self
                .packages
                .iter()
                .find(|package| package.name == name)
                .ok_or_else(|| {
                    Error::new(format!("No package named '{name}' in this workspace."))
                        .with_hint(format!("Members: {}", self.member_names().join(", ")))
                });
        }

        if let Some(root) = self.resolve.as_ref().and_then(|resolve| resolve.root.as_ref()) {
            if let Some(package) = self.packages.iter().find(|package| &package.id == root) {
                return Ok(package);
            }
        }

        let members: Vec<&Package> = self
            .packages
            .iter()
            .filter(|package| self.workspace_members.contains(&package.id))
            .collect();

        match members.len() {
            1 => Ok(members[0]),
            0 => Err(Error::new("This workspace has no packages to build.")),
            _ => Err(Error::new("This workspace has more than one package.").with_hint(format!(
                "Choose one with -p, for example: cargo parcel -p {}",
                members[0].name
            ))),
        }
    }

    pub fn member_names(&self) -> Vec<String> {
        self.packages
            .iter()
            .filter(|package| self.workspace_members.contains(&package.id))
            .map(|package| package.name.clone())
            .collect()
    }
}
