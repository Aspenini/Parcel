/**
 * A very small typed HTML builder.
 *
 * Interpolated strings are escaped; anything already marked as `Html` passes
 * through untouched. That makes it impossible to accidentally inject unescaped
 * content while still composing markup naturally.
 */

declare const htmlBrand: unique symbol;

export type Html = { readonly [htmlBrand]: true; readonly value: string };

export type Renderable = Html | string | number | false | null | undefined | readonly Renderable[];

/** Marks a string as already-safe markup. */
export function raw(value: string): Html {
  return { value } as Html;
}

export function escape(value: string): string {
  return value
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&#39;");
}

function isHtml(value: unknown): value is Html {
  return typeof value === "object" && value !== null && "value" in value;
}

function resolve(value: Renderable): string {
  if (value === null || value === undefined || value === false) return "";
  if (Array.isArray(value)) return value.map(resolve).join("");
  if (isHtml(value)) return value.value;
  if (typeof value === "number") return String(value);
  return escape(value as string);
}

/** Tagged template producing escaped-by-default markup. */
export function html(strings: TemplateStringsArray, ...values: Renderable[]): Html {
  let out = strings[0] ?? "";
  for (let index = 0; index < values.length; index += 1) {
    out += resolve(values[index]!) + (strings[index + 1] ?? "");
  }
  return raw(out);
}

export function render(value: Renderable): string {
  return resolve(value);
}

/** Joins renderables with a separator, the way `Array.join` would. */
export function join(values: readonly Renderable[], separator: Renderable = ""): Html {
  const gap = resolve(separator);
  return raw(values.map(resolve).join(gap));
}

/** Builds a `class` attribute from conditional parts. */
export function classes(...parts: Array<string | false | null | undefined>): string {
  return parts.filter((part): part is string => Boolean(part)).join(" ");
}

/** A URL-safe fragment identifier derived from a heading. */
export function slug(text: string): string {
  return text
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, "-")
    .replace(/^-+|-+$/g, "");
}
