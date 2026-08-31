/** Hero, the case for the tool, and what it can carry. */

import { html, join, raw, type Html } from "../html.ts";
import { icons } from "../icons.ts";
import { site } from "../site.ts";
import {
  accent,
  button,
  commandLine,
  eyebrow,
  featureGrid,
  heading,
  lede,
  section,
  terminalWindow,
} from "../components.ts";
import type { TerminalLine } from "../highlight.ts";

const heroTranscript: readonly TerminalLine[] = [
  { kind: "prompt", text: "parcel build packaging/release.parcel" },
  { kind: "blank" },
  { kind: "bold", text: "Quark Downloader 1.2.0" },
  { kind: "dim", text: "packaging/release.parcel" },
  { kind: "blank" },
  { kind: "bold", text: "Staging" },
  { kind: "dim", text: "  build/Quark Downloader.app  →  /Applications/Quark Downloader.app" },
  { kind: "dim", text: "  build/quark                 →  /usr/local/bin/quark" },
  { kind: "ok", text: "  5 items staged" },
  { kind: "blank" },
  { kind: "bold", text: "Signing" },
  { kind: "ok", text: "  quark" },
  { kind: "ok", text: "  Quark Downloader.app" },
  { kind: "blank" },
  { kind: "bold", text: "Package" },
  { kind: "ok", text: "  dist/Quark Downloader-1.2.0.pkg" },
  { kind: "blank" },
  { kind: "bold", text: "Notarizing Quark Downloader-1.2.0.pkg" },
  { kind: "ok", text: "  Notarized Quark Downloader-1.2.0.pkg" },
  { kind: "ok", text: "  Stapled Quark Downloader-1.2.0.pkg" },
  { kind: "ok", text: "  Gatekeeper accepts Quark Downloader-1.2.0.pkg" },
  { kind: "blank" },
  { kind: "bold", text: "Disk image" },
  { kind: "ok", text: "  dist/Quark Downloader-1.2.0.dmg" },
  { kind: "blank" },
  { kind: "plain", text: "Built in 48.2s" },
  { kind: "dim", text: "  dist/Quark Downloader-1.2.0.pkg   9.4 MB" },
  { kind: "dim", text: "  dist/Quark Downloader-1.2.0.dmg   9.1 MB" },
];

const nativeTools = [
  "pkgbuild",
  "productbuild",
  "productsign",
  "pkgutil",
  "hdiutil",
  "codesign",
  "notarytool",
  "stapler",
  "spctl",
  "ditto",
] as const;

export function hero(): Html {
  return html`
    <section class="hero" id="top">
      <div class="hero-glow" aria-hidden="true"></div>
      <div class="container hero-inner">
        <p class="hero-eyebrow">${site.name} ${site.version} · macOS</p>

        <h1 class="hero-headline">
          One file describes the release.<br />
          ${accent("Parcel builds the rest.")}
        </h1>

        <p class="hero-lede">
          A scriptable installer and distribution builder for macOS. Staging, packages, disk images,
          code signing, notarization and stapling — from a single <code>.parcel</code> file.
        </p>

        <div class="hero-actions">
          ${button("Get started", "#quickstart", "primary")}
          ${button("View on GitHub", site.repository, "link")}
        </div>

        <div class="hero-window">
          ${terminalWindow({ title: "quark — parcel build", tone: "dark", floating: true }, heroTranscript)}
        </div>
      </div>
    </section>
  `;
}

/** The pile of native tools Parcel replaces, then the one command. */
export function replaces(): Html {
  return html`
    <section class="section section--dark band" id="quickstart">
      <div class="container container--narrow">
        <p class="eyebrow reveal">Instead of this</p>
        <p class="pile reveal">
          ${join(
            // The separator travels with the word before it, so a wrapped line
            // never begins with a stray dot. The space between spans is the
            // only break opportunity.
            nativeTools.map(
              (tool, index) => html`<span class="pile-item"
                >${tool}${index < nativeTools.length - 1
                  ? html`<span class="pile-dot" aria-hidden="true">·</span>`
                  : ""}</span
              >`,
            ),
            raw(" "),
          )}
        </p>

        <div class="pile-arrow reveal" aria-hidden="true">
          <svg viewBox="0 0 24 40" fill="none" stroke="currentColor" stroke-width="1.4" stroke-linecap="round">
            <path d="M12 2v33" />
            <path d="M5 28l7 8 7-8" />
          </svg>
        </div>

        ${commandLine("parcel build packaging/release.parcel")}

        <p class="band-note reveal">
          Parcel stages the payload, signs it inside-out, builds the artifacts, signs those, sends them
          to Apple, staples the tickets and checks the result with Gatekeeper.
        </p>
      </div>
    </section>
  `;
}

export function payloads(): Html {
  return section(
    { id: "overview", tone: "light" },
    html`
      ${eyebrow("Overview")}
      ${heading(html`No .app required.<br />${accent("Package anything you install.")}`)}
      ${lede(
        `Parcel builds an internal filesystem that mirrors the layout you want on disk, then hands it
         to the native packaging tools. An application bundle is one kind of payload, not a requirement.`,
      )}
      ${featureGrid([
        {
          icon: icons.app,
          title: "Applications",
          body: "Bundles land in /Applications by default, with nested frameworks, helpers, XPC services and plug-ins signed in the right order.",
        },
        {
          icon: icons.terminal,
          title: "Command-line tools",
          body: "A single compiled binary into /usr/local/bin, with the mode you ask for and its own signature. No bundle in sight.",
        },
        {
          icon: icons.layers,
          title: "Frameworks and plug-ins",
          body: "Anything with a filesystem destination: shared libraries, audio units, Quick Look generators, developer tools.",
        },
        {
          icon: icons.daemon,
          title: "Support files and daemons",
          body: "Configuration, resources, launch agents and daemons, placed exactly where they belong with the permissions they need.",
        },
      ])}
    `,
  );
}
