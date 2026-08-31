/**
 * Builds the static site into `dist/`.
 *
 * Everything is rendered at build time: the published page carries no framework,
 * no highlighting library and no hydration — only a small progressive-enhancement
 * script.
 */

import { copyFile, mkdir, rm, writeFile } from "node:fs/promises";
import { join } from "node:path";

import { favicon, page, type Assets } from "./src/layout.ts";
import { join as joinHtml, type Html } from "./src/html.ts";
import { site } from "./src/site.ts";
import { hero, payloads, replaces } from "./src/sections/opening.ts";
import { configuration, validation } from "./src/sections/authoring.ts";
import { outputs, pipeline, signing } from "./src/sections/release.ts";
import { closing, commandReference, rust } from "./src/sections/ecosystem.ts";

const root = import.meta.dir;
const outputDirectory = join(root, "dist");
const assetsDirectory = join(outputDirectory, "assets");

function body(): Html {
  return joinHtml([
    hero(),
    replaces(),
    payloads(),
    configuration(),
    outputs(),
    pipeline(),
    signing(),
    validation(),
    rust(),
    commandReference(),
    closing(),
  ]);
}

/** Bundles the client script and the stylesheet, both content-hashed. */
async function buildAssets(): Promise<Assets> {
  const result = await Bun.build({
    entrypoints: [join(root, "src/client/main.ts"), join(root, "src/styles/main.css")],
    outdir: assetsDirectory,
    naming: "[name]-[hash].[ext]",
    target: "browser",
    minify: true,
    sourcemap: "none",
  });

  if (!result.success) {
    for (const log of result.logs) console.error(log);
    throw new Error("Asset bundling failed.");
  }

  const find = (extension: string): string => {
    const artifact = result.outputs.find((output) => output.path.endsWith(extension));
    if (!artifact) throw new Error(`No ${extension} output was produced.`);
    return `assets/${artifact.path.split("/").pop()}`;
  };

  return { script: find(".js"), styles: find(".css") };
}

function sitemap(): string {
  const today = new Date().toISOString().slice(0, 10);
  return `<?xml version="1.0" encoding="UTF-8"?>
<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">
  <url>
    <loc>${site.url}</loc>
    <lastmod>${today}</lastmod>
  </url>
</urlset>
`;
}

function robots(): string {
  return `User-agent: *
Allow: /

Sitemap: ${site.url}sitemap.xml
`;
}

async function build(): Promise<void> {
  const started = performance.now();

  await rm(outputDirectory, { recursive: true, force: true });
  await mkdir(assetsDirectory, { recursive: true });

  const assets = await buildAssets();
  const html = page(assets, body());

  await Promise.all([
    writeFile(join(outputDirectory, "index.html"), html),
    writeFile(join(outputDirectory, "favicon.svg"), favicon()),
    writeFile(join(outputDirectory, "sitemap.xml"), sitemap()),
    writeFile(join(outputDirectory, "robots.txt"), robots()),
    // Tells GitHub Pages to publish the directory as-is rather than running Jekyll.
    writeFile(join(outputDirectory, ".nojekyll"), ""),
    // Keeps the custom domain configured across deployments.
    writeFile(join(outputDirectory, "CNAME"), `${site.customDomain}\n`),
    // The rustup-style installer advertised as `curl …/install.sh | sh`.
    copyFile(join(root, "..", "install.sh"), join(outputDirectory, "install.sh")),
  ]);

  const elapsed = (performance.now() - started).toFixed(0);
  const size = (html.length / 1024).toFixed(1);
  console.log(`built dist/ in ${elapsed}ms · index.html ${size} kB · ${assets.styles} · ${assets.script}`);
}

async function serve(): Promise<void> {
  await build();

  const server = Bun.serve({
    port: Number(Bun.env["PORT"] ?? 4321),
    async fetch(request) {
      const url = new URL(request.url);
      const path = url.pathname === "/" ? "/index.html" : url.pathname;
      const file = Bun.file(join(outputDirectory, path));
      if (await file.exists()) return new Response(file);
      return new Response("Not found", { status: 404 });
    },
  });

  console.log(`serving http://localhost:${server.port}`);
}

const wantsServe = Bun.argv.includes("--serve");
await (wantsServe ? serve() : build());
