/** The page shell: head, chrome, and the assets the build produced. */

import { html, raw, render, type Html } from "./html.ts";
import { site } from "./site.ts";
import { footer, header } from "./sections/chrome.ts";

export type Assets = {
  readonly styles: string;
  readonly script: string;
};

/**
 * Runs before first paint so reveal animations and copy buttons are only armed
 * when scripting is actually available.
 */
const bootstrap = `document.documentElement.classList.add("js");`;

function structuredData(): string {
  return JSON.stringify({
    "@context": "https://schema.org",
    "@type": "SoftwareApplication",
    name: site.name,
    applicationCategory: "DeveloperApplication",
    operatingSystem: "macOS 13 or later",
    softwareVersion: site.version,
    description: site.description,
    url: site.url,
    codeRepository: site.repository,
    programmingLanguage: "Swift",
    offers: { "@type": "Offer", price: "0", priceCurrency: "USD" },
  });
}

export function page(assets: Assets, body: Html): string {
  const title = `${site.name} — ${site.tagline}`;

  return `<!doctype html>
<html lang="en">
${render(html`
  <head>
    <meta charset="utf-8" />
    <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover" />

    <title>${title}</title>
    <meta name="description" content="${site.description}" />
    <link rel="canonical" href="${site.url}" />

    <meta name="color-scheme" content="light dark" />
    <meta name="theme-color" content="${site.themeColor.light}" media="(prefers-color-scheme: light)" />
    <meta name="theme-color" content="${site.themeColor.dark}" media="(prefers-color-scheme: dark)" />

    <meta property="og:type" content="website" />
    <meta property="og:site_name" content="${site.name}" />
    <meta property="og:title" content="${title}" />
    <meta property="og:description" content="${site.description}" />
    <meta property="og:url" content="${site.url}" />
    <meta name="twitter:card" content="summary" />
    <meta name="twitter:title" content="${title}" />
    <meta name="twitter:description" content="${site.description}" />

    <link rel="icon" href="favicon.svg" type="image/svg+xml" />
    <link rel="stylesheet" href="${assets.styles}" />

    <script>
      ${raw(bootstrap)}
    </script>
    <script type="application/ld+json">
      ${raw(structuredData())}
    </script>
  </head>
`)}
<body>
${render(header())}
<main id="main">
${render(body)}
</main>
${render(footer())}
<script type="module" src="${assets.script}"></script>
</body>
</html>
`;
}

/** A standalone favicon drawn from the same glyph as the wordmark. */
export function favicon(): string {
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 28 28">
  <style>
    .glyph { stroke: #1d1d1f; }
    @media (prefers-color-scheme: dark) { .glyph { stroke: #f5f5f7; } }
  </style>
  <g class="glyph" fill="none" stroke-width="1.9" stroke-linejoin="round">
    <path d="M14 2.6 24.4 8v12L14 25.4 3.6 20V8z" />
    <path d="M3.6 8 14 13.4 24.4 8" />
    <path d="M14 13.4v12" />
  </g>
</svg>
`;
}
