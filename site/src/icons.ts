/**
 * Line icons drawn in the style of SF Symbols: a 24-unit grid, 1.5-unit
 * strokes, round joins, no fills.
 */

import { html, raw, type Html } from "./html.ts";

function icon(paths: string): Html {
  return html`<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${raw(paths)}</svg>`;
}

export const icons = {
  app: icon(`
    <rect x="3" y="4" width="18" height="16" rx="3.2" />
    <path d="M3 8.5h18" />
    <circle cx="6.2" cy="6.25" r="0.55" fill="currentColor" stroke="none" />
    <circle cx="8.4" cy="6.25" r="0.55" fill="currentColor" stroke="none" />
  `),

  terminal: icon(`
    <rect x="3" y="4" width="18" height="16" rx="3.2" />
    <path d="M7.5 10.5l2.6 2.4-2.6 2.4" />
    <path d="M12.8 15.6h4" />
  `),

  layers: icon(`
    <path d="M12 3.4l8.2 4.3-8.2 4.3-8.2-4.3z" />
    <path d="M4.2 12.1l7.8 4.1 7.8-4.1" />
    <path d="M4.2 16.2l7.8 4.1 7.8-4.1" />
  `),

  daemon: icon(`
    <rect x="3.2" y="4.6" width="17.6" height="6" rx="2.2" />
    <rect x="3.2" y="13.4" width="17.6" height="6" rx="2.2" />
    <path d="M6.8 7.6h.01M6.8 16.4h.01" />
  `),

  box: icon(`
    <path d="M20.4 8.2v7.6a1.6 1.6 0 0 1-.85 1.41l-6.8 3.6a1.6 1.6 0 0 1-1.5 0l-6.8-3.6a1.6 1.6 0 0 1-.85-1.41V8.2" />
    <path d="M3.6 8.2l8.4-4.4 8.4 4.4-8.4 4.4z" />
    <path d="M12 12.6V20" />
  `),

  disk: icon(`
    <circle cx="12" cy="12" r="8.6" />
    <circle cx="12" cy="12" r="2.4" />
    <path d="M15.4 6.6l-2 3.6M8.6 17.4l2-3.6" />
  `),

  shield: icon(`
    <path d="M12 3.2l7 2.6v5.6c0 4-2.9 7.6-7 9.4-4.1-1.8-7-5.4-7-9.4V5.8z" />
    <path d="M9.1 12.1l2.1 2.1 3.9-4.1" />
  `),

  cloud: icon(`
    <path d="M7.4 18.4a4 4 0 0 1-.5-7.97 5.2 5.2 0 0 1 10.06-1.2A3.9 3.9 0 0 1 17.6 18.4z" />
    <path d="M9.8 14.3l1.8 1.8 3.2-3.5" />
  `),

  checklist: icon(`
    <path d="M4.4 7.1l1.5 1.5 2.7-2.9" />
    <path d="M4.4 16.1l1.5 1.5 2.7-2.9" />
    <path d="M11.6 7h8M11.6 16h8" />
  `),

  stethoscope: icon(`
    <path d="M6 3.6v4.9a4 4 0 0 0 8 0V3.6" />
    <path d="M4.4 3.6h3.2M12.4 3.6h3.2" />
    <path d="M10 12.4v2.1a4.4 4.4 0 0 0 8.8 0v-1.1" />
    <circle cx="18.8" cy="11.2" r="2" />
  `),

  wand: icon(`
    <path d="M5 19l9.4-9.4" />
    <path d="M15.4 4.2l.9 2.1 2.1.9-2.1.9-.9 2.1-.9-2.1-2.1-.9 2.1-.9z" />
    <path d="M6.6 4.4l.5 1.2 1.2.5-1.2.5-.5 1.2-.5-1.2-1.2-.5 1.2-.5z" />
  `),

  key: icon(`
    <circle cx="8.2" cy="12" r="3.6" />
    <path d="M11.8 12h8.4" />
    <path d="M17.6 12v3.1M20.2 12v2.2" />
  `),
} as const satisfies Record<string, Html>;
