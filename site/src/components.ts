/** Reusable pieces of the page. */

import { classes, html, join, raw, type Html, type Renderable } from "./html.ts";
import { highlight, terminal, type Language, type TerminalLine } from "./highlight.ts";

// MARK: Structure

export type SectionOptions = {
  readonly id?: string;
  readonly tone?: "light" | "muted" | "dark";
  readonly wide?: boolean;
  readonly className?: string;
};

export function section(options: SectionOptions, children: Renderable): Html {
  return html`
    <section
      ${options.id ? raw(`id="${options.id}"`) : ""}
      class="${classes("section", `section--${options.tone ?? "light"}`, options.className)}"
    >
      <div class="${classes("container", options.wide && "container--wide")}">${children}</div>
    </section>
  `;
}

export function eyebrow(text: string): Html {
  return html`<p class="eyebrow reveal">${text}</p>`;
}

export function heading(text: Renderable, level: 2 | 3 = 2): Html {
  return level === 2
    ? html`<h2 class="headline reveal">${text}</h2>`
    : html`<h3 class="subheadline reveal">${text}</h3>`;
}

export function lede(text: Renderable): Html {
  return html`<p class="lede reveal">${text}</p>`;
}

/** The accented half of a two-part headline. */
export function accent(text: Renderable): Html {
  return html`<span class="accent">${text}</span>`;
}

export type ButtonKind = "primary" | "secondary" | "link";

export function button(label: string, href: string, kind: ButtonKind = "primary"): Html {
  const isExternal = href.startsWith("http");
  const attributes = isExternal ? raw(' target="_blank" rel="noreferrer"') : raw("");

  if (kind === "link") {
    return html`<a class="text-link" href="${href}"${attributes}>${label}<span class="chevron" aria-hidden="true">›</span></a>`;
  }
  return html`<a class="button button--${kind}" href="${href}"${attributes}>${label}</a>`;
}

// MARK: Windows

export type WindowOptions = {
  readonly title?: string;
  readonly tone?: "dark" | "light";
  readonly className?: string;
  readonly floating?: boolean;
};

/** A macOS window frame: traffic lights, title bar, content. */
export function windowFrame(options: WindowOptions, children: Renderable): Html {
  return html`
    <div
      class="${classes(
        "window",
        `window--${options.tone ?? "dark"}`,
        options.floating && "window--floating",
        options.className,
      )}"
    >
      <div class="window-bar">
        <span class="window-lights" aria-hidden="true"><i></i><i></i><i></i></span>
        ${options.title ? html`<span class="window-title">${options.title}</span>` : ""}
      </div>
      <div class="window-body">${children}</div>
    </div>
  `;
}

// MARK: Code

export type CodeOptions = {
  readonly language: Language;
  readonly source: string;
  readonly fileName?: string;
  readonly copy?: boolean;
};

export function code(options: CodeOptions): Html {
  const source = options.source.replace(/^\n+|\n+$/g, "");
  return html`
    <div class="code">
      ${options.fileName
        ? html`<div class="code-head">
            <span class="code-name">${options.fileName}</span>
            ${options.copy === false ? "" : copyButton(source)}
          </div>`
        : options.copy === false
          ? ""
          : html`<div class="code-head code-head--bare">${copyButton(source)}</div>`}
      <pre class="code-body"><code data-language="${options.language}">${highlight(source, options.language)}</code></pre>
    </div>
  `;
}

function copyButton(source: string): Html {
  return html`
    <button class="copy" type="button" data-copy="${source}" aria-label="Copy to clipboard">
      <span class="copy-idle">Copy</span><span class="copy-done" aria-hidden="true">Copied</span>
    </button>
  `;
}

/** A single command, presented the way a marketing page presents one. */
export function commandLine(command: string): Html {
  return html`
    <div class="command reveal">
      <code class="command-text"><span class="command-sigil" aria-hidden="true">$</span>${command}</code>
      ${copyButton(command)}
    </div>
  `;
}

export function terminalWindow(
  options: WindowOptions,
  lines: readonly TerminalLine[],
): Html {
  return windowFrame(options, html`<pre class="terminal"><code>${terminal(lines)}</code></pre>`);
}

// MARK: Grids

export type Feature = {
  readonly icon: Html;
  readonly title: string;
  readonly body: string;
};

export function featureGrid(features: readonly Feature[]): Html {
  return html`
    <div class="grid grid--features">
      ${join(
        features.map(
          (feature) => html`
            <article class="card reveal">
              <span class="card-icon" aria-hidden="true">${feature.icon}</span>
              <h3 class="card-title">${feature.title}</h3>
              <p class="card-body">${feature.body}</p>
            </article>
          `,
        ),
      )}
    </div>
  `;
}

export type Step = {
  readonly title: string;
  readonly body: string;
};

/** The release flow, as a numbered vertical run of steps. */
export function steps(items: readonly Step[]): Html {
  return html`
    <ol class="steps">
      ${join(
        items.map(
          (step, index) => html`
            <li class="step reveal">
              <span class="step-index" aria-hidden="true">${String(index + 1).padStart(2, "0")}</span>
              <div class="step-text">
                <h3 class="step-title">${step.title}</h3>
                <p class="step-body">${step.body}</p>
              </div>
            </li>
          `,
        ),
      )}
    </ol>
  `;
}

// MARK: Tabs

export type Tab = {
  readonly id: string;
  readonly label: string;
  readonly panel: Html;
};

export function tabs(groupId: string, items: readonly Tab[]): Html {
  return html`
    <div class="tabs reveal" data-tabs="${groupId}">
      <div class="tablist" role="tablist" aria-label="Configuration examples">
        ${join(
          items.map(
            (tab, index) => html`
              <button
                class="tab"
                role="tab"
                type="button"
                id="${groupId}-tab-${tab.id}"
                aria-controls="${groupId}-panel-${tab.id}"
                aria-selected="${index === 0 ? "true" : "false"}"
                tabindex="${index === 0 ? "0" : "-1"}"
              >
                ${tab.label}
              </button>
            `,
          ),
        )}
      </div>
      ${join(
        items.map(
          (tab, index) => html`
            <div
              class="tabpanel"
              role="tabpanel"
              id="${groupId}-panel-${tab.id}"
              aria-labelledby="${groupId}-tab-${tab.id}"
              ${index === 0 ? raw("") : raw("hidden")}
            >
              ${tab.panel}
            </div>
          `,
        ),
      )}
    </div>
  `;
}
