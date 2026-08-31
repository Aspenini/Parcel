/** The page's frame: the translucent header and the footer. */

import { html, join, type Html } from "../html.ts";
import { navigation, site } from "../site.ts";

export function wordmark(): Html {
  return html`
    <svg class="wordmark-glyph" viewBox="0 0 28 28" fill="none" aria-hidden="true">
      <path
        d="M14 2.6 24.4 8v12L14 25.4 3.6 20V8z"
        stroke="currentColor"
        stroke-width="1.7"
        stroke-linejoin="round"
      />
      <path d="M3.6 8 14 13.4 24.4 8" stroke="currentColor" stroke-width="1.7" stroke-linejoin="round" />
      <path d="M14 13.4v12" stroke="currentColor" stroke-width="1.7" stroke-linejoin="round" />
    </svg>
  `;
}

export function header(): Html {
  return html`
    <a class="skip-link" href="#main">Skip to content</a>
    <header class="nav" id="nav" data-nav>
      <div class="nav-inner">
        <a class="nav-brand" href="#top" aria-label="${site.name} home">
          ${wordmark()}<span class="nav-brand-name">${site.name}</span>
        </a>

        <nav class="nav-links" aria-label="Sections">
          ${join(
            navigation.map((item) => html`<a class="nav-link" href="${item.href}">${item.label}</a>`),
          )}
        </nav>

        <div class="nav-actions">
          <a class="nav-link nav-link--strong" href="${site.repository}" target="_blank" rel="noreferrer">
            GitHub
          </a>
          <button class="nav-toggle" type="button" data-nav-toggle aria-expanded="false" aria-controls="nav-drawer">
            <span class="nav-toggle-bar"></span>
            <span class="nav-toggle-bar"></span>
            <span class="visually-hidden">Menu</span>
          </button>
        </div>
      </div>

      <div class="nav-drawer" id="nav-drawer" data-nav-drawer hidden>
        ${join(
          navigation.map((item) => html`<a class="nav-drawer-link" href="${item.href}">${item.label}</a>`),
        )}
        <a class="nav-drawer-link" href="${site.repository}" target="_blank" rel="noreferrer">GitHub</a>
      </div>
    </header>
  `;
}

export function footer(): Html {
  const columns = [
    {
      title: "Parcel",
      links: [
        { label: "Install", href: "#install" },
        { label: "Overview", href: "#overview" },
        { label: "Configuration", href: "#configuration" },
        { label: "Commands", href: "#commands" },
      ],
    },
    {
      title: "Release",
      links: [
        { label: "Signing", href: "#signing" },
        { label: "Notarization", href: "#signing" },
        { label: "Validation", href: "#validation" },
        { label: "Rust projects", href: "#rust" },
      ],
    },
    {
      title: "Source",
      links: [
        { label: "Repository", href: site.repository },
        { label: "Read me", href: `${site.repository}#readme` },
        { label: "Examples", href: `${site.repository}/tree/main/Examples` },
        { label: "cargo-parcel", href: `${site.repository}/tree/main/cargo-parcel` },
      ],
    },
  ] as const;

  return html`
    <footer class="footer">
      <div class="container">
        <div class="footer-grid">
          ${join(
            columns.map(
              (column) => html`
                <div class="footer-column">
                  <h2 class="footer-title">${column.title}</h2>
                  <ul class="footer-links">
                    ${join(
                      column.links.map(
                        (link) => html`
                          <li>
                            <a
                              href="${link.href}"
                              ${link.href.startsWith("http") ? html` target="_blank" rel="noreferrer"` : ""}
                              >${link.label}</a
                            >
                          </li>
                        `,
                      ),
                    )}
                  </ul>
                </div>
              `,
            ),
          )}
        </div>

        <div class="footer-base">
          <p class="footer-note">
            Parcel drives Apple's own packaging tools. It is not affiliated with or endorsed by Apple Inc.
          </p>
          <p class="footer-note footer-note--dim">
            ${site.name} ${site.version} · Written in Swift · Requires macOS 13 or later
          </p>
        </div>
      </div>
    </footer>
  `;
}
