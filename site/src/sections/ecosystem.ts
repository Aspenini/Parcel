/** Build-system integration, the command surface, and the closing call. */

import { html, join, type Html } from "../html.ts";
import { icons } from "../icons.ts";
import { site } from "../site.ts";
import {
  accent,
  button,
  code,
  commandLine,
  eyebrow,
  heading,
  lede,
  section,
  terminalWindow,
} from "../components.ts";
import type { TerminalLine } from "../highlight.ts";

const cargoTranscript: readonly TerminalLine[] = [
  { kind: "prompt", text: "cargo parcel pkg" },
  { kind: "blank" },
  { kind: "plain", text: "Building quark with Cargo" },
  { kind: "dim", text: "    Finished `release` profile [optimized] target(s) in 0.10s" },
  { kind: "blank" },
  { kind: "bold", text: "quark 1.2.0" },
  { kind: "dim", text: "target/parcel/quark.parcel" },
  { kind: "blank" },
  { kind: "bold", text: "Staging" },
  { kind: "dim", text: "  target/release/quark  →  /usr/local/bin/quark" },
  { kind: "ok", text: "  1 item staged" },
  { kind: "blank" },
  { kind: "bold", text: "Package" },
  { kind: "ok", text: "  dist/quark-1.2.0.pkg" },
  { kind: "blank" },
  { kind: "plain", text: "Built in 0.2s" },
];

const commands = [
  { name: "parcel build", summary: "Stage, sign, package, notarize and staple a release." },
  { name: "parcel check", summary: "Validate a configuration without building anything." },
  { name: "parcel sign", summary: "Stage and sign the payload only." },
  { name: "parcel notarize", summary: "Notarize and staple artifacts a previous build produced." },
  { name: "parcel clean", summary: "Remove build intermediates, or artifacts too with --all." },
  { name: "parcel doctor", summary: "Check the toolchain, certificates and notarization tools." },
  { name: "parcel credentials", summary: "Manage keychain-backed notarization profiles." },
] as const;

const options = [
  { flag: "--dry-run", summary: "Report exactly what a build would do, and do none of it." },
  { flag: "--verbose", summary: "Show every native command, its arguments and its output." },
  { flag: "--no-notarize", summary: "Build and sign, but skip the trip to Apple." },
  { flag: "--output <dir>", summary: "Override where artifacts are written." },
  { flag: "--define <k>=<v>", summary: "Supply a {Variable} to the configuration." },
] as const;

export function rust(): Html {
  return section(
    { id: "rust", tone: "muted" },
    html`
      ${eyebrow("Rust projects")}
      ${heading(html`Cargo already knows.<br />${accent("So stop repeating yourself.")}`)}
      ${lede(
        html`Parcel is build-system independent and needs no integration to be useful. For Rust there is a
        companion subcommand, <code>cargo-parcel</code>, published as the
        <code>${site.cargoCrate}</code> crate. It reads Cargo's own metadata and hands it over.`,
      )}

      <div class="rust-install">
        ${commandLine(site.cargoInstallCommand)}
        <p class="panel-note reveal">
          The crate is <code>${site.cargoCrate}</code>. Parcel itself still needs to be on
          <code>PATH</code>.
        </p>
      </div>

      <div class="duo duo--offset">
        <div class="reveal">
          ${terminalWindow({ title: "quark — cargo parcel", tone: "dark" }, cargoTranscript)}
        </div>

        <div class="reveal">
          <h3 class="panel-title">
            <span class="panel-icon panel-icon--inline" aria-hidden="true">${icons.wand}</span>
            Nothing to configure
          </h3>
          <p class="panel-body">
            The package name, version, binary and target directory come from Cargo. The reverse-DNS
            identifier is derived from the crate's repository when it can be. Anything Cargo cannot know
            goes in <code>Cargo.toml</code>:
          </p>
          ${code({
            language: "toml",
            source: `
[package.metadata.parcel]
identifier = "com.example.quark"
team-id = "ABCDE12345"
sign = true
notarize = true
profile = "parcel-release"
`,
            fileName: "Cargo.toml",
          })}
          <p class="panel-note">
            Workspaces are handled with <code>-p</code>. Projects wanting full control keep their own
            <code>.parcel</code> file and receive Cargo's values as
            <code>{CargoPackageName}</code>, <code>{CargoBinary}</code> and friends.
          </p>
        </div>
      </div>
    `,
  );
}

export function commandReference(): Html {
  return section(
    { id: "commands", tone: "light" },
    html`
      ${eyebrow("Commands")}
      ${heading(html`A small surface.<br />${accent("On purpose.")}`)}

      <div class="table-wrap reveal">
        <table class="table">
          <caption class="visually-hidden">Parcel commands</caption>
          <tbody>
            ${join(
              commands.map(
                (command) => html`
                  <tr>
                    <th scope="row"><code>${command.name}</code></th>
                    <td>${command.summary}</td>
                  </tr>
                `,
              ),
            )}
          </tbody>
        </table>
      </div>

      <h3 class="subheadline reveal">Options worth knowing</h3>

      <div class="table-wrap reveal">
        <table class="table">
          <caption class="visually-hidden">Frequently used options</caption>
          <tbody>
            ${join(
              options.map(
                (option) => html`
                  <tr>
                    <th scope="row"><code>${option.flag}</code></th>
                    <td>${option.summary}</td>
                  </tr>
                `,
              ),
            )}
          </tbody>
        </table>
      </div>

      <p class="table-note reveal">
        The configuration argument may be omitted when a project holds exactly one
        <code>.parcel</code> file in the current directory, <code>packaging/</code> or
        <code>installer/</code>.
      </p>
    `,
  );
}

export function closing(): Html {
  return html`
    <section class="section section--dark closing" id="install">
      <div class="container container--narrow">
        <h2 class="headline reveal">${accent("Build it once.")}<br />Ship it properly.</h2>
        <p class="lede reveal">
          One command builds Parcel from source and puts it on your PATH. Requires macOS 13 or later
          and the Swift compiler.
        </p>
        ${commandLine(site.installCommand)}
        <p class="band-note reveal">
          Installs into <code>~/.parcel</code>. No sudo, and nothing is copied into
          <code>/usr/local/bin</code>.
        </p>
        <div class="closing-actions reveal">
          ${button("Open the repository", site.repository, "primary")}
          ${button("Read the documentation", `${site.repository}#readme`, "link")}
        </div>
      </div>
    </section>
  `;
}
