/** Writing a configuration, and finding out what is wrong with it. */

import { html, type Html } from "../html.ts";
import { icons } from "../icons.ts";
import {
  accent,
  code,
  eyebrow,
  featureGrid,
  heading,
  lede,
  section,
  tabs,
  terminalWindow,
} from "../components.ts";
import type { TerminalLine } from "../highlight.ts";

const applicationConfig = `
[Package]
Name=Quark Downloader
Identifier=com.example.quark
Version=1.2.0
OutputDirectory=../dist

[Application]
Source=../build/Quark Downloader.app

[Files]
Source=../build/quark
Destination=/usr/local/bin/quark
Mode=755
Sign=true

[Signing]
Enabled=true
TeamID=ABCDE12345

[Notarization]
Enabled=true
Profile=parcel-release

[PKG]
Enabled=true

[DMG]
Enabled=true
Contents=PKG
VolumeName=Quark Downloader
`;

const toolConfig = `
[Package]
Name=MyTool
Identifier=com.example.mytool
Version=1.0.0

[Files]
Source=../build/mytool
Destination=/usr/local/bin/mytool
Mode=755
Sign=true

Source=../config/default.conf
Destination=/Library/Application Support/MyTool/default.conf
Mode=644

Source=../resources/*
Destination=/Library/Application Support/MyTool/Resources/

[Signing]
Enabled=true
TeamID=ABCDE12345

[PKG]
Enabled=true
`;

const diskImageConfig = `
[Package]
Name=MyApp
Identifier=com.example.myapp
Version=1.0.0

[Application]
Source=../build/MyApp.app

[PKG]
Enabled=false

[DMG]
Enabled=true
VolumeName=MyApp
Layout=DragToApplications
Background=resources/dmg-background.png
WindowWidth=720
WindowHeight=420
AppPosition=180,200
ApplicationsPosition=540,200
`;

const componentsConfig = `
[Component "Application"]
Source=../build/MyApp.app
Destination=/Applications/MyApp.app
Required=true

[Component "CLI"]
Source=../build/myapp
Destination=/usr/local/bin/myapp
Mode=755
Required=false
Default=true

[Component "Developer Tools"]
Source=../build/developer/*
Destination=/Library/Application Support/MyApp/Developer/
Required=false
Default=false

[Installer]
Welcome=resources/welcome.md
License=../LICENSE
Conclusion=resources/finished.md
`;

const checkTranscript: readonly TerminalLine[] = [
  { kind: "prompt", text: "parcel check release.parcel" },
  { kind: "blank" },
  { kind: "error", text: "error: release.parcel:7: Source '../build/mytool' does not exist." },
  { kind: "dim", text: "       hint: Paths are resolved relative to packaging." },
  { kind: "error", text: "error: release.parcel:8: Destination 'bin/mytool' is not an absolute install path." },
  { kind: "dim", text: "       hint: Install paths start at the root of the target volume." },
  { kind: "error", text: "error: release.parcel:9: Mode '99x' is not a valid octal permission." },
  { kind: "dim", text: "       hint: Use a value such as 755 or 644." },
  { kind: "error", text: "error: release.parcel:13: Destination '/usr/bin/quark' is inside /usr/bin/," },
  { kind: "error", text: "       which is protected by the system." },
  { kind: "dim", text: "       hint: Command-line tools normally install into /usr/local/bin." },
  { kind: "caution", text: "warning: release.parcel:24: TeamID 'SHORT' does not look like a team identifier." },
  { kind: "error", text: "error: release.parcel:28: [Notarization] is missing Profile." },
  { kind: "dim", text: "       hint: Create one with 'parcel credentials add <name>'." },
  { kind: "blank" },
  { kind: "error", text: "5 errors found." },
];

const doctorTranscript: readonly TerminalLine[] = [
  { kind: "prompt", text: "parcel doctor" },
  { kind: "blank" },
  { kind: "bold", text: "Parcel Doctor" },
  { kind: "blank" },
  { kind: "bold", text: "System" },
  { kind: "ok", text: "  Supported macOS version" },
  { kind: "ok", text: "  Xcode Command Line Tools" },
  { kind: "blank" },
  { kind: "bold", text: "Packaging" },
  { kind: "ok", text: "  pkgbuild" },
  { kind: "ok", text: "  productbuild" },
  { kind: "ok", text: "  hdiutil" },
  { kind: "blank" },
  { kind: "bold", text: "Signing" },
  { kind: "ok", text: "  codesign" },
  { kind: "ok", text: "  Developer ID Application" },
  { kind: "ok", text: "  Developer ID Installer" },
  { kind: "blank" },
  { kind: "bold", text: "Notarization" },
  { kind: "ok", text: "  notarytool" },
  { kind: "ok", text: "  stapler" },
  { kind: "blank" },
  { kind: "plain", text: "Parcel is ready." },
];

export function configuration(): Html {
  return section(
    { id: "configuration", tone: "muted" },
    html`
      ${eyebrow("Configuration")}
      ${heading(html`Readable at a glance.<br />${accent("Safe to commit.")}`)}
      ${lede(
        html`Configurations use the <code>.parcel</code> extension and live wherever you like — a project can
        hold as many as it has packaging targets. Paths resolve relative to the file itself, so a build
        behaves the same from any directory.`,
      )}

      ${tabs("config", [
        {
          id: "application",
          label: "Application",
          panel: code({
            language: "parcel",
            source: applicationConfig,
            fileName: "packaging/release.parcel",
          }),
        },
        {
          id: "tool",
          label: "Command-line tool",
          panel: code({ language: "parcel", source: toolConfig, fileName: "packaging/cli.parcel" }),
        },
        {
          id: "dmg",
          label: "Disk image",
          panel: code({ language: "parcel", source: diskImageConfig, fileName: "packaging/app-dmg.parcel" }),
        },
        {
          id: "components",
          label: "Components",
          panel: code({
            language: "parcel",
            source: componentsConfig,
            fileName: "packaging/full-installer.parcel",
          }),
        },
      ])}
    `,
  );
}

export function validation(): Html {
  return section(
    { id: "validation", tone: "light", wide: true },
    html`
      ${eyebrow("Validation")}
      ${heading(html`It tells you what is wrong.<br />${accent("All of it. At once.")}`)}
      ${lede(
        `Nothing is worse than a packaging error that only appears three minutes into a notarization
         submission. Parcel checks the whole configuration up front and reports every problem in file
         order, with the line that caused it and what to do about it.`,
      )}

      <div class="split reveal">
        ${terminalWindow({ title: "parcel check", tone: "dark" }, checkTranscript)}
        ${terminalWindow({ title: "parcel doctor", tone: "dark" }, doctorTranscript)}
      </div>

      ${featureGrid([
        {
          icon: icons.checklist,
          title: "Before anything runs",
          body: "Missing sources, relative destinations, duplicate install paths, invalid modes, malformed bundles and unreadable scripts — caught before a single file is staged.",
        },
        {
          icon: icons.shield,
          title: "System paths refused",
          body: "An install path under /System, /usr/bin or /usr/lib is an error, not a surprise at install time. Command-line tools belong in /usr/local/bin.",
        },
        {
          icon: icons.key,
          title: "Certificates checked early",
          body: "If signing is enabled, Parcel confirms the Developer ID certificates exist and match your team before it starts building.",
        },
        {
          icon: icons.stethoscope,
          title: "A doctor for the machine",
          body: "parcel doctor needs no project. It reports the toolchain, the certificates and the notarization tools, and says plainly what is missing.",
        },
      ])}
    `,
  );
}
