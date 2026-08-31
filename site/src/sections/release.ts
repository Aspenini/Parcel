/** What Parcel produces, and the flow that produces it. */

import { html, type Html } from "../html.ts";
import { icons } from "../icons.ts";
import {
  accent,
  code,
  eyebrow,
  heading,
  lede,
  section,
  steps,
  windowFrame,
} from "../components.ts";
import { wordmark } from "./chrome.ts";

/** A mock of Apple's Installer, which is the interface Parcel targets. */
function installerMock(): Html {
  const stages = [
    "Introduction",
    "Read Me",
    "Licence",
    "Destination Select",
    "Installation Type",
    "Installation",
    "Summary",
  ] as const;

  return html`
    <div class="installer">
      <aside class="installer-sidebar">
        <ul class="installer-stages">
          ${stages.map(
            (stage, index) => html`
              <li class="installer-stage ${index === 0 ? "is-current" : ""}">${stage}</li>
            `,
          )}
        </ul>
      </aside>
      <div class="installer-pane">
        <h4 class="installer-title">Welcome to the Quark Downloader Installer</h4>
        <p class="installer-copy">
          This installer places <strong>Quark Downloader</strong> in your Applications folder and the
          <code>quark</code> command-line tool in <code>/usr/local/bin</code>.
        </p>
        <ul class="installer-list">
          <li>The application needs macOS 13 or later</li>
          <li>The command-line tool is optional</li>
        </ul>
        <div class="installer-actions">
          <span class="installer-button">Go Back</span>
          <span class="installer-button installer-button--primary">Continue</span>
        </div>
      </div>
    </div>
  `;
}

/** A mock of the drag-to-Applications disk image window. */
function diskImageMock(): Html {
  return html`
    <div class="dmg">
      <figure class="dmg-item">
        <span class="dmg-icon dmg-icon--app">${wordmark()}</span>
        <figcaption class="dmg-label">Quark Downloader</figcaption>
      </figure>

      <span class="dmg-arrow" aria-hidden="true">
        <svg viewBox="0 0 48 16" fill="none" stroke="currentColor" stroke-width="1.4" stroke-linecap="round" stroke-linejoin="round">
          <path d="M2 8h42" />
          <path d="M37 2l7 6-7 6" />
        </svg>
      </span>

      <figure class="dmg-item">
        <span class="dmg-icon dmg-icon--folder">
          <svg viewBox="0 0 48 40" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linejoin="round">
            <path d="M3 11.5a3 3 0 0 1 3-3h12l4 4.5h17a3 3 0 0 1 3 3v18a3 3 0 0 1-3 3H6a3 3 0 0 1-3-3z" />
          </svg>
        </span>
        <figcaption class="dmg-label">Applications</figcaption>
      </figure>
    </div>
  `;
}

export function outputs(): Html {
  return section(
    { id: "outputs", tone: "muted" },
    html`
      ${eyebrow("Outputs")}
      ${heading(html`Two native formats.<br />${accent("Either one, or both.")}`)}
      ${lede(
        html`Enable a package, a disk image, or a disk image carrying the package. Parcel uses Apple's own
        Installer rather than shipping an installation runtime of its own, so what your users open is the
        interface they already know.`,
      )}

      <div class="showcase">
        <article class="showcase-item reveal">
          <div class="showcase-visual">
            ${windowFrame({ title: "Install Quark Downloader", tone: "light" }, installerMock())}
          </div>
          <div class="showcase-text">
            <span class="showcase-icon" aria-hidden="true">${icons.box}</span>
            <h3 class="showcase-title">.pkg</h3>
            <p class="showcase-body">
              A full installer. Multiple components the user can choose between, welcome and licence pages
              written in Markdown, pre- and post-install scripts, and an install layout that can reach
              anywhere on the volume.
            </p>
            <ul class="showcase-list">
              <li>Component packages assembled into a product archive</li>
              <li>Markdown installer pages, converted to HTML on the way in</li>
              <li>Signed with your Developer ID Installer certificate</li>
            </ul>
          </div>
        </article>

        <article class="showcase-item showcase-item--reverse reveal">
          <div class="showcase-visual">
            ${windowFrame({ title: "Quark Downloader", tone: "light" }, diskImageMock())}
          </div>
          <div class="showcase-text">
            <span class="showcase-icon" aria-hidden="true">${icons.disk}</span>
            <h3 class="showcase-title">.dmg</h3>
            <p class="showcase-body">
              The drag-to-Applications experience, in three lines of configuration. Or wrap the installer
              package in a disk image when that suits the release better.
            </p>
            <ul class="showcase-list">
              <li>Background picture, window size and icon positions</li>
              <li>Compressed, read-only, and signed</li>
              <li>Falls back to the default layout when a build machine withholds Automation access</li>
            </ul>
          </div>
        </article>
      </div>
    `,
  );
}

export function pipeline(): Html {
  return section(
    { id: "pipeline", tone: "dark" },
    html`
      ${eyebrow("The release flow")}
      ${heading(html`Seven steps.<br />${accent("One command.")}`)}
      ${lede(
        `Each stage feeds the next, and every stage can be inspected with --verbose or previewed
         with --dry-run before anything is written.`,
      )}
      ${steps([
        {
          title: "Stage",
          body: "Payloads are copied into an internal filesystem that mirrors the install layout. Wildcards expand, modes are applied, and your build output is never modified.",
        },
        {
          title: "Sign the payload",
          body: "Bundles from the inside out — nested frameworks, XPC services, helpers and libraries first, the bundle last. Standalone executables are signed in their own right.",
        },
        {
          title: "Build",
          body: "A component package per component, a distribution file describing the installer, then a product archive. Disk images go through hdiutil.",
        },
        {
          title: "Sign the artifact",
          body: "The package with your Developer ID Installer certificate, the disk image with Developer ID Application. Parcel finds both itself.",
        },
        {
          title: "Notarize",
          body: "Submitted to Apple and awaited. If Apple rejects it, you get Apple's own log rather than an exit code.",
        },
        {
          title: "Staple",
          body: "The ticket is attached to the artifact so it validates without a network connection. The package is stapled before the disk image is built around it.",
        },
        {
          title: "Verify",
          body: "Gatekeeper is asked the same question it will be asked on a user's machine, so you find out now rather than from a bug report.",
        },
      ])}
    `,
  );
}

export function signing(): Html {
  return section(
    { id: "signing", tone: "light" },
    html`
      ${eyebrow("Signing and notarization")}
      ${heading(html`Certificates it finds.<br />${accent("Secrets it never sees.")}`)}

      <div class="duo">
        <article class="panel reveal">
          <span class="panel-icon" aria-hidden="true">${icons.shield}</span>
          <h3 class="panel-title">Signing that understands bundles</h3>
          <p class="panel-body">
            Give Parcel a team identifier and it discovers the right Developer ID certificates on its own.
            Bundles are signed depth-first so every seal is computed over content that is already signed,
            with the hardened runtime and a secure timestamp.
          </p>
          ${code({
            language: "parcel",
            source: `
[Signing]
Enabled=true
TeamID=ABCDE12345
`,
            copy: false,
          })}
          <p class="panel-note">
            Explicit <code>ApplicationIdentity</code> and <code>InstallerIdentity</code> overrides are there
            when a machine holds several certificates.
          </p>
        </article>

        <article class="panel reveal">
          <span class="panel-icon" aria-hidden="true">${icons.cloud}</span>
          <h3 class="panel-title">Credentials stay in the keychain</h3>
          <p class="panel-body">
            An app-specific password has no business in a file you commit. Store a profile once and the
            configuration only ever names it — <code>notarytool</code> prompts you directly, and Parcel
            never handles the secret.
          </p>
          ${code({ language: "bash", source: "parcel credentials add parcel-release", copy: true })}
          ${code({
            language: "parcel",
            source: `
[Notarization]
Enabled=true
Profile=parcel-release
`,
            copy: false,
          })}
        </article>
      </div>
    `,
  );
}
