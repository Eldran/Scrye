<!--
  Prepended to every release by .github/workflows/release.yml; GitHub's generated commit
  summary is appended underneath. Edit this file rather than the workflow YAML — install
  instructions change more often than build steps do.

  Keep it short. Someone reading this wants to know which file to click and what to
  expect on first launch; everything else belongs in the guide.

  Two double-brace placeholders are substituted when the release is drafted:

    {{REPO}}      this repository's URL
    {{VERSION}}   the tag, e.g. v1.0.0

  Use {{REPO}} for every link. Relative links do not reliably resolve on a release page the
  way they do in a README, because a release is rendered several path segments deep.
-->

## Download

| Platform | File | Then |
|---|---|---|
| **Windows 10/11 (x64)** | `Scrye-{{VERSION}}-win-x64.zip` | Unzip anywhere, run `Scrye.App.exe` |
| **Linux (x64)** | `Scrye-{{VERSION}}-linux-x64.tar.gz` | `tar -xzf` it, run `./Scrye.App` |
| **Mac (Apple silicon and Intel)** | `Scrye-{{VERSION}}-macos.dmg` | Open it, drag Scrye to Applications |

All of them are **self-contained** — no .NET install, no runtime, nothing to set up. Settings
and profiles are written to your user profile, not the program folder, so you can delete the
program to uninstall and keep them.

### First launch on Windows

Windows will show **"Windows protected your PC"**. These builds are not code-signed, and an
unsigned executable that no one has downloaded before always gets that screen. Click **More
info**, then **Run anyway**.

Every asset's SHA-256 is shown beside it below, and `SHA256SUMS.txt` has them all in one file
for `sha256sum -c`.

### First launch on Linux

Any desktop distro already has what Avalonia needs. A minimal or container image needs
`libx11-6`, `libice6`, `libsm6`, `libfontconfig1`, plus at least one monospaced font — the
font picker enumerates the monospaced fonts it can find and looks broken without any.

To get Scrye in your applications menu with its icon, run `sh install-desktop-entry.sh` in
the unpacked folder (`--remove` takes it away again).

### First launch on macOS

Open the `.dmg` and drag Scrye onto Applications. The app is not registered with Apple, so
macOS blocks it the first time:

1. Open Scrye. macOS says it could not check the app. Click **Done**, not *Move to Trash*.
2. Open **System Settings → Privacy & Security**, scroll down to the message about Scrye and
   click **Open Anyway**, then confirm.

You do this once per version you download. Scrye needs macOS 14 or newer.

The Mac build is new and has been used far less than the other two, so please open an issue
if something is off. Text-to-speech and saved auto-login passwords do not work on macOS yet.

## What's bundled

The plugins for [3Scapes](https://www.3scapes.org/) come with Scrye:

- **Getting around:** the 3S Map automapper, 3S Farmer, 3S Stepper, 3S Chaos Sea and
  3S Warfields.
- **Guild HUDs:** Bladesinger, Changeling, Cyborg, Elemental, Gentech, Juggernaut, Mage,
  Necromancer, Shaman and Viking, plus one for a hired mercenary.
- **Everyday:** 3S Chat, 3S Vitals, 3S Crafting, the 3S Compendium hunting log, 3S Corpses
  and 3S World Events.
- **For fun:** 3S Balatro, a table for the card game.

For [3K-3Kingdoms](https://3k.org/) there are Map 3K, Farmer 3K and Vitals 3K. The plugin list
folds away the ones for the MUD you are not on.

Plugins are **off until you turn them on, per character**, so if you play elsewhere they
simply sit there unused. New versions show up under **Plugins → Catalogue** between releases.
The [README]({{REPO}}#plugins) says more about them, and how to write your own.

## Getting started

Add a world, connect, and read [the guide]({{REPO}}/blob/main/docs/Scrye-Guide.md) when you
want triggers, aliases, profiles, plugins or the phone companion. Bug reports and questions
are welcome in [Issues]({{REPO}}/issues).
