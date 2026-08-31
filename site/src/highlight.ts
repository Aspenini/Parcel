/**
 * Syntax highlighting for the handful of languages this site shows.
 *
 * A general highlighter would be far more code than the page needs, and would
 * have to be shipped to the browser. These run at build time and emit plain
 * spans, so the published page carries no highlighting code at all.
 */

import { escape, html, join, raw, type Html } from "./html.ts";

export type Language = "parcel" | "bash" | "toml" | "swift" | "plain";

type Token = { readonly kind: string; readonly text: string };

function span(kind: string, text: string): string {
  return kind === "plain" ? escape(text) : `<span class="t-${kind}">${escape(text)}</span>`;
}

function renderTokens(tokens: readonly Token[]): string {
  return tokens.map((token) => span(token.kind, token.text)).join("");
}

/** `.parcel` configuration: sections, keys, values and {Variables}. */
function highlightParcel(line: string): string {
  const trimmed = line.trimStart();

  if (trimmed.startsWith("#") || trimmed.startsWith(";")) {
    return span("comment", line);
  }

  const section = /^(\s*)(\[)([A-Za-z]+)(\s*)("[^"]*")?(\])(.*)$/.exec(line);
  if (section) {
    const [, indent, open, name, gap, label, close, rest] = section;
    return (
      escape(indent ?? "") +
      span("punct", open ?? "") +
      span("section", name ?? "") +
      escape(gap ?? "") +
      (label ? span("label", label) : "") +
      span("punct", close ?? "") +
      escape(rest ?? "")
    );
  }

  const pair = /^(\s*)([A-Za-z][A-Za-z0-9]*)(=)(.*)$/.exec(line);
  if (pair) {
    const [, indent, key, equals, value] = pair;
    return (
      escape(indent ?? "") +
      span("key", key ?? "") +
      span("punct", equals ?? "") +
      highlightValue(value ?? "")
    );
  }

  return escape(line);
}

/** Values are plain, except for `{Variable}` placeholders. */
function highlightValue(value: string): string {
  let out = "";
  let index = 0;
  const pattern = /\{[A-Za-z][A-Za-z0-9]*\}/g;
  let match = pattern.exec(value);

  while (match !== null) {
    out += span("value", value.slice(index, match.index));
    out += span("variable", match[0]);
    index = match.index + match[0].length;
    match = pattern.exec(value);
  }
  out += span("value", value.slice(index));
  return out;
}

/** Shell: the command name, its flags, and quoted arguments. */
function highlightBash(line: string): string {
  if (line.trimStart().startsWith("#")) return span("comment", line);

  const tokens: Token[] = [];
  const pattern = /(\s+)|("[^"]*"|'[^']*')|(--?[A-Za-z][\w-]*)|(\S+)/g;
  let isFirstWord = true;
  let match = pattern.exec(line);

  while (match !== null) {
    const [text, whitespace, quoted, flag, word] = match;
    if (whitespace !== undefined) {
      tokens.push({ kind: "plain", text });
    } else if (quoted !== undefined) {
      tokens.push({ kind: "string", text });
    } else if (flag !== undefined) {
      tokens.push({ kind: "flag", text });
    } else if (word !== undefined) {
      tokens.push({ kind: isFirstWord ? "command" : "plain", text });
      isFirstWord = false;
    }
    match = pattern.exec(line);
  }
  return renderTokens(tokens);
}

/** TOML, for the `Cargo.toml` examples. */
function highlightToml(line: string): string {
  if (line.trimStart().startsWith("#")) return span("comment", line);

  if (/^\s*\[/.test(line)) return span("section", line);

  const pair = /^(\s*)([\w.-]+)(\s*=\s*)(.*)$/.exec(line);
  if (pair) {
    const [, indent, key, equals, value] = pair;
    const kind = /^".*"$/.test(value ?? "") ? "string" : "value";
    return (
      escape(indent ?? "") + span("key", key ?? "") + span("punct", equals ?? "") + span(kind, value ?? "")
    );
  }
  return escape(line);
}

const swiftKeywords = new Set([
  "public", "internal", "private", "struct", "enum", "func", "let", "var", "if",
  "else", "guard", "return", "throws", "try", "case", "switch", "for", "in",
  "while", "import", "extension", "protocol", "class", "final", "static", "init",
  "throw", "defer", "where", "self", "nil", "true", "false",
]);

function highlightSwift(line: string): string {
  if (line.trimStart().startsWith("//")) return span("comment", line);

  const tokens: Token[] = [];
  const pattern = /(\s+)|("(?:[^"\\]|\\.)*")|([A-Za-z_]\w*)|(\d+)|([^\sA-Za-z_\d"]+)/g;
  let match = pattern.exec(line);

  while (match !== null) {
    const [text, whitespace, string, word, digits, punctuation] = match;
    if (whitespace !== undefined) tokens.push({ kind: "plain", text });
    else if (string !== undefined) tokens.push({ kind: "string", text });
    else if (word !== undefined) {
      tokens.push({ kind: swiftKeywords.has(word) ? "keyword" : /^[A-Z]/.test(word) ? "type" : "plain", text });
    } else if (digits !== undefined) tokens.push({ kind: "number", text });
    else if (punctuation !== undefined) tokens.push({ kind: "punct", text });
    match = pattern.exec(line);
  }
  return renderTokens(tokens);
}

const highlighters: Record<Language, (line: string) => string> = {
  parcel: highlightParcel,
  bash: highlightBash,
  toml: highlightToml,
  swift: highlightSwift,
  plain: escape,
};

export function highlight(source: string, language: Language): Html {
  const highlighter = highlighters[language];
  return raw(source.split("\n").map(highlighter).join("\n"));
}

// MARK: Terminal output

export type TerminalLine =
  | { readonly kind: "prompt"; readonly text: string }
  | { readonly kind: "ok"; readonly text: string }
  | { readonly kind: "warn"; readonly text: string }
  | { readonly kind: "error"; readonly text: string }
  | { readonly kind: "caution"; readonly text: string }
  | { readonly kind: "bold"; readonly text: string }
  | { readonly kind: "dim"; readonly text: string }
  | { readonly kind: "plain"; readonly text: string }
  | { readonly kind: "blank" };

/**
 * Terminal transcripts are described rather than parsed: the exact colouring
 * Parcel produces is known, so guessing at it from text would only lose detail.
 */
export function terminal(lines: readonly TerminalLine[]): Html {
  // Each line is its own block, so the spans are joined with nothing between
  // them: a literal newline inside the <pre> would add a second line box.
  return join(
    lines.map((line) => {
      if (line.kind === "blank") return html`<span class="tl-blank"> </span>`;
      if (line.kind === "prompt") {
        return html`<span class="tl-prompt"><span class="tl-sigil">$</span> ${line.text}</span>`;
      }
      // The mark belongs inside the indentation, the way the CLI prints it.
      if (line.kind === "ok" || line.kind === "warn") {
        const indent = /^ */.exec(line.text)?.[0] ?? "";
        const rest = line.text.slice(indent.length);
        const mark = line.kind === "ok" ? "✓" : "!";
        return html`<span class="tl-${line.kind}">${indent}<span class="tl-mark">${mark}</span> ${rest}</span>`;
      }
      if (line.kind === "error" || line.kind === "caution") {
        return html`<span class="tl-${line.kind}">${line.text}</span>`;
      }
      return html`<span class="tl-${line.kind}">${line.text}</span>`;
    }),
  );
}
