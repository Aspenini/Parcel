/**
 * Progressive enhancement only. Everything on the page is readable and usable
 * with this script blocked; it adds motion, tab switching and copy buttons.
 */

const prefersReducedMotion = window.matchMedia("(prefers-reduced-motion: reduce)");

// MARK: Scroll reveal

/** Shows anything already on screen, without waiting for a callback. */
function revealInView(): void {
  for (const target of document.querySelectorAll<HTMLElement>(".reveal:not(.is-visible)")) {
    const rect = target.getBoundingClientRect();
    if (rect.top < window.innerHeight && rect.bottom > 0) target.classList.add("is-visible");
  }
}

function armReveals(): void {
  const targets = document.querySelectorAll<HTMLElement>(".reveal");

  if (prefersReducedMotion.matches || !("IntersectionObserver" in window)) {
    targets.forEach((target) => target.classList.add("is-visible"));
    return;
  }

  // Content in the first screenful should not have to wait for the observer to
  // deliver, which would otherwise show as a late flash on load.
  revealInView();
  window.addEventListener("load", revealInView, { once: true });

  const observer = new IntersectionObserver(
    (entries) => {
      for (const entry of entries) {
        if (!entry.isIntersecting) continue;
        entry.target.classList.add("is-visible");
        observer.unobserve(entry.target);
      }
    },
    { rootMargin: "0px 0px -12% 0px", threshold: 0.08 },
  );

  targets.forEach((target) => observer.observe(target));
}

// MARK: Header

function armHeader(): void {
  const nav = document.querySelector<HTMLElement>("[data-nav]");
  if (!nav) return;

  const update = (): void => {
    nav.classList.toggle("is-scrolled", window.scrollY > 8);
  };

  update();
  window.addEventListener("scroll", update, { passive: true });

  const toggle = document.querySelector<HTMLButtonElement>("[data-nav-toggle]");
  const drawer = document.querySelector<HTMLElement>("[data-nav-drawer]");

  if (toggle && drawer) {
    const setOpen = (open: boolean): void => {
      toggle.setAttribute("aria-expanded", String(open));
      nav.classList.toggle("is-open", open);
      drawer.toggleAttribute("hidden", !open);
    };

    toggle.addEventListener("click", () => {
      setOpen(toggle.getAttribute("aria-expanded") !== "true");
    });

    drawer.addEventListener("click", (event) => {
      if ((event.target as HTMLElement).closest("a")) setOpen(false);
    });

    document.addEventListener("keydown", (event) => {
      if (event.key === "Escape") setOpen(false);
    });
  }
}

/** Marks the navigation link for whichever section is currently in view. */
function armSectionSpy(): void {
  const links = Array.from(document.querySelectorAll<HTMLAnchorElement>(".nav-link[href^='#']"));
  if (links.length === 0 || !("IntersectionObserver" in window)) return;

  const byId = new Map<string, HTMLAnchorElement>();
  const sections: HTMLElement[] = [];

  for (const link of links) {
    const id = link.getAttribute("href")?.slice(1);
    if (!id) continue;
    const target = document.getElementById(id);
    if (!target) continue;
    byId.set(id, link);
    sections.push(target);
  }

  const visible = new Set<string>();

  const observer = new IntersectionObserver(
    (entries) => {
      for (const entry of entries) {
        if (entry.isIntersecting) visible.add(entry.target.id);
        else visible.delete(entry.target.id);
      }

      // The topmost visible section wins, which matches what the reader is
      // actually looking at while scrolling down.
      const current = sections.find((sectionElement) => visible.has(sectionElement.id));
      for (const [id, link] of byId) {
        link.classList.toggle("is-current", current?.id === id);
      }
    },
    { rootMargin: "-45% 0px -45% 0px" },
  );

  sections.forEach((sectionElement) => observer.observe(sectionElement));
}

// MARK: Tabs

function armTabs(): void {
  for (const group of document.querySelectorAll<HTMLElement>("[data-tabs]")) {
    const tabList = group.querySelector<HTMLElement>("[role='tablist']");
    if (!tabList) continue;

    const tabButtons = Array.from(tabList.querySelectorAll<HTMLButtonElement>("[role='tab']"));

    const select = (index: number, moveFocus: boolean): void => {
      tabButtons.forEach((tab, position) => {
        const selected = position === index;
        tab.setAttribute("aria-selected", String(selected));
        tab.tabIndex = selected ? 0 : -1;

        const panel = document.getElementById(tab.getAttribute("aria-controls") ?? "");
        panel?.toggleAttribute("hidden", !selected);
      });
      if (moveFocus) tabButtons[index]?.focus();
    };

    tabButtons.forEach((tab, index) => {
      tab.addEventListener("click", () => select(index, false));
    });

    tabList.addEventListener("keydown", (event) => {
      const current = tabButtons.findIndex((tab) => tab.getAttribute("aria-selected") === "true");
      if (current < 0) return;

      const step = event.key === "ArrowRight" ? 1 : event.key === "ArrowLeft" ? -1 : 0;
      if (step !== 0) {
        event.preventDefault();
        select((current + step + tabButtons.length) % tabButtons.length, true);
        return;
      }
      if (event.key === "Home") {
        event.preventDefault();
        select(0, true);
      }
      if (event.key === "End") {
        event.preventDefault();
        select(tabButtons.length - 1, true);
      }
    });
  }
}

// MARK: Copy buttons

function armCopyButtons(): void {
  for (const button of document.querySelectorAll<HTMLButtonElement>("[data-copy]")) {
    button.addEventListener("click", () => {
      const text = button.dataset["copy"];
      if (text === undefined) return;

      void navigator.clipboard
        .writeText(text)
        .then(() => {
          button.classList.add("is-copied");
          window.setTimeout(() => button.classList.remove("is-copied"), 1600);
        })
        .catch(() => {
          button.classList.add("is-failed");
          window.setTimeout(() => button.classList.remove("is-failed"), 1600);
        });
    });
  }
}

function start(): void {
  armReveals();
  armHeader();
  armSectionSpy();
  armTabs();
  armCopyButtons();
}

if (document.readyState === "loading") {
  document.addEventListener("DOMContentLoaded", start, { once: true });
} else {
  start();
}
