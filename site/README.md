# parcel.aspenini.com

The Parcel website. A static page built with [Bun](https://bun.sh) and
TypeScript 7, deployed to GitHub Pages by
[`.github/workflows/pages.yml`](../.github/workflows/pages.yml) on every push to
`main` that touches this directory.

## Working on it

```bash
cd site
bun install
bun run serve
```

That builds into `dist/` and serves it at <http://localhost:4321>. Rebuild with
`bun run build` after a change; `bun run check` type-checks and builds, which is
exactly what CI runs.

| Script | What it does |
| --- | --- |
| `bun run build` | Render `dist/` |
| `bun run serve` | Build, then serve `dist/` on port 4321 (`PORT` overrides) |
| `bun run typecheck` | `tsc --noEmit` with TypeScript 7 |
| `bun run check` | Type-check, then build |

## How it is put together

Everything is rendered at build time. The published page ships no framework, no
hydration and no syntax-highlighting library — only a small progressive
enhancement script for scroll reveals, tab switching and copy buttons. With that
script blocked the page is still complete and readable.

```
site/
├── build.ts              Renders dist/, bundles the assets
└── src/
    ├── html.ts           Escaped-by-default tagged template for markup
    ├── highlight.ts      Build-time highlighting, and terminal transcripts
    ├── components.ts     Sections, windows, code blocks, tabs, cards, steps
    ├── icons.ts          SF-Symbols-style line icons
    ├── layout.ts         <head>, page shell, favicon
    ├── site.ts           Name, URLs, navigation — the single source of truth
    ├── sections/         The page, in reading order
    ├── client/main.ts    The progressive enhancement script
    └── styles/main.css   Tokens, layout, components, light and dark
```

`src/html.ts` escapes every interpolated string unless it is explicitly marked
as `Html`, so markup cannot be injected by accident.

## Deployment

The workflow builds with Bun, type-checks, and publishes `site/dist` with
`actions/deploy-pages`. Two things in the output matter to Pages:

- **`CNAME`** carries the custom domain (`parcel.aspenini.com`). GitHub clears
  the domain setting when a deployment arrives without it, so it is written on
  every build from `site.customDomain` in `src/site.ts`.
- **`.nojekyll`** stops Pages from running the output through Jekyll.
- **`install.sh`** is copied from the repository root so
  `https://parcel.aspenini.com/install.sh` is the script the homepage one-liner
  pipes to `sh`.

Changing the domain means editing `customDomain` and `url` in `src/site.ts`, and
pointing DNS at GitHub Pages.

## Repository settings

Pages must be set to **Build and deployment → Source → GitHub Actions** once, in
the repository's settings. Until then the workflow builds but the deployment
step fails.
