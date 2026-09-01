/** Site-wide facts, kept in one place so nothing is duplicated in markup. */

export const site = {
  name: "Parcel",
  version: "0.1.0",
  tagline: "A scriptable installer and distribution builder for macOS.",
  description:
    "Parcel turns finished macOS software into signed, notarized .pkg and .dmg releases from a single .parcel file. No more hand-wiring pkgbuild, productbuild, hdiutil, codesign and notarytool.",
  repository: "https://github.com/Aspenini/Parcel",
  url: "https://parcel.aspenini.com/",
  /**
   * The advertised install one-liner. The script itself lives at the repo
   * root and is copied into the published site as /install.sh.
   */
  installCommand: "curl -fsSL https://parcel.aspenini.com/install.sh | sh",
  /**
   * The Cargo plugin. The crate is `parcel-cargo`; the binary it installs is
   * `cargo-parcel`, so `cargo parcel` works as a subcommand.
   */
  cargoCrate: "parcel-cargo",
  cargoInstallCommand: "cargo install parcel-cargo",
  /**
   * Written into the published output so GitHub Pages keeps the custom domain
   * across deploys; without it the setting is cleared on the next publish.
   */
  customDomain: "parcel.aspenini.com",
  themeColor: { light: "#fbfbfd", dark: "#000000" },
} as const;

export const navigation = [
  { label: "Overview", href: "#overview" },
  { label: "Configuration", href: "#configuration" },
  { label: "Outputs", href: "#outputs" },
  { label: "Signing", href: "#signing" },
  { label: "Rust", href: "#rust" },
  { label: "Commands", href: "#commands" },
] as const;

export function repositoryPath(path: string): string {
  return `${site.repository}/blob/main/${path}`;
}
