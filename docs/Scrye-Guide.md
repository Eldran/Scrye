**English** · [Svenska](Scrye-Guide.sv.md) · [Italiano](Scrye-Guide.it.md) — the translations cover the getting-started sections

# Scrye — User & Plugin Guide

Scrye is a cross‑platform MUD client (C# / .NET 10, Avalonia UI). It connects to text MUDs, renders their ANSI/MXP output, and gives you the usual automation — triggers, aliases, timers, macros, highlights — plus a profile system, themeable UI, capture panes, the MIP feed, a Lua/JavaScript **plugin** system that can add commands and live **HUD panels**, and a **mobile companion** that mirrors all of it to your phone.

This guide has two parts:

1. **Using Scrye** — for everyone.
2. **Writing plugins** — for plugin authors, with a full `scrye.*` API reference.

---

# Part 1 — Using Scrye

## Connecting to a world

A "world" is a MUD connection. You can connect two ways:

- **Quick connect** — type a host and port and go. This is session‑only: nothing is saved.
- **Saved profiles** — a world defined by a MUD, and optionally an Account and a Character under it. Saved worlds remember their settings and reconnect the same way each time. Select a node in the sidebar and press **Connect**, or just **double-click a character**.

Each connected world gets its own tab with an output pane and a command line.

When a world drops, Scrye retries on its own with growing pauses, and gives up after a while.
At any point while it is down a **⟳ Reconnect** button sits at the left of the bottom bar (or
type `.reconnect`): it connects again in the same tab, scrollback and all, and if it cannot,
says why. Double-clicking a character whose tab is already open goes to that tab — and, if it
has dropped, reconnects it with the profile as it is now, so a host or password you have fixed
since is the one used — rather than opening a second tab.

To stop the automatic retries, untick **Reconnect automatically when the connection drops**, under
the auto-login fields on the Connection tab of the profile. The tab then stays down until you press
Reconnect. Set on a MUD it covers its accounts and characters, unless one of them is set
differently. It takes hold in open tabs as soon as you save. On by default.

**Closing the tab or Scrye keeps the end of it too.** For a saved profile, your command history
(Up/Down) and the last 1000 lines of output, colours and all, are saved per character when you
disconnect or close the tab, and are back the next time you open that character, above an *end of
saved output* line. What you type at a password prompt is left out. Capture panes are not part of
it (3S Chat keeps its own — see `chat history`), and neither are quick connects. `.history off`
turns it off for the character and deletes what was saved.

**TLS** encrypts the connection and checks the server's certificate. A server that uses a
certificate of its own making fails that check; for one you know does, tick **Accept
self-signed** beside TLS (in a profile or in Quick Connect). It is off by default, because it
accepts an impostor's certificate just as happily. (Before 1.10.7 ticking TLS turned this on
too; a profile saved then still has it ticked, so it connects as it did until you untick it.)

**Delete** in the sidebar removes the selected MUD, account or character *and everything under
it* — every account, character, trigger, alias, timer and setting — so it asks twice: the first
press says what would go and turns the button into **Confirm delete**, and a second press
within eight seconds does it. Selecting something else, or waiting, puts it back.

**A "press Enter" before the login.** Some MUDs stop between their banner and the login prompt
and wait for Enter — 3Scapes prints `<Entering 3Scapes.  Enter your character name or press enter to continue>` there. Scrye presses it for
you, once per connection, and says so (`* connect: pressed Enter for you`). It only answers a
line that says Enter carries on — "press enter to continue", or a bare `[Hit return]` —
and only at the front door: after the first thing you type, the first auto-login reply, or sixty
lines of text, any later "press return" is yours to answer.

**A prompt that does not end its line.** Some MUDs send a prompt with neither a newline nor
the telnet GA/EOR marker that says "this is a prompt" (`What is your name: ` and a bare `> ` are
the usual ones). Scrye shows such a line once the server has been quiet for about a third of a
second, as a prompt, so triggers, auto-login and plugins see it straight away rather than when
the next text arrives. Only something that looks like a prompt — ending in `>`, `:`, `?`, `]`,
`)` or `#` — is shown early; half a sentence is never cut, and the line break the server sends
after the prompt does not add an empty line. On a MUD that does mark its prompts with GA/EOR
this steps aside.

**Text that runs into the prompt.** On the same MUDs, something that happens right behind a
command's output arrives before that third of a second is up and without a line break of its own:
`> Erm arrives, following Akida.` — one line, and no prompt for anything waiting on one. Text
that arrives behind a waiting bare `> ` now ends the prompt as its own line first, which is
exactly what you see when the quiet spell wins the race: `> ` as a prompt, then the text on its
own line, where triggers anchored at the start of a line find it. Only the bare `> ` is treated
this way (not `HP: 100 >`, not `>text`), and not on a MUD that marks its prompts with GA/EOR.

## The main window

- **Output pane** — the MUD's text, with ANSI colors, MXP links, and clickable command links. It has its own scrollback; scroll up to read history, and it snaps back to the bottom on new output.
  Each world's output and chat panes keep their place when you switch to another character's tab and back: at the newest line if that is where you were, or at the line you were reading if you had scrolled up (with the lines that came in meanwhile counted on the **▼ new lines** chip).
  Drag to select, then **Ctrl+C** or right-click to copy. The menu also offers **Copy as ANSI** and **Copy as HTML**, which keep the colours — useful for pasting a fight into a forum or a bug report. **Ctrl+A** selects the whole scrollback.
- **Command line** — type a command and press **Enter** to send it. Handy keys:
  - **Up / Down** — walk back and forth through the whole command history. The same command
    never comes up twice, however many times you ran it.
  - **Ctrl+Up / Alt+Up** (and Down) — the same walk, **filtered by what you have already
    typed**: type `vtrade `, hold Ctrl or Alt, and press Up, and you cycle only the vtrade
    commands. The filter is the text *before the caret*, so you can park mid-line and filter
    on a stem, and it is fixed when the walk starts — editing the box starts a fresh one.
    Alt+Up is MUSHclient's key for this; Ctrl+Up does the same thing.
  - **Tab** — complete the word under the caret from words seen in the output.
  - **PgUp / PgDown** — page through the scrollback. They work from anywhere in the window
    — the command line, the output pane, a HUD panel — so you never have to click into the
    output first. Inside a capture pane they page *that* pane, which keeps its own place.
    The exceptions are controls with pages of their own (a multi-line box, a list, the world
    tree) and the Settings/Edit-world overlays, which keep the keys while they are open.
    One line of overlap between pages; paging back to the bottom resumes following the
    newest lines.
  - **Ctrl+End** — back to live: the **▼ back to bottom** chip without the mouse. **Ctrl+Home**
    jumps to the oldest line kept. Like PgUp/PgDn they move the pane you are in, else this
    world's scrollback.
  - **Ctrl+F** — open the find bar to search the scrollback.
  - **Esc** — clear the input. Press it again on the empty line and you are back to live too.
  - Global Settings → Appearance has **Keep the last command in the input box**: after Enter
    the command stays put with its text selected, so Enter on its own repeats it and typing
    replaces it. Off by default — the box clears, as it always has.
  - **Pasting several lines** — paste text of more than one line and the lines are held, not
    sent: the output says how many, with the first and the last. **Enter** on an empty command
    line sends them, **Esc** drops them. They go out exactly as they are — no aliases, no `;`
    splitting, no `.` or `/` handling — which is what a whole note for a board wants. A
    one-line paste goes into the box as it always did.
- **Click almost anywhere and start typing.** The command line takes focus back after a click
  that had nothing better to do with it — the output, a HUD panel, a world tab. Controls that
  use the keyboard keep it: text boxes, buttons, the world list, scrollbars, and the output
  pane while a selection is up, so Ctrl+C still copies what you just dragged over. The
  **▼ back to bottom** chip is the exception among buttons — it hands the keyboard back,
  because "take me back to live" is the moment you want to be typing.
- **F11** — fullscreen on and off.
- **Ctrl+Tab** — switch to the next connected world tab; **Ctrl+Shift+Tab** to the previous
  one. Both wrap around, so with two characters connected either key flips between them. The
  world you land on has the keyboard, ready to type. (These two keys are the client's: a macro
  bound to Ctrl+Tab will not fire.)
- **Esc** in Settings, the profile editor or Quick Connect is **Cancel** (nothing is saved).
  **Enter** in Quick Connect connects. While one of them is open your macros are off, so typing
  in its fields only ever types.
- **Which Scrye, and is there a newer one.** The last line of the MUD list says which version
  you are running (`Scrye v1.9.1`). A few seconds after start Scrye asks GitHub whether a newer
  release is out, and if so a notice sits above the Settings button: *Scrye v1.9.2 is out* (hover
  it for the release note), with **Get it** (opens the release page in your browser), **Later**
  (hides it until the next start) and **Skip** (never mentions that version again — the next one
  still will be). Clicking the version line checks again on the spot and says what it found. It
  only ever reads one small file; nothing is downloaded or installed for you, and an offline
  start simply shows nothing.

## Several commands at once

A semicolon separates commands, so one line can be several:

```
vtrade refine smithy transfer all;vtrade refine smelter transfer all;vtrade refine all fill
```

Each part takes its own trip through the alias pipeline, so `n;gg;s` fires the `gg` alias in
the middle exactly as if you had typed it on its own. Spaces around a separator are trimmed
and a trailing `;` is ignored, so `n; s;` is just two commands.

To send a real semicolon, double it: `say I went there;; it was fun` goes out as one command
with one `;` in it.

Two things never split, because a semicolon already means something there: `/` script-console
lines, where `;` separates Lua statements, and `.walk`/`.seq` lines, where the sequence parser
owns it. Neither does anything a trigger, timer or plugin sends to the **World** — the
separator is for what a person types, and a plugin sending `say a;b` means one command. A rule
whose destination is **Client** is the one exception, and it splits only the template you
typed into the Send box, never text a wildcard carried in from the MUD (see *Reaching a plugin
from a rule*). Clickable links the *MUD* sends (MXP `<SEND>`) are taken literally, for the same
reason they never reach the script console: one click should be one command.

## Reaching a plugin from a rule

A trigger, alias or timer's **Send to** box picks where its text goes, and the choice that
matters here is **Client**.

**World** is the old behaviour: straight to the MUD, alias pipeline skipped. That is right for
`flee` and wrong for `cs pause`, because `cs pause` is a command the *chaos-sea plugin* answers
and 3Scapes has never heard of — sent to the world it comes back "Huh?".

**Client** runs the text the way a line you typed is run: plugin aliases first, then your own
aliases, then the MUD if nothing claimed it. So the whole pause-do-things-resume shape becomes
one rule:

```
Send to:  Client
Send:     cs pause;open cask;get all;cs resume
```

The semicolon splits it the same way it splits a typed line, and one command per line works too
— mix them freely. The split is applied to **what you wrote**, before `%1` and `${var}` are
filled in, so a semicolon that arrives inside a wildcard is part of the text and not a new
command. That matters on a trigger: the MUD authored the line your wildcards captured, and the
MUD does not get to turn one rule of yours into three commands.

Two things a Client send deliberately does *not* do. It does not touch the input box or the
command history — the box is yours. And it does not poke the **idle guard**: a rule firing is
not a person at the keyboard, which is the whole reason the guard can tell a bot from you.

If a rule ends up feeding itself — an alias whose command matches its own pattern — it stops
after five hops and says so in the output rather than looping. Five is well past anything you
would compose on purpose.

**Pausing inside a rule.** A `wait N` (or `pause N`, seconds, decimals allowed) as one of the
commands holds everything after it:

```
Send to:  Client
Send:     open cask;wait 2;get all from cask;close cask
```

`open cask` goes at once, the rest two seconds later, in order. It's the same word a sequence
uses, and it works in a **World** send too, one command per line. Waits add up along the way,
wildcards are filled in when the rule fires (not when the wait ends), and only a wait *you*
wrote counts — a `wait 2` that arrives inside `%1` is text. The delay runs on the rule
engine's own one‑second clock, so it never touches a walk or sequence in progress, and several
rules can be waiting at once. A trigger that pauses is still a trigger: it isn't stopped by
`.stop`, and it keeps going while the idle guard has the timers suspended, since it's the tail
of something that already fired rather than a thing that fires on its own.

### From a sequence

Sequence steps go straight to the wire, so every speedwalk you have written still behaves
exactly as it did. Prefix a step with `>` to send it through the client pipeline instead:

```
.walk >cs pause;open cask;get all;wait 2;>cs resume
```

Unprefixed steps are untouched, `wait N` still pauses (only when unprefixed — `>wait 2` asks
the client to run a command spelled `wait 2`), `>cs step x3` repeats, and `>>` is a literal `>`
for a MUD that wants one.

Macros already work this way and always have: a key binding goes through the same pipeline
typing does, so `F1 = cs pause` has never needed anything special.

## Client commands

A handful of commands are handled by Scrye itself rather than sent to the MUD. They all start
with a dot, and they're intercepted before plugins see them, so a plugin can't shadow one.

| Command | What it does |
|---|---|
| `.log` | **Start logging this session's output to a file.** Everything that appears in the output pane, as plain text. |
| `.log html` | Same, but a self-contained HTML file that keeps the colours. |
| `.log off` | Stop logging. A bare `.log` while already logging also stops it. |
| `.history` | Whether this character's commands and output are kept when the tab closes. `.history on` / `.history off` switches it (default on); off also deletes what was saved. |
| `.notes` | Open or close the [Notes pane](#notes). |
| `.note <text>` · `.noteall <text>` | Add a line to this character's notes, or to the ones all your characters on this MUD share. |
| `.walk north;north;east x3;wait 2` | Run an ad-hoc walk. `x3` repeats a step, `wait N` pauses. |
| `.seq <name>` | Run a saved sequence — or pick it from the **sequence strip** above the input line and press Run. |
| `.stop` · `.pause` · `.resume` | Control the running walk or sequence. The same three buttons appear in the sequence strip while one is running. |
| `.all <command>` | Send one command to **every** connected world. |
| `.idle` | Show or set the idle guard (`.idle on`, `.idle off`, `.idle 300`, `.idle 10m`). The **Idle** toggle in the bottom bar switches it; the command is how you set the limit. |
| `.antiidle` | Show or set the anti-idle (`.antiidle on`, `.antiidle off`, `.antiidle 180`, `.antiidle 3m`, `.antiidle away 30`, `.antiidle away off`). The **Anti-idle** toggle in the bottom bar switches it. |
| `.tts` | Toggle text-to-speech (Windows only). |
| `.ts` / `.timestamps` | Toggle the HH:mm:ss gutter in the output and capture panes (or the **⏱ Time** toggle in the bottom bar). |
| `.companion` | The mobile companion — see its own section below. |
| `.mip` | Audit the MIP feed for structural drift — see below. |
| `.mip fields` | List what this character actually receives — every field, key and frame type. |
| `.gmcp` | What the GMCP feed offers and what has arrived — see [Seeing what actually arrives](#seeing-what-actually-arrives--gmcp). |
| `.mxp` | Which MXP tags the server sends and which Scrye uses — see [Seeing what the server actually sends](#seeing-what-the-server-actually-sends--mxp). |
| `.profile` | Where the plugins' time goes — see [Where the time goes](#where-the-time-goes--profile). |
| `.import <file>` | Read a MUSHclient world file (`.mcl`) or exported plugin and say what would come across. Add `apply` to keep it. |
| `.reconnect` | Connect this world again now — after it dropped, while auto-reconnect is waiting, or to replace a connection that has gone strange. The **⟳ Reconnect** button at the left of the bottom bar does the same and shows whenever the world is down. |

### Bringing rules over from MUSHclient

`.import <path to a .mcl>` reads a MUSHclient world file and reports what it found, without
changing anything. Add `apply` to keep it:

```
.import C:\mush\worlds\3scapes.mcl
.import C:\mush\worlds\3scapes.mcl apply
```

Most of a hand-written rule set crosses unchanged — `match`, `regexp`, `sequence`, `group`,
`keep_evaluating`, `one_shot`, `repeat` and `omit_from_output` all mean the same thing in both clients,
MUSHclient's non-regex `*` and `?` wildcards are the ones Scrye already compiles, and `%1`–`%9`
in send text needs no rewriting. Triggers, aliases, interval timers, macros and variables all
come across, including MUSHclient's *Send to Execute* rules, which land on Scrye's **Client**
destination. Everything the file did not already put in a group is put in one named after the
file, so it is a single collapsed header in Settings and a single thing to delete if you change
your mind. Importing the same file twice updates its rules rather than doubling them.

What does **not** cross is listed, with the reason, rather than imported half-working:

- **Script rules.** The XML only names the function; the Lua lives in the plugin's `<script>`
  block and has to be ported by hand. A trigger that fires and does nothing is worse than a
  trigger you know is missing.
- **Time-of-day timers** — Scrye timers repeat on an interval.
- **Notepad, status-line and log-file destinations**, which Scrye has no equivalent for. A
  speedwalk send is skipped too, pointing you at `.walk` and sequences instead.

Three things are imported but flagged in the report: multi-line triggers (they come across
with their line count; Scrye fires one once, when the block's last line arrives, where
MUSHclient can fire it again while the block is still in its window), rules using `@variable`
expansion (converted for you: `@name` becomes `${name}` and `@!name` becomes `${!name}`, in the
pattern and in the send; check that the variables themselves came across), and regex rules with no `ignore_case` setting, which come across
case-sensitive because in this format an absent flag is a real answer. Colour triggers print
the colour they produced beside the number it came from, so you can check one against
MUSHclient's own swatch before keeping the rest.

Separately, anything starting with **`/`** is Lua rather than a MUD command — see
[The script console](#the-script-console).

Logs are written to the logs folder (`%APPDATA%/Scrye/logs`, or `~/.config/Scrye/logs` on
Linux and macOS). The log captures **displayed output only** — it is a transcript of what you
saw, so out-of-band protocol traffic like MIP and GMCP is not in it. Commands you send to the
MUD *are* recorded, as `> command` lines, the same way they are echoed to the screen; client
`.` commands and `/` script lines are not, because they never reach the session.

### Logging every session automatically

Rather than remembering `.log`, tick **Log every session** in a profile's settings (with
**as HTML** beside it if you want the colours kept). It's a normal cascade setting, so setting
it on a **Character** is what makes it per-character — and that's the useful place for it,
because the file is named after the character:

```
2026-08-14-Bjorn.log
2026-08-14-Bjorn-2.log     <- a second session the same day
2026-08-14-Freya.html
```

Date first, so a folder sorted by name is also sorted by day. A second session on the same day
gets `-2`, `-3` and so on rather than overwriting the first.

Two things it deliberately does: an **auto-reconnect keeps writing to the same file** instead of
starting a fragment per dropped connection, and **`.log off` stays off** for the rest of the
session — a blip on the link won't turn logging back on after you've explicitly stopped it.
A later `.log` re-arms both.

If the log can no longer be written — the disk filled up, the folder went away — it stops
itself and says so once (`[log] transcript stopped - could not write ...`), and the game goes on
showing as normal. `.log` starts a fresh one, and auto-log starts one on the next connect.

## The script console

Anything you type starting with **`/`** is run as Lua on this world's session loop instead of
being sent to the MUD. It's the quickest way to poke at a world without opening Settings:

```
/world.Send("look")
/world.Note("hello from Lua")
/world.SetVariable("tank", "Bjorn")
/world.AddAlias("greet", "hi *", "say hello %1")
```

The `world` table is small and deliberate — these eight functions, nothing else:

| Call | What it does |
|---|---|
| `world.Send(text)` | Send a command to the MUD, exactly as if you'd typed it. |
| `world.Note(text)` | Print a local line in the output pane. Never reaches the MUD. |
| `world.GetVariable(name)` | Read a variable; `nil` when unset. |
| `world.SetVariable(name, value)` | Write a variable. |
| `world.AddTrigger(name, pattern, send)` | Add a trigger that sends a command on a match. |
| `world.AddAlias(name, pattern, send)` | Add an alias. |
| `world.DeleteTrigger(name)` | Remove one by name; returns `true` if it existed. |
| `world.DeleteAlias(name)` | Same for aliases. |

Rules added this way are **session-only** — they vanish on restart. To keep one, put it in
Settings, where it becomes part of the profile cascade.

It runs on the session loop, so a script never executes concurrently with trigger processing,
and it's **sandboxed exactly like a plugin**: native Lua 5.4 with the standard library, but no
`io`, no `os.execute`, no `require`, no `load`, no `debug`. A runaway loop hits the same
dispatch budget a plugin does and is aborted rather than freezing the client.

> **This is the one privileged input.** A command from your phone can do everything else —
> walk a route, fire a sequence, send to the MUD — but `/` script is refused unless that
> device was explicitly granted scripting, which it is not by default. That's why it's the
> only prefix checked before anything is echoed: a rejected command leaves no trace of having
> half-run. If you're wondering why `.walk` isn't gated the same way, it's because a sequence
> is a command list this desktop already authored, whereas `/` is arbitrary code.

## Profiles and the cascade

Settings resolve through a four‑layer cascade, from most general to most specific:

**Global → MUD → Account → Character**

Deeper layers win for single values (theme, font), and collections (triggers, aliases, macros, variables) are merged across layers. This means you can set something once globally and override it for one character. The **Global** layer is edited in **Settings**; MUD/Account/Character layers are edited from the world/profile UI.

A MUD, account or character can't be created or renamed with a name that's already in use there
(an account and a character directly on the MUD share one set of names): Save says so and writes
nothing, rather than replacing the profile that has the name.

**Where a rule reaches.** Where you add a trigger, alias, timer, sequence or macro decides who
it runs for:

| Added in | Runs for |
|---|---|
| **Settings** (the Global layer) | every world — every character on every account and MUD |
| a MUD's **Edit** | everyone on that MUD |
| an account's **Edit** | every character in that account |
| a character's **Edit** | that character only |

**Only for — some characters, not all.** Every rule has an **Only for** box (macros have it as
the third box on their row). Leave it empty and the rule reaches everyone its layer does; type
character names, comma‑separated (`Eldran, Nille`), and it runs for those characters only. So a
trigger for two of your three characters goes on the account with *Only for: Eldran, Nille* —
one copy, not two. Names are matched case‑blind and whole. For everyone else the rule is simply
not there: it doesn't run, and it doesn't replace a same‑named rule from a shallower layer. A
tab connected from an account (or a bare MUD) rather than a character has nobody to match, so
narrowed rules stay off it. Under each rule list the editor names the characters its layer
reaches, so you can see what to type.

**Moving a rule.** Under each trigger, alias, timer and sequence list there is a **move to…**
picker and a **Move** button: pick a layer — Global, a MUD, an account or one character — and
press Move, and the selected rule leaves this list. Nothing is written until you **Save**: then the rule is added to its new
layer first, and this layer is saved without it, so it can never be lost on the way (if a save
fails part‑way you get a copy in both places, not none). **Cancel** puts it back. If the new
layer already has a rule with that name, the moved one becomes `name (2)`. Macros stay in
Settings — the profile editor has no Macros tab to show one moved elsewhere — so limit a macro
with its **Only for** box instead. Settings says at the top that everything in it applies to
every world.

## Automation

- **Triggers** — match lines of MUD output (plain text or regex) and react: send commands and/or run script. A trigger can send **multiple commands** — separate them so each goes on its own line.
- **Aliases** — match what *you* type and rewrite/act on it. A matching alias consumes your input.
- **Timers** — run on an interval.
- **Sequences** — a named list of commands you can fire together (e.g. a walk).
- **Highlights** — recolor matching text in the output without changing anything else.
- **Macros / keybindings** — bind a key (e.g. `F1`, `Ctrl+K`, `NumPad1`) to send a command or run an action. The numpad's operator keys are `NumPlus`, `NumMinus`, `NumMultiply`, `NumDivide` and `NumDecimal` (word names, since `+` and `-` separate the parts of a key like `Ctrl+K`). A key with no macro bound still types its character as usual. Macros fire from the command line and from the rest of the window, but **not while you are typing in another text box** — a plugin panel's input, a filter, a Settings field — so a bound numpad key types its digit there instead of walking you.
- **A time limit on your patterns.** A regular expression can be written so that it takes practically forever on some lines — `(a+)+$` is the classic, and it is easy to bring one in from MUSHclient without noticing. A trigger or alias whose pattern takes more than 250 ms on a line is skipped for that line (the rest still run), and Scrye says once which rule it was. Rewrite it; until then it simply never matches the lines it chokes on.

These are all editable in Settings (Global) or per world/character.

### Variables in a pattern

A trigger or alias pattern can name a variable, and the rule then follows whatever the
variable holds:

| Pattern | Send | |
|---|---|---|
| `${targ} arrives.` | `kill ${targ}` | attacks your current target, whoever that is |
| `rr ${tank}` | `rescue ${tank}` | an alias that only fires for the current tank |
| `${!friends} pokes you.` | `heal %0` | with `friends` set to `Eldran\|Bjorn` |

- **`${name}`** is the value matched **as plain text**. A target called `a.b*` matches
  `a.b*`, not "a, any character, b, anything". Wildcards keep their numbers: in
  `${targ} hits * for *.`, `%1` and `%2` are still the two stars.
- **`${!name}`** is the value read **as regex**, grouped, so a list like `Eldran|Bjorn` means
  "either of these names". Put it in brackets to capture which one matched:
  `^(${!friends}) pokes you\.$` gives you the name in `%1`.
- **An unset or empty variable matches nothing.** The rule stays quiet until the variable has
  a value. Matching an empty name would be worse: an unanchored regex `${targ} arrives` would
  fire for everyone the moment you cleared the target.
- **It changes straight away.** Set the variable from another trigger (*Send to: Variable*),
  from a script (`world.SetVariable`, `scrye.setVariable`) or in Settings, and the very next
  line is matched against the new value. Patterns are only recompiled when one of their own
  variables changes, so variables that change all the time (MIP's `hp`, MXP's `${mxp.hp}`)
  cost nothing to rules that don't use them.
- **A `${!list}` that isn't valid regex** (an unbalanced bracket, say) makes the rule match
  nothing. Scrye says so once in the output and the rule picks up again when the value is fixed.
- **Ignore case** covers the value too: `${targ}` set to `bob` matches `BOB arrives.`.
- A variable name starts with a letter or `_` and can contain letters, digits, `_` and `.`.
  Anything else after a `$` is left alone, so a regex `$` anchor, or `\${targ}` to match that
  text literally, still works.

The editor's **Test** box has no live variables, so there each `${name}` stands for any value,
and the result says so. Plugin triggers (`scrye.addTrigger`) don't expand variables in their
patterns: a plugin matches more widely and compares in its handler, and **Copy Lua** says this
in a note when you copy a rule that uses them.

### Triggers over several lines

A trigger can match a block of lines instead of one: a score screen, a two-line kill message,
a room description. Type the pattern on as many lines as the block has:

```
* dies.
You receive * gold.
```

and it matches those two lines when they arrive one after the other, with `%1` and `%2` taken
from either line. Wildcard patterns need nothing else. A **regex** can span lines with `\n`
(`^HP: (\d+)\nSP: (\d+)$`), and the number of `\n`s says how many lines it covers; the
**Lines** box beside *Regex* sets it by hand, for a pattern that should look further back than
its own lines, up to 50. Over several lines `^` and `$` match at the start and end of every
line, as they do in MUSHclient.

The block has to end on the line that just arrived, so a multi-line trigger fires **once**, as
the block's last line comes in, and not again while that block is still inside the window.
Gag, highlight and capture act on that last line only — the earlier ones are already on screen.
The **Test** box takes several lines for such a trigger; the last one is the newest.

### Firing for every match on a line

A trigger normally fires once per line, on its first match. Tick **Repeat on line** and it fires
once for **every** match, each time with that match's own wildcards — `(\w+) hits you` on
`Bob hits you. Ann hits you.` sends its command for Bob and then for Ann. Only the send (or the
variable, or the script) repeats: the line is captured, gagged, notified and sounded once, and
with highlighting each match is coloured. It is for **regex** triggers — a wildcard pattern
always spans the whole line, so it can match just once — and for single-line ones; a one-shot
fires on its first match only, and one line fires a trigger at most 50 times. MUSHclient's
*Repeat on same line* (`repeat="y"`) imports as this setting.

### Finding things in a long list

Every rule list in Settings and in a world's editor is **sorted A–Z** and has a **filter box** above it that matches on name, pattern and group as you type.

Triggers, aliases and timers also have a **Group** field, and the list draws one collapsible heading per group with the rules sorted inside it — click a heading to fold it away. Anything with no group set collects under *(no group)* at the bottom. Groups are just a label you choose, so use whatever divisions you actually think in: `combat`, `travel`, `guild`. They earn their keep twice over, because a plugin or script can switch a whole group on and off at once rather than hunting down each rule.

Two things worth knowing about the ordering. It is **display only** — the file keeps the order you added things in, and match order has never come from this list anyway: the engine sorts rules by their **Sequence** number (lower runs first), which is the field to reach for when one trigger genuinely has to beat another. And the list re-sorts when you *leave* a rule rather than as you type, so renaming something doesn't make it jump around under the cursor mid-edit.

### Moving a rule into a plugin — Copy Lua

Try a rule out in the editor first, then take it into a plugin without retyping it: select a
trigger, alias or timer and click **Copy Lua** under its list. The clipboard then holds the rule
as plugin code — `scrye.addTrigger{…}`, `scrye.addAlias{…}`, or `scrye.every(…)` (`scrye.after`
for a one-shot timer) — ready to paste into a plugin's `main.lua`.

The pattern, *Regex*, *Ignore case* and *Lines* carry straight over, and a send to the MUD
becomes `send = …`, which the plugin host expands exactly as a profile rule does (`%1`, `%0`,
`%<name>`, `${var}`). The other targets turn into a `run` function using the wildcards it is
handed: an echo becomes `scrye.print`, a variable `scrye.setVariable`, and a capture pane, sound
or notify their `scrye.capture`, `scrye.sound` and `scrye.notify` calls. Patterns go in long
brackets (`[[…]]`), so a regex keeps its backslashes as you typed them.

What a plugin rule cannot do is **said, not dropped**: a gag, a highlight, *Keep evaluating*,
*One-shot*, *Repeat on line*, a sequence other than 100 or a rule that is switched off each get a
`-- note:` line at the top, and a send to Scrye's own commands or a script function becomes a
comment where its code should go.

## Appearance

In **Settings → Appearance**:

- **Theme** — several dark/light color schemes with different accents. The game **output pane stays near‑black in every scheme** so the MUD's own colors always read correctly — even under Light. The **Void (black on black)** scheme takes that to its conclusion: pure-black output *and* pure-black panels, with the borders carrying the structure.
- **MUD colors (ANSI palette)** — choose how the MUD's ANSI color codes are painted:
  - **Modern (xterm)** — the softer xterm/VGA palette (default).
  - **MUSHclient (classic)** — MUSHclient's default palette (pure‑primary bright colors, olive yellow), if you want it to look exactly like MUSHclient. Applies to new output.
- **Font** — a dropdown of the **monospaced** fonts installed on your machine, with a live preview. MUD output needs a fixed‑width font so columns line up; the picker only lists monospaced fonts so you can't break alignment by accident. There's also an "Advanced" box for a custom comma‑separated fallback chain.
- **Font size**.

Scrye also lifts any near‑black text the MUD sends so it stays legible on the dark background — bright colors are left untouched.

## HUD panels

Plugins can contribute **HUD panels** — small floating widgets (status bars, gauges, maps, buttons) that sit over the output and stay in sync with game state. You can **drag panels** by their title to reposition them so they don't overlap, and **resize** them by dragging the grip in the bottom-right corner — a panel smaller than its content scrolls, and **double-clicking the grip** snaps it back to auto-size. Both dragging and resizing **snap to alignment** — the edges of the output area and the edges of the other panels — so stacks line up without pixel-hunting; **hold Alt** while dragging for free, pixel-exact placement. Positions and sizes are remembered per world.

### Books — several panels in one place

On a smaller screen the panels crowd each other. A **book** stacks several of them in one
place and shows one at a time, with a row of **tabs** under the title to flip between them —
the Viking panels in one book, the Farmer, Map and Vitals in another, say.

- **Make a book** by dragging a panel by its title and dropping it onto **another panel's
  title**: that panel's border lights up while the drop will take it. The two become a book,
  with the one you dropped on show. Drop more panels onto the book's title to add pages.
  Dropping anywhere else just moves the panel, as before.
- **Flip** by clicking a tab. The page opens where the book is, the size the book is.
- **Move, resize or roll up** the page on show and the whole book follows.
- **Take a page out** with the **⤴** next to its title; it's set down beside the book. A book
  left with one page goes back to being a single panel.
- **The pages keep running.** A page that isn't on show is only not drawn — the plugin, its
  values and its timers carry on, so it's up to date the moment you flip to it. A page whose
  plugin you turn off leaves the tabs and comes back into its book when you turn it on again.
- **A tab lights up** *(1.24)* when something happened on a page you can't see, if its plugin says
  so - 3S World Events does for a new event. It pulses for some ten seconds and stays lit until
  you flip to it. A rolled-up panel or book shows **new** on its title instead.
- A panel that has tabs of its own (Viking Status, the Farmer) keeps them inside its page.
- A plugin can keep its panel out of books with `solo = true`, for one that should always be in view.

Books are saved per world with the rest of the layout.

## Chat from your other worlds

With several worlds open, a tell to a character on one MUD is easy to miss while you're
playing another. Scrye relays it: a chat line from a world you're **not** looking at is drawn
in whichever tab **is** in front, prefixed with the world it came from.

```
[Aardwolf] Bob: you around?          <- a tell, from the Aardwolf tab
[Aardwolf/Guild] raid in 10          <- a channel, when you've asked for that channel
```

It also lands in the **Chats pane** (`3s-chat`) of the tab you're in, so it doesn't scroll away
in the middle of a fight — timestamped and labelled with the world it came from, alongside this
world's own chat.

By default only **tells** relay — channel chatter from a MUD you aren't reading is noise, but
a tell is worth interrupting you. To change it, set **Relay chat to the front tab** in the
world's settings: a comma-separated list of channel names (`Tell, Guild`), `*` for everything,
or `none` for nothing. It's a normal cascade setting, so putting it on the **Global** layer
sets the default for every world, and a single character can then override it.

It's a property of the world the chat comes *from* — "what may this world interrupt me with" —
not of the tab you happen to be in.

Three things it deliberately does not do:

- **You can't reply from the other tab.** What you type goes to the world you're in. Routing a
  reply somewhere else based on the last line you happened to see is how a private message
  ends up on the wrong MUD. Switch tabs to answer.
- **A relayed line is not MUD output.** It never reaches the current world's triggers or
  session transcript — a foreign line tripping a local trigger and firing automation would be a
  bad surprise, and your Aardwolf log should not contain 3Scapes chat. It reaches the Chats pane
  only because `3s-chat` asks for it explicitly, through a hook (`scrye.onRelay`) kept separate
  from the one carrying this world's own chat: the pane shows it, but it isn't notified a second
  time, isn't written to this world's chat log, and isn't replayed into this world's history
  next session.
- **Your own outgoing tells don't relay.** You know what you just sent.

## GMCP — structured data from the MUD

GMCP is out-of-band JSON: your vitals, who is attacking you, the room you are in, chat lines and
guild status, sent alongside the ordinary game text. None of it changes gameplay. Scrye
negotiates it automatically (telnet option 201) and there is nothing to turn on in the game.

**Subscribing is the part that matters**, and it is the part that is easy to get wrong. A server
that sends only the packages you asked for will send *nothing at all* to a client that agrees to
the option and then stays quiet — which looks exactly like a server that has no GMCP. So on
negotiation Scrye sends `Core.Hello` and then subscribes to the four roots 3Scapes publishes:

```
Core.Supports.Set ["Char 1","Room 1","Comm 1","Guild 1"]
```

Roots rather than exact package names, so a package added later starts arriving without a client
release. If no data has appeared a few seconds after subscribing, Scrye tries the bare
`Core.Supports` spelling once and says so in the output — 3Scapes' help text and the GMCP
specification name the mechanism slightly differently, and the retry turns a puzzling silence
into one line naming what happened.

### Seeing what actually arrives — `.gmcp`

| Command | What it does |
|---|---|
| `.gmcp` | Whether the option was negotiated, what was subscribed to, what the server answered with `Core.Supported`, and every package that has arrived with a count and a one-line sample. |
| `.gmcp <package>` | The whole of that package's last payload, pretty-printed. Case-insensitive, so `.gmcp char.vitals` is fine. |
| `.gmcp raw on` / `off` | Echo every message into the output as it lands. Noisy on purpose — this is the one to run for a few minutes the first time a feed goes live. |
| `.gmcp fields` | Write a markdown report into the log folder: every room you walked through and which area it was in, then every package with its fields, its raw payloads, and how many *different* ones it sent. The artefact worth keeping from a session — it says what the server actually sends, which is the only thing worth writing a plugin against. |
| `.gmcp new` | What is new since earlier sessions on this MUD: packages and fields never sent before, remembered fields that did not turn up this time, packages the server offers in `Core.Supported` that Scrye does not subscribe to, and offered ones that have not arrived. The same list opens the `.gmcp fields` report. |
| `.gmcp learn` | Teach the memory from the field reports already in the log folder — this world's (`gmcp-fields-<world>-*.md`), or `.gmcp learn all` for every report there, or `.gmcp learn <file>` for one. A memory started today then knows what every earlier capture saw, so the first "new" it reports is a real change. The log folder holds every MUD's reports, which is why plain `learn` reads only this world's. |
| `.gmcp watch on` / `off` | Whether GMCP notices appear in the output at all: the handshake line on connect, a package the server offers that Scrye does not subscribe to, and a new package or field the moment it arrives. **Off by default** — GMCP is for plugins, not for reading — and remembered per MUD. Off only quiets the notices: the memory still learns, and `.gmcp new` lists what changed. |
| `.gmcp mute <package>` / `unmute` | Quiet one package that changes too fast to be news — a system still being built on the live server. `.gmcp mute Craft.*` quiets a whole family, `.gmcp mute` alone lists what is muted, `.gmcp unmute *` clears them all. A muted package still reaches plugins and state and its fields are still remembered; only the "new field" notices and the raw echo skip it. Remembered per MUD. |

The three ways a feed can be silent — never negotiated, negotiated but never subscribed, and
subscribed but nothing has changed yet — look identical from the output pane and need different
fixes, so `.gmcp` names which one it is rather than making you guess.

Scrye also remembers the *shape* of the feed — every package and field path this MUD has sent,
kept between sessions in `%APPDATA%/Scrye/gmcp-shape/<host>.json`, one file per MUD for every
character on it. When the server adds something (a `production` field on `Guild.City`, a whole
`Room.Death` package) it is remembered, and with `.gmcp watch on` a line like
`GMCP: new field in Guild.City: production` appears as it lands, once. Numbers inside names
count as one field (`items[].name`, `hird_#`, `materials_g#c#`), and a room's exit names and the map legend's glyphs are data rather than fields, so
walking somewhere new does not raise a notice. The first session after the memory starts is the
baseline and says nothing — on that evening everything is new, so nothing is news. The server
offering a package outside the subscription (a new top-level group) is said the moment
`Core.Supported` lands, because such a package cannot arrive at all until Scrye asks for it.
Watch is off unless you turn it on, so none of this reaches the output of a player who only
wants GMCP for their plugins; `.gmcp new` shows the same list at any time.

### What it feeds

Every package lands in the **State** inspector under its own name (`char.vitals.hp`,
`room.info.area`), and the ones with a MIP equivalent are *also* copied onto the paths MIP
already feeds, so a HUD panel or a plugin written against `character.health.current` works from
either protocol without knowing which one it is talking to:

| GMCP | also lands at |
|---|---|
| `Char.Vitals` hp / maxhp / sp / maxsp | `character.health.current` / `.max`, `character.spell.current` / `.max` |
| `Char.Vitals` enc / coffin / coffin_max | `character.encumbrance`, `character.coffin.current` / `.max` *(no MIP equivalent)* |
| `Char.Combat` attacker / attacker_hp / rounds | `enemy.name`, `enemy.health`, `combat.round` |
| `Char.Combat` target | `combat.target` *(no MIP equivalent)* |
| `Room.Info` num / name / area | `room.num` / `.name` / `.area` |
| `Room.Info` exits | `room.exits` — the plain list, `"e,w"` |

`Room.Contents`, `Room.Map`, `Comm.Channel.Text` and the `Guild.*` packages have no MIP
counterpart and stay on their own paths; plugins read them with `scrye.onGmcp("Room.Contents",
fn)` or from the state tree.

Two things worth knowing, both from 3Scapes' own help: packages flow **only while subscribed**
and **only when their values change**, and the Room packages are sent when you *enter* a room —
`look` does not resend them. A quiet feed is often just a quiet moment.

**How a payload lands in the tree depends on the package's shape**, and `.gmcp` tags each
package with the rule it is under:

- *whole* (untagged) — every payload is the whole object, so a field it does not carry is removed.
  `Char.Vitals`, `Char.Combat`, `Room.Info`.
- *paged* — the package has sent `pages`; nothing is ever removed, because "not in this
  payload" means "on another page". Every `Guild.*` list.
- *snapshot/delta* — the package has sent `full`; a payload **with** `full` replaces the tree,
  one without it merges. `Merc.*`, `Mud.Status`, `Guild.Market` — and `Room.Contents`, which
  sends `full` every time, so an empty room still clears the last one's items.

The rule is learned from what the package has sent, never assumed, so a package that has only
ever sent deltas is treated as whole.

**The reboot countdown.** `Mud.Status` (subscribed as `"Mud 1"`) carries the server's uptime
and seconds to the next reboot, refreshed about every two minutes. Scrye shows it in the status
bar under the command line — `● Goran: Connected · reboot in 9d 3h`, hover for how long the MUD has been up — counting down between refreshes, and at thirty minutes and again at
five it says so in the output *and* notifies (so it reaches the phone): a reboot cuts off
exactly the unattended runs a notification exists for. Logging in already inside a mark shows
the countdown without a toast.

### The feed as it actually is

Captured from a live session rather than read off the help text, because two of these are not
what the help text implies.

**`Room.Info.exits` is an object, not a string** — direction to *destination room number*:

```json
{ "num": 3872, "name": "On the outer wall", "area": "Angarboda",
  "exits": { "w": 3873, "e": 0 } }
```

That is the map graph handed over, edge by edge, which is a great deal more than the room
header ever gave. A destination of `0` still means the exit is there; the server is just not
saying where it leads, which is precisely the frontier a mapper wants to walk to. Destinations
live at `room.info.exits.<dir>` and are cleared when you leave; `room.exits` is the compact
list, in compass order.

**Not every key is a compass point, and two of them can lead to the same place.** `in`, `out`
and `enter` all turn up as exits — the gatehouse of Midgard reports
`{"nw": 50940, "sw": 50943, "in": 50943}`, where `in` goes exactly where southwest goes.
`room.exits` lists the compass points first, in compass order, then everything else
alphabetically: `sw,nw,in`.

**An empty `exits` does not mean a dead end.** Hidden exits are not included, so a room whose
exits are all hidden reports `{}` — Da Void does, and you can walk straight through it. There is
no way to learn those but to try them. Treat `{}` as "nothing to tell you", never as "nowhere
to go".

**`"Unknown"` is an answer, not a gap.** It is what the connective parts of the world report:
the realm between named areas, and the main town. In a walk across six areas, 25 of 40 rooms
came back that way. So it is worth showing — "you are out in the realm" is real information —
but it is shared by a great many rooms that have nothing to do with each other, so it can label
a room and can never key one. `num` is the identity.

One more, from the Sea of Chaos: an exit can point at **the room you are standing in**
(`{"num": 60494, "exits": {"n": 0, "e": 60494}}`). The sea is generated fresh each time and is a
fair worst case rather than a typical room — the bundled chaos-sea bot maps it by dead reckoning
for that reason and needs none of this — but a general mapper has to survive it.

### If you are building a mapper

Four rules, learned the hard way rather than read off the help text:

1. **Key on `num`.** Not the name (rooms share them — three "Mithil Stonedown Home" in one
   village) and not the area (`"Unknown"` covers half the world).
2. **A compass exit reverses; a special one does not.** North out is south back, almost
   always. `in` need not come back as `out`, and `enter` need not come back at all — record
   those one way and learn the return by walking it.
3. **`{}` means "find out yourself".** Absent exits are hidden, not missing.
4. **Two exits can share a destination, and an exit can point at its own room.** Neither is an
   error to be corrected.

`room.exits` lists the compass points first for exactly reason 2: those are the ones you may
reason about in both directions, and the rest are the ones you may not.

**`Comm.Channel.Text` carries more than the three documented fields, and not always the same
ones.** A tell you sent:

```json
{ "channel": "tell", "talker": "Lobo", "text": "ahh ok fattar",
  "prefix": "You tell Rocky:", "outgoing": 1, "targets": ["Rocky"] }
```

A channel line you received:

```json
{ "channel": "ctell", "talker": "Kimura", "text": "has reconnected.",
  "prefix": "[Corp Notify] Kimura" }
```

Only `channel`, `talker` and `text` can be relied on. The rest follow the kind of line rather
than appearing at random: `targets` is there when the line was aimed at somebody — a tell is
between two characters — and absent on a public channel like `ctell`, which has no one
recipient. `outgoing` marks lines you sent. `prefix` is the rendered line-opener and is missing
on a soul, which is its own message rather than something somebody said:

```json
{ "channel": "soul", "talker": "Ulfr", "text": "Ketilsson nods with clear respect." }
```

Between them that is enough to route and re-render chat without touching the text stream — as
long as nothing assumes a field it has not checked for.

`Room.Contents` carries a `full` flag beside its `items`, each of which has a `type`
(`"item"` or `"monster"`), a `name` and a `count`. An empty room sends `"items": []`, which has
no leaves at all — so there is no `room.contents.items` in the state tree to read, and the
previous room's contents are cleared rather than left behind.

`Room.Map` comes as `kind:"compass"` below cartography skill 1 and as `kind:"los"` once the
skill is trained. `w` and `h` give the grid's size and **`h` varies room by room** — from a
single row in a closed space to nine in the open. `up`, `down` and `enter` are flags for this
room rather than the map: `enter: 1` alongside an `enter` exit, `down: 1` alongside a `v` glyph.

**`Core.Supported` arrives twice, and the first one is every package at `0`.** The server
answers once before your subscription lands — "subscribed to nothing" — and again after it, with
each package at `1`. `.gmcp` calls it out if the *latest* answer is all zeros, because that is
what a subscription that did not take looks like, and from the output pane it is
indistinguishable from a server that has no GMCP at all.

**A monster's name is not spelled the same in every package.** `Room.Contents` gives
`"A misfigured thing {somewhat chaotic}"` and `Char.Combat` gives the same creature as
`"a misfigured thing {somewhat chaotic}"`. Match them case-insensitively, and strip the
`{…}` qualifier before putting a name in a command.

The `Guild.*` packages are advertised in `Core.Supported` for every character, but four captures
across two different guilds — including one of nearly two hours and ten thousand messages — saw
**no `Guild.*` message at all**. Treat them as announced but not yet flowing, and keep reading
guild state from MIP until one turns up.

Guild *notices* do arrive, though, as ordinary chat on their own channel:

```json
{ "channel": "vnotify", "talker": "Skadi", "prefix": "-~* Viking Notify *~-",
  "text": "Skadi has committed 9 hirdmadrs to patrol (auto-patrol)." }
```

So a guild plugin can follow what the guild is doing through `Comm.Channel.Text` today, even
with `Guild.*` silent.

**Reading a capture.** A package's message count is not the number of *things* it told you:
`Room.Info` announcing 534 times across a long walk is a few hundred rooms, most of them
announced more than once. The report counts both — "534 message(s), 187 of them different" —
and opens with the rooms it named, grouped by area, because on a capture taken to find out where
you have been that is the answer and the last payload is not.

**On volume.** In that same session `Char.Combat` was 5,769 messages and `Char.Vitals` 2,989 —
between them 84% of everything that arrived, against 534 for `Room.Info`. Whatever a plugin
hangs off `scrye.onGmcp("Char.Combat", …)` runs about once a second while you are fighting, so
keep it to reading a field and setting a flag, and do the thinking somewhere less busy.

**A value above its maximum is normal, not a glitch, and it can stay that way for good.**
A wiz boost puts you over your ceiling and drains back down as you spend it. A guild change can
strand you there permanently: spell points earned in a guild that used them, carried into one
whose abilities do not, have nothing to spend them on — a capture showed `sp` 4885 against a
`maxsp` of 53 for exactly that reason. So `cur <= max` is not a rule on any field, and "it will
even out shortly" is not a safe assumption either.

Scrye carries both numbers across unchanged. The bundled `progress` and `gauge` widgets show the
true reading in their caption — `315/45` — and draw the bar full rather than overflowing it. If
you compute a percentage yourself, clamp it: `math.min(cur / max, 1)`. And a maximum of **zero**
is a real reading too — a character with no morgue coffin reports `0/0` — so guard the divisor
rather than the numbers.

### Field paths vs state paths

`.gmcp fields` prints two columns for each field, because they are not the same string. The
**field** column is the server's own spelling, which is what would show you a `maxHP` where you
expected `maxhp`. The **state path** column is what you type into `scrye.getState`: the state
tree lowercases every key and numbers array elements with a dot, so `Room.Contents`'s
`items[0].name` is read as `room.contents.items.0.name`.

### Turning it off

Per world, in the world editor (**GMCP**, on by default). It is worth having the switch on
3Scapes specifically: GMCP and MIP carry much the same data, and turning one off is how you find
out which one a panel or a plugin is actually being driven by.

## MXP — what the server can do

MXP is markup a MUD can send inline: clickable commands, links, colours, and a few things that
reach further into the client. Scrye turns it on only when the MUD negotiates it (telnet option
91), so nothing changes on a MUD that doesn't use it. When it does, the output says
`[MXP] enabled` as you connect.

**3Scapes and 3Kingdoms are Pueblo worlds.** They complete the telnet negotiation and then send
plain text anyway; what actually switches their markup on is the older Pueblo handshake — the
server prints `This world is Pueblo 1.10 enhanced.` at connect and emits links only to a client
that answers `PUEBLOCLIENT 1.10`. Scrye answers it (the output says
`[MXP] Pueblo world - answered PUEBLOCLIENT 1.10, markup on`) and from then on honours every
tag: Pueblo predates MXP's secure/open line modes, so there is no such thing as an untrusted line
in it — the server is responsible for escaping what players say. Pueblo's own vocabulary is
handled alongside MXP's: `<A xch_cmd="north">` is a command link, `<IMG xch_mode=html>` a mode
switch, `<P>` a paragraph break, `<xch_mudtext>` a wrapper with nothing to draw.

### Seeing what the server actually sends — `.mxp`

| Command | What it does |
|---|---|
| `.mxp` | Whether MXP is on for this world, whether the server negotiated it, and every tag it has sent — with a count, whether it arrived on a secure line, and whether Scrye acted on it or stripped it. |
| `.mxp raw on` / `off` | Echo every tag into the output as it arrives. |
| `.mxp bytes on` / `off` | Echo the wire itself: every inbound chunk as `[bytes <]` and every telnet reply Scrye sends as `[bytes >]`, telnet commands by name, `ESC` as `\e`. The witness that settles "negotiated but nothing arrives" — it is how the Pueblo handshake above was found. |

Three kinds of silence look identical in the output pane and mean completely different things,
so the report names which one you have: MXP **turned off** for this world (the option was
refused, and nothing you see says anything about the server), **negotiated but quiet** (the
server can, and has not yet — MXP rides in the ordinary text, so look at a room with exits), and
**not negotiated at all**.

The column worth reading is the last one. Markup a client does not implement is stripped
silently — which is the right thing to do with it, and which also means "the server sends
something we ignore" reads exactly like "the server sends nothing". Each stripped tag is
something the MUD is offering that you are not getting.

The other column that earns its place is secure/open. A `<SEND>` on an ordinary line is ignored
by design (see below), so a server that never marks its lines secure produces a stream full of
link tags and not one clickable link — which looks like a broken client and is not.

The whole design rests on **secure mode**. A MUD marks a line secure before sending anything
powerful; on an ordinary line those tags are ignored. That's what stops another player's `say`
from containing a clickable "quit" — Scrye refuses to make a link out of markup the server
didn't vouch for, and in *locked* mode it doesn't even look for tags.

| What the MUD sends | What you get |
|---|---|
| `<SEND href="kill troll" hint="attack it">troll</SEND>` | **Click the word** to send the command; the hint shows as a tooltip. With `PROMPT`, it goes into your input box instead of being sent. |
| `<A href="https://…">site</A>` | A link that opens in your browser. |
| `<B> <I> <U> <S>` | Bold, italic, underline, strikethrough. |
| `<COLOR fore back>`, `<FONT color=>` | Inline colour, independent of ANSI. |
| `<VAR hp>85</VAR>` | Sets **`${mxp.hp}`** — usable in triggers, aliases, timers and HUD panels. |
| `<DEST chat>…</DEST>` | Routes those lines into the **capture pane** named `chat`, exactly as a trigger's capture would. |
| `<GAUGE hp max=maxhp caption="Health">` | Publishes `mxp.gauge.hp.value` / `.max` / `.caption` to the state store, so a HUD gauge or `scrye.watch` can bind it. |
| `<!ENTITY …>` and `<!ELEMENT …>` | The MUD's own shorthand, expanded to the tags above. |

**Server variables are namespaced.** A `<VAR hp>` becomes `${mxp.hp}`, never `${hp}`. A MUD
cannot redefine a variable your own aliases depend on — if you set `targ` with an alias, no
server can touch it.

`<IMAGE>` and `<SOUND>` are deliberately not supported: both mean fetching or playing something a
remote server names, which is a poor trade in a text client. MSP already covers sound.

If you write MUD code and want to add MXP to your game, two things matter more than the tag list.
Emit `<SEND>` **inline** rather than defining custom elements — Scrye supports definitions, but
support varies across clients. And **escape anything a player can influence** (`&` `<` `>` become
`&amp;` `&lt;` `&gt;`), or a player-chosen name becomes markup on someone else's screen.

## Capture panes

A **capture pane** is a separate scrolling pane that collects specific lines — for example, all chat channels and tells routed into one "Chats" pane. Plugins (and triggers) can route lines into named panes. Show and hide the pane areas — above and below the output — with the **Panes** toggle in the bottom bar.

Panes appear on their own. A plugin that captures into one declares it in its manifest, so enabling the plugin creates the pane there and then — you don't have to open the Panes area and wait for something to arrive. A pane a trigger routes into is created the first time a line lands in it. Either way the layout is remembered per world, so it comes back where you left it.

**Close a pane and it stays closed** — including across restarts, even if a plugin declares it. It only returns if a line is actually routed into it, at which point there's something in it worth reading.

**Right-click a pane's tab** for the things you can't do any other way:

- **Move to top** / **Move to bottom** / **Move to right side** — dock the pane above the output, along the bottom, or down the right edge. The top area appears when a pane is moved there (and goes when the last one leaves); drag the line between it and the output to make it taller or shorter.
- **Float as window** — pop it out into its own window, handy on a second monitor.
- **Close pane**.

**A ⚙ on a pane's tab** opens the settings of the plugin that fills it — for Chats, the channels and
their colours. Click it again, or **✕**, to close them.

Closing a floated pane's window puts it back where it was docked before (top, bottom or right).

## Notes

**Notes** in the bottom bar (or `.notes`) opens a pane you type in yourself. It has two pages: one for
the character, and **Shared**, which all your characters on the same MUD see, also while several are
logged in. A quick connect has the shared page only.

- It is **saved as you go**, about a second after a change, and when the tab closes.
- `.note <text>` adds a line to the character's page from the command line, `.noteall <text>` to the
  shared one. The pane does not have to be open.
- **From the output or a capture pane:** right-click and pick *Add … to Keyser's notes* or *… to the
  shared notes*. It takes what you have marked, or the line you clicked when nothing is.
- **Right-click in the notes** to send to the MUD: the marked lines, or the line the caret is on. They go as they
  are, with no aliases and no `;` splitting, like a paste of several lines.
- Right-click the **Notes** tab to dock it at the top, bottom or right, or to float it. It comes back
  where you left it.

The pages are plain text files (see [Where files live](#where-files-live)) that you can also edit in
another program. If a page is changed there and here at once, Scrye keeps yours, puts the other version
beside it as *Keyser (changed elsewhere …).txt* and tells you.

## Plugins

Plugins add commands and HUD panels. Manage them in the **Plugins** panel for a world:

- Plugins are **opt‑in per character** — enabling one for a character doesn't add it to every character.
- Each plugin can be **enabled / disabled / reloaded / removed**.
- **Reload** re‑reads the plugin's script from disk, so you can edit a Lua plugin and reload it live — no restart needed (this works for script‑only changes; changes to Scrye itself need a rebuild).
- **New plugin** scaffolds a working `plugin.json` and `main.lua` in your user plugins folder (named `my-plugin`, `my-plugin-2`, …) — the quickest way to start one without hand-writing a manifest. To fill it with rules you already have, use **Copy Lua** in the rule editors (see *Moving a rule into a plugin* under Automation). **Open folder** opens that folder, and **↻** rescans the disk for anything added or removed outside Scrye. A plugin that is running when ↻ finds a new version of it on disk is reloaded from the new copy.

**Only the plugins for the MUD you are on.** Each plugin says whether it reads GMCP, MIP or both, shown
beside its version. 3Scapes speaks GMCP and 3Kingdoms only MIP, so on one of them the
other's plugins are folded behind a heading at the end of the list — *▸ GMCP plugins, for 3Scapes (26)*
— in the installed list and the Catalogue both. Press it to open or close it. A plugin that is switched
on stays in the main list wherever it belongs, a catalogue update is never folded away, and a folded
plugin can still be turned on. Scrye tells the two apart by what arrives and, before you connect, by
the address (3k.org, port 3000 or 3200). On a world where neither says, nothing is folded.
Both parts of the list are in name order.

### The catalogue

**Catalogue** at the top of the Plugins panel lists the plugins published with Scrye's releases that fit this world, each with its version, size, what it declares it will do, and where you stand:

- *not installed* — **Install** downloads it into your user plugins folder. It arrives switched off, like any new plugin: turn it on under the installed list for the characters that want it.
- *installed v1.4.0 → v1.5.0* — **Update** replaces your copy. If it was running it is reloaded straight away.
- *installed* — you have this version. *you have v…, newer than this* — your copy is ahead of the release (one you are working on).
- *cannot run on this Scrye* — it needs a newer plugin API than this build has; update Scrye first.

**You hear about updates.** A few seconds after Scrye starts it reads the catalogue once and, if any plugin you use has a newer version there, says so in the sidebar under the release notice — "2 plugin updates: 3S Viking Status 2.27.5, 3S Viking Kingdom 1.1.0", with every one listed in the tooltip. **Show** opens Plugins → Catalogue in the world you are looking at, where the Update buttons are; **Later** hides it until next start. "Plugins you use" means switched on for at least one profile — a bundled plugin nobody enabled is never mentioned — and nothing is installed without the click. A plugin loaded from the extra folder is left out: the catalogue does not update those.

Every file is checked against the size and SHA‑256 the catalogue lists before anything is written, and the plugin is swapped in whole: a failed or tampered download leaves what you had untouched. **Refresh** reads the list again.

Updating a plugin that ships with Scrye does not touch Scrye's own folder: the update goes into your user plugins folder, and whichever copy has the **higher version** is the one that loads. So an update wins today, and when a later Scrye release bundles a newer version still, that one takes over without you doing anything. **Remove** on the updated copy goes back to the bundled one (switch it on again afterwards — removing turns a plugin off). The extra plugin folder from Global Settings still beats both — the catalogue will not update a plugin you are loading from there.

The catalogue is `catalog/index.json` in the Scrye repository. It points at a release tag, so what you install is exactly what that release shipped.

**Publishing a release** (for whoever cuts releases):

1. Set `<Version>` in `Directory.Build.props` to the new number (`1.9.2`) and commit — a build
   that does not know it is the new release keeps offering that release to itself.
2. Tag (`v1.9.2`, annotated: its message is the release note Scrye shows) and push the tag.
3. From the repository root:

   ```
   dotnet run --project src/Scrye.Cli -- --release v1.9.2
   ```

   It writes `catalog/index.json` (the plugin catalogue for that tag) and
   `catalog/release.json` (what every running Scrye reads to say a new version is out), and
   warns if the tag's `Directory.Build.props` still carries another version. Commit both on
   main and push. `--catalog v1.9.2` writes only the catalogue.

The catalogue step reads the plugin files from the tag through git, not from your working folder, so the checksums are of the exact bytes GitHub serves for that tag — Windows line endings in a checkout cannot break them. Lua test harnesses (`*_test.lua`) and dot-files are left out.

## The plugins that ship with Scrye

Everything below comes in the box. Like any plugin, each one is opt‑in per character — turn on the
ones you want.

### Two lines: classic and GMCP

One plugin ships twice. **3Scapes** speaks GMCP, so it gets the maintained line. **3K‑3Kingdoms**
speaks only MIP, so the older dead‑reckoning version is kept alive beside it, frozen (bugfixes
only). The pair answers to *different* aliases on purpose, so having both installed never causes a
collision:

| Job | GMCP line (3Scapes) | Classic line |
|---|---|---|
| Chaos‑sea bot | **3S Chaos Sea** — `cs` | **Chaos Sea (classic)** — `csc` |

The classic chaos‑sea bot is for **3K**, or any character without GMCP. (There is no classic
mapper any more: the dead‑reckoning 3S Map was retired in favour of the GMCP one, which since 1.8.0
also carries the auto‑explore sweep. The two Viking classics — the MIP Viking Status and the MIP
Auto‑Raid — were retired in September 2026 when 3Scapes dropped its MIP feed; the Viking guild
doesn't exist on 3K, so nothing was left for them to read.)

Since December 2026 3Kingdoms' MIP names each room by number, so the mapper and the farmer have a
3K version again: **Map 3K** (`mapk`) and **Farmer 3K** (`farmk`), and **Vitals 3K** (`vitalsk`) beside them, below. Use
those on 3Kingdoms and 3S Map / 3S Farmer / 3S Vitals on 3Scapes; do not turn on both of a kind for one
character.

### Every alias at a glance

| Alias | Plugin |
|---|---|
| `mapg` | 3S Map (GMCP) |
| `farm` | 3S Farmer |
| `mapk` | Map 3K |
| `farmk` | Farmer 3K |
| `vitalsk` | Vitals 3K |
| `cs` · `csc` | Chaos Sea (GMCP / classic) |
| `-` `..` `.stop` `record` `pa` … | 3S Stepper |
| `chat` | 3S Chat |
| `vitals` | 3S Vitals |
| `build` `atrade` `mkref` `mkdispatch` `mkunits` `vsk` `vstock` `vtick` `vikdump` `vplan clear` | Viking Status |
| `vgo` `vhere` `vikloc` `vnav` `vmgo` `vmrun` `vicons` | Viking World |
| `vgrudge` | Viking Kingdom |
| `cyb` | 3S Cyborg |
| `jug` | 3S Juggernaut |
| `gt` · `gtsys` | 3S Gentech |
| `elhud` | 3S Elemental |
| `clhud` | 3S Changeling |
| `bshud` | 3S Bladesinger |
| `nchud` | 3S Necromancer |
| `prhud` | 3S Priest |
| `wdhud` | 3S Warder |
| `corpses` | 3S Corpses |
| `loot` | 3S Loot |
| `shhud` · `shaman skill` | 3S Shaman |
| `balhud` | 3S Balatro |
| `wf` | 3S Warfields |
| `mhud` | 3S Mercenary |
| `crafthud` | 3S Crafting |
| `mdb` | 3S Compendium |
| `wev` | 3S World Events |
| `mage` | 3S Mage |
| `vfx` | Viking Effects |
| `araid` | Auto‑Raid |

---

### 3S Map (GMCP) — `mapg`

The automapper for a world that gives rooms numbers. Position is never inferred, so it never
drifts: a room is the number the server states, and links are room‑number to room‑number, learned
both from what the server says and from what you actually walk. Where the two disagree it tells you
and believes the walk.

It draws **one grid per area**, plus one more for each unconnected piece of an area — which is what
makes `Unknown` (the label the MUD puts on every stretch of connective realm) readable as a handful
of small maps rather than one tangle. Coordinates on screen are a layout recomputed from the links,
never an identity.

Every step of a walk is confirmed: each arrival is checked against the room the route expected,
and anything unexpected stops the walk. Everything it ever sends is a single bare movement word
(or the command of a link you added by hand).

**Fast walk** (1.18.0, on by default) keeps three steps on their way at once instead of waiting
for each room before sending the next, so a long walk takes about a third of the time. Nothing
is checked less: arrivals are still matched to their steps in order, and links are learned
exactly as they would be one step at a time. A link you added by hand is sent on its own, once
the steps before it have landed. If a step goes wrong — the wrong room, or `You cannot go` —
the steps already sent behind it still land, and then the walk stops and says where you ended
up. Switch it with the **Fast walk** button on the Map tab or `mapg fast on|off`. An explore
always goes one step at a time.

**Zooming and dragging the flat map** (1.22.0). Scroll the mouse wheel over the map to show more
or fewer rooms — six steps from 13 to 41 rooms across, zooming on the spot under the pointer — and
drag the map to look around the area instead of only at the part you stand in. **Fit**, on the
Map tab, sizes and places the map to show the whole level you're looking at in one go. A map you
dragged away stays where you put it while you walk inside it, and comes back to you when you walk
out of it or onto another map; **Center** always brings it back (and undoes a Fit). The zoom step is
kept per character. Dragging and the wheel need Scrye with plugin API 1.25; on an older Scrye, Fit
and `mapg zoom` still work.

**When the map is written** (1.23.0). What the map *learns* — a new room, a link, a name, a
mark — is on disk within fifteen seconds, as before. Walking through rooms it already has
changes only their visit counts; those are written every five minutes, at a disconnect, with the
next real write, or on `mapg save`. (Before, any walking rewrote the whole map file every
fifteen seconds, and every other character open on the same MUD re-read it each time.) A step's
cost no longer grows with the size of the map either: on a 4,600-room map it went from about
35 ms a room to about 1.

**The 3D view** (1.19.0, needs Scrye with plugin API 1.24). `mapg view 3d`, or the **3D**
button on the Map tab, shows every level of the map you're on at once: rooms as points at their
places on the map, stairs as vertical lines, an unexplored exit as a small `?` and a door to
another map as a small `>`. Drag to turn it, drag up or down to tilt it, Shift+drag to pan, scroll
to zoom, and double-click empty space (or press **Center**) to reset the view. The level you stand
on is drawn bright and the others dimmed; **Up**/**Down** brighten another level instead. Hover,
click and right-click work as on the flat map (the hover line, the details and route, the
walk-there menu). Each level shows the same section(s) the flat map would (`mapg sections`). While
3D is on, a short how-to for these controls sits above the note box; it goes away in 2D. The
mobile companion always shows the flat map. `mapg view 2d` goes back.

**A fight doesn't stop a walk you asked for** (1.17.0). When something attacks you on the way it
says so once and keeps walking, since walking on is how you get away. If wimpy runs with you (or
anything else puts you in a room off the route) it waits two seconds for any step still on its
way to land, then plans again from wherever you ended up — up to five times a walk, after which
it stops and says where. An arrival in the middle of a fight that contradicts what an exit is
known to lead to teaches the map nothing, so a retreat never rewrites a good link. `mapg stop`
still stops the walk, and an explore (`mapg explore`) still stops the moment a fight starts.

| Command | What it does |
|---|---|
| `mapg` (or `mapg status`) | Status — rooms known, new this session, where you are, walk progress, link disagreements, shifting exits. |
| `mapg help` | The built‑in one‑line summary of everything below. |
| `mapg on` / `mapg off` | Per‑room commentary as you walk. Default **on**. |
| `mapg areas` | Every area, with a count of rooms known in it. |
| `mapg rooms` | Every known room (capped at 40 rows). |
| `mapg rooms <text>` | The same, filtered to areas whose name contains `<text>`. |
| `mapg here` | Full detail for the room you're in — neighbours, how each is known, unexplored and shifting exits. |
| `mapg room <number>` | The same detail for any room. |
| `mapg path <number>` | Print the route there. Sends nothing. |
| `mapg go <number>` | Actually walk it. |
| `mapg stop` | Stop a walk in progress. |
| `mapg view 2d` / `3d` | The map flat, one level at a time, or every level at once in 3D (needs Scrye with plugin API 1.24; the Map tab's **3D** button too). The phone always shows 2D. |
| `mapg zoom in` / `out` / `fit` / `reset` / `1`–`6` | How much of the flat map shows: a step in or out, the whole level you're looking at (the Map tab's **Fit** button), back to the default (21 rooms across, on you), or a step by number. `mapg zoom` alone says how it is. The mouse wheel over the map zooms too, and you can drag the map to look around. |
| `mapg fast on` / `off` / `<n>` | Fast walk: keep *n* steps (default 3, up to 6) on their way at once; `off`, or 1, sends one at a time. The Map tab's **Fast walk** button switches it too. |
| `mapg explore` | Name the nearest room that still has an unexplored exit, and print the route. |
| `mapg explore go` | Same, but walk there. |
| `mapg explore area [N]` | **The sweep**, fenced to the area you're standing in: a route to the nearest room with an unexplored exit, one step through it, and again — one move per confirmed arrival, until nothing unexplored is reachable. A probe that lands in another area steps straight back and the door is remembered as an edge. With `N`, stops after N new rooms. The Map tab's **Explore** button is this. |
| `mapg explore all [N]` | The same sweep across every area. |
| `mapg explore hp <pct>` | Stop a sweep under this HP (default 50; 0 turns it off). A sweep that stops for any reason — combat, HP, a move you typed, `mapg stop`, a walk that failed — never resumes on its own; every end prints the same summary: rooms learned, exits blocked, edges found, why. |
| `mapg blocked` | Exits a probe found shut this session (the watchdog, or "You cannot go"); the sweep skips them. `mapg blocked clear` forgets them, and so does a restart. |
| `mapg frontier` | Every room with an unexplored exit, and which directions. |
| `mapg map` | Describe the map you're standing on and which maps it borders. |
| `mapg maps` | Every map, with room counts and borders. |
| `mapg maps <text>` | Filtered by map name **or** by a bordering map's name. |
| `mapg name` | The current map's name (and what its auto label would be). |
| `mapg name <text>` | Rename the map you're on. `mapg name -` restores the auto label. The name stays as the map grows. |
| `mapg fav` / `mapg fav <n>` | Add/remove the room you're in (or room *n*) on the **Favs** tab — a point to run back to; clicking it there walks to that very room (max 20). Since 1.15.0 favourites are rooms, not maps; ones saved before keep the room you stood in. |
| `mapg favname <name>` / `mapg favname #<n> <name>` | Give the favourite you stand in (or favourite *n*) a name of your own — `bank`, `healer` — up to 30 characters; `-` removes it. *(1.20.0)* The name is the first column on the **Favs** tab, and the details line and a walk there use it. On the tab, right-click a favourite and pick **Name…**: the name box under the list then names that one (Enter saves, an empty box removes the name). |
| `mapg note <text>` / `mapg note -` | A note on the room you're in — *"guard hits hard"*, *"lever: pull"* — or remove it. `mapg note #<n> <text>` writes on any room. Shown when you hover the room, in its details line and beside where you stand, and drawn `n` on the map. Kept with the map (every character on the MUD sees it), never in an export. |
| `mapg notes` | Every room you wrote a note on. |
| `mapg gap <n>` | No route to a room? Where the map's knowledge breaks between you and it. The same answer comes by itself whenever `mapg go`/`path`, a click or a Favs row finds no route: how many rooms are on each side, the **likeliest breaks** — rooms you can reach that the target's side is known to lead into, and what is wrong with the way back (never walked, not listed — a hidden door for `mapg link` —, marked shifting, found shut, or leading somewhere else) — and the unexplored exits nearest each side. Room names are links that walk there; the rooms are lit `f` on the map and listed on the **Find** tab (`mapg find` clears them). |
| `mapg level up` / `mapg level down` | Shift the view one level. `mapg level` follows your own level again. |
| `mapg sections all` / `mapg sections near` | A level can be several places that don't join *on* that level — an area's west and east wings one floor down, each down its own stairs. **near** (the default) draws only the part you're in on your own level, and on another level the part(s) nearest yours by stairs; the status line says how many parts are hidden. **all** draws every part of the level, as before. Remembered. |
| `mapg redraw` | Lay the current map out again from its links. |
| `mapg export` | Write the whole map to Scrye's exports folder (`%APPDATA%\Scrye\exports`) as `3s-map-all-<date>.json`, plus a picture of the map you're on as an `.svg` — open it in any browser; hover a room for its number and name. |
| `mapg export <area>` · `mapg export svg` | Just that area's rooms · just the picture. |
| `mapg import <file>` | Add a map someone exported (put the file in your exports folder first) to yours. Rooms you don't have come in whole; rooms you do have keep your name and exits and only gain links you haven't walked; their map names and places come in only where you have none. Nothing of yours is overwritten. `mapg import` alone lists the map files there. |
| `mapg draw on` / `mapg draw off` | Panel drawing. Default **on**. |
| `mapg shift` | List every exit marked SHIFTING. |
| `mapg shift <dir>` | Mark that exit here as shifting — an elevator or portal. Nothing is learned or routed through it and it draws as `~`. |
| `mapg shift <room> <dir>` | The same for any room. Add `off` to either form to un‑mark it. |
| `mapg link` | **A door the room does not list.** The mapper only learns a way from commands it can trust: compass moves, and words the room's own exit list names (`portal`, `enter`…). A door you get through with `climb rope`, `say open` or `pull lever` is never learned — so a route that needs it says *no known route*. Go through the door by hand, then type `mapg link` (or press **Link last move** on the Map tab): the room you came from, the command you typed last, and the room you are in now become a link. A command that went nowhere is never used. One way only — a door back is its own link. |
| `mapg link <command>` | The same, saying which command did it — `mapg link say open;enter` for a door of several commands (`;` between them). |
| `mapg link <from> <to> <command>` | Link any two rooms by number, without standing there. |
| `mapg unlink [<room>] <command>` · `mapg links` | Drop a hand-added link (this room's, or that room's) · list them all (the **Hand links** button). `mapg here` marks them *added by hand*, and the room details under the map have an **[unlink]** for each. Routes and walks use them like any walked exit; the walker sends the command as written. Exports carry them; `mapg import <file>` lists a shared file's hand-added links but only takes them with `mapg import <file> links`, since they are commands your character will send. |
| `mapg forget <number>` | Drop one room from the store. |
| `mapg forget map [seed]` → `… yes` | Drop a whole map — the one you're standing on, or the one whose seed room you name (the Maps tab's right‑click *Forget this map* arms this for you). It asks first and prints the exact `yes` command; the confirmation only counts for that same map, and any other `mapg` command cancels it. Links into the dropped rooms from elsewhere show as unexplored until re‑walked, and a name you gave the map is kept, so mapping it again brings the name back. |
| `mapg forget area <name>` → `… yes` | The same for every piece of an area at once, by area name. |
| `mapg save` | Write the store to disk now, visit counts included. |
| `mapg wipe` → `mapg wipe yes` | Erase every room, map name and favourite. The confirmation only counts if it's the very next `mapg` command. |

**Shifting exits mark themselves too.** If a walk through the same exit lands you somewhere new
twice, the plugin marks it shifting on its own and stops routing through it — you ride the elevator
yourself. **A shifting exit also cuts the map on both sides.** Every floor's lobby says its `n`
leads to the elevator car, and if those links counted, the car would pull every floor into one map
and each lobby would fight for the one square south of it — floor 0 drawn displaced over floor 30.
So a link *into* a room whose way back is marked shifting doesn't join maps: each floor is its own
map, the car is a one‑room map of its own, and the lobby's `n` draws as `>` — a way to another
map, which is what an elevator door is. Standing on floor 30, you see floor 30. Routes are unaffected:
you can still walk to the car from any lobby, just never *through* it.

**The legend.** Under the map, each square's colour and mark is spelled out: you, a room, a way
to another map (`>` — on a room that has one, and also drawn out in the direction the door lies,
so from inside the elevator lobby the way north into the car shows as a `|` and a `>` where the
car is; hover that `>` to see the room behind it, click for the route, right‑click to walk),
up / down / both (`^` `v` `%`), an unexplored exit (a warning‑coloured square with no mark — any
exit with nothing known behind it, whether the server withheld the destination or named a room
nobody has visited; a shifting exit looks the same), and `!` for a room the layout had to draw off
its links. With the farmer loaded, its room rules show too: `A` (red) for a room it never enters,
`P` (green) for one it passes through without fighting, `R` for the room it rests in. The swatches take their colours from the
same palette the grid uses, so they always match whatever theme you're on.

**What is in sight, and where you are going (1.9.0).** The server sends a line‑of‑sight grid with
every arrival (Room.Map), and the map reads it: a room it shows monsters in is painted purple —
the game's own colour for them — and a room with players in it green, a few rooms out in every
direction, refreshed as you move. A route lights up too: *Show route* (or a click on a room) tints
the rooms it runs through, the next step brighter and the end flagged, and stays until you move or
`mapg stop`; a walk keeps its remaining route lit as it goes; and while the farmer patrols, the
leg it is walking is lit the same way, so you can see where it is heading before it moves. The
sight marks are drawn over a route — a room the server shows monsters in is shown so even when it
is where the route ends, because that is why the farmer chose it.

**Click a room (1.10.0).** Any room on the grid answers a click with a details line under the map:
its name and area, its exits and which are unexplored, how often you have stood in it, and what
Room.Contents last showed there — mobs counted, players named, and how long ago — with links that
walk there, light the route, or print the room in full (`mapg room`). The line follows the room
you clicked until you click another.

**Places.** `mapg place <name>` bookmarks the room you stand in (`mapg place <name> <n>` any
room); `mapg go <name>` and `mapg path <name>` take the name from then on. The **Places** tab
lists them — name, room, map — a click walks to that exact room, a right‑click offers the usual
walk / route / details plus *Remove*, and the box at the top names the room you stand in. Places
are marked on the map (an anchor), named when you hover them, saved with the store and shared
across your characters like it; `mapg unplace <name>` drops one, `mapg places` lists them, and a
forgotten room takes its place with it. Numbers are refused as names, since `mapg go` would not
know which you meant.

**Find, and the doors (1.11.0).** `mapg find <text>` — or the box on the **Find** tab — lights every
room whose *name* contains the text (a crown on the map, case‑blind) and lists them with the map
each is on; a click walks there, and a blank search clears. Under it the **Doors** table lists
every way off the map you stand on — which map it leads to, from which room and direction, and the
room it lands in — so hopping between areas is a click on the door rather than a hunt along the
border. From the other side, the same door reads the other way.

**With the mouse.** Hovering a room fills the peek line. **Left‑click a room** prints the route to
it; **right‑click** offers *Walk there* / *Show route* / *Room details* / *Forget room* (the last is
`mapg forget` for that square — it sits in the menu, never on a plain click, so a slip of the mouse
can't erase a room; a whole map goes through the Maps tab's *Forget this map* or `mapg forget map`,
which ask first). Every room's menu also has *Add note…* (or *Edit note…*) and *Add to favourites* (or *Remove from
favourites*): the note entry points the **note** box under the details line at that room — type and
press Enter, an empty box removes the note. With no room clicked, the box is about the room you're
in. **Right‑click the square you're standing on** and the menu lists that room's
exits first — *Mark shifting: s* and so on (or *Unmark shifting* for one already marked). That's
the elevator case: ride the Megacity lift once, right‑click where you stand, mark the way out, and
the map stops believing whichever floor it named — no need to wait for the second ride that marks it
automatically, and no room number to look up for `mapg shift`. On the **Maps** and **Favs** tabs,
clicking a row walks there and right‑clicking gives the first three entries — plus *Forget this map*
on the Maps tab and *Remove from favourites* on the Favs tab. The Maps tab also has a search box and a rename box for the map you're
standing on.

---

On a Scrye with plugin API 1.26 (1.24.0) the panel's five tables — maps, favourites, found rooms, ways off the map and places — are striped lists. The map you stand on is written in the accent colour (the `>` of the table), its borders beside it and its room count at the right; a favourite you stand in says *here*. A click and a right‑click on a row do exactly what they did on the table. The buttons and the boxes are unchanged.

On a Scrye with plugin API 1.27 (1.25.0) the flat map is drawn as rooms rather than tiles: each room has a border in its colour over a muted tint of it, blue connectors join them, and the map sits in a frame of its own. An empty square is a faint dot, an unexplored exit a dashed outline on a dashed connector, and the room you stand in has a ring around it. The colours and marks mean what the legend says, and clicking, hovering, dragging and zooming work as before. Zoomed so far out that a room is under eight pixels, the borders are left off.

The 3D view has the same look: rooms are slabs lying on the floor of their level, with the same colours, letters and icons on them, blue connectors run along the floor, and a pale line joins one level to the next. Your level is at full strength; levels above it are pale (light blue in the Light scheme), levels below a rusty red‑brown, and both are slightly see‑through. Marked rooms there — monsters, a route — keep most of their own colour. A room above that would lie over one of yours is only a faint outline, and a click there goes to your room. **Up** and **Down** light another level, and the shades then count from that one. It opens turned 35 degrees, which **Center** and a double‑click on empty space bring back. Turning, tilting, panning, zooming and clicking work as before.

### 3S Farmer — `farm`

An area farming bot (3Scapes, GMCP). It locks to the area you're standing in and patrols the rooms
the map knows there — the explored map is the fence — fighting whatever the server lists in each
room. Explore first, by walking or with `mapg explore area`: a mapped area is a farmable one.

**One map** (1.16.0). With 3S Map loaded the farmer keeps no saved map of its own. The map plugin
hands it an area the first time you stand in it and again at every `farm start` (over
`map.query.area`), and the farmer adds the rooms as you walk them; what it holds is this
session's working copy. The first time the new version hears the map plugin it says so and drops
its old saved copy. Without 3S Map it works as it always did: it learns rooms from `Room.Info`
as you walk them and saves its own graph.

**Set it up, then start.** While it isn't patrolling, the farmer follows the named area you stand
in, so excludes, preferences and no‑loot — from the roster, the Mobs tab or the typed commands —
go to *that* area before you ever press Start. **Read area** (`farm area`) reads the area in
without starting: it takes the mapper's rooms, says how many the patrol would work with and what
is already excluded, and the status line reads *ready*. Set things up, then press **Start**.
In `Unknown` there is no area to set up — walk into a named one.

**The Settings tab** shows what each setting is now, above its box — defaults included, marked
*(default)*. Out of the box the HP floor is on: under 50% HP the patrol rests after a kill
(30 s at a time) until it is back at 50%.

**The chassis.** One step per confirmed arrival, verified by room number. A step that lands
somewhere else, an arrival nothing ordered (a wimpy, a summon), a move you typed, or a step that
never lands stops the patrol — and it never resumes on its own. Combat only pauses it. Between
rooms it heads for the stalest room, unless the server's line‑of‑sight grid (`Room.Map`) shows
monsters nearby, in which case it goes there first; rooms with a player in sight are skipped. The map can't say *which*
monster stands in a room, so a mob it won't fight (never‑listed, excluded, your party's) can draw
it once — but once it has seen that room it ignores its mark and walks on, visiting the room only
in its normal turn.
An elevator car is never a room to patrol, even though it sits in the area: the mapper's
**shifting** mark comes along with the room, and a door whose way back is marked shifting is not a
patrol link — the same rule the map uses to keep the floors apart.

**The fists.** There are no mob files: the target list *is* `Room.Contents`. Every monster not
excluded here, not the party's and not on the never‑list is attacked as `kill <word>`, the plain
words of its name from the end (`Small cur` → `cur`), rotated on "There is no X here". A player in
the room means hands off everything. After a killing blow it breathes for a moment so your own
looting triggers go first, then reads the refreshed roster.

The game lists a room only as you walk in, so a mob that wanders in later is not on the roster. If
it attacks you between fights the Farmer takes that fight on (1.20.0): the kill is looted and
counted like any other. If it joins a fight already going, each kill is logged under its own name.
One that leaves you alone goes unnoticed until the next round, and an excluded one is only waited out.

**Excludes and the party, from the panel.** Click a mob's row in the roster to exclude it in this
area (click again to allow it); right‑click for the never‑list — mobs never attacked anywhere, which
is where guild followers go. Players in the room are on the roster too, by name, as *party* or
*stranger — hands off*; click a player's row to put them in your party (or take them out), so the
mobs beside them are fair game. The lists sit at the bottom of the panel — never‑list, party,
excludes, room rules — click a name to drop it, and the boxes add a name by hand. The **settings**
are boxes too — pace, hp, sp, rest, limit, panic — each one the typed command with its arguments,
so the panel and the commands cannot disagree. The panel is three tabs: **Patrol** (status, the
buttons, gauges, the roster, counters, the kill log), **Mobs** (never‑list, party, excludes, fight
order, always‑list) and **Settings** (the after‑kill chain and no‑loot, rotation, the settings
boxes, room rules). A patrol that stands still says why: the panel's **Waiting** row, `farm`, and once in
the output. The **Next room** row names the room the patrol is heading for and why (mobs in sight,
the stalest, or the rest room), and the map lights the leg it is walking there.

On a Scrye with plugin API 1.26 (1.19.0) the panel is drawn rather than written. The status is a heading — *Patrolling Smurf Village*, with the
room you are in, and *paused* or *resting*, under it — and the mood is a badge beside it in the mood's colour: green patrolling, red fighting,
amber holding, blue travelling, grey off. On patrol the **Target** card
names the mob being fought, in red. **In the room** is a striped list: the mob, `x 3` when there are several, and the verdict as
a coloured dot and word (*next*, *fighting*, *excluded*, *party*, *avoid tag*, *gave up*). A click
and a right‑click on a row do what they did on the table. Session, Rooms, Kills and Kills/h are
four tiles; the counters that have something to say (XP, Tally, Waiting, Next room…) follow as a
list, and one that would only read `-` is left out. They stand over the target and the room (1.20.1), and on
patrol Waiting and Next room keep their lines, so the panel holds still from mob to mob. The **Kill log** heading says *this session* or
*all time*, and each row is the mob, its average fight and what the last one paid, with the kills as
the figure at the right. On **Mobs** and **Settings** every list sits under a heading with its tip
at the right (*click to allow*, *click to drop*); an empty list shows one dim line saying how to
fill it, rather than a row that looks like an entry. The buttons and boxes are where they were, and
`farm` in the output prints the same text it always did. On an older Scrye the plain panel stays.

| Command | What it does |
|---|---|
| `farm start` / `farm stop` / `farm pause` | Lock to this area and patrol; stop (so does moving yourself); hand brake, toggles. The panel's buttons are these. |
| `farm go <area>` | Ask the mapper to walk you there, then lock and start on arrival. |
| `farm seek <name>` | Search this area for a player (the **seek** box on the Patrol tab does the same). It walks the explored rooms like a patrol but fights nothing and walks on when something attacks (no resting on the HP floors either; the panic floor still applies), sends its steps a few at a time so it spends as little time as possible in each room (`farm seek burst <n>`, default 3; 1 = one at a time — each arrival is still checked against its step), heads first for rooms the line-of-sight map shows players in, and stops, says where and buzzes your phone when that name is in your room — if it spots them while later steps of a burst are already on their way, it lets those land and walks back. The name matches whole words in the player's full title (`walker` finds "Jarl of Ein, Walker hinn Hersir...", not "Skywalkers"). A room checked and found holding someone else does not pull the search back for two minutes; a full circuit without them goes round again. A running patrol turns into the search; `farm stop` ends it, and the rotation never moves a search to another area. |
| `farm pace <s>` | Seconds between an arrival and the next step. `0` (or `fast`, the default) steps as soon as the room has shown — on its prompt — so walking between mobs goes as fast as the server answers; `1` or more waits that long. |
| `farm exclude <name>` / `farm include <name>` / `farm excludes` | This area's excludes (substring, case‑blind): never attacked in this area, attacked everywhere else. On the Mobs tab too — a line names the area they go to (the one you stand in, or the one being farmed), a click on a row allows that mob again, and the box under the table adds one by name. A monster tagged `avoid` in the 3S Compendium (`mdb tag <name> = avoid`) is left alone in its area too — by its whole name, not a fragment — and `farm excludes` lists those under the area's own. |
| `farm room <n> avoid` / `farm room <n> pass` / `farm room <n> rest` / `farm room <n> -` | Room rules: **avoid** — the patrol never enters that room (routes go round it); **pass** — it may walk through but never fights there and never heads there on purpose; **rest** — a pass room that is also where the patrol goes to rest (below); `-` clears. Easiest from the map: right‑click a room and the menu offers *Farmer: pass through only* / *never enter* / *rest here* / *clear rule* whenever the farmer is loaded. `farm room` lists them; they're also a table on the panel, where a click clears one, and the map draws them in their own colours — `A` for a room never entered, `P` for pass‑through, `R` for the rest room (see the map's legend). |
| `farm never [<name>\|-<name>]` | Mobs never attacked anywhere. |
| `farm prefer <name>` / `farm prefer -<name>` | The fight order for this area: when several mobs stand together, the first fragment in the list that matches anything present is fought first, then the next, then the roster's own order. On the panel with a box to add and a click to drop. |
| `farm spawn <name>` / `farm spawn -<name>` | A mob that a kill can bring out in this area — in Idavallen a dead Einherjer may be followed by a Valkyrie, so `farm spawn valkyrie` there. Once a room the patrol killed something in is clear and looted, it sends `kill <name>` before walking on; "There is no X here" and it goes. Every kill asks again, so a second one is caught too. If the mob takes a moment to appear, give it one with `farm delay`. Excluded and never‑listed names are not tried. On the Mobs tab with a box to add and a click to drop. |
| `farm always <name>` / `farm always -<name>` | A mob fought even with a stranger in the room — the aggro ones that will not let you walk on anyway. Everything else still waits for the stranger to leave, and the **Waiting** row names what is being held back. |
| `farm rota add <area>` / `farm rota here` / `farm rota del <area>` / `farm rota on\|off` / `farm rota idle <s>` / `farm rota kills <n>` | Areas farmed in turn. `farm rota here` (the **Add this area** button on the Settings tab) adds the area you stand in, under the exact name the patrol locks to. Once the circuit of the current area is done and nothing has been killed for the idle time (300 s by default), the mapper is asked for a walk to the next area in the list — wrapping round — and the patrol starts there on arrival. Never mid‑fight, resting, parking or paused; a kill resets the clock. A one‑room or dead‑end fence counts as a finished circuit. `farm rota kills <n>` (a box on the Settings tab) adds a kill quota: after that many kills by the patrol in an area it moves on between fights — once the room it is fighting in is finished and looted — whether or not the area is farmed out; whichever rule is met first applies, and `0` (the default) turns the quota off. |
| `farm party [<name>\|-<name>]` | Real player party members, whose presence is not a stranger's. |
| `farm members` / `farm members on\|off` | *(1.21.0)* The party from the game's own `members`. The patrol sends it by itself when a player it does not know stands beside something it would fight, waits for the answer, and fights on if they are in the party; at most once a minute, or every five when nobody was named. The answer is hidden. Default **on**; `farm members` reads it now. Names from `farm party` count as well. |
| `farm hp <start%> [<panic%>] [<resume%>]` | No new fight or step under start% (it rests — at the rest room if this area has one: it walks there first, fighting nothing on the way); under panic% the fight is abandoned, `farm panic <cmd>` sent once, and the patrol retreats to the rest room, or stops if there is none. A rest ends at resume% (default: start%), so it does not fight one round and rest again. Refuses to start with a floor set and no HP feed.  **On by default at 50%** — `farm hp 0` switches it off. |
| `farm sp <floor%> [<resume%>]` | The same floor for SP, off `char.vitals.sp/maxsp`. A feed whose max is under its current is no percent, and such a floor stays quiet (`farm sp` says so). |
| `farm rest <seid> <secs>` | Sit out low Seid between fights; the seconds are also how often any rest re‑checks its floor. |
| `farm log` / `farm log clear` | The kill log: every mob killed, how many, the average fight length (timed from the `kill` that opened it) and how long ago the last one fell. It is a table on the panel too, most‑killed first, and it survives a restart. |
| `farm log session` / `farm log view all\|session` | The same log for this session only (since Scrye loaded the plugin); it starts empty each time. The panel's **This session** / **All time** buttons switch which one the table shows, and the choice is remembered. `farm log clear session` empties only the session log; `farm log clear` empties both. |
| `farm after add <cmd>` / `farm after del <n>` / `farm after -` | The after‑kill chain: commands of yours sent in order after each killing blow's breath (`get all from corpse`, `skin corpse`, `bury corpse`); `farm after` lists them, `-` clears, and the old one‑command form `farm after <cmd>` still works. The panel lists the chain (click a row to remove it) with a box to add one. |
| `farm delay <s>` | The after‑kill delay (the breath): seconds the patrol waits after each killing blow before the after‑kill chain and the next mob, so your own looting and skinning triggers go first. `0` to `30`, tenths allowed, default `2`; `farm breath <s>` is the same. Persisted, and on the Settings tab as a box under the chain, with the current value beside it. |
| `farm noloot <name>` / `farm noloot -<name>` | A mob (substring, per area) whose corpse gets none of the chain — a quest mob you must not bury, a corpse you never want to loot; `farm noloot` lists them, and the panel does too (click allows again). |
| `farm limit 45m` / `farm limit 2h` / `farm limit 50k` / `farm limit -` | End the run after that long, or that many kills. Checked between fights only — a limit never abandons a mob mid‑swing. Reached, the patrol parks at the rest room when the area has one (walking there, fighting nothing, stopping on arrival) or stops where it stands, and your phone hears either way. One run, one limit; the panel's **Limit** row counts down. |
| `farm rooms` | Coverage: this area's rooms — reachable, visited this run, or cut off. |
| `farm wipe yes` | Forget the graph. |

**Contracts with the mapper.** The farmer never walks a trip itself: `farm go` is a `map.goto`
event, answered by `map.walk.started` and exactly one of `map.walk.arrived` / `map.walk.stopped`.
The mapper's `map.room` feed keeps the farmer's idea of "here" in step with the mapper's own.

---

### Map 3K — `mapk`

3S Map for 3Kingdoms: the same panel and the same commands, as `mapk` (`mapk help`). It needs MIP on
in the profile. 3Kingdoms tells the client less than 3Scapes does, so two things differ.

**Links come from walking.** The MUD says which exits a room has, never where they lead. An exit is
known once you have walked it. The way straight back is assumed until you walk it: go north into a room
that has a south exit, and south is taken to lead back. Routes use such an exit, and an explore does not
go and look behind it. In the room lines its number has a `?` after it. If it turns out to lead somewhere
else, the map learns that and plans another way. `enter`, `out` and the like have no opposite, so those
are still known only by walking, and where two rooms lead the same way into one, nothing is assumed.

In an area with crooked exits an explore can therefore miss a room that is only reached by such an exit.
`mapk assume off` and another `mapk explore area` walks every exit.

**Area names come from `rating`.** MIP names no area, but the MUD's `rating` command does. The map sends
it once in every room, takes the name (`Chess Board [Tiro]` is filed as Chess Board) and hides the
answer; typed by you, it is shown as always. Rooms you walked before are asked about as you pass through
them again. A room you rush through with more moves already typed is skipped until next time, and has
the area of the room before it meanwhile. So `mapk explore area` stops at the area's real edges.

Town and the realms between areas (chaos, fantasy, science) are no area, and `rating` gives no name
there. Those rooms are filed as "Unknown": the Farmer does not start in them, and an explore there stops
after 100 new rooms unless you give a number.

| Command | What it does |
|---|---|
| `mapk assume on\|off` | Whether the way straight back is assumed. On to begin with. |
| `mapk rating on\|off` | Whether the map asks. On to begin with. |
| `mapk area <name>` | Name the room you stand in yourself; the MUD's name does not replace it. The **area** box on the Map tab does the same. |
| `mapk area all <name>` | The same for every room of the map you stand on, up to its borders. |
| `mapk area auto` | Drop the name you gave this area and go back to the MUD's. |
| `mapk border <dir> [off]` | The area ends at this exit: for a place `rating` has no name for. `mapk explore area` leaves the exit alone. Also on the right-click menu of the room you stand in. |

If the MUD does not answer `rating`, the map stops asking and says so. New rooms then belong to the area
they were entered from, and an explore of an area stops after 100 new rooms unless you give a number
(`mapk explore area 300`).

Some rooms have no number and cannot be mapped. The map says so when it notices one, and carries on
from the next room that has a number.

The map is shared by your characters on 3Kingdoms and kept apart from 3S Map's; neither imports the
other's files.

### Farmer 3K — `farmk`

3S Farmer for 3Kingdoms: the same panel and commands, as `farmk` (`farmk help`). It **needs Map 3K**,
which gives it the rooms and the area to stay inside.

What a room holds comes from MIP's HAA frames, which the plugin turns on once you are logged in
(`3klient HAA on`). If the MUD sends none, the `=M=` and `=P=` display markers do the same job; with
neither, it says so and fights nothing. The MUD sends the list when a room is *looked at*, so brief mode
may leave rooms without one: keep full descriptions on while you farm. A `look` reads the room again.

- The MUD never says where an exit leads, only that it is there. In an area you walked one way, the Farmer
  takes an exit pointing straight back along one you walked to lead back, and corrects itself if it does
  not. Rooms entered some other way (`enter`, a hole) need their way out walked once: `mapk explore area`
  does that. A start says how many rooms it knows no way to.
- XP is the MUD's own rounded figure, so the panel shows a rate (after ten minutes), the run's gain and
  how far you are towards the next level (or that you have enough for it), and nothing per kill.
- 3Kingdoms has no line-of-sight map, so the patrol cannot see mobs in the next room: it goes to the
  room it has not stood in for the longest.

Both plugins are generated from the 3S ones by `tools/derive_3k.py`; change those, not these.

### 3S Pathfinder (Rust)

No commands and no panel. It's a route‑search engine compiled to WebAssembly, and both **chaos‑sea**
bots ask it for routes when it's loaded. Without it each
falls back to its own Lua search — the same answers, just slower once a map gets big, which on a
well‑explored sea is exactly when you notice.

---

### 3S Stepper — `-` · `..` · `record`

The area bot. It walks a recorded route, kills the mobs it meets on the way, and records new routes
as you walk them. It reads the room and its contents from GMCP where that's available, so the
`=S=` / `=M=` / `=P=` display markers aren't needed; the old triggers stay as a fallback and stand
down for any room GMCP already described.

**Walking**

| Command | What it does |
|---|---|
| `- <area>` or `walker <area>` | Start botting that area from step 1. |
| `.areas` | List every area, bundled and recorded. |
| `..` | Step, or resume — arms the bot and glances so the room's mob is spotted before you move. |
| `.pause` / `.stop` | Pause where you are / stop and save the position. |
| `.resume` | Continue from where you actually are (or restart from the saved spot if not running). |
| `.dcr` | Disconnect recovery — always restart from the saved area and position. |
| `.reset` | Back to step 1 of the current route. |
| `.tostart` | Walk the route backwards to its start room, then pause. |
| `killbot` | Stop completely. |
| `.stack <n>` | For the next `n` kills, attack and immediately move on — so the mobs pile up on you. |
| `.binfo` | The built‑in help card. |
| `.dbg on` / `.dbg off` | Verbose tracing. Default **off**. |

**Settings** — `.set <option> on|off`

| Option | Meaning | Default |
|---|---|---|
| `autoresume` | After "There is no `<mob>` here", wait a second and carry on. | **on** |
| `hardmode` | Also fight mobs the area marks as hard. | from the area |
| `loop` | At the end of the route, go back to step 1 instead of stopping. | from the area |
| `notify` | Buzz your phone on the "waiting on you" pauses. | **on** |

`hardmode` and `loop` are taken from the area each time you start one, so setting them applies to
the current run only.

**Party** — `pa <name>` adds a name, `pr <name>` removes it. Someone on the list doesn't count as
"a player is here", so the bot keeps fighting. The list is shared with the chaos‑sea bots.

**Recording**

| Command | What it does |
|---|---|
| `record <name>` | Start recording. Letters, digits and underscores, no spaces — and it can't start with a digit. |
| `record` | Status — name, steps so far, kill word, and the route. |
| `record kill <word>` | The kill word applied to every mob captured in this recording. |
| `r: <command>` | Send a command **and** record it as a non‑movement step (`r: open door`). |
| `record undo` | Drop the last step. |
| `record save` (or `record stop`) | Store it. Without a kill word it stores `CHANGEME` and warns. |
| `record cancel` | Throw it away. |
| `stepexport <name>` | Print an area as a Lua block for `3s_areas.lua`. Works for bundled areas too. |

While recording, the movement words (`n`, `north`, `ne`, `out`, `enter`, …) are passed through and
appended to the route automatically — just walk the circuit you want.

**With the mouse.** The **Bot** tab's controls are clickable words — Step, Pause/Resume, Reset,
Return, Stop, and a loop toggle — and **every area name in the list starts it**. The **Record** tab
has Save / Undo / Cancel.

---

On a Scrye with plugin API 1.26 (1.2.0) the status line is drawn as a heading: the area, the step under it, and the bot's state as a coloured badge (green running, red fighting, amber paused or recording, grey idle). The area list sits under an **Areas** heading that counts them. The clickable words — Step, Pause, Reset, Return, Stop and the area names — are unchanged.

### 3S Chaos Sea — `cs` (classic: `csc`)

The chaos‑sea explorer. It maps rooms on a 3D grid, queues the exits it hasn't walked, and
BFS‑walks to the nearest frontier room; in auto mode it fights what it meets on the way. The GMCP
version reads the room, its contents and combat from the feed and takes its arrival signal from the
MUD's own room header, so none of the `=S=` / `=M=` / `=P=` / `=A|W|I=` markers need switching on.
It also asks the server which exits are still unexplored rather than deducing it — in the sea an
exit's destination reads 0 until you have walked it, which survives the coordinate collisions a
dead‑reckoned map cannot avoid.

The classic (`csc`) is the same bot frozen at its pre‑GMCP state, for 3K and MIP‑only characters. It
needs the display markers and MIP, and glances to map the room you start in. **Every command below
works under either alias.**

| Command | What it does |
|---|---|
| `cs` | The help list. |
| `cs enable` / `cs disable` | Start/stop room parsing. Enabling also freezes the world automapper so the two don't fight. |
| `cs step` | Walk one leg toward the nearest unexplored exit. |
| `cs auto on` / `cs auto off` | Explore continuously, killing on the way. |
| `cs pause` | Pause / continue (a toggle). |
| `cs follow on` / `cs follow off` | Led through a sea by someone else: map the rooms as you go and send nothing (GMCP version, 2.7.0 — see below). Also the **Follow** button. |
| `cs leave` | Cancel auto and walk back to the start. |
| `cs reset` | Wipe the map and all counters, back to 0 0 0. |
| `cs set <x> <y> <z>` | Override the believed position (a non‑numeric argument leaves that axis alone). |
| `cs find <x> <y> <z>` | Print the route to a coordinate. Doesn't walk it. |
| `cs locate` | Find the room you are standing in on the saved map and correct the position (GMCP version only; it also does this by itself — see below). |
| `cs kill <name>` | The mob keyword to attack. Default **mutant**. |
| `cs goal <words>` | Stop‑words — pause when an item in the room matches. Default **cask portal**. |
| `cs exclude <full mob name>` | Never attack this one. |
| `cs delay <secs>` | Pause after a killing blow before re‑reading the room. Default **2.5**, range 0.5–10. |
| `cs rest <seid> [secs]` | Rest when Seid drops below `<seid>`, for `secs` at a time. Default **off**, 60 s. |
| `cs seanum <n>` | The sea number New Sea will use (1–120). Default **1**. |
| `cs party` / `cs party <names>` / `cs party clear` | The whitelist of names that don't count as "a player is here". Comma‑separated. |
| `cs members` / `cs members on\|off` | *(2.11.0)* The party from the game's own `members`, sent when a player it does not know is in the room with something to fight, before moving on. Default **on**; `cs members` reads it now. |
| `cs notify on` / `cs notify off` | Phone notifications. Default **on**. |
| `cs view 2d` / `cs view 3d` | The sea map one layer at a time, or every layer at once in 3D: rooms, links, a way down as a vertical line, the frontier targets, the start and you. Drag to turn, Shift+drag to pan, scroll to zoom; **Reset view** on the panel puts the camera back. Needs Scrye with plugin API 1.24 (the panel's **3D** button too); the phone always shows 2D. |
| `cs trail` | The last 80 moves and what answered each: the step sent, what confirmed it and where that put the bot, refusals, waits. Paste it if the bot got lost (2.6.0). |
| `cs debug_all` | Dump the position and every known room. |

**When it loses its place (GMCP version, 2.4.0).** A sea is static once made, so the map stays
right even when the bot's idea of where it stands does not — after the sea teleports you, or when a
missed step leaves no queued exit reachable. Every maze room has the same number, but not the same
*shape*: the bot matches the room's Room.Map picture and exits against the saved map of the layer.
It moves only when exactly one place fits **and** enough evidence stands behind it — a rare exit set
counts for more than a corridor, and a bigger map needs more, because the room you landed in may not
be on the map at all and still look like one that is. On Auto it walks to gather that evidence (up to
30 rooms, writing nothing to the map while it does), tells the phone if it cannot, and waits paused;
with Auto off it waits, and walking a step yourself narrows it down. `cs locate` asks on demand and
says how close it is (*"not yet surely (19.3 of 25.8 bits)"*). `cs reset` still starts the map over,
and unpausing by hand carries on from wherever the position says.

**Keeping count of its steps (2.6.0).** The bot's position is counted, one confirmed step at a
time, so it is only as good as the pairing of each step with the answer to it. That pairing is
now guarded where it used to slip:

- Each step has its own three-second clock. (It used to run on across steps, so a few seconds
  into any unbroken walk a step that had only just left was called lost — the commonest way the
  bot ended up a room off.)
- **Lag is waited out.** If the MUD has said nothing at all since a step went out, the bot says
  so and waits for the answer (up to 30 s) instead of giving the step up and sending another.
- A redrawn map of the same maze — a monster moving in sight — is not an arrival.
- After a refusal, or a step it did give up, it sends nothing for two seconds, so an answer still
  on its way cannot be mistaken for the next step's.
- **The map notices.** A room that has stated its exits and states different ones on a later
  visit is a different room: the bot does not write it over the map, it looks for itself (as
  after a teleport) and, if it cannot find the place, relearns from where it stands. The same
  when an exit it has taken twice still reads as never walked. With Auto off this stays quiet —
  you are walking, and the room is yours to explain.
- **A `look` is not an arrival (2.11.1).** A `look` sent just before a step — 3S Loot's own, which it
  hides, or yours — prints the header of the room being left. That header no longer confirms the
  step. And while 3S Corpses and 3S Loot are busy with a corpse, the bot sends no `kill` and takes
  no step.
- A direction you type yourself is followed, so a step by hand between the bot's own does not
  leave it believing it is still where it was.

**Companions are not the sea's (2.6.0).** A Shaman's manifestation or a pet that follows you is
listed by the MUD as a monster like any other, so it used to make every room look occupied: a
`kill mutant` into each one. Manifestations (`A manifestation of Corvus`, `A clear manifestation
of …`) and pets (`Erm, the Genetic Experiment {Offensive}`) are now passed over by name. A
follower of a kind the plugin does not know is told apart by the MUD's own answer: listed in two
rooms while there was "no mutant here", and it is left alone for the rest of the session — the
bot says so. `cs exclude <full name>` is still the permanent way.

**A prompt the next line ran into (2.6.1).** 3Scapes sends its prompt as `> ` with no newline, so
a line that arrives right behind it joins it — `> Erm arrives, following Akida.`, a pet a step
behind — and the client never sees a prompt. The bot acts on the prompt, so it used to stand in
that room until something else made the MUD print one (a `look` by hand); with a companion that
was the second room after every kill. Such a line is now read as the prompt it begins with, and
if no prompt comes at all after a route's last room the watchdog walks on after twenty seconds.

**Following someone else (GMCP version, 2.7.0).** When another player leads you through a sea
you send nothing, so no room you arrive in answers a step of the bot's — and it used to write
each one over the room before. With **Follow** on (`cs follow on`, or the button) the bot is
passive: no steps, no kills, nothing sent. It works out which way each room lay and maps it, so
the map and the unexplored exits are there when you want to take over — `cs auto on` (or **Auto**)
ends Follow and explores on from the room you stand in.

The way each step went is read off the room itself, most trusted first: a direction you typed;
the layer changing (down or up); the one exit of the room you left whose way back the new room
has; the two map pictures, shifted over each other until only one way agrees; someone seen
leaving that way a moment before (`Akida leaves north.`); and, where the only ways open are on
and straight back — a corridor that looks the same from every room — **straight on**. That last one
is an assumption (`cs trail` marks it *assumed*): a leader who turns round in the middle of such
a corridor puts the bot a couple of rooms out until a room it knows says otherwise.

When nothing settles it, nothing is guessed. The map so far is set aside whole and a **new
piece** is begun in the room you stand in, so the rooms after it are still mapped; the status line
says so. Each room is then also held against the map set aside, the way a teleported bot looks
for itself, and when one place is sure the piece is joined to it and they are one map again. The
same happens if the sea teleports you, or a room turns out not to be the one the map has there.
Taking over before a piece has been joined keeps the piece you stand in and forgets the other.

Three things to know: switch Follow on in a room the bot has seen (or `look` once after
switching it on) so the first step can be placed; `cs reset` first if the leader's sea is not the
one your saved map is of; and `look` while following is fine — a header you asked for is not
taken for a step.

**New Sea is a button, not a command.** The panel's **New Sea** button loots the cask, retreats,
sets the sea number and dives again — and it only works while paused, and refuses if the sea is
under an hour old and this session started it. There's no typed equivalent.

**With the mouse.** The panel has no tabs: a status line, the map grid for your level (`@` you,
`f` frontier, `v` a down exit, `S` start, `#` explored, `.` unknown) with a legend, and buttons for
On/Off, Step, Auto, Pause, Leave, Reset, Sea# −/+ and New Sea.

---

The classic mapper (`csc`, 1.4.0) draws its status on a Scrye with plugin API 1.26: a heading with the bot's state as a coloured badge, and position, level, rooms, frontier, dives and the sea timer as a row of tiles. Its map, buttons and the hunt and sea lines are as they were.

On a Scrye with plugin API 1.26 (2.9.0) the status banner of `cs` is drawn too: a heading with the bot's state as a coloured badge — *ready*, *walking*, *auto*, *fighting*, *resting*, *paused*, *following*, *lost*, *loop* — and the layer, rooms, kills and sea timer as a row of tiles.

On a Scrye with plugin API 1.27 (2.10.0) both maps of `cs` have the look of 3S Map. The flat map shows your layer as bordered rooms *with the links between them*, 17 by 15 rooms around you: you are the ringed tile, an unexplored way is a dashed outline (or a room marked `f`, when the way leads to a square that has one), and `v` and `S` are as before. In 3D the rooms are slabs on their layer, the view opens turned 35 degrees, layers above yours are pale and layers below red‑brown, and they stand further apart than they did. A room above that would lie over one of yours is only a faint outline.

### 3S Chat — `chat`

Collects every chat channel and tell into the **Chats** capture pane — one line per message, tagged
and coloured per channel, with a dim timestamp. The pane starts empty every time Scrye runs, so the
plugin keeps the last 100 lines itself and replays them **when it loads**, between markers — you
come back to the tail of last session rather than a blank pane. A dim date line stands wherever the
day changes, so yesterday's lines do not read as today's. Everything is also written to a log file
of the character's own, `%APPDATA%/Scrye/logs/plugins/<character>/3s-chat.log`, unless you turn that
off with `chat log off`.

The `[tag]` on a line is the channel's name **as the game shows it** — the banner the MUD opens
the line with (`[PARTY]`, `-~* Crafting *~-`, `[Corp Notify]`) — not the feed's command for the
channel (`ptell`, `crtell`, `ctell`). On a GMCP session the banner arrives beside the text (the
`prefix` field of `Comm.Channel.Text`) and the client puts it back in front before plugins see the line. The channel remembers the name, and every command below takes
either one: `chat hide party` and `chat hide ptell` are the same thing. `chat channels` lists both.

The name that opens a line is a link: click it and `tell <name>` is put in the command bar, ready
for you to type the message (on a tell you sent, the link is the one it went to).

Chat relayed from your *other* open worlds appears in the same pane tagged with the world's name —
deliberately without notifications, logging or scrollback, so a busy second world can't drown the
one you're playing.

| Command | What it does |
|---|---|
| `chat` / `chat help` | List the commands. A command typed with the wrong arguments (`chat watch` with no name) answers with its usage instead of going to the MUD. |
| `chat watch <name>` | Watch a name. Any message that says it gets a `*`, a notification and a beep. The name is matched as a whole word in any case — `Al` is not found in "also" — and a tell you sent yourself never counts. |
| `chat unwatch <name>` / `chat watched` | Remove one / list them. |
| `chat notify` | Show every notification setting at once. |
| `chat notify tells on\|off` | Whether a tell notifies you. Default **on**. Only tells *to* you: one you send is shown and logged, silently. (`chat notify tells` on its own reports rather than subscribing.) |
| `chat notify <channel>` | Subscribe a channel to notifications. Default: **none subscribed**. |
| `chat unnotify <channel>` | Unsubscribe it. |
| `chat cooldown <seconds>` | The least time between two notifications from one subscribed channel, so a busy channel does not beep for every line. Default **30**; `0` notifies on every line. Tells and watched names are never held back. `chat cooldown` alone reports. |
| `chat sound on\|off` | The PC beep half only — the phone push is unaffected. Default **on**. `chat sound` alone reports. |
| `chat history <lines>` | How many lines of each pane are kept for the next session: 0 (none) to 1000. Default **100**. `chat history` alone reports. |
| `chat log on\|off` | Whether chat and tells are written to this character's log file. Default **on**. Separate from `chat history`: turning one off leaves the other alone, and `chat log off` keeps what is already in the file. `chat log` alone reports. |
| `chat pane tells on\|off` | Give tells a **Tells** pane of their own *instead of* Chats, so they do not scroll away under channel chatter. Tells you send go there too, as do tells relayed from another world. The tells already in the history open the new pane. |
| `chat pane <channel> on\|off` | The same for a channel — `chat pane party on` makes a **Party** pane. Each pane keeps its own history. Turning it off sends the lines back to Chats; the emptied pane is yours to close. `chat pane` alone lists them. The **▾** beside the **Panes** button does the same by mouse: it lists Tells and Party with an on/off button each, plus any other channel that has a pane of its own. |
| `chat clear` | Clear the saved history that gets replayed at load (the pane itself is cleared from the pane). |
| `chat channels` | Every channel that has ever spoken, with whether it is shown and what colour it wears. |
| `chat hide <channel>` / `chat show <channel>` | Take a channel out of the pane (and the replayed history), or put it back. A hidden channel is still written to the log, and a notify subscription on it still fires — hiding is about the pane's noise, not the message. Only a channel that has spoken can be hidden, shown or coloured — a mistyped name is refused. |
| `chat forget <channel>` | Take a channel off the list, with its colour and hidden/shown choice. It is listed afresh if it ever speaks again. |
| `chat color <channel> <name\|#RRGGBB\|token\|->` | Give a channel its own colour: one of sixteen names (`chat colors` shows them), a theme token (`dim`, `accent`, `info`, `success`, `warning`, `error`), or a hex; `-` puts the built-in default back. `colour` works too. |

**The settings are in the Chats pane.** Click the **⚙** on the **Chats** tab: they open beside the
messages, and the ⚙ or **✕** closes them again. A colour or a hidden channel applies to the lines
that come from then on; those already in the pane stay as they are. In a pane docked on the right or floating in a window of its own they open under the
messages. (On a Scrye before plugin API 1.28 they are a **Chat** panel on the HUD instead, and the
phone still shows them as one, on its Panels tab.)

They do the same by mouse as the commands above, the Trade tab's way: the left column lists every
channel in its colour — click one to *pick* it (it turns bold with a `>`), then click a colour
in the right column to paint it. Each channel line carries its own `hide`/`show` link, a `pane` link
(dim while the channel shares Chats, lit once it has a pane of its own) and a `notify` switch
(dim = off, lit = on; on the tell line it switches tell notifications), and a
box underneath takes the verbs without `chat ` (`hide gamers`, `color party lime`). Both settings
persist per character. In the command form the colour is the last word, so a channel with a
space in its name works too: `chat color Viking Trade teal`.

At most one notification fires per line: a tell beats a subscribed channel, which beats a watched
name. The old miniwindow commands (`chatwin`, `chatup`, `chatdown`, `chatend`, `chatsize`) are
swallowed with a note — the pane is a HUD pane now, and scrolls and sizes itself.

---

On a Scrye with plugin API 1.26 (1.2.1) the dim line over the panel's two columns is a **Channels** heading that names the picked channel. The columns themselves are unchanged: every channel line carries four links of its own.

### 3S Vitals — `vitals`

A compact gauge stack: your vitals, plus the current enemy and its health. It works on both feeds
and figures out which bars you should have on its own.

A Viking gets HP / Seid / Vig / Rad by their own named keys. A **Cyborg** gets HP / Power / Heat —
power is the resource and heat is what stops you spending it. A **Gentech** gets HP / PU / CPC, its
two guild pools. A **Mage** gets HP / SP / Umbra / Conc — SP is real for a mage, spells cost it, so it
keeps its bar and the two guild pools follow. A **Juggernaut** gets HP / SP / Heat / Stim, heat and stims
as the percents the guild feed sends. An **Elemental** gets HP / SP / Energy, the guild pool. A **Bladesinger** gets HP / SP / Nekra / Sokra, its two guild pools. A **Shaman** gets HP / SP / Vis / Vis Major, its two pools under the server's own names. A **Necromancer** gets HP / SP / NP, its necro points. A **Priest** gets HP / SP / Mana / Piety. A **Warder** gets HP / Focus / Voids / Boils — no SP bar, since focus is what a warder's weaves cost. None of these have anything in common with each other beyond the package name. **Every other guild** gets HP / SP plus its two guild
pools, labelled with the server's own names for them — so any guild's bars come out right without
the plugin having to know that guild exists. On GMCP the Viking and generic sets carry a fifth
gauge, **Coffin**; the Cyborg set carries it as its fourth.

The bars run from dark to light (2.7.0): light at the tip when full, darker the lower they get, with
the numbers beside them. **HP is green, SP blue and the enemy red** for every guild. The guild's own
pools are violet, brass and teal in the order they are listed, heat is orange and the coffin bone.

| Command | What it does |
|---|---|
| `vitals guild auto` | Detect the bar set from the feed. **The default.** |
| `vitals guild viking` | Pin the Viking set regardless. |
| `vitals guild cyborg` | Pin the Cyborg set regardless. |
| `vitals guild gentech` | Pin the Gentech set regardless. |
| `vitals guild mage` | Pin the Mage set regardless. |
| `vitals guild juggernaut` | Pin the Juggernaut set regardless. |
| `vitals guild elemental` | Pin the Elemental set regardless. |
| `vitals guild bladesinger` | Pin the Bladesinger set regardless. |
| `vitals guild shaman` | Pin the Shaman set regardless. |
| `vitals guild necromancer` | Pin the Necromancer set regardless. |
| `vitals guild priest` | Pin the Priest set regardless. |
| `vitals guild warder` | Pin the Warder set regardless. |
| `vitals guild generic` | Pin the generic set regardless. |

The **Settings** tab has the same choices as buttons, and says which set is active, which feed it's
reading, and whether that was detected or pinned.

### Vitals 3K — `vitalsk`

The same glance for 3Kingdoms, from MIP: HP, SP and your guild's two pools as bars, the guild's own
status lines in the guild's colours, the enemy with its condition and the combat round, and your level
with how far you are towards the next (from the MUD's rounded XP). A pool your guild does not have gets
no bar. The bars are light when full and darker the lower they get (0.2.0), in 3S Vitals' colours: HP
green, SP blue, the enemy red, and the two pools violet and brass.

The MUD sends the pools' names only as you log in, usually before the client is listening. When they do
come they are kept; otherwise name the pools yourself.

| Command | What it does |
|---|---|
| `vitalsk gp1 <name>` · `vitalsk gp2 <name>` | What your guild calls the pool. `-` goes back to the MUD's name. |
| `vitalsk sp` · `gp1` · `gp2` · `guild` · `xp` | Show or hide that part. |

The **Settings** tab does both. Everything is kept per character.

---

## The Viking suite (3Scapes)

Four plugins where there used to be one. Status and World are the two halves of the old panel, cut
along its natural seam; Kingdom and Effects are new — the dynasty pages and the effect timer bar
were never in the classic at all. They're built to run together, and each carries its own commands.

| Plugin | Owns | Alias |
|---|---|---|
| **Viking Status** | The settlement: city, builds, production, people, trade, skills | `build` `atrade` `mkref` `vsk` … |
| **Viking World** | Everywhere you travel *to*: sea, voyage, maps, missions | `vgo` `vnav` `vmrun` `vikloc` |
| **Viking Kingdom** | The dynasty: hird, recruiting, thralls, grudges, war | `vgrudge` |
| **Viking Effects** | The status‑effect timer bar | `vfx` |

**Viking World is self‑sufficient for travel** — it owns `vgo`, the route planner and the mission
runner. What it needs **Viking Status** for is two tabs: **Mission** reads the mission list Status
publishes, and **Plan** draws the grid Status computes. Without Status those two sit empty and
everything else works.

Two more Viking plugins are documented on their own below: **Auto‑Raid** (`araid`), which
dispatches your longships, and **3S Vitals**, which draws a Viking's
HP / Seid / Vig / Rad bars — and every other guild's too.

---

### Viking Status — `atrade` · `build` · `vsk` · `mkref`

The settlement half of the HUD, fed by the `Guild.*` GMCP packages. Thirteen tabs: **Stats**,
**Skills**, **City**, **Builds**, **Production**, **People**, **Settlers**, **Holds**, **Livestock**,
**Trade**, **Trade Auto**, **Trade Log** and **Feeds** (the last being the debugging window — every
package with its burst count and age, and every feed key with its value).

**Livestock** reads `Guild.Livestock`: every herd by building — breed, head, generation, trait,
age, and its constitution / hardiness / vigour / fertility / yield with quality as a percent,
plus *harvest* when there is something to collect and *STERILE* when there is not going to be —
the breeding queue with each slot's animal, trait, meat and countdown, feed per tick, and one
market block per lineage whose livestock market you have looked at (`Lodbrok's Hold`,
`Ericsgard`, …). In a market block each lot's five stats are coloured against your own best herd
of that species: green beats it, dim does not — so a better animal jumps out of a list of
thirty without reading the numbers. A lineage's block stays until the next full burst, which is
the server's own idea of what is current.

#### The auto‑trader — `atrade`

Runs your caravans: reads the market feed, picks what to sell where, and dispatches carts. It knows
the cartyard only releases about one caravan every three minutes, so it holds after each dispatch
and reads the yard's own "Ready in" refusal to set the clock exactly rather than spamming doomed
carts at it.

It also treats a town's demand as an **answer**: zero demand gets no cart however good the price,
and every dispatched cart provisionally debits that town locally, so a quiet stretch between feed
pushes can't stack a second caravan into demand the first already claimed.

**It always loads disarmed.** That is deliberate and not persisted — `atrade on` is a decision you
make each session.

| Command | What it does |
|---|---|
| `atrade` (or `atrade status`) | Armed state, modes, settings, warehouse fill and current mode. |
| `atrade on` / `atrade off` | Arm / disarm. |
| `atrade scalp on\|off` | Buy‑low/sell‑high arbitrage buying. Default **on**. |
| `atrade restock on\|off` | Buy a whole cart of any raw material that drops under the Raw> buffer (or its floor). Default **off**. |
| `atrade refined on\|off` | Also sell refined goods — bread, tools, cloth… Default **on**. |
| `atrade notify on\|off` | A phone buzz per confirmed dispatch. Default **off**. |
| `atrade exempt` | List the goods held back from trading. |
| `atrade exempt <good>` | Hold/release one good. `atrade exempt clear` releases all. |
| `atrade floor <good> <n>` | Never sell that good below `n` units in the warehouse. |
| `atrade floor <good> 0` (or `off`) | Clear that floor. `atrade floor clear` clears every one; `atrade floor` lists them. |
| `atrade floorset <good>` | Apply the Trade tab's **Floor** box to that good — the same command the right‑click menu runs. Setting the same value again clears it. |
| `atrade stats` / `atrade stats reset` | Session totals — carts each way and rough daler in and out. |
| `atrade log` | The last 15 trades. |

**When a trade is logged.** Each row is written at the moment the daler actually moves, which is
not the same moment for both sides. A **buy** pays at the yard, so it logs when the cart leaves. A
**sell** is paid when the cart reaches the town and comes home, so it's held until the feed shows
that cart back and logged then — the Trade Log lists what's still rolling and what it's worth in the
meantime, so nothing looks forgotten in between. Carts in flight survive a restart: one still out is
picked up again, and one that docked while Scrye was closed is logged and marked as such.

The daler figure is the trader's own estimate — price × units — because the feed carries no per‑cart
takings. What changed is *when* it is counted, not how exactly it is known. Manual `mkdispatch`
carts are different again: they log immediately, as `MAN`, and stay out of these totals.

A floor **raises** the category reserve, never lowers it, and a floored raw material restocks when
it drops under its floor rather than under the Raw> buffer.

**Raw materials move in whole carts, both ways.** A cart costs the same yard time whether it carries
20 units or 313, so the Raw> buffer (or a floor) is a *minimum that triggers a restock*, never a
target: one unit under the line and the restocker buys a **full cart**, capped only by what the town
has, your budget and warehouse space — a partial cart still goes when those bind. The other half is
on the sell side: a raw is sold only once a **whole cart of surplus** sits above the minimum, so the
pile lives between `min` and `min + cart` and the cart you just bought is never shipped back out.
Under warehouse pressure (the `soft` fill) that relaxes to the ordinary dispatch minimum — space
matters more than yard time then. Refined and special goods are unaffected; they are never restocked.

**Numbers** — `atrade <name> <n>`:

| Setting | Default | What it means |
|---|---|---|
| `keep` | 20 | Units of *every* good held back from selling (your mission reserve). |
| `stock` | 300 | The Raw> buffer — the minimum kept on raw goods, and the line a restock triggers under. Raw goods are timber, iron, ore, furs, grain, mead, fish, sunstone, spoils and honey. |
| `reserve` | 5000 | Daler never spent below this. |
| `margin` | 1 | Minimum profit per unit before the scalper will buy. |
| `carts` | 0 | Max carts at once. 0 = auto, from your Trading Post tier. |
| `min` | 70 | Minimum % of cart capacity before a cart goes out. |
| `rel` | 40 | Value floor — a cart must be worth this % of the best load available. |
| `flush` | 500 | A pile this big jumps the queue and ignores the value floor. 0 = off. |
| `soft` | 70 | Warehouse fill % that enters PRESSURE: rank by biggest pile, pause scalping, drop the value floor. |
| `full` | 90 | Warehouse fill % that enters CLEARING: stop buying entirely. |
| `clear` | 25 | Minimum cart fill % while clearing (replaces `min`). |
| `escort` | 5 | Escort size per cart (1–20). |
| `yard` | 180 | Seconds held after each dispatch. A real refusal overrides it with the exact number. |

#### The build planner — `build`

| Command | What it does |
|---|---|
| `build` | Print the planner rows into the output pane (the Builds tab is the better view). |
| `build all` | Show or hide maxed (tier 5) buildings. |
| `build refresh` | Redraw from current feed values — no MUD traffic. |
| `build scan` | Read every building's tier costs and requirements from `vbuild list`, gagged, and remember them. |
| `build start <name>` | Affordability‑checked build — refuses if maxed, already building, requirements unmet, or unaffordable. |

`build scan` runs itself 20 seconds after each connect. There's no GMCP source for build costs, so
this scan is the real mechanism, not a fallback.

#### The market — `mkref` · `mkdispatch` · `mkunits`

| Command | What it does |
|---|---|
| `mkref` | Refresh prices. **Now a fallback** — with the `Guild.TradeGoods` feed live it says so and sends nothing. |
| `mkdispatch buy\|sell [qty] <good> <town>` | Send one cart by hand. `qty` defaults to the Units setting, clamped 20–1000. Good names match longest‑first (`fine furs`, `salted fish`); towns match exact, then prefix, then substring, so `lodbrok` finds Lodbrok's Hold. Logged as `MAN` and kept out of the trader's counters. |
| `mkunits` / `mkunits <n>` | Show or set the manual cart size. Default **100**. |

#### Skill Watch — `vsk`

Scans `vskills` for every skill's level, point cost and daler cost, and prices each row against your
live pools and daler. There is no GMCP package for the skill listing, so the text scan is the only
way — but the affordability half comes straight off the feed, and each pool is paired to its GXP
track by **matching values**, not by assuming the names line up.

| Command | What it does |
|---|---|
| `vsk` | Help plus a one‑line status. |
| `vsk refresh` (or `vsk scan`) | Rescan. (`vskills <tree>` typed in the game rescans just that tree.) |
| `vsk peek` | The raw last capture, with what each line parsed as. |
| `vsk feed` | Which state key each pool and daler is actually read from, and its value. |
| `vsk auto on\|off` | Rescan at login. Default **on**. |
| `vsk alert on\|off` | Notify when a skill becomes trainable. Default **off** — and it fires on the crossing only, never on the first render after login. |
| `vsk src <pool\|daler> <path>` | Read that number from a different state key. `-` clears it. |
| `vsk clear` | Forget the scanned catalogue. |

#### The rest

| Command | What it does |
|---|---|
| `vstock` | Refresh warehouse stock. **Now a fallback** — with `Guild.Warehouse` live it says so and sends nothing. |
| `vtick on` / `vtick off` | Keepalive: send `l` every five minutes. |
| `vikdump` | Print every feed key seen this session and its value. |
| `vplan clear` | Forget the tracked building placements and redraw. Doesn't touch the game. |
| `vikbar` · `viktab` · `markwin` | Swallowed with a note — panels are shown, hidden and switched in the HUD. |

#### With the mouse

**Trade tab.** Left‑click a good's **name** to hold/release it (held names go amber, floored ones
blue). Right‑click it for a menu — hold or release, set the floor, clear it. Click a **town cell**
to dispatch that good there for the configured Units; buy cells are blue, sell cells green. Click a
line in the quick‑dispatch list to send that exact cart.

**Skills tab.** Left‑click **INFO** or the skill name for `vhelp`. Right‑click either for
**Info / Train** — `vtrain` is reachable only through that menu, on purpose, because it spends
points and daler and shouldn't sit under a stray click.

**Stats tab** has a *Commit patrol* button; **Builds** has *Scan costs*; **Production** has the
stock refresh.

---

On a Scrye with plugin API 1.26 (2.30.0) the tabs are drawn rather than written. **Stats** has the four pools and the gxp tracks as bars over the list, and each figure — daler, rank, renown, missions, threk, ledung — as a row of its own; an incoming raid or war host is a red row. **Builds** is a row a building: its tier step in the tier's colour, each cost green when you have it and red when you do not, and *ready*, *short*, *needs*, *building* or *max* as the badge. **City** lists ships (where bound and when back, or *docked*) and carts; **Production** what each good makes or drains a tick, the routes, and the warehouse with a good's grades beside it and the amount at the right. **Holds**, the hird guard and staffing on **People** (staffed green, vacant amber, with what the post wants), **Settlers** (mood as a bar, income and upkeep as figures) and **Livestock** (a herd with its quality as the badge, breeding slots with their time left, market lots that keep their right-click buy menu) are rows too. The Trade, Trade Auto, Trade Log, Skills and Feeds pages sit in the same striped list but stay lines of text, links and all; the refinery bars, the inputs and the buttons are untouched. On an older Scrye the text pages stay.

### Viking World — `vgo` · `vnav` · `vmrun` · `vikloc`

Everywhere you travel to. Six tabs: **Sea** (live voyage, the chart, resolve options, saga),
**Voyage** (boons, aids, goods, curios), **Map** (the territory grid with click‑to‑travel),
**Mission**, **Plan** (computed by Viking Status, drawn here with the other maps) and **Travel**.

Routes are **planned, not remembered**: the plugin reads the territory's edge grids from the feed
and works out the route itself, so naming a spot with `vikloc` is all it takes to be able to walk
there — the list isn't limited to places with a hand‑recorded route.

| Command | What it does |
|---|---|
| `vgo <town>` | Walk to a settlement. Matches its travel code, its full name, or any part of the name. |
| `vhere <town>` | Tell the plugin where you're standing, so routes plan from the right place. |
| `vikloc <x> <y> <name>` | Name a map cell — which is also what makes it travelable. `vikloc <x> <y>` with no name clears it. |
| `vmgo <n>` | Walk to mission `<n>`'s town and hand it in. |
| `vmrun` | Run every mission that has a route, then travel home. Typing it again stops the run. |
| `vmrun stop` | Break off. |
| `vmrun pace <secs>` | Wait between missions. Default **2**, range 0.5–30. |
| `vicons` (or `sicons`) | Toggle the drawn icons on every grid here. Default **on**. |

**Auto sea‑navigation — `vnav`.** Turned on, it tours the charted islands, wrecks and objectives
nearest‑first and resolves each node it stops at by your preference list.

| Command | What it does |
|---|---|
| `vnav on` / `vnav off` | Auto‑navigation. Default **off**. |
| `vnav resolve <list>` | The preference list. Default `hold,evade?hull<40,hunt,ration,salvage,resupply?supplies<50,plunder`. |
| `vnav resolve off` | Hold at every node and resolve them yourself. |
| `vnav resolve first` | Always take whatever the MUD offers first. |
| `…,*` at the end of a list | Last resort: answer an option set you don't recognise with its first offer. |
| `vnav reset` | Forget what's been toured, so every charted feature is a candidate again. |

The list is comma‑separated keywords, each optionally carrying a condition — `evade?hull<40` means
*evade, but only if hull is under 40*. Metrics are `hull`, `morale`, `supplies` and `stress`. The
first entry that is both offered and true is the one it takes. There's no `vnav` status command; the
Sea tab's top line always shows it.

**The options depend on the encounter**, and your list will meet sets it doesn't know. When that
happens the bot does not guess: it prints what the node actually offered, tells you none of it is in
your list, and holds there — once per node, not once per burst. Add the word and carry on, or end
your list with `*` to let it take the first offer at any node it doesn't recognise.

**With the mouse.** On the **Sea** tab, click a chart cell to queue a course to it and click a
resolve option to take it; there's a *Clear voyage queue* button. On **Map** and **Travel**, clicking
a town name walks there. Clicking a **terrain cell** travels to it if that cell is somewhere you can
go — a town, or a spot you've named with `vikloc`; anything else just tells you what's there. Both
the Sea and Map tabs carry an **Icons on/off** button (the same as `vicons`). On **Mission**,
clicking a row walks and hands in that mission; buttons cover Run all, Stop, Fetch and Submit.

---

On a Scrye with plugin API 1.26 (1.5.0) the text beside the charts is drawn. On **Sea** the ship's hull, morale, supplies and stress are bars (stress is the one where low is green) and the voyage's state, position, threat, captain and crew are a row each; with no voyage under way the fleet is listed, a ship a row. **Voyage** counts boons, aids, goods and curios as rows, **Map** lists named locations with what they are and where, and **Mission** shows each mission as a row whose town is the link that walks there, with what it needs and the rep. The charts, the map, the town links and every button are as they were.

### Viking Kingdom — `vgrudge`

The dynasty half — content the old panel never showed at all. Seven tabs: **Hird** (the roster with
levels, atk/def, loyalty, status, champions, and the bond matrix), **Recruit** (what each post wants
in a hire, the hiring hall, training, the spymaster, varangians), **Thralls**, **Grudges**,
**Kingdom** (lineage standings, trade reputation, diplomacy), **Dynasty** (house, spouse, children,
schooling, heir) and **War**.

| Command | What it does |
|---|---|
| `vgrudge` | Print the grudge board — every town with a raid cooldown and how long until it cools, soonest first. Towns not listed are ready to raid. |

That's the only command; everything else is read from the tabs. The **Grudges** tab is the other
half of auto‑raid's targeting, so it's worth a look before arming the raider.

---

On a Scrye with plugin API 1.26 (1.2.0) the seven tabs are drawn rather than written. The hird's counts and its roster are rows — level, age, attack/defence, status and mode beside the name, loyalty as a coloured figure, a champion starred — and so are the grudges (the cooldown as a red or amber figure), the lineage standings, trade reputation, diplomacy, recruit needs, thralls by building and the dynasty. The bond grid and the War tab stay as lines of text. On an older Scrye the text pages stay.

### Viking Effects — `vfx`

Every active status effect as a countdown bar, scaled to the longest duration seen this session,
ticked down locally between server refreshes and sorted soonest‑first. It warns on screen — and
optionally on your phone — when something is about to drop.

| Command | What it does |
|---|---|
| `vfx` | The settings line, then the whole effect list. |
| `vfx warn <secs>` | The threshold at which an effect counts as expiring — also the red line on the bars. Default **30**. |
| `vfx notify on\|off` | Buzz the phone when something crosses that line. Default **off**. |

Bars run red at or under the warn threshold, amber up to four times it, green above. An effect that
hits zero locally shows `gone?` for a few seconds rather than vanishing, in case the server just
hasn't refreshed yet. The god's name and focus are shown without a countdown, because the server
gives the expiry as a wall‑clock time the plugin sandbox can't anchor.

---

On a Scrye with plugin API 1.26 (1.1.0) the list is drawn: every effect is a bar that runs down from the longest it has been seen, green, then amber, then red under the warn line, with the time left beside it; the god and focus are a heading over the bars. On an older Scrye the text list stays.

### 3S Juggernaut — `jug`

The Juggernaut guild HUD, from the guild's GMCP feed. Five tabs:

- **Status** — heat and stims as bars, battery, ammo, missiles and clan powers against their
  max, jump jets / low light / follower stim when they're on, the fight (the target's condition,
  rounds on it, hits last round, frenzy), and the suit you wear with its level, guild xp toward
  the next level and valour.
- **Suits** — every suit, highest level first, with its guild xp and valour; the one you wear is
  marked. Kills in this suit and in all suits underneath.
- **Loadout** — the weapon mounts with their ammo, the skills against their max with the cost of
  the next point (green when you can afford it), and the tech tree.
- **Session** — this login's kills, time and kills per hour, the best, smallest and last kill with
  the server's class number for each, missiles and clan powers used / wasted / donated, the same
  since reset, lifetime combat, and every kill this login newest first with its rounds and damage.
- **Clan** — title, clan and honour, rank, evaluation, vault, storage, the depot and what it is
  building, and your kill totals.

| Command | What it does |
|---|---|
| `jug` | Print the Status page into the output window. |

Two numbers are shown as the server's own until their meaning is confirmed: **Reset** (`reset_pct`,
which climbs slowly out of a fight) and **Battery**.

---

On a Scrye with plugin API 1.26 (1.1.0) the five tabs are drawn rather than written. Heat, stims and the suit's progress are bars over the Status list; the summary is the panel's heading. **Suits** lists each suit with its level and valour and the way to its next level as a coloured figure, the worn one in the accent. **Loadout** shows mounts, skills and tech as rows — have/max as a dot and figure in red, amber or green, and what the next level costs beside it, green when you can pay. **Session** has the tallies as rows and one row a kill: rounds and damage, the class at the right. On an older Scrye the text pages stay, and the alias prints the same text either way.

### 3S Cyborg — `cyb`

The Cyborg guild HUD. Four tabs:

- **Status** — power against its max, stored power and regen, heat with an overheating flag,
  adrenaline, pain editor, stims, ammo and its loaded type, SI level, guild xp against the cost
  of the next step, credits, rank and time in the guild.
- **Implants** — the activated systems, two columns, sorted.
- **Chassis** — hardpoints, power grid, weapon array, machine percent, then every body slot used
  and free.
- **Combat** — kills total and this login, combat rounds, online time, the strategy order and the
  firing patterns.

| Command | What it does |
|---|---|
| `cyb` | Print the Status page into the output window — a glance without opening the panel. |

That's the only command; everything else is read from the tabs.

Two pairs are worth knowing about because they look like one number and aren't. **Power** is your
working pool (`power`/`power_max`); **Reserve** is a separate store an implant grants, shown beside
it. **Ammo** is what's in the gun and the second figure is what's in the case — when the gun empties,
the case tops it up, so the two are shown side by side and never divided. **SI** reads as
`107 -> 108   54.78%`: the percentage is progress toward the next level, and at 100% the level
ticks over. **Control** on the Chassis tab is what your active implants draw against everything you
could draw, with the remaining headroom spelled out — that's the number that tells you whether you
can switch another implant on.

---

On a Scrye with plugin API 1.26 (1.2.0) the four tabs are drawn rather than written. Power, heat, adrenaline, the pain editor, stims and guild xp are bars over the Status list (heat red as it climbs, with OVERHEATING beside it), and the chassis capacities are bars on Chassis. The rest of each page is a striped list under its headings; the implant and slot names and the firing patterns stay as lines of text inside it. On an older Scrye the text pages stay, and the alias prints the same text either way.

### 3S Crafting — `crafthud`

A HUD for the crafting system, any guild. It reads the `Craft.*` packages (3Scapes sends them
once the client asks for `"Craft 1"`, which Scrye does) and sends nothing by itself: the only
commands it can cause are the ones you click. Seven tabs:

- **Status** — storage, souls and the production queue as bars; then what wants doing at a
  glance: items ready to collect, skills with the xp to train, the Dismantler and whether
  automation is on. Under that, each block only while it has something in it:
  **Production** (what each building is making, a live countdown, how deep its queue is - a
  stalled queue says what it is short of on a line of its own), **Gathering and refining**
  (every gatherer, transmuter and refinery with the time to its next unit, or the server's own
  reason when it has stopped), **Refineries** (each stage it has open, with its share),
  **Ready to collect** (with the quality and when it expires) and **Under construction**
  (a countdown, or *pending* with what it still needs). Then **Buildings**: every building
  there is, grouped by realm, with its tier at the right - T0 for one not built - and what the
  next step costs. Last, your realm levels with their drop standing, and your bonuses.
- **Materials** — everything in store, grouped by category, with the quantity, the best
  quality and the qualities held; the heading says what last came in.
- **Skills** — every skill grouped by realm, with trained rank (and the rank the banked xp
  has already earned), xp toward the next, and the training price. One with the xp to train
  is marked *xp ready*; a locked one is dimmed.
- **Tokens** — a row of tiles a realm, tier 1 at the left, each in its tier's colour when you
  hold some.
- **Market** — the open token exchanges, material orders and scroll orders.
- **Recipes** — what you know, under its building, with materials, time and rank; then the
  catalogue as a row a building (how many recipes, which ranks, and whether you have built it).
  What a refinery refines is on Status, not here.
- **Raw** — anything that has arrived non-empty and has no row yet, under the server's own
  name. Empty most of the time; worth a look after the game adds something.

The realms wear the same colours everywhere - Chaos red, Fantasy purple, Science blue, global
and any-realm yellow - and each tier T0-T5 has a colour of its own, shared by buildings and
tokens.

**What clicks.** Spending tokens or materials is always a right-click *menu*, never a bare
click, so a slip of the mouse costs nothing.

| Click | Left | Right (menu) |
|---|---|---|
| A building | `cbuild info <name>` | Build it, or upgrade it to the next tier (`cbuild build <name> confirm`) |
| A skill | `chelp <skill>` | Train it (`ctrain <skill>`); a locked skill has no menu |
| A known recipe | `crecipes <name>` | Make 1-5 (`cmake <building> <name> <qty>`) |
| A refinery, or one of its stages | `crefine` | On a stage: set its share (`crefine allocate <realm> <material> <n>`) |
| A realm's heading (Buildings, Skills) | Fold or unfold that realm | |

| Command | What it does |
|---|---|
| `crafthud` | Print the Status page into the output window. |
| `crafthud recipes` · `crafthud recipes <building>` | Print the catalogue, or one building's recipes - the catalogue is some 700 recipes, too many for a panel. |
| `crafthud fold <realm>` · `crafthud foldskills <realm>` | Fold or unfold a realm in the building list or the skill list (what the headings do). Folds are remembered. |
| `crafthud qty <n>` · `crafthud qty` | Add a quantity of your own to the make menu (above 5), or take it off again. |
| `crafthud pct <n>` | Add a share of your own to a refinery stage's menu. |

A finished job is announced in the output window.

On a Scrye with plugin API 1.26 (0.20.0) every tab but Raw is drawn - bars, tiles and striped
lists under headings - with every click and menu above where it was. An older Scrye shows the
same content as text, where a block that is empty says so instead of being left out.

---

### 3S World Events — `wev`

3Scapes announces a world event to everyone at once, in the middle of whatever is scrolling by.
This plugin catches the announcement from GMCP (`WorldEvent.Announce`), so it is not lost in a
fight. The **Events** tab shows the latest event: its theme, realm, region, difficulty, the text, and how
long ago it was announced. It goes when the event has closed; `wev history` prints the ones before it.

**Open now**, at the top, lists every way in that is open (0.3.0): the portals, and the
*primordials* by name, each with its region, realm, difficulty and the time until it closes. The
colour of the name is the realm's. The game sends the list when you log in and again when something
opens or closes; the time counts down in between. The latest event says
**Closes in** too. Under the list is how long it is *at most* until the next portal and
the next primordial: the game only says "under 2 hours", so it is counted down from there, and so
the plugin sends the game's own `worldevent` once after every login or relogin, which is more exact
(`wev login off` stops that; typing it yourself works too). **Tokens** shows the portal and boss tokens you have
earned and how many can still be earned per difficulty.

A new event gives a notification (on a paired phone too) and a beep. The list keeps the last 50
events between sessions and is shared by all your characters on the MUD. An event several of them
hear at once is listed and notified once. Something that opens without being announced is told from
the list instead. If the panel is behind another page of a
[book](#books--several-panels-in-one-place), its tab lights up until you open it (0.2.1, Scrye 1.24).

**The Map tab** draws an event's dungeon as you walk it (0.2.0). It only listens: no step is sent
to the game, and nothing walks for you. Every room you have been in is drawn, with the ways between
them and a dashed square for each exit you have not taken; `E` is the entrance, `v` and `^` stairs,
`T` a treasure room, and the ringed one is you. Point at a room for its name and exits. Each floor
has its own map. Above it are the floor, the rooms walked, the exits left to try, and the enemies
and time left as the server reports them (every five minutes; the time counts down in between).

One room of a floor may have *swirling patterns of energy* on its walls; the map marks it `M` and
says so. Type `study patterns` there and the map takes in the whole floor: the rooms you have not been in as dark squares, and `B` the
boss, `P` a puzzle, `T` treasure, `S` stairs, `M` the pattern's own room. The pattern does not say
how the rooms are joined, so the ways between them still appear as you walk. If it does not fit the
rooms you have walked, it is not used and the output says so.

The rooms in there share one number, so the map counts your steps. If something moves you in a
way it cannot explain, it says *lost* and draws nothing until you reach a room it knows. The map is
kept when you step out, reconnect or restart, and starts afresh in a new dungeon; **Start over** (or
`wev map new`) does it by hand. When the boss is dead the map says *finished*; it can still be read until you enter
the next dungeon. 3S Map is put on hold while you are inside.

| Command | What it does |
|---|---|
| `wev` | Print what is open and the latest event. |
| `wev open` | Print what is open, with the time until it closes. |
| `wev history` | Print the list, newest last. |
| `wev notify on\|off` | The notification. Default **on**, per character. |
| `wev sound on\|off` | The beep. Default **on**, per character. |
| `wev login on\|off` | Send `worldevent` once after a login. Default **on**, per character. |
| `wev map new` | Start the dungeon map over from where you stand. |
| `wev raw` | The WorldEvent messages as the server sent them, for working out what they mean. |

An event that came before the plugin was
switched on is listed as *before* that time. Needs Scrye 1.23.1.

---

### 3S Compendium — `mdb`

A personal hunting log that fills itself in, any guild. Nothing is typed in and nothing is sent
to the MUD: it listens to feeds the client already has (the room, what is in it, deaths, your
fights, your XP) and keeps one entry per monster per area. The book is shared by all your
characters on the same MUD.

What an entry holds:

- **Sightings and kills.** A sighting is one visit to a room with the monster in it; a kill is
  any death of it, and *yours* is the share your character dealt. Your name is learned from a
  "You dealt the killing blow" line or a chat line you send, or set with `mdb me <name>`.
- **Fights, per character.** For a monster that fought you: how long a fight takes, the
  server's round count, the lowest your hit points fell, what a kill pays in XP, and the hit
  points it cost when it fought you alone. These are kept for each of your characters and the
  panel shows the numbers of the one you are playing.
- **What it gave.** Coins and items taken after a kill, and what fell on the floor when a
  corpse was destroyed. *(0.13.0)* With 3S Loot on, also what it **drops**, taken or not, and how
  often: "Scrappy looking pistol 3 of 12" is three of the twelve kills 3S Loot looked at.
- **Yours.** A note and a few tags (`avoid`, `quest`, `good-xp`...), never touched by the feed.
  Tags that warn - `avoid`, `danger`, `deadly`, `aggro` - show in red, and 3S Farmer leaves a
  monster tagged `avoid` alone.
- **Where.** The rooms it has been seen in; a room's name clicks to the mapper's route, and its
  right-click menu walks there.

An area with levels - a Megacity floor, a Sea of Chaos opened at a level - is kept per level
(`Megacity [20]`), so the same monster at two sizes is two entries. `setsea <n>` sets the sea's
level by itself; `mdb level` sets any other.

Five tabs:

- **Here** — the room you stand in and each monster in it: seen how often, killed how often
  and by you, when last, what a fight with it is like, and your tags and note.
- **Area** — every monster recorded in this area, most killed first, with what a kill pays and
  how long it takes for this character.
- **Best** — what pays, by area: click an area to open it into its monsters, best XP a kill
  first, with time, XP a minute of fighting, and coins.
- **Items** — everything a monster has given, by area, with how often and from whom. Type in
  the search box (or `mdb items <word>`) and only matching items show, every area that has one
  already opened - so "sword" answers both which monsters and which areas.
- **Notes** — every entry that carries a note or a tag.

Click a monster's name anywhere in the panel and its whole entry opens under that row; click
again to close it. `[note]` and `[tag]` in an open entry put the command in the input box,
ready for the text.

| Command | What it does |
|---|---|
| `mdb` | The areas in the book. |
| `mdb here` · `mdb area [name]` | The monsters in this room, or in an area (this one when no name is given). |
| `mdb <name>` | Every entry whose name contains `<name>`, with your other characters' numbers beneath your own. |
| `mdb best [area]` | What pays: measured kills, best XP first - the whole list, where the tab is capped. |
| `mdb drops <item>` | Which monsters have given it. |
| `mdb items [word]` · `mdb items -` | Search the Items tab for a word; `-` shows everything again. |
| `mdb note <name> = <text>` | Your note on it (nothing after `=` clears it). |
| `mdb tag <name> = <words>` | Your tags on it. |
| `mdb tagged [tag]` | Everything with that tag; with no tag, the tags in use. |
| `mdb level [text]` · `mdb level -` | The level of the area you stand in: show, set, or clear. |
| `mdb export` | Write the book to a file in Scrye's exports folder. |
| `mdb import [file]` | Merge a file into the book (no file: what is there). The merge keeps the larger of each count, so importing the same file twice changes nothing. |
| `mdb ignore [name]` · `mdb unignore <name>` | Never record it - your own followers arrive as monsters - or record it again. |
| `mdb forget <name>` | Delete its entries (it asks first). |
| `mdb me [name]` | Show or set which killer is you. |

On a Scrye with plugin API 1.26 (0.11.0) the five tabs are drawn as striped lists: a monster is
a row with its kills at the right - or *new*, *not killed* or *ignored* - and its tags and note
on a line under it. Best and Items are grouped under area headings that open on a click, and
under an item each monster that gave it is a row of its own. An opened entry still sits under
its row, with every link in it. An older Scrye shows the same content as text.

---

### 3S Mercenary — `mhud`

Your hired mercenary, any guild — a merc is an NPC anyone can hire, so this is its own plugin
beside Vitals rather than a tab in a guild HUD. It reads the five `Merc.*` packages (3Scapes
sends them once the client asks for `"Merc 1"`, which Scrye does) and nothing else. Four tabs:

- **Status** — HP, stamina and action points as gauges, the merc's own target and how much of
  it is left, then the page: class and weapon type, permanent level against its cap and the
  level of *this hire* against its own, regen per round, whether it is following, whether it is
  dormant. Anything the feed sends that nobody has named yet (`status`, `cost`, `theme`,
  `gender`, `abils`) is printed raw under its own key in a "not yet understood" line — read it
  off the panel, say what it is, and it gets a label.
- **Stats** — xp toward the next permanent and instance level, unspent skill points, the fund;
  this session's rounds, damage out and in, healing and abilities beside their lifetime twins;
  and what has been spent, with its three parts.
- **Talents** — every talent with its points, effective value and level gate, sorted by the
  gate, and marked *trained*, *open* or *locked (lvl N)* against the merc's level. The header
  says how many points are free and what the next one costs.
- **Skills** — the same for skills (raw and effective), trained ones first.

On a Scrye with plugin API 1.26 (1.2.0) the four tabs are drawn rather than written. Status
opens with the merc's name and a badge - *following*, *not following*, or *dormant* - then HP,
stamina and action points as bars with the numbers and the regen beside them; the target is a
card with its own bar and is only there while the merc has one; the levels are tiles. Stats
shows xp as bars against what the next level costs, this session's figures in a list with the
lifetime ones beside them, and the spending as tiles under its total. Talents and Skills are
lists: a talent carries a badge for *trained*, *open* or *locked* (a locked one is dimmed),
a trained skill its effective value at the right, with the raw one beside it when the two
differ. An older Scrye keeps the gauges, the text and the tables.

| Command | What it does |
|---|---|
| `mhud bury on\|off` | *(1.3.0)* `merc bury` after each of your kills. Default **off**, per character. `mhud bury` says whether it is sent, and if not, why. |
| `mhud` | Print the Status page into the output window. (`merc` is the game's own command for your mercenary, so the plugin stays off it.) |

The packages arrive as one snapshot and then deltas — a round sends only `stam` and
`target_hp` — and the plugin merges them itself, so it shows the same bars on a client that
predates the state tree's own snapshot/delta rule (below).

**Bury after a kill** *(1.3.0)*: the row under the bars, or `mhud bury on`. Your mercenary gets
something out of the corpse and leaves it as it was, so `merc bury` goes out before 3S Corpses, the
guild power, the coffin and the looting. 3S Farmer and 3S Chaos Sea ask for it at the killing blow;
for kills by hand 3S Loot does, so that plugin has to be on - in areas set to *Nothing* too. It is
sent only while you have a mercenary who is not dormant, and is the only command this plugin sends.

---

### 3S Gentech — `gt` · `gtsys`

The Gentech guild HUD. Five tabs:

- **Status** — PU, PU store and CPC against their maxima, medkits, timeslides and their refill
  clock, capsules, guild level, the guild‑exp and echelon/Order tracks, res credits and the split that feeds them,
  attack/defence bias, efficiency.
- **Systems** — a row per implanted system: on or off, what it's set to, and its live countdown.
  Then the energy field level and the DDB / shield / synthorg loadout.
- **Progress** — division, class and rank, time in the guild and in combat, kills and deaths,
  phase rank, quest points, power slots, the passive bonus factors, and the quartermaster figures.
- **Stats** — this fight's rounds and enemy, the exp and gexp rates, lifetime totals, best and
  worst enemy by class.
- **Config** — the autoguild order, panic heal, HMS, DNA and the gen timer.

| Command | What it does |
|---|---|
| `gt` | Print the Status page into the output window. |
| `gtsys` | Print the Systems page — the one with the countdowns. |

The countdowns arrive from the server about every four seconds, so nothing is ticked locally: a
number on the Systems tab is one the server sent. A countdown at zero reads `--` rather than `0s`,
because a lapsed timer and a stopped clock look identical otherwise.

**Where your gxp goes.** Guild levels stop at **50**; past that you climb *echelons*, and echelons
in turn buy *Orders*. Earned gxp is **split** between two destinations, and you set the split in
game and can change it whenever you like:

| `Gexp split` | Where the gxp goes |
|---|---|
| **100** | all of it to **research credits** — which is what phases experiments, raising your phase rank |
| **0** | all of it to **echelons** — which accumulate toward the next Order |

The Status tab shows the setting with both halves spelled out (`100% to research credits · 0% to
echelons`), sitting directly under Res credits — one of the two destinations it routes between.

Three rows on Status track the results, and they are three different things despite looking like
the same arithmetic:

- **Guild exp** — `gexp` against `gexp + g2n`. The server never sends the threshold itself, so the
  panel adds the two numbers together to get it — in the capture that came to a round 1,000,000 —
  and shows the feed's own `g2n_pct` beside the bar as a live check that the sum is right.
  `to next` spells out what is still owed, and reads **ready** rather than `0 gexp`.
- **Echelons** — `echelon_gexp` against `echelon_required`: echelons **held** against echelons
  **needed for the next Order**. `to Order` spells out the shortfall.
- **Res credits** — the research-credit balance, fed by the split.

**Timeslides** carry a `refill` line under them: at 100% the server hands out a fresh set.

This one was built from a capture taken on **another player's character**. A field whose meaning
the capture didn't establish was shipped under the **server's own field name** with its raw value,
in a *"Not yet understood"* block on the Status tab, rather than under a label that might be a lie.
Seven started there; five have since been named by a Gentech player — `g2n` and `g2n_pct` (the gexp
still owed before the next level, and the same as a percent), `reset_pct` (the timeslide refill
clock), `phase_rank` (how far your experiments are phased — raised with research credits), and
`rush` (a healing power, so it now sits with the systems that toggle). Two are still unnamed and still in the block: **`dgexp`** and
**`illuminated`**. If you play Gentech and recognise either, that block is where to look.

---

On a Scrye with plugin API 1.26 (1.2.0) the five tabs are drawn rather than written. PU, the PU store, CPC, medkits, timeslides, guild exp and echelons are bars over the Status list. **Systems** is a row a system: its setting and time left, and *on* or *off* as a green or grey dot. The other pages are striped lists under their headings; the two-column blocks (autoguild order, rates, bonus factors) stay as lines of text inside them. On an older Scrye the text pages stay, and the alias prints the same text either way.

### 3S Changeling — `clhud`

The Changeling guild HUD, from the guild's GMCP feed. Three tabs:

- **Status** — protoplasm and stamina as bars, super with the time its count comes to, and
  bioplasts; the dissipate, thermotaxis, adrenalize and hyperproliferate abilities, on or off;
  your two instincts and what sets them off; and the form you are in and for how long.
- **Form** — the form's group, form points, time in it, intimacy and perform; what the next form
  costs (marked when your points cover it) and what the last one did, complex and ingested; and
  your familiar.
- **Record** — kills, relinquishes, best kill and arch foe with their class numbers, your guild age
  and how much of it was spent in combat.

`clhud` prints the Status page into the output window.

Built from one capture. **Super** (counts down, about one step every two seconds) and **Reset** are
shown as the server's own numbers until their meaning is confirmed, and the instincts had not been
seen set. Another guild's packages are never read as a changeling's.

---

On a Scrye with plugin API 1.26 (1.1.0) the three tabs are drawn rather than written: protoplasm and stamina are bars, and the rest of each page is a striped list under its headings. On an older Scrye the text pages stay, and the alias prints the same text either way.

### 3S Elemental — `elhud`

The Elemental guild HUD, from the guild's GMCP feed. Four tabs:

- **Status** — your title, form and size; **Energy**, **Vortex** and the **Reset** clock as
  bars, the reset with the time until it turns; every defence (negation, barrier, wave, siphon,
  engulfed, diffused, dissipated) with what it is covering while it is up, and the energy
  shield; your **charges** — blasts, waves and natural convergence, which the reset clock gives
  back, then engulfs and shrouds, which come back at the daily reset — a spent one in red; and
  the panic setting.
- **Energy** — the gexp still owed for the next guild level and how long that takes at the pace
  of the last ten minutes, the lifetime / used / to spend / link totals, and what this session
  has gained.
- **Skills** — every skill against its total and what its next level costs. A skill at its
  total is light green; one you can afford to raise is yellow; one you cannot is orange and
  says how much energy is missing. **Click a skill** for `info <skill>`; **right-click** one
  that can still grow to `enhance` it.
- **Setup** — panic hp and action, resolve, the emit power output, prismatic emission,
  equipollent and consistency.

`elhud` prints the Status page into the output window.

A character that `gswap`s keeps its last elemental figures on the panel, with a line saying
which guild it is in now; another guild's packages are never read as an elemental's. The energy
maximum follows your wisdom and is only sent at login, so after a wisdom change the pool can
read above its maximum until you next log in.

---

On a Scrye with plugin API 1.26 (0.2.0) the four tabs are drawn rather than written. Energy, vortex and the reset clock are blue bars over the Status list. **Skills** is a row a skill: the name is still the link (left click `info`, right click `enhance`), have / total beside it, and the price as a dot and figure — yellow when your energy covers it, orange with *short n* when it does not. On an older Scrye the text pages stay, and the alias prints the same text either way.

### 3S Bladesinger — `bshud`

The Bladesinger guild HUD, from the guild's GMCP feed. Four tabs:

- **Status** — your guild level; the **Nekra** and **Sokra** pools as bars; the **Blur reset**
  and **Portal reset** clocks, each with the time until it turns — the first gives your Blur
  charges back, the second the Portal power's uses; **Regeneration**, a row each for hp, sp,
  nekra and sokra: what the runes on your gear give, the most of it you can use, and what is
  therefore in use — a row whose runes give more than the max says by how much, in amber, since
  that much is wasted; and the evade setting, when one is set.
- **Guild** — how far into the guild level you are, the gxp earned and still owed, how long the
  rest takes at the pace of the last ten minutes, and what this session has gained.
- **Runes** — runes prepared and inscribed, then every rune by name with how many you hold. A
  count that has moved since the plugin loaded says by how much: green up, amber down.
- **Setup** — the evade and evade 2 settings, and any field the guild sends that the plugin has
  no row for yet, under the server's own name.

`bshud` prints the Status page into the output window.

The two clocks are timed from what the server sends, so the time left appears after about
twenty seconds of watching. A character that `gswap`s keeps its last bladesinger figures on the
panel, with a line saying which guild it is in now.

---

On a Scrye with plugin API 1.26 (0.2.0) the four tabs are drawn rather than written. Nekra and sokra are bars in their own violet and gold, the blur and portal clocks in steel, the guild level's progress in green. **Regeneration** is a row a pool: what the runes give and the most that counts, and what is in use as the figure. The rune counts stay as their two-column block of text. On an older Scrye the text pages stay, and the alias prints the same text either way.

### 3S Necromancer — `nchud`

The Necromancer guild HUD, from the guild's own GMCP feed (`info gmcp` in game describes it).
Four tabs:

- **Status** — your title, form and class; your **circle** (the guild level) and the percent of the
  way to the next: at 100% you have the gxp to advance, and past 200% the row says how many
  levels the size of this one that gxp would pay for; **necro points** and **open memory globes** as bars;
  the **Repower** clock with the time until it turns; the hp and sp fuses, regen, and worth /
  protection / veil; the **charges** — teleports, glamors and deathsaves, amber when none are
  left — and your death favor; while there is a fight, the enemy under the guild's short name
  for it with its condition (perfect, bruises, bleeding, emergency, Death — greener the worse it
  is doing) and your rage; and the eight **reagents**.
- **Powers** — every repower-restricted power: ready, used, or not usable in this form, with
  the charges it holds and, for Corpsecion, the time until its reset. Under it, what you have
  memorized this cycle — each power with its tier and how many — and the globe count.
- **Undead** — your follower (not raised, or by name with its health once it is), your
  familiar, the preserved corpses on you and on the follower as two counts, your bloodkin,
  and your last fifteen kills, newest first, each with its time and class. Above them: how many
  kills are logged, and the class of the fifteen added up with the average beside it.
- **Setup** — wimpy, both comtrances (the second with the stat and value it fires at), the shadowsave and deathguard with their command and the hp
  they fire below, the display toggles (hscan, gscan,
  highlight, gbrief, gore), your sponsor, join date, recruits and avenged deaths, and any field
  the guild sends that the plugin has no row for yet, under the server's own name.

On a Scrye with plugin API 1.26 the four tabs are drawn rather than
written: section headings, bars that run from dark to light with the number beside them, tiles
for the fuses, regen and wards, a dot a charge for teleports, glamors and deathsaves, the enemy
and the follower as cards with a badge for their state, the powers and kills as striped lists,
and the reagents as small tiles with one that has run out in red. A heading whose block is
empty - Fight, outside a fight - is hidden. Setup lists what is set as rows - the thing, when it
fires, and its command at the right - with the display toggles as a row of tiles, a switched-on
one in green. An older Scrye shows the text panel throughout.

`nchud` prints the Status page into the output window.

Hit points, spell points and the coffin are not part of the guild's feed — **3S Vitals** draws
them, with necro points beside them. The repower clock moves a percent at a time, so the time
left appears once it has been seen to step twice. A character that `gswap`s keeps its last
necromancer figures on the panel, with a line saying which guild it is in now.

A bloodkin, a rage and a used power have not been seen on the wire yet: those rows
are drawn from the guild's description of them and show whatever the server sends.

---

### 3S Priest — `prhud`

The Priest guild HUD, from the guild's own GMCP feed. It needs Scrye 1.20 or later. Five tabs:

- **Status** — your rank, path, guild level and standing; **mana** and **piety** as bars; how far
  it is to the next guild level, with the pace per hour and the time left once a couple of minutes
  have been seen; favor, faith and morale; the last gxp, and what is left of an offering while it
  runs down. Then the charges — mends, beseech and invincibility, amber when none are left — with
  the clocks of the mend and cleansing resets, and chariot, heal all and maname as ready, used
  or locked. Meditating, reciting, strayed and a holy burden get a row only while they are on.
- **Effects** — everything active on you, with whose protection or where it is when the game says;
  under it the last eight that have **ended**, with the time, so a dropped protection is seen. An
  effect that comes back leaves that list. Last, your acolyte (its mana and beseeches) and servant.
- **Spells** — every attack, healing and miscellaneous spell with its sphere, its reagents and
  what it costs in sp and mana. A spell above your guild level says which level it needs; one
  whose reagent has run out is red and says which.
- **Reagents** — the six lowest as bars, then the whole stock: amber under a quarter of the most
  you can carry, red when out.
- **Setup** — paction, hplan, hplan2 and contingency, each with its command and when it fires,
  the facts of your guild record, and any field the plugin has no row for yet.

`prhud` prints a one-line summary in the output window. Hit points, spell points and the coffin
are not part of the guild's feed — **3S Vitals** draws them, with mana and piety beside them. A
character that `gswap`s keeps its last priest figures on the panel, with a line saying which guild
it is in now.

It was built from one capture of a level 79 priest. An unlocked heal all or maname, a summoned servant
and a command in hplan2 have not been seen yet: those rows show whatever the server sends.

---

### 3S Warder — `wdhud`

The Warder guild HUD, from the guild's own GMCP feed. It needs Scrye 1.20 or later. Three tabs:

- **Status** — your guild level; **focus** as a bar, with the last change beside it while it is not
  full; and the **reset** clock, with the time left once it has moved a couple of steps. Then your
  voids and boils, amber when none are left. While focus is moving, **Focus / min** is the net
  change over the last minute, spending and regeneration together, and **Empty in** is how long it
  lasts at that pace — red under a minute — so you can see whether a strategy costs more than you
  regain. Under that what you are set to (the combat strategy, pwards in order, baijan), what is
  left to the next guild level with the gxp per hour and the time left, and the darkfriends you
  have killed, in all and this session.
- **Skills** — your skills, talents and character levels. The feed sends no maximum for them, so
  they are numbers and not bars. Talents you have not trained are on a line of their own.
- **Guild** — the gxp you have to spend on skills, talents and character, with what is already
  spent; your gxp in all, treasury, box and salutes; and any field the plugin has no row for yet.

`wdhud` prints a one-line summary in the output window. Hit points and the coffin are not part of
the guild's feed — **3S Vitals** draws them, with focus, voids and boils beside them. A character
that `gswap`s keeps its last warder figures on the panel, with a line saying which guild it is in now.

It was built from one capture of a level 92 warder. Which gxp goes to what is read from the server's
field names (`gxp`, `tgxp`, `cgpx`), which the Guild tab shows beside each.

---

### 3S Corpses — `corpses`

Decides what a fresh corpse gets, and does it when a bot asks. It acts for a **Necromancer**
only so far. The rule, in order:

1. **Coffin** — `wrap ground keep`, while the coffin has room. A bare `wrap` would take a
   preserved corpse you are carrying before the one on the ground; `ground` wraps the corpse at
   your feet only, and `keep` never unwraps a weaker corpse to make room.
2. **Preserved** — `preserve corpse`, which leaves the corpse lying on the ground, and then:
   - while you carry fewer than the minimum (10 unless you set it): `get corpse` — it is yours;
   - from there on, with a follower raised: `=get corpse` — the follower picks it up itself.

   Each stands in for the other: what the follower cannot carry you pick up, and what you
   cannot carry the follower takes.
3. **Absorbed** — `absorb`, when neither of you can carry it, or when the ginseng or goldenrod
   that preserving uses has run out. The panel says which.

How each step went is read from the game's own lines, at once: "You prepare the corpse…" sends
the pick-up, "…corpse of <name>: Taken." and "The <follower> takes corpse" confirm it, and "You
cannot carry that much." or "The <follower> cannot carry that much." refuse it. The GMCP counts
— the coffin, the corpses on you, the corpses on the follower — decide the plan and confirm a
step whose line was missed.

A refusal in words makes that carrier **full** on the spot. Silence does not: an unanswered
pick-up of yours counts as a refusal only at 90% encumbered or more, and the follower's only
after three in a row with its count unchanged half a minute later. Whoever counts as full is
tried again once their load drops (`=drop corpse` empties the follower), ten minutes pass, or
you say `corpses reset`.

**Topping up.** The minimum works the other way too. When you fall under it — you absorbed or
used some — the follower gives corpses back with `=give corpse`, one a second, until you carry
the minimum again or it has none left. This runs with or without a bot. Corpses asked for that
have not shown on you after twenty seconds are asked for once more; after that it waits for a
count to move, and the panel says so.

**With a bot.** 3S Farmer and 3S Chaos Sea hand each kill over **first**, straight after the
killing blow, and wait for the answer — twelve seconds at most, so a hiccup cannot stop a run.
Their own looting comes after it (the Farmer's breath and after-kill commands, Chaos Sea's
post-kill delay): the loot stays on the ground when the corpse is dealt with, so an after-kill
command should pick up from the floor, not from the corpse. With this plugin unloaded or
switched off they do not wait at all.

**By hand** nothing is sent. The panel shows the coffin, what you and the follower carry, your
encumbrance, and what the next corpse would get and why. `corpses do`, or the **Do this corpse**
button, runs the rule once on the corpse at your feet.

| Command | What it does |
|---|---|
| `corpses` | The counts and what the next corpse gets. |
| `corpses do` | Work the corpse at your feet now. |
| `corpses min <n>` | The minimum on you: under it you keep corpses and the follower tops you up; from it on the follower takes them (default 10). |
| `corpses topup on` · `corpses topup off` | The follower gives corpses back while you are under the minimum, or not. |
| `corpses on` · `corpses off` | Answer the bots, or not. |
| `corpses reset` | Forget who counted as full. |

The **Settings** tab has the same as buttons: answering the bots, the minimum, and topping up.

---

On a Scrye with plugin API 1.26 (0.6.0) the Status tab is drawn: the coffin is a bar (amber when full), and what you and the follower carry, your load and the next corpse are a striped list, with what was done under **Done**. The buttons and the Settings tab are as they were. On an older Scrye the text page stays, and the alias prints the same text either way.

### 3S Loot — `loot`

Picks up what a kill leaves, by rules you set for each **area** and each **character**. Nothing is
picked up until you have set one: the default for areas without a rule is *Nothing*.

On the **Here** tab, three buttons set the rule for the area you stand in:

- **Everything** — all of it.
- **Only my list** — things whose name holds a word on your list: `pistol` takes "A scrappy looking
  pistol". There is a list for the area and one for everywhere, and coins have a switch of their own.
- **Nothing** — the lists are kept, so you can switch back and forth.

**Seen here** lists what kills in the area have left and how often. **Click a row** to put the thing on
the area's list (*+ add*) or take it off (*on my list*); right-click it to take it everywhere instead,
or to remove the row until the thing is seen again.

The **Log** tab lists what was taken from each corpse, newest first: the last hundred of this session.

**From the corpse or the ground.** Many guilds have a power that removes the corpse, and its things
then lie on the ground. *Take from* says where to look, per character:

| Take from | What it does |
|---|---|
| `auto` | `look at corpse` first: loots the corpse if it is there, otherwise the ground. |
| `corpse` | The corpse only. |
| `ground` | The guild power first, then the ground. |

For the ground it sends `look` and takes only what was not there before, so signs and other people's
gear stay. The answers to `look at corpse`, `look` and `members` are hidden (`loot hide off` shows them). A thing
that cannot be picked up is tried by two or three words of its name, then left alone until you log
out.

**Guild power.** Write the command under *Guild power* and it is sent once for each corpse: after the
looting, or before it with `ground`. It goes out in areas set to *Nothing* too. Leave it empty if a
trigger of yours sends the power already.

**3S Compendium.** *(0.3.0)* What 3S Loot finds after a kill is also written in the monster's entry in
3S Compendium (0.13.0), taken or not. Nothing is told for a kill it did not look at: in areas on
*Nothing*, or with `corpse`, *Everything* and `divvy` off, where it takes all without looking first.
When several mobs have died in the room and the things lie on the ground, they are left out, since
nobody can tell which mob had what.

**The coffin.** With **Wrap into the coffin** on (it is off to begin with), the corpse is wrapped after
the guild power, and what it held is taken off the ground. With `corpse` it is looted first and wrapped
after. It happens in areas set to *Nothing* too. When the coffin is full, or does not take the corpse,
the corpse is looted as usual. The switch shows how full the coffin is. You do not need this with 3S
Corpses, which wraps by itself for the bots: a corpse it has dealt with gets no guild power and no
wrapping from 3S Loot, only a look at the ground.

**Whose kills.** Your own: by your name, your hird's or your mercenary's, or any kill in your own
fight while no other player was in the room when you came in. With another player there it has to
know your name; it learns it from a line you send on a channel, from `members` when you are alone in
the party, or from `loot me <name>`.

Turn on **The party's kills** for the party's too. The plugin reads who is in it from the game's
`members`: when you turn the setting on, when somebody it does not know makes a kill in your room, and
again when the list is more than five minutes old. A `members` you type yourself is read as well.
A pet's kill counts when everyone else in the room is a member. `loot party <name>` adds
somebody the list does not have.

**Coins in a party.** With **Share coins in a party** on (the default), coins are shared with the
game's `divvy` instead of being picked up when `members` lists a party. This works on its own; *The
party's kills* does not have to be on. When a guild power is set, `divvy` is sent after it, once the
coins lie on the ground. If `divvy` is not answered, `get coins` picks them up. Coins still follow
*Coins with my list* and the area's rule.

**With a bot.** 3S Farmer (1.21.0) and 3S Chaos Sea (2.11.0) hand over their own kills, after 3S
Corpses and before their own after-kill commands, and wait up to fifteen seconds. A mob on the
Farmer's no-loot list is not handed over. The Farmer does not wait for a kill a party member made.
Take `get all from corpse` out of your triggers and the Farmer's after-kill commands, or things are
looted twice.

With several corpses in the room at once, `look at corpse` shows one of them; if none is removed between
the kills, the other can be left unlooted.

| Command | What it does |
|---|---|
| `loot` | The rule here, the lists and the settings. |
| `loot all` · `loot list` · `loot none` | The rule for this area. `loot area default` drops it. |
| `loot take <word>` · `loot take -<word>` | This area's list. |
| `loot everywhere <word>` · `loot everywhere -<word>` | The list that counts in every area. |
| `loot default all\|list\|none` | Areas without a rule. |
| `loot coins on\|off` | Coins with *Only my list*. Default **on**. |
| `loot coffin on\|off` | Wrap the corpse, after the guild power. Default **off**. |
| `loot divvy on\|off` | In a party, share coins with `divvy`. Default **on**. |
| `loot from auto\|corpse\|ground` | Where to take from. Default **auto**. |
| `loot power <command>` · `loot power -` | The guild power. |
| `loot party on\|off` · `loot party read` | The party's kills; read `members` now. |
| `loot party <name>` · `loot party -<name>` | Somebody `members` does not list. |
| `loot helper <name>` · `loot helper -<name>` | A killer that counts as you (`hirdmadr` does). |
| `loot now` | Loot the corpse at your feet. |
| `loot log` · `loot log clear` | What was taken. |
| `loot trace` | What was sent for the last kills and what the game answered — for when something was not picked up. |
| `loot forget <name>` | Remove a thing from *Seen here* until it is seen again. |
| `loot copy <character>` · `loot undo` | Take over another character's rules, and take that back. |
| `loot on` · `loot off` · `loot hide on\|off` · `loot me <name>` | |

### 3S Shaman — `shhud`

The Shaman guild HUD, from the guild's GMCP feed. Six tabs:

- **Status** — your title (and rank and subguild, when they say something else), guild level,
  spirits learned, companions and the bond cap (click **Companions** for `shcompanion`); the **Vis** and **Vis Major** pools as bars,
  under the server's own names; terra, caelum, fervor and claw depth; how many powers are
  running; and your guild age with the share of it spent in combat.
- **Skills** — a row for each of the six categories (De Bello Spirituali, Comes Spiritualis,
  Magia Spiritualis, De Natura, De Societate, De Praesidiis): guild xp, the last round's, skills
  held, skills maxed and levels against the level cap, with a total. Under it, every skill by
  category - each category's heading says the GXP it has to spend - lowest tier first (I primary, II secondary, III tertiary), and in Comes Spiritualis
  each spirit's own skills under the spirit's name. **Click** a skill for the game's own help
  page (`shhelp skills/<skill>`); **right-click** it to train it (`shtrain <skill>`) or, with
  *Show here*, to open its short text at the top of the tab (the same again closes it).
  Press **Refresh (shskills)** at the top of the tab, or type `shskills`, and each skill also shows its level and whether it
  can be trained: **ready** in green when its category has the GXP for the next level,
  otherwise how much is missing, or *locked* or *capped*.
- **Powers** — combat powers, pet skillsets, maintained spells and De Societate powers in their
  own groups, running ones first, each marked on or off and maintained, with what it does
  written under it. A pet skillset also says whether its spirit is bonded. **Click** a power
  to toggle it (`shmaintain <power>`, which the guild remembers over a relog); its
  **right-click** menu has the help page and, for a De Societate bond, `shactivate` to raise or
  drop it at once.
- **Leyline** — the discord where you stand, each realm's total, and every area that has drifted
  from baseline, most disturbed first. The link at the top runs `shley`, the game's own list
  of damaged lines and rites.
- **Map** — the Shaman Wilds in colour: forest, hills, mountains, icy plain, lake and river, the
  hall and where you stand, with the wildlife abroad listed under it. Press **Refresh (shmap)**
  to draw or update it; click a cell for what it is and how far from you. The map is read off
  the screen when `shmap` runs - the guild sends no map of its own. Between two of them the mark
  follows your steps (north, south, east, west and the diagonals) from the rooms you enter - the
  wilds answer with one room number for every cell, so a step there is a room arriving after a
  direction went out, told by GMCP or by the room's own short line; when
  it cannot tell where a move took you, the heading says *you have moved: Refresh*.
  The six ancestral manifestations are marked in magenta where you last met each one, and
  listed under the map with their own names; the plugin remembers them between sessions.
  **Gather round** (or `shaman gather`) walks the wilds for you and sends `shgather` on every
  forest, hills, mountains and icy-plain cell that has not been gathered in the last three
  hours, sweeping the land row by row from the north - one row end to end, the next one back -
  and fording rivers on the way. It starts with a `shmap` and asks for another every 40 steps to check
  its place, waits for each room to arrive before the next step, and stands still while
  something fights you. It pauses when the herb pouch is full (raw herbs at their cap, read
  from `shherb` at the start and counted on with each find) - `shherb prepare`, then start it
  again. It stops on **Stop** (`shaman gather stop`), under 40% HP, when it
  loses its place or leaves the wilds, and when the idle guard fires. Where it has gathered is
  remembered, so a round started again does what is left; a `shgather` you type counts too.
  The next round starts on the row the last one stopped on and wraps round to the top, so
  rounds you cut short still get round the whole land. The exits of each room it stands in
  are remembered: a cell that nothing leads into is given up at the first
  refusal, counted apart as *with no way in*, and not looked for again.
  Ground gathered in the last three hours is drawn dark on the map, so what is left stands
  out; a click on a dark cell says when it is back. **Gathered on/off** (`shaman gather map`)
  puts the map back to the land itself without forgetting anything, and `shaman gather forget`
  wipes the record.
  The lines under the buttons say how many spots are due, when the next one comes back, and
  which herbs `shgather` has found since the plugin loaded, by name.
- **Session** — the GXP you have earned since you logged in: the total, per hour (and per hour
  of combat), per round and per fight; what each skill category earned, biggest first, each with a bar of its share that runs from
  light to dark ochre; and your last
  eight fights with their rounds, GXP and GXP per round. **Reset session** starts it over.
  GXP spent on training is not counted as lost, and lifetime figures are not in the feed.

`shhud` prints the Status page into the output window.

The server does not name the area you stand in, so the Leyline tab names it only when exactly
one drifted area carries the same discord, and says so. A skill's own level and the cost of its
next one are not in the feed: the plugin reads them off the screen each time `shskills` runs -
it sends it once itself a few seconds after a shaman logs in or reconnects -
and sets them against the live GXP, so a skill turns ready as you earn it. After you train a
level the costs of that category are out of date until you run `shskills` again - the tab says
so and stops calling anything in it ready. The Status page counts the skills that are ready. The tiers and spirit groups are not in the
feed either: they are the guild's help pages' and `shskills`' as of 6 Dec 2026. Another guild's packages are never read as a
shaman's.

---

On a Scrye with plugin API 1.26 (0.11.0) the tabs are drawn rather than written. The two Vis pools are ochre bars over the Status list and the summary is the panel's heading. **Skills** lists each category with what you hold and its levels, the GXP as the figure, and each skill as a row: the tier and the linked name (left click help, right click train, as before), what the next level costs or how much is missing, and the level as a badge that turns green when it can be trained. A spirit's own skills are indented under the spirit. **Powers** shows each power with *maintained* or *bonded* beside it and *on* or *off* as a dot. **Leyline**, the manifestations on **Map** and the fights on **Session** are rows with their figure at the right. The map itself, its header line and the buttons are as they were; on an older Scrye the text pages stay, and `shhud` prints the same text either way.

### 3S Balatro — `balhud`

A table for the Balatro card game, from the game's own GMCP feed. It follows the account's
game, whichever character is carrying the Balatro Hand. Four tabs:

- **Table** — the deck and stake, the phase, ante, round, money, the hands and discards left
  and the score against its target; the blind being played with its rule, and the hand the game
  last scored as chips x mult; the ante's three **blinds** with their targets, what skipping
  each one pays and the boss's rule, the one that is up marked with `>`; then your Jokers and
  consumables, and **the hand** — every card under the number the game knows it by, in its
  suit's colour. The first row of buttons sends `balatro blind`, `balatro skip`,
  `balatro cashout` and `balatro status`.
- **Run** — every poker hand with its level, base chips x mult and how often you have played
  it, and the deck: how many of each suit and rank are still left to draw.
- **Shop** — your money, the reroll price, and the cards, vouchers and booster packs for sale
  under their numbers; a price is green when you can pay it. **Click a name** for the game's
  own explanation of it (`balatro view <name>`), **right-click** to buy, redeem or open it.
  An opened pack's cards are picked the same way. The buttons send `balatro reroll` and
  `balatro leave`.
- **Profile** — career counts, every deck, the twenty challenges and the achievements with
  what each one asks for. **Click an unlocked deck** to start a run with it (`balatro new
  <deck>`; the game refuses while a run is still going), **right-click** it for a stake once
  you have earned more than one on it. **Click an unlocked challenge** for `balatro challenge
  <n>`.

**Playing a hand.** Click cards in the hand to pick them — up to five; click one again to put it
back. A picked card is starred, and under the hand the panel names the poker hand the pick makes
and what it is worth: `Full house   (40 + 46) x 4 = 344` is the hand's own chips plus the
scoring cards', times its mult — the base, which your Jokers and card effects then add to. **Play** and **Discard** then
send `balatro play` / `balatro discard` with the picked numbers, in the order you picked them;
**Clear** empties the pick, and **Sort suit** / **Sort rank** send `balatro sort` /
`balatro sort nosuit`. The pick follows the cards, not the numbers, so sorting keeps it.
Nothing is sent while the game is still working on your last action. A card marked `!` must be
played; `??` is face down.

**What you own.** Under each Joker is the game's own line about it — its rule, or what it has
stored up (`Stored: +4 Mult`, `Current: +120 Chips`). Click a Joker or consumable for the full
explanation; right-click a Joker to **move it left or right** (Jokers score left to right; the
plugin sends `balatro reorder` with the whole new order) or to sell it, and a consumable to use
it — on the picked cards too, for the ones that want targets.

`balhud` prints the Table page into the output window. The game's large figures arrive as
`3e2` or `4.5e2` and are written out (300, 450) for as long as that is readable.

The game sends its feed when you ask it about the game, so after a login the tabs say
`waiting for Balatro.State...` until you do: **click `balatro status`** on that line (or type
it) and they fill. If a tab stays empty after that, `balhud debug` prints what the plugin has
heard on each package.

Built from one run's captures up to its third shop. Consumables you own, an opened pack and
tags waiting have not been seen filled yet: they are drawn the way the shop's items are, and
will be checked against the real thing when a capture has them.

---

On a Scrye with plugin API 1.26 (0.4.0) the four tabs are drawn rather than written: the run's figures, the blinds (the one that is up in blue, its state as a badge), the poker hands with their level at the right, your Jokers and consumables with what they sell for, and the shop's shelves with the price as a badge — green while your money covers it, red when it does not. Names keep their links and right-click menus. The cards in your hand and the deck count stay as lines of text, which is what lets you click single cards. On an older Scrye the text pages stay.

### 3S Warfields — `wf`

A HUD for the Warfields, the battles beyond the War Gate. The area sends no GMCP of its own, so
the plugin **reads what the game prints**: send `warstatus`, `warmap`, `warmap local`, `warlog`
or `honours` yourself, or press the button on a tab, and the framed box that comes back fills
that tab. Nothing is sent for you unless you press a button, type `wf refresh` or have it walk
(below).

| Tab | What it shows |
|---|---|
| **Battle** | The battle, its size and how hard it is, your side, the scale, each side's players / sectors / colours, and every regiment still in the field with its strength and morale. |
| **Map** | The field as `warmap` printed it: you in yellow, your side's units in blue capitals, the enemy's in red small letters, the unit list under it. It notes how many rooms you have walked since it was read. |
| **Here** | The soldiers in your room, grouped by regiment, with the officer, the colour-bearer and the drummer pointed out. Once `warstatus` has been read each regiment is marked yours or the enemy's. |
| **Log** | The war log, and news from the `[Warfields]` line as it comes. |
| **Honours** | Remembrance, rank in the Order, battles seen and won. |

| Command | Effect |
|---|---|
| `wf` | The battle in a line. |
| `wf refresh` | Sends `warstatus` and `warmap` (on a field only). |
| `wf forget` | Clears what was read of the last battle. |
| `wf walk` | Walks to the nearest enemy unit and leaves the fighting to you; walks on when the room is clear. |
| `wf fight` | Walks there and fights as well. |
| `wf objectives` | Reads this battle's briefing; in the Hall of Gates, every battle's. |
| `wf camp` | Walks back to the room you came in by. |
| `wf stop` | Stops any of them. |
| `wf colours on\|off` | Whether `wf fight` carries a taken colour to your camp and plants it (on unless you change it). |
| `wf hp <under%> <until%>` | The HP floor, `50 90` unless you change it; `wf hp 0` for none. |

**Walking and fighting** *(0.3.0)*. The Map tab has a button for each mode, one for the way
back to camp and one for Stop, and a
click on the map walks to that square, or to the unit on it (that walk ends when you are there, or
when the unit is gone). The walker reads `warmap` as it goes, without showing it on your screen,
and goes round walls, water and other enemy units where it can. One square of the map is 2 x 2
rooms on some fields and a single room on others; the plugin works out which from your steps
*(0.5.1)*. Where it is 2 x 2 it may look through a square before it finds the unit marked there.
Since the units move, the map is read again as soon as a room is finished, and when the room it
came to for a unit is empty. When nothing is marked it goes looking *(0.4.0)*: at anybody in sight
who is not one of your units, where the scouts on the `[Warfields]` line say, towards the enemy's
camp *(0.4.1: `warmap` marks only the units you can see, and at the start that may be none of
theirs)*, then over the ground it has not seen. That is how a scattered regiment's men are found, who are on no map.

- **Walk** stops as soon as an enemy is in the room, says who is there, and never attacks. Under the
  HP floor it does not lead you to the next fight, but it does not pull you out of one either.
- **Walk and fight** attacks with `kill` and the enemy army's word (`kill confederate`), or a
  name's last word. When no word works it says so and leaves the start to you. A soldier whose side is not known is not attacked. Under the floor it
  steps back the way it came until no enemy is in the room, rests, and goes back at the upper number.
- The game does not send the room's list again when men fall or march in, so the walker sends
  `look` after each fight, when a regiment arrives, and now and then while enemies stand by.
- **The way out** *(0.3.1)*. You choose your side with `enlist` at the muster ground, and the room
  that sends you to is remembered: it is where `muster` leaves a battle that is not yet decided.
  Its square is green on the map, and `wf camp` (or **To camp**) walks back to it, not held up by
  low HP or by an enemy it can walk away from. It does not send `muster` for you, since leaving
  early strikes you from the battle's rolls.
- **Colours** *(0.4.0)*. When you take a regiment's colour, **Walk and fight** finishes the room,
  carries the colour to the room you came in by, sends `plant colour` and goes back to the fight.
  It does not stop to fight on the way *(0.5.1)*, unless they do not let it by, and a target you
  clicked before you took the colour waits until it is planted. A colour is planted in the room
  named as your army's camp and in no other; if that is not where it was thought to be, the plugin
  looks for it round about, and tells you when it cannot plant.
  (You can carry one at a time: a second is lost.) **Walk** only reminds you.
- When the battle is decided it finishes the room and stops.
- It stops, and tells you, when your wimpy carries you off, when it cannot get on, and when the
  idle guard fires; and it stops when you leave the field.

Every room of a battle's field shares one room number, like the Sea of Chaos, so 3S Map is
**held** while you are on a field and let go when you step back to the muster ground. The first
time on a new battle's field the hold starts with your first step out of the camp.

**How a battle is won**, from `help warfields`: when the scale tips fully, when every unit of the
enemy's army has fallen with none left to send, or, in some battles, when their commander falls.
Kills, officers, broken units, colours taken and planted, and ground taken all tip the scale, but
only what players do decides it.

Each side also has a task of its own, told in the battle's briefing (`battles <number>`). The Battle
tab shows yours under **To win** *(0.5.0)*, with the odds and the enemy's commander. Press
**Objectives** once in the Hall of Gates and every briefing is read and kept, off your screen; one
you read yourself is kept too. The briefings seen so far do not say that a task done wins the battle.

Not read yet: the hall's `battles` board, volleys and charges, and the map's ground colours (which
side holds what). Whose a regiment is comes from its soldiers' names, from
the camp you enlisted into, from who attacks you, and from the regiment lists in `warstatus`; one that neither places, or whose name
fits a regiment of each army, is shown as "side not known" rather than guessed.

On a Scrye with plugin API 1.26 (0.2.0) the tabs are drawn: the battle as a heading with your side
as its badge, regiments and units as striped lists with their morale in colour, the soldiers in your
room under their regiment, and the map as a grid of tiles in the colours of the ground with each
unit's letter on it. The Log stays as text. On an older Scrye the text pages stay.

---

### 3S Mage — `mage`

The Mage guild HUD, built from a capture of Joakim's own mage. Six tabs:

- **Status** — Umbra and Concentration as gauges and against their maxima; imbues, bridges and
  rifts, with the clocks toward the next batch of imbues and bridges and toward the school spells
  resetting; the gem (what is left before it breaks — it turns red under 25%); guild level with
  progress toward the next, gxp to the next level and gxp to spend; school and title; the
  familiar (name, kind, level, health) and the staff; and the effects currently up, in the
  server's own names.
- **Spells** — the whole spellbook, merged from the seven `Guild.Spells*` packages the directory
  names, shown **one category at a time**: level, current cost with the base cost in brackets
  where a focus has lowered it, the focus standing, and *offline* or *not learned* where that
  applies. A button per category; the choice is remembered.
- **Focus** — every focused spell with its standing, points and cost reduction, most points
  first, against the allowance.
- **Skills** — the skill tree with children drawn under their parent, have/max, the next cost,
  and rows you can afford right now called out. Gxp available at the top.
- **Config** — the perform setting (mode, action, SP threshold) and the contingencies in
  priority order: what gets cast when something drops.
- **Progress** — gxp and gxp/hour, SP burnt since joining, clarity (climbs to 100 and stops),
  whether the guild quest is solved, time in the guild, in combat and channelling, when you joined
  the guild and the school, coins and items donated, and the bonus lines the server writes in
  prose.

| Command | What it does |
|---|---|
| `mage` | Print the Status page into the output window. |
| `mage spells [category]` | Print the spell shelf; a category name or its first letters picks it (`mage spells off`, `mage spells sum`). |
| `mage focus` · `mage skills` · `mage config` · `mage progress` | Print that page. |

One quirk worth knowing: the login snapshot of `Guild.State` sends the character's **total** gxp
in `gxp_last_round`; the panel treats a value in the millions as that quirk and shows only the
real per-round figures that follow.

Built from a capture of Joakim's own mage, so the fields were named by a player rather than
guessed at. One is still unexplained and sits under the server's own name, raw, in a *"Not yet
understood"* block on the Status tab: `school_casts`.

---

On a Scrye with plugin API 1.26 (1.1.0) the six tabs are drawn rather than written. Umbra and concentration are bars over the Status list (they replace the two gauges). **Spells** is a row a spell — level and name, your focus standing, the cost (and base cost) as the figure — under the category buttons. **Focus** shows standing and points with the cost reduction as a coloured figure, **Skills** nests a skill under its parent with the next cost at the right (green when affordable), and **Config** lists each contingency as what is sent, when, and on what. On an older Scrye the text pages stay, and the alias prints the same text either way.

### Auto‑Raid — `araid`

Dispatches your docked longships at a target town, solo or as a convoy. Auto‑targeting picks at
random among the **calm pool** — the towns within 2 heat of the lowest — and rotates on a timer, so
you don't grind one town's heat up. `keep` and `reserve` protect ships at the dock.

**It always loads disarmed**, like the trader, and that isn't persisted.

| Command | What it does |
|---|---|
| `araid` | Status — armed, target, ships, keep, reserve, convoy. |
| `araid on` / `araid off` | Arm / disarm. |
| `araid target <town>` | The manual target. |
| `araid auto on\|off` | Let it pick the town itself. Default **off**. |
| `araid pool home\|foreign` | Which group auto‑targeting raids: home (your lineage, with heat) or foreign (historical, spread at random). Default **home**. |
| `araid ships <n>` | Ships per pass. Default **2**. `araid ships all` (or `araid all`) sends as many as the dock allows. |
| `araid keep <n>` | Always leave this many docked. Default **0**. |
| `araid reserve <ship>` | Never send this one — your voyage ship. `araid reserve none` clears it. |
| `araid hold <secs>` | How long auto‑targeting sticks with a town before rotating. Default **60**. |
| `araid convoy on\|off` | Send one convoy command and let the game crew it, instead of ship by ship. Default **off**. |
| `araid targets` | The valid targets, as Home and Foreign - and it sends `vlongship targets`, whose listing the plugin reads to refresh both lists. The home towns come off the feed (Guild.Kingdom names them by lineage, Guild.City carries their heat); the foreign towns have no GMCP source since September 2026, so the listing is what keeps that list current (a built-in default covers the first run). |
| `araid heat` | Print the per‑town heat table — the names stay clickable there. |
| `araid notify` | Show both notification settings. |
| `araid notify fleet on\|off` | Buzz when ships come home. Default **off**. |
| `araid notify send on\|off` | Buzz on every dispatch. Default **off**. |

Convoy is only used when it's on, at least two ships are wanted, **and** your reserved ship isn't
sitting in the dock — otherwise it falls back to ship‑by‑ship so the named ship can be protected.

**With the mouse.** Clicking any town name — in the panel or in `araid heat` output — targets it.
The Raid tab has toggles for arming, auto‑target, pool and convoy; the Settings tab has an input box
for each of the five values; and the **Raids** tab is the raid log the server keeps (Guild.Fleet's
`raidlog`): every raid with its ship, town, daler and the goods it brought, a total line, and the
same log folded by town — best paying first, a click targets it — and by ship.

On a Scrye with plugin API 1.26 (2.4.0) the panel is drawn. The target is the heading with the arm switch as its badge (amber *armed*, grey *off*); docked ships, pool, convoy, ships, keep, hold and reserve are a row of tiles. The towns are a striped list under **Home** and **Foreign** headings — the pool the auto‑target picks from is marked — with *calm* or *target* beside the town and its heat as the figure; a town is still the link that targets it. On **Raids** the log and its two summaries are lists under their own headings, and a click on a raid or a town still targets it. The buttons and the Settings boxes are as they were.

## Mobile companion

Scrye can serve a small web app to your phone so you can read output, send commands, watch your HUD panels and get push notifications while you're away from the PC. The desktop stays in charge: it holds the connection, runs the triggers and plugins, and the phone is just another view of it. Close the phone, come back an hour later, and it resumes where it left off — or takes a fresh snapshot if it's been away too long.

### Turning it on

Click **📱 Companion** in the bottom bar. The panel shows whether the server is running, a **QR code** to point your phone's camera at, the access token, and everything in this world that can raise a notification — and lets you change it. Triggers have a **Notify tick box** (the change saves to the connected character's profile and applies immediately, no reconnect); plugin settings appear underneath with live switches, and where a plugin reports a list — the chat plugin's watched names and notifying channels — you can add entries and remove them with the ✕. Start and stop the server from there.

Two triggers can't be edited from the panel: an **unnamed** one inherited from a shallower profile layer, because the cascade merges rules by name and there'd be nothing to attach the override to, and any trigger in a **quick-connect** world, which has no profile to save into. Both say so on the row.

The token is deliberately only shown in the panel. It used to be printed into the output pane, which meant session logging wrote a live credential to disk — the panel avoids that entirely.

The same things are available from the command line, which is quicker mid-fight:

| Command | What it does |
|---|---|
| `.companion` | Start the server and open the panel. Prints the URL and this world's session id. |
| `.companion status` | Is it running, where, how many phones are registered for notifications. |
| `.companion tailscale` | How to reach it from outside the house — prints the exact `tailscale serve` command to run. |
| `.companion notify` | List everything in this world that can raise a notification. |
| `.companion notify test` | Send a test notification to every registered phone. |
| `.companion off` | Stop the server. |

There's one more diagnostic worth knowing:

| Command | What it does |
|---|---|
| `.mip` | Audit the MIP viking feed's **structure** against what the parsers expect, and report anything that looks like it has drifted. |
| `.mip fields` | List every MIP field, feed key and frame type this character has received, each with a live sample. |
| `.mip fields save` | The same as a markdown file in the log folder, to hand to whoever is writing the plugin. |

The feeds are positional — `BATTLE` is eleven pipe-separated fields, and each unit record is six or nine comma-separated ones depending on whether the unit is in reserve or fielded — so if the server inserts a field, nothing errors. The parser just reads the wrong slot from then on and the numbers quietly go wrong. `.mip` watches every key that arrives and flags two things: a key whose layout no longer matches a **recorded expectation**, and a key whose shape **changes mid-session**, which is drift no matter what any table claims.

Two honest limits. It can only speak for keys the server actually sent, so run it after visiting whatever exercises the feeds (and with the right `vtoggle` flags on). And only a handful of keys have a recorded expectation — the ones whose layout was read directly off a parser. Everything else is listed as "no recorded expectation" with its observed shape, which still catches a later change but has never been checked against anything.

### Finding out what a guild sends — `.mip fields`

Before you can write a plugin for a guild, you have to know what that guild's characters actually receive, and `.mip` won't tell you: it audits *structure*, for keys something already parses. `.mip fields` answers the earlier question, listing three different things because MIP carries three:

- **Vitals (FFF)** — the fixed per-character slots every guild fills in: `hp`/`sp`/`gp1`/`gp2` and their maxima, plus `gline1`/`gline2`, the guild's own status lines as free text. Same eight numbers whatever you play; what they *mean* is the guild's business. A field the server never sent shows as `(not sent)` rather than blank, which is itself a finding — Vikings don't use SP, so it arrives as nonsense or not at all.
- **Feed keys (BBE)** — key/value pairs, where a guild puts whatever it likes. Read from a plugin as `scrye.getState("vik.<key>")`, lower-cased. The `vik.` prefix is historical: BBE is the generic carrier and the Viking guild was simply first to use it, so *every* guild's keys land there.
- **Tags** — the frame types themselves, listed whether or not Scrye decodes them. A tag with no decoder is the interesting case, and its raw payload is parked in state as **`mip.<tag>`** — so a plugin can use a new guild's feed the day the MUD starts sending it, without waiting for the client to learn its structure.

Every row carries a live sample, because a shape fingerprint tells you a value has four pipe-separated fields and a sample tells you what they mean.

### Parsing a guild's status lines — `character.gline1.raw`

Not every guild uses BBE. Measured on 3Scapes: a Viking character receives 238 feed keys, an elemental character receives **none** — everything that guild knows about itself is in its two gline strings. So for a gline-only guild, parsing those isn't one option, it's the only one.

They arrive colour-tagged, and the tags are the field boundaries:

```
character.gline1        Emit : 16  Form: Time(1550)  Rating: 745
character.gline1.raw    <yEmit> : <r16>  <gForm>: <cTime>(<r1550>)  <cRating>: <r745>
```

Labels in one colour, values in another. Pull every `<r…>` run out of the raw line and you have `16`, `1550`, `745` unambiguously; the stripped line offers only whitespace to guess at. Scrye publishes both — the plain one is what you show a player, the raw one is what you parse.

A guild that uses no colour tags loses nothing: the viking glines delimit with brackets (`H[7044|7053] S[5319|5319]`), so their raw and plain forms are identical.

Both appear in `.mip fields`, so you can see the parseable form without going looking for it.

`.mip fields save` writes the same report as a markdown file in the log folder, named after the world and timestamped. That's the one to use when the person writing the plugin isn't the person with the character: run it on each character and send the files.

Both only speak for what the server has actually sent this session, so play for a bit first — and on 3Scapes, turn the feeds on with `vtoggle`.

**Switching characters without reconnecting works.** MIP is registered per *login*, not per connection, so the handshake sent when you connect doesn't cover a second character who logs in on the same session. Scrye notices the password prompt, clears the previous character's `character.*`, `enemy.*` and `vik.*` state so none of their numbers linger in a HUD, and re-sends the handshake at the next prompt — you'll see `[MIP] new login - handshake will re-send` in the output. If a MUD lets you swap characters *without* re-authenticating, that isn't detectable and you'll need to reconnect.

The server binds to **loopback only**. On the same machine that's `http://127.0.0.1:4747`; to reach it from a phone you need [Tailscale](https://tailscale.com) in front of it, which also gives you HTTPS (iOS won't allow notifications or home‑screen install without it). `.companion tailscale` prints the one command you need; the full walkthrough — including the login and consent steps that aren't obvious — is in **`docs/Scrye-Companion-Setup.md`**.

Once Tailscale is serving, the phone URL looks like `https://desktop-xxxx.your-tailnet.ts.net/` — scan the panel's QR code rather than typing it. If the phone is signed into the same tailnet, Scrye recognises it by its Tailscale login and **you never type the token either**. The token is the fallback for anything off the tailnet, and it changes every time the server starts.

### Putting it on the home screen

**On iPhone / iPad**, do this in **Safari** — Chrome on iOS cannot install web apps, and notifications on iOS only work from an installed app.

1. Open the `https://…ts.net/` URL in Safari.
2. Tap the **Share** button, scroll down, tap **Add to Home Screen**.
3. Launch it from the home‑screen icon. It runs full‑screen with no browser chrome.

**On Android**, installing is optional. Chrome gives an ordinary tab everything the companion needs, notifications included — there's no equivalent of the iOS restriction. If you want the icon and the full‑screen window anyway, open the URL in Chrome and use **⋮ → Add to Home screen** (or the install prompt Chrome offers on its own). Firefox and Samsung Internet work too.

### Using it

Three tabs across the top:

- **Output** — the game's text, in colour, with a command line, a **↑** history button and a command pad underneath.
- **Chat** — your capture panes (Chats, and any others plugins route into), each on its own sub‑tab.
- **Panels** — your HUD panels, rendered from the same specs the desktop uses. Gauges, bars and text update live; buttons, input fields and colorgrid cells are all tappable and fire the same plugin callbacks they do on the desktop. `text` widgets render the plugin colour markup exactly as the desktop does — colours, bold, and `click=` runs as tappable links — so a plugin report's inline actions (dispatch a trade, target a town, pick a route) work by tap. `row` containers lay out side by side too, wrapping onto the next line when the screen is too narrow. Two desktop-only exceptions: colorgrid micro-icons fall back to the character grid, and hover affordances don't exist on a touch screen.

The header shows the connection dot, the character, and vitals. The **⋯** menu switches worlds and enables notifications.

One deliberate restriction: the phone **cannot run script**. Commands starting with `/` (the script console) are rejected from a companion device. Everything else — commands, aliases, sequences, panel buttons — works normally.

### Notifications

Tap **⋯ → Enable notifications** on the phone and accept the permission prompt. Then `.companion notify test` from the desktop to confirm it arrives. On iOS the button only works once Scrye is on the home screen; on Android it works straight away.

What actually fires one:

- **Triggers** with **Notify** ticked. `.companion notify` lists them for the current world, including any that are currently disabled.
- **Plugins** calling `scrye.notify()`. These can't be enumerated (plugin code is arbitrary), so the list mentions them but can't name them.

On 3Scapes, the **3s-chat** plugin is the usual source. It notifies on **tells by default** and on nothing else, so your pocket stays quiet during ordinary channel chatter:

| Command | What it does |
|---|---|
| `chat notify` | Show what currently notifies. |
| `chat notify tells off` \| `on` | Turn tell notifications off or back on. |
| `chat notify <channel>` | Also notify for that channel. |
| `chat unnotify <channel>` | Stop notifying for that channel. |
| `chat cooldown <seconds>` | At most one notification per subscribed channel in that time (default 30; 0 = every line). |
| `chat watch <name>` | Notify (and beep) when that name appears in any chat message. |
| `chat unwatch <name>` / `chat watched` | Remove one / list them. |
| `chat sound off` \| `on` | Silence just the PC beep — the phone still buzzes and the pane still marks. |

All of these persist per character. The sound toggle exists because the beep and the push
notification serve different moments: sitting at the PC you may want quiet, while the phone
should still buzz when you walk away.

**The Companion panel is the overview.** Its NOTIFICATIONS section lists the notify-flagged
triggers, and a PLUGIN SOURCES section below it shows what each reporting plugin will buzz
the phone about — with a live **on/off button per row** that runs the plugin's own toggle
command, so you flip sources without remembering any syntax. The bundled sources:

| Plugin | Source | Default | Command |
|---|---|---|---|
| 3s-chat | Tells / sound / channels / watched names | tells on | `chat notify …` (table below) |
| 3s-raid-gmcp | Fleet returns; each auto-dispatch | off | `araid notify fleet\|send on\|off` |
| 3s-chaossea | Bot pauses: goal found, wimpy, out of rooms, idle guard | on | `cs notify on\|off` |
| 3s-stepper | Route done / arrived home / idle guard | on | `.set notify on\|off` |
| 3s-viking-status-gmcp | Each cart the auto-trader sends | off | `atrade notify on\|off` |
| 3s-viking-fx | An effect about to expire | off | `vfx notify on\|off` |
| 3k-chaossea | The classic bot pauses: goal found, wimpy, stuck, out of rooms, idle guard | on | `csc notify on\|off` |

**3S Farmer** also notifies — when it stops or parks, and when it finds the player you asked it to
look for — but has no switch of its own, so it has no row in that section.

The bot plugins default **on** because their notifies fire exactly when the bot has stopped
and is waiting for you; the raid and auto-trade ones default **off** because they fire during
routine operation.

**If nothing arrives**, debug in this order:

1. `.companion status` — if it says **0 devices registered**, the phone was never subscribed.
   iOS Settings toggles don't create a subscription; tap **Enable notifications** *inside* the
   installed companion app.
2. `.companion notify test` — the readout is a real verdict, e.g. `delivered 1, pruned 0
   expired, 0 failed`. A failure names its cause verbatim from the push service
   (`403 from web.push.apple.com: {"reason":"BadJwtToken"}`), so a broken key, clock skew or
   an oversized payload is a visible sentence instead of a silent shrug.
3. If the test delivers but the game never notifies — nothing is *configured* to notify.
   Set the **Notify** flag on a trigger or use the chat commands above.

### Working on a plugin where it lives

Scrye looks for plugins in two folders: the ones bundled beside the executable, and your own
under `%APPDATA%\Scrye\plugins`. **Global Settings → Plugins** adds a third of your choosing —
so a plugin you are writing can be loaded from wherever you keep it, instead of being copied
into place after every edit.

It is searched **first**, so a plugin there overrides a bundled one with the same id. That is
deliberate: a folder you deliberately pointed the client at should beat what shipped, or
pointing at it achieves nothing. The new folder is picked up by worlds you connect after
saving, so reconnect to load a change.

Everything else works as normal — every immediate subfolder holding a `plugin.json` is a
plugin, and the Plugins panel lists them alongside the rest. Only "Remove" treats them
differently: it deletes from your own `%APPDATA%` folder and never from an extra one, since a
plugin you are in the middle of editing is not something a button should delete.

## Where files live

Scrye stores its data under your user profile:

| What | Location |
|---|---|
| Profiles | `%APPDATA%/Scrye/profiles` |
| Plugin storage (`scrye.store`) | `%APPDATA%/Scrye/plugin-data/<world>/<plugin-id>.json` |
| Plugin logs (`scrye.log`) | `%APPDATA%/Scrye/logs/plugins/<world>/<plugin-id>.log` — a folder per character, like the storage above. A `<plugin-id>.log` directly in `plugins` is from an older Scrye and is no longer written to. |
| Plugin data shared by a MUD's characters (`scrye.shared`: the 3S Map, for one) | `%APPDATA%/Scrye/plugin-shared/<host>/<plugin-id>.json` |
| Files plugins export for you (`scrye.exports`) | `%APPDATA%/Scrye/exports` |
| Pane and HUD layout | `%APPDATA%/Scrye/layouts/<world>.json` |
| What the GMCP feed has looked like (`.gmcp`) | `%APPDATA%/Scrye/gmcp-shape/<host>.json` |
| Debugger recordings | `%APPDATA%/Scrye/recordings` |
| Your notes | `%APPDATA%/Scrye/notes/<host>/<character>.txt`, and `_shared.txt` beside it |
| Saved commands and output | `%APPDATA%/Scrye/session-history/<host>/<character>.json` |
| Crash / session logs | `%APPDATA%/Scrye/logs` |
| User plugins | `%APPDATA%/Scrye/plugins` (also loaded from the `plugins` folder next to the app) |
| Sounds | `%APPDATA%/Scrye/sounds` |
| Companion push signing key | `%APPDATA%/Scrye/companion-vapid.json` (generated once; deleting it un‑registers every phone) |
| Registered phones | `%APPDATA%/Scrye/companion-push.json` |

`<world>` and `<character>` are the character's name. When two of your characters share a name on two
MUDs, the second is filed as `Keyser (3K)`, so each has its own chat history, plugin settings, layout,
scrollback, notes and logs. The name is given the first time a character is opened and is kept if you rename it.

(On macOS/Linux "%APPDATA%" maps to the platform's application‑data folder.)

---

# Part 2 — Writing plugins

A plugin is a folder with a manifest and a script. When enabled for a character, its script runs once (registering hooks, timers, rules, and panels), then reacts to game events for the life of the session.

## Anatomy

```
my-plugin/
  plugin.json     ← manifest
  main.lua        ← entry script
```

Drop the folder into `%APPDATA%/Scrye/plugins/` (or the `plugins` folder next to the app), then enable it from the Plugins panel and hit **Reload** after edits.

## The manifest — `plugin.json`

```json
{
  "id": "my-plugin",
  "name": "My Plugin",
  "version": "1.0.0",
  "author": "Your Name",
  "description": "What it does, in one line.",
  "mudIds": ["*"],
  "entry": "main.lua",
  "lang": "lua",
  "data": { "areas": "areas.json", "badwords": "badwords.txt" },
  "enabled": true,
  "requires": { "scryeApi": ">=1.1 <2.0" },
  "permissions": ["output.read", "commands.send", "ui.panels"],
  "panes": ["Chats"]
}
```

| Field | Meaning |
|---|---|
| `id` | Unique id. Used for storage, logs, and its state namespace. Keep it stable. |
| `name` | Display name in the Plugins panel. |
| `version`, `author`, `description` | Metadata. `version` is *your* version, unrelated to the API version. |
| `mudIds` | Which worlds it applies to. `["*"]` (or empty) = all worlds; otherwise a list of MUD ids. |
| `feeds` | *(1.29, optional)* What the plugin reads from the MUD: `["gmcp"]`, `["mip"]` or both. The Plugins panel folds away the ones the current MUD sends nothing to. Leave it out and the plugin is never folded. |
| `entry` | Entry script relative to the folder. Default `main.lua`. |
| `lang` | `"lua"` (native Lua 5.4), `"js"` (Jint), or `"wasm"` (compiled WebAssembly — see below). Default `lua`. |
| `data` | Data files the plugin ships, as script key → file name. See below. Optional. |
| `enabled` | Whether it's a candidate to load. Users still opt in per character. |
| `requires` | Compatibility constraints. See below. Optional. |
| `permissions` | What the plugin intends to do, shown to the user. See below. Optional. |
| `panes` | Capture panes the plugin writes to. The host creates them when it loads. See below. Optional. |

## Declaring capture panes — `panes` (API 1.11)

A capture pane normally appears the first time something is routed into it. That is fine once
you've used the plugin for a while — the pane is in your saved layout and comes back on every
start — but it reads as a bug the first time: enable the chat plugin on a new machine, see
nothing, and wonder whether it worked. The pane only turns up when somebody eventually speaks.

List the panes your plugin captures into and the host creates them at load instead:

```json
"panes": ["Chats"]
```

Names are matched to `scrye.capture` case-insensitively, so declare them exactly as you use them.
The field is optional and additive — an older client ignores it, so you can add it without raising
your `requires` range.

Two things it deliberately does **not** do. It won't resurrect a pane you closed by hand: that
choice is remembered per world and survives restarts, and only a line actually routed into the
pane brings it back (at which point there's something in it to read). And disabling the plugin
leaves the pane alone rather than deleting it along with whatever it had captured.

## Shipping data with a plugin — `data`

A plugin has no filesystem. What it has instead is a `data` map in the manifest: name the files
your plugin ships, and the host reads them from your plugin folder at load and hands them over as
`scrye.data.<key>`. A word list, a route table, a room map, a colour palette — anything that is
your plugin's *source* rather than its state belongs here, instead of being pasted into the script
as a giant literal.

```json
"data": { "areas": "areas.json", "badwords": "badwords.txt" }
```

```lua
local AREAS = scrye.data and scrye.data.areas
for _, word in ipairs(scrye.data.badwords or {}) do ... end
```

**The file extension picks the shape:**

| Extension | You get |
|---|---|
| `.json` | A nested table — objects become tables, arrays become 1-based lists, numbers are Lua numbers. |
| `.txt` `.list` `.lines` `.words` | A list of the non-blank lines, trimmed, with `#` comment lines dropped. |
| anything else | The raw text, for a format your plugin parses itself. |

JSON rather than Lua for structured data: the sandbox has no `load`/`dofile`, so a `.lua` data
file could only ever reach you as a string.

**Rules.** Plain file names only — no folders, no `..`, no absolute paths; the file must sit
directly in your plugin folder. Files are read-only and capped at 4 MB each, 32 entries per
manifest. A key must be a valid identifier so `scrye.data.areas` works with dot access.

**Failure is per-entry.** A missing file, malformed JSON or an oversized file drops *that key*,
prints why to the world output, and lets the plugin load anyway. So check before you use it —
`scrye.data.areas` being nil is the case where the author (you) shipped a broken file, and saying
so beats behaving as if the data were empty.

This is not storage. Nothing writes here; `scrye.store` is still where state between sessions
goes.

## The idle guard (dead-man's switch)

Automation that runs while nobody is watching is the thing most likely to get you in trouble —
a bot that keeps walking an area for six hours after you fell asleep, a heal timer firing into an
empty room. Scrye watches for that and stops.

The **Idle** button in the bottom bar switches it on and off; the **▾** beside it opens its
settings: the limit in minutes, which kinds of activity count as you being here, and a status line
saying how long is left, what last reset the clock and what was last ignored. Changes apply at once
and are saved to this world's own profile layer (a quick-connect tab keeps them for the session).

While the guard is on, a small **Idle guard** panel on the HUD shows the time left as a bar (and
"fired" once it has gone off). It is an ordinary HUD panel: drag it where you want it, roll it up,
or put it in a book, and it stays there next time. It goes away when the guard is switched off.
The same numbers are in the state store as `scrye.idle.left` (seconds), `scrye.idle.pct` and
`scrye.idle.text`, for a plugin or the State inspector.

```
.idle              the current setting, what counts, and what last reset it
.idle on / off     turn it on or off
.idle 600          limit in seconds
.idle 10m          the same, in minutes
```

Or set it in a profile layer, where it inherits Global → MUD → Account → Character like everything
else:

```json
{ "idleGuard": true, "idleGuardSeconds": 600, "idleGuardSources": "keyboard, macro", "idleGuardHoldPlugins": true }
```

**What counts as you being here** is your choice, from six kinds of activity (all of them unless you
narrow it): typing in this world's command line (including `.` and `/` lines), macro keys, clicking
links in the output, clicking links and toggles in plugin panels, the phone companion, and commands
broadcast from another world with **All** on. Tick only the keyboard and a tap on the phone, or a
command typed into another tab, goes out as usual but leaves the clock running. What never counts,
whatever you tick, is output from the MUD or anything a trigger, timer or plugin sends. A bot
producing output all night must never look like someone at the keyboard; that is the whole point.

**What happens.** At 80% of the limit you get one warning — type anything to reset it. At the limit,
Scrye suspends its own profile timers and pauses a running sequence, and fires `scrye.onIdle` in
every plugin so each one stops what it is driving. Your next command resumes the timers and the
sequence automatically, because the hazard was being away and you are back. Plugins stay stopped
until you restart them deliberately — `..` for the stepper, `cs auto on` for the chaos sea —
since a bot silently resuming because you typed `look` is exactly the surprise this feature exists
to prevent.

**The hard stop.** A plugin that ignores `scrye.onIdle` — or one written before it existed — would
otherwise carry on regardless, and one that sends something every few minutes to keep the MUD from
idling you out would keep a bot alive all night. So once every plugin has been told, Scrye also
**holds** them: plugin timers stop advancing and anything a plugin sends to the MUD is dropped (the
first one is named in the output, so you can see who tried). Your next counted activity lifts the
hold and says how many commands were held; nothing held is sent late. The hold is the **When it
fires, also hold every plugin** box in the **▾** menu, on unless you untick it, or
`"idleGuardHoldPlugins": false` in a profile layer.

Off by default, limit 600s, clamped to 60–7200s.

**In a plugin:**

```lua
scrye.onIdle(function()
  if running then stop() ; scrye.print("idle guard fired - stopped") end
end)
```

## The anti-idle

The idle guard's opposite. In a party you may not type for minutes at a time, and a MUD that
stops your guild experience once it counts you as idle does not care that you are sitting right
there. With the anti-idle on, Scrye presses **Enter** for you whenever nothing has gone to the MUD
for three minutes.

The **Anti-idle** button in the bottom bar switches it on and off; the **▾** beside it opens its
settings and a status line (time to the next Enter, how many it has sent). Changes apply at once and
are saved to this world's own profile layer, like the idle guard's.

```
.antiidle             the current setting and status
.antiidle on / off    turn it on or off
.antiidle 180         send Enter after this many quiet seconds (also turns it on)
.antiidle 3m          the same, in minutes
.antiidle away 30     stand down after 30 minutes with nothing from you
.antiidle away off    no away limit
```

```json
{ "antiIdle": true, "antiIdleSeconds": 180, "antiIdleAwayMinutes": 30 }
```

**What it sends** is one empty line, as if you had pressed Enter - the MUD answers with a fresh
prompt and nothing else. It is not a command: it is not in the transcript, plugins do not see it
in `scrye.onCommand`, and it never resets the idle guard.

**The quiet time** restarts whenever anything goes to the MUD - your command, a trigger's, a
plugin's - because the game's own idle timer restarts then too. While you are typing, or a bot is
running, the anti-idle sends nothing.

**The away limit** is optional (the *Stand down when I have done nothing for a while* box, 10 to
60 minutes). With it on, once you have done nothing yourself for that long the anti-idle says so
and stops sending; the next thing you do starts it again. "You" means what the Idle menu's list
says counts as you - a plugin's or a trigger's command never does. With it off, the anti-idle keeps
going until you switch it off.

It only runs while connected, and a new connection starts its clocks again, so the first Enter
comes a whole interval after login. It is independent of the idle guard: the guard firing stops
your bots, not the anti-idle - the away limit is what stops that.

Off by default, 180s, clamped to 30–1800s; away limit off, or 10–60 minutes.

## The plugin API version

Scrye versions the plugin contract — the `scrye.*` functions, the widget vocabulary, the manifest
schema — **separately from the application**. Scrye 2.4 and Scrye 3.1 might both speak plugin API
1.1. Declare what you need:

```json
"requires": { "scryeApi": ">=1.1 <2.0" }
```

A client that can't satisfy the range refuses the plugin at load and says so in the world output
and the Plugins panel, rather than letting your script die on a missing function forty lines in.

**The grammar** is space-separated constraints, all of which must hold. Each is an operator
(`>=`, `>`, `<=`, `<`, `=`) plus a version, or a bare version meaning `>=`. Versions are `major`
or `major.minor`.

| Spec | Means |
|---|---|
| `">=1.1 <2.0"` | The usual shape: needs a 1.1 feature, expects 2.0 to break it. |
| `"1.1"` | 1.1 or newer, including 2.x. Fine if you only use long-stable calls. |
| `"=1.1"` | Exactly 1.1. Rarely what you want. |

**Semantics.** A **minor** bump only adds — new functions, new widget types, new optional manifest
fields — so everything that worked keeps working. A **major** bump removes or changes meaning, and
plugins written for the previous major are expected to break.

Omitting `requires` entirely means "load me anywhere", which is what every plugin written before
this field existed does. That's fine for simple plugins; declare a range once you depend on
something specific.

**Current API version: 1.26.** Recent history: 1.2 added inline colour markup in `scrye.print`/
`scrye.capture`; 1.3 markup in `text` widgets, colorgrid `labels`, and bound buttonrows; 1.4 the
manifest `data` map (`scrye.data.<key>`); 1.5 `scrye.onIdle`. **1.6 is the automapper batch**, all
additive: `scrye.onCommand` (observe every outgoing command), `scrye.json` (encode/decode),
`scrye.store.setMany` (N keys, one disk write), `scrye.emit`/`scrye.on` (inter-plugin events),
colorgrid `onHover`, and sub-second timers (250 ms resolution). **1.7 adds colorgrid
`weave = true`**: even cells render as full tiles and odd cells as thin connector lines
(`-` `|` `/` `\` `x` in their palette colour), so a map can draw rooms on even cells and the
exits between them on the odd cells they share; click/hover coordinates stay raw (halve the
even ones), and the companion simply shows the same characters as an ASCII map. **1.8 adds
colorgrid `icons = { ["char"] = "glyph" }`** — micro-icons: an iconed cell draws a muted tile
of its palette colour with a tiny host-drawn vector glyph on top, so terrain reads as terrain.
The glyph vocabulary: `water dashes grass hill tree pine mountain house tower gate ruin star
person ship anchor flag bolt crown hammer cross dot`. Icons beat `labels` letters for the same
character, cells under 8 px fall back to plain tiles (then the letter rules), unknown names
render as plain tiles, and the companion ignores the map — the character grid remains the
text fallback. 1.8 also adds colorgrid `cell = N`: the cell-size ceiling, default 12 px
(clamped 3–64) — raise it when a chart's icons deserve room (the viking sea chart uses 24);
cells still shrink to fit the panel width. And the **`row` container**
(`{ type = "row", widgets = { ... } }`): its children are ordinary widgets laid out side by
side, each at its measured width — the escape hatch from the panel's vertical stack. The
viking sea chart uses it to put the resolve choices beside the chart instead of below it.
The companion renders rows side by side too, wrapping children onto the next line when the
screen is too narrow for them. **1.9 adds `onRightClick`** as a second, distinct action on
`colorgrid`, `button` and `buttonrow` (the companion maps a long-press onto it); **1.10 adds
`scrye.onRelay`**, chat arriving from another open world; **1.11 adds the manifest `panes`
field**, so a plugin's capture panes exist as soon as it loads instead of on first traffic;
**1.12 adds the `barlist` stages field**, a seventh column of `qty,pct;…` rawest first, so a
bar draws one segment per quality stage instead of a single amber/green split. 1.13–1.19 are
described in `ScryeApi.cs`; **1.20 adds `lines` on `scrye.addTrigger`**, triggers that match a
block of lines (see [Rules](#rules)); **1.21 adds `scrye.exports`**, a file a plugin may write
and read in Scrye's exports folder (see [Files the user keeps](#files-the-user-keeps--scryeexports-121));
**1.22 adds `solo` on `scrye.addPanel`**, a panel that stays out of books;
**1.23 adds `width` on `input`**, a field N characters wide beside its Set button;
**1.24 adds the `scene3d` widget**, a map in 3D with a 2D stand-in (see the
[widget reference](#hud-widget-reference)), and `scrye.api`, the API version as a string;
**1.25 adds `onDrag` and `onWheel` on `colorgrid`**, so a map can be dragged to look around and
zoomed with the mouse wheel.

**1.26 adds four widgets for panels that should not be one block of text** - `section`,
`meters`, `stats` and `entries` - and `style` on a widget. Each is bound to one state value of
tab-separated rows, like `list`, `table` and `barlist`, so what they show can grow and shrink
while the panel's widget set stays fixed. 3S Necromancer is the first panel built from them. An
older Scrye draws an unknown widget as a label of its raw text, so check `scrye.api` and keep a
text panel for it (the Necromancer plugin shows how). A field of a `stats` or `entries` row may
carry the same markup a `text` widget takes: `@{colour}` and `bold` apply to that field, and a
`click=`, `rclick=` or `menu=` makes the row (an entry's title) or the tile (a stat) a link that
runs its command as if typed - so a panel moved from text to rows keeps every click it had, as
3S Crafting does. Plain words from the game need their `@` doubled, as in text. The panels themselves changed with it: a
tabbed panel's tabs are pills in the panel's accent, and the open tab is kept when a plugin
rebuilds its panel.

**1.27 adds `style = "rooms"` on a `weave` `colorgrid`**, which draws a map as bordered rooms and
connectors on a framed ground instead of flat tiles. Three characters have a shape of their own
there: `.` is a faint dot (nothing there), `?` a dashed outline (not seen yet) and `@` a ringed
tile (you). The palette, labels, icons and every callback work as in the plain weave; an older
Scrye ignores the style. The same style on a `scene3d` draws the rooms as slabs on a floor per
level, and there the widget also takes `labels` and `icons`, drawn on the slabs.

**1.28 adds `pane` on `scrye.addPanel`**, a panel drawn inside a capture pane instead of on the HUD
(see [HUD panels](#hud-panels-1)).

**1.29 hands 3Kingdoms' MIP frames to `scrye.onGmcp`** as three packages of the client's own:

| Package | From | Payload |
|---|---|---|
| `Mip.Room` | BAH | `{ "num": 29370, "name": "A Lonely Highway", "exits": { "e": 0, "w": 0, "ne": 0 } }` - a destination is always 0, not said |
| `Mip.Exits` | DDD | `{ "exits": { "n": 0, "portal": 0 } }`, when a room is looked at (walking in included) and again on the heartbeat; empty in the dark |
| `Mip.Thing` | HAA | `{ "type": "monster", "key": "Knight", "name": "An Honorable Knight" }`, one per thing (`monster`, `player`, `item`); only after `3klient HAA on` |
| `Mip.XP` | BCA | `{ "xp": 1500000, "start": 1000000, "next": 2000000, "level": 23 }` - rounded by the MUD |

**1.30 adds `attention` on `scrye.addPanel`**, a state path that lights the panel's tab in a book
(see [HUD panels](#hud-panels-1)).

## Permissions

```json
"permissions": ["output.read", "commands.send", "ui.panels"]
```

These are shown to the user in the Plugins panel before they enable your plugin. Declaring them is
good manners and will matter more later.

**Be clear about what this is.** Today these are *declarations, not enforcement* — nothing stops a
plugin that didn't declare `commands.send` from calling `scrye.send`. The real sandbox is the
scripting engine: no `io`, no `os.execute`, no filesystem, no CLR access, and that part is
enforced. What is **not** bounded is the thing that matters most on a MUD — `scrye.send` can issue
any command your character can type. A plugin can't read your files; it can drop your inventory.
That's why `commands.send`, `output.modify`, `aliases.manage` and `variables.write` are flagged as
sensitive in the manager.

| Permission | What it means |
|---|---|
| `commands.send` | Send commands to the MUD as you |
| `output.modify` | Hide or rewrite lines before you see them |
| `output.read` | Read everything the MUD sends |
| `triggers.manage` / `aliases.manage` | Add its own triggers / aliases |
| `variables.read` / `variables.write` | Read / change world variables shared with your triggers |
| `state.read` / `state.write` | Read character state / publish into the state tree |
| `timers.manage` | Run code on a timer |
| `storage.private` | Save data between sessions |
| `storage.shared` | Save data shared by every character on this MUD |
| `notifications.show` | Show notifications (and push to your phone) |
| `sound.play` | Play sounds |
| `capture.write` | Route lines into capture panes |
| `log.write` | Write to its own log file |
| `files.export` | Save and read files in Scrye's exports folder |
| `ui.panels` | Add HUD panels |

Unknown names are shown verbatim rather than hidden, so a plugin written for a newer Scrye still
communicates its intent on an older one.

## The scripting environment

Lua plugins run on **native Lua 5.4** (the reference implementation, via KeraLua) in a **sandbox**: you get the standard library — `string`, `table`, `math`, `utf8`, `coroutine`, `os.time`/`os.date`/`os.clock`, `pcall`, `tonumber`, etc. — but **no `io`, no `os.execute`, no filesystem, no `require`, no `load`**. 5.3/5.4 language features are available: integer division `//`, bitwise operators, `goto`, and the integer subtype. For durable data use `scrye.store` (key/value) and `scrye.log` (a log file); the host handles the file I/O for you.

JavaScript plugins run on **Jint** and see the same `scrye.*` API (with JS idioms: arrays instead of Lua tables, `onSubmit`/`onClick` as functions, etc.).

WebAssembly plugins (`"lang": "wasm"`) are **compiled modules** speaking the
[scrye-wasm-abi](scrye-wasm-abi.md). Choose wasm when a plugin outgrows scripting:
pathfinding over big graphs, heavy text crunching, or when you want to ship a binary.
Three things are different about wasm plugins:

- **Permissions are enforced**, not just declared: an API call whose permission isn't in
  your manifest traps with a message naming it. (Lua/JS permissions remain declarations.)
- **Runaway protection is real**: every callback runs under a ~100 ms deadline and a
  64 MB memory cap. An infinite loop traps and counts toward quarantine instead of
  freezing the client.
- **No ambient anything**: no clocks, no filesystem, no randomness — only the `scrye`
  API surface exists.

The supported authoring path is Rust, via the `scrye-plugin` SDK in `sdk/rust/`
(closure-based API that feels like the Lua one — see `sdk/rust/examples/hp-watch`, and
`sdk/rust/plugins/3s-pathfinder` for the real thing: BFS path search that the chaos‑sea
bots delegate their route finding to over inter-plugin events, with automatic fallback to
the Lua search when the pathfinder isn't loaded):

```
rustup target add wasm32-unknown-unknown
cargo build --release --target wasm32-unknown-unknown
```

Copy the built `.wasm` next to your `plugin.json` and set `entry` to it. Any language
that emits a core wasm module can target the ABI; the spec document is authoritative.

Everything runs on the session's loop thread, so your script never re‑enters concurrently — you don't need locks.

## The `scrye.*` API

### Output & input
| Call | Description |
|---|---|
| `scrye.print(text)` | Echo a line to the local output, tagged with your plugin id. |
| `scrye.api` | *(1.24)* The plugin API version this Scrye speaks, as a string (`"1.24"`). Older hosts have no `scrye.api`, so `if scrye.api then` is the test for "1.24 or newer". Lua and JavaScript. |
| `scrye.send(text)` | Send a command to the MUD. |
| `scrye.log(text)` | Append a line to your plugin's log file (one per character). |

### State & variables
The **state tree** is a shared key/value space the whole app reads from. Game feeds publish into it (e.g. `character.health.current`, `enemy.name`, and MUD‑specific feeds like `vik.*`). Plugins publish their own derived state under `plugin.<id>.*` and bind HUD widgets to it.

| Call | Description |
|---|---|
| `scrye.getState(path)` | Read a state value as a string (`""` if unset). |
| `scrye.setState(path, value)` | Publish a value (use `"plugin." .. scrye.id .. ".key"`). |
| `scrye.watch(path, function(value, path) ... end)` | React whenever a state path (or subtree) changes. |
| `scrye.getVariable(name)` / `scrye.setVariable(name, value)` | Read/write a world variable (shared across plugins & triggers). |

### Event hooks
| Call | Fires when |
|---|---|
| `scrye.onLine(function(line) ... end)` | Each output line. **Return `false` to gag** the line, or **return a string to rewrite** it. |
| `scrye.onPrompt(function() ... end)` | The MUD shows a prompt. |
| `scrye.onIdle(function() ... end)` | The idle guard fired — nobody is at the keyboard. Stop whatever you are driving. |
| `scrye.onConnect(fn)` / `scrye.onDisconnect(fn)` | Connection opens / closes. |
| `scrye.onGmcp(function(json, package) ... end)` or `scrye.onGmcp("Char.Vitals", fn)` | A GMCP message (optionally filtered by package). A plugin loaded mid-session (enabled, reloaded or updated) is first replayed what it missed: for each package the messages that rebuild its current state - the last one, or the last full report and the changes since - in arrival order. Chat (`Comm.*`) and `Room.Death` are events and are not replayed. |
| `scrye.onChannel(function(channel, message) ... end)` or `scrye.onChannel("Party", fn)` | A MIP chat message. Tells arrive with channel `"Tell"`. |
| `scrye.onRelay(function(world, channel, message) ... end)` or `scrye.onRelay("Tell", fn)` *(1.10)* | Chat from **another open world**, delivered here because this world's tab is in front. Same filtering as `onChannel`, with the source world as an extra first argument. |
| `scrye.onCommand(function(command) ... end)` | *(1.6)* A command went out to the MUD — **any** origin: typed input (after aliases), macros, sequences, triggers, other plugins. Observe-only; the send already happened, nothing you return changes it. **Never `scrye.send` from inside the handler** — that send re-fires every onCommand hook, including yours. This is the hook that makes an automapper possible: it sees moves it didn't originate. |

### Timers
| Call | Description |
|---|---|
| `scrye.after(seconds, fn)` → id | Run once after a delay. |
| `scrye.every(seconds, fn)` → id | Run repeatedly. |
| `scrye.cancel(id)` | Cancel a timer. |

Since API 1.6, `seconds` honours fractions: the scheduler ticks at **250 ms**, so that is the
effective resolution and floor — `scrye.after(0.25, fn)` works, `scrye.after(0.01, fn)` fires on
the next tick anyway. Profile timers (the ones in Settings) still tick in whole seconds.

### Inter-plugin events *(1.6)*

| Call | Description |
|---|---|
| `scrye.emit(name, data)` | Broadcast an event to **every** loaded plugin — including yourself. `data` is a string; use `scrye.json` for structured payloads. |
| `scrye.on(name, function(data, name, source) ... end)` | Handle an event. `name` matches case-insensitively; `source` is the emitting plugin's id. |

This replaces the world-variable side-channels plugins used to coordinate through (`party`,
`cs_auto`, …). Emit chains are capped at depth 8 — an A-emits→B-emits→A cycle is cut with a
report, not a hang. An emit from your load script (before the session finishes wiring) is
dropped: register handlers at load, emit from hooks.

Conventions the bundled plugins speak over this channel: `map.path.find` / `map.path.result`
(BFS delegation to the wasm pathfinder — see `sdk/rust/plugins/3s-pathfinder`), `map.room` /
`map.walk.started` / `map.walk.stopped` (the automapper's position feed), and **`map.hold`**
(`{"on":true|false}`): suspend the automapper while YOUR plugin owns movement through space
that must not be mapped. The chaos-sea explorer holds the map while a randomly generated sea
is active, so sea steps never dead-reckon phantom rooms into a real area. The hold is
transient — never persisted, released by the sender, shown on the map panel as
`HELD (<plugin>)`, and `map on` always overrides it.

### JSON *(1.6)*

| Call | Description |
|---|---|
| `scrye.json.encode(value)` → `json` or `nil, err` | Any nil/boolean/number/string/table to JSON text. |
| `scrye.json.decode(json)` → `value` or `nil, err` | JSON text back to Lua values, same shapes as `scrye.data` files. |

Shape rules worth knowing: a table whose keys are exactly `1..n` encodes as an array, anything
else as an object; an **empty table encodes as `{}`**; integral numbers encode without a decimal
point (`42`, not `42.0`). Functions aren't data — encoding one gets you `nil, err`, as does
decoding malformed text; check the error instead of trusting the input. This is the intended way
to keep structured state in `scrye.store` — stop hand-rolling `z|x|y|...` line formats unless you
really want them.

### Rules
| Call | Description |
|---|---|
| `scrye.addTrigger{ pattern=, regex=, ignoreCase=, lines=, send=, run= }` | Match output; `send` a command and/or `run` a function. |
| `scrye.addAlias{ ... }` | Match what the user types; a match consumes the input. |

`pattern` is required. `regex=true` for regex; otherwise it is a wildcard pattern matched against the whole line, `*` standing for anything. `ignoreCase` defaults to true. `run` receives the capture groups (or the `*`s) as arguments.

A trigger can match a block of lines, as a user trigger can ([Triggers over several lines](#triggers-over-several-lines)). Put a newline in the pattern and it spans that many lines on its own; `lines = N` makes it look further back, up to 50. It fires once, when the block's last line arrives, with captures from any of its lines. Aliases stay one line.

```lua
scrye.addTrigger{ pattern = "* dies.\nYou receive * gold.",
                  run = function(mob, gold) scrye.print(mob .. " dropped " .. gold) end }
scrye.addTrigger{ pattern = [[^Begin score$[\s\S]*^Level: (\d+)$]], regex = true, lines = 12,
                  run = function(level) scrye.setState("level", level) end }
```

### Persistent storage
Survives restarts (`%APPDATA%/Scrye/plugin-data/<world>/<id>.json`), scoped to your plugin:

```lua
scrye.store.set("key", "value")
local v = scrye.store.get("key")   -- string or nil
scrye.store.delete("key")
local keys = scrye.store.keys()    -- { "k1", "k2", ... }
scrye.store.setMany{ a = "1", b = "2" }   -- (1.6) N keys, ONE disk write
```

Values are strings — serialize tables with `scrye.json.encode` (1.6). Every `set()` rewrites the
plugin's whole store file, which is fine for a counter and quadratic for a mapper flushing forty
area keys; that is what `setMany` is for. Unchanged values in a batch are skipped, and a batch
that changes nothing writes nothing.

### Storage shared by a MUD's characters — `scrye.shared` *(1.14)*
The same functions as `scrye.store` — `get`, `set`, `setMany`, `delete`, `keys` — but one file for
every character on the same MUD: `%APPDATA%/Scrye/plugin-shared/<host>/<id>.json`. Use it for what
is true of the world whoever is playing (a map, a monster's habits), and keep `scrye.store` for what
belongs to one character (settings, progress).

```lua
local world = scrye.shared or scrye.store    -- absent before 1.14: fall back to per character
world.set("rooms", scrye.json.encode(rooms))
```

It is still yours alone — another plugin has a file of its own. The scope is the profile's **Host**
text, so two profiles that spell the same server differently get a file each. Declare
`storage.shared`.

### Files the user keeps — `scrye.exports` *(1.21)*
A plugin has no filesystem, with one exception: the exports folder, `%APPDATA%/Scrye/exports`,
shared by every plugin and meant for the user — a map to hand to a friend, a picture, a table to
open in a spreadsheet.

```lua
local path, err = scrye.exports.write("myplugin-report.csv", text)   -- full path, or nil + why
local text, err = scrye.exports.read("friend-map.json")              -- the text, or nil + why
for _, name in ipairs(scrye.exports.list()) do ... end               -- newest first
```

A **file name, never a path**: letters, digits, space and `. _ - ( )`, ending in `.json` `.svg`
`.txt` `.csv` `.md` or `.html`, up to 100 characters and 16 MB. Anything else is refused with a
reason — shown to the user, not thrown — so nothing a plugin writes can land elsewhere or be
something that runs. Writing a name again replaces the file (it lands whole or not at all).
Prefix names with your plugin id. JavaScript: `write`/`read` return `null` on failure and
`scrye.exports.lastError()` says why. Declare `files.export`. On a Scrye before 1.21
`scrye.exports` is absent — check for it and tell the user to update.

### Alerts & routing
| Call | Description |
|---|---|
| `scrye.notify(text)` | Toast notification (+ taskbar flash when unfocused; pushed to registered phones). |
| `scrye.sound("beep")` | Play `"beep"`, a path, or a file in the sounds folder. |
| `scrye.capture(pane, text)` | Route a line into a named capture pane. Declare the pane in the manifest's `panes` *(1.11)* so it exists from load rather than from the first line. |

**Offering optional panes — the `plugin.<id>.panes` convention.** The **▾** beside the Panes
button lists the optional capture panes loaded plugins offer, each with an on/off button. A
plugin publishes newline-joined rows to exactly `plugin.<id>.panes`, in the four-field shape
described below for notifications: `label \t detail \t on|off \t command`, where the command is
the plugin's own alias that flips the pane (`chat pane tells off`). Publish again whenever the
answer changes. A row whose state is not `on` or `off`, or that has no command, is not shown.

**Reporting notification sources — the `plugin.<id>.notify` convention.** A plugin that
calls `scrye.notify()` should also *say so*, so the Companion panel can show the user what
will buzz their phone and let them toggle it. This is plain state, not an API call: publish
newline-joined rows to exactly `plugin.<id>.notify`, one source per row, four tab-separated
fields:

```
label \t detail \t state \t command
```

The `state` field decides what the panel draws, and there are four kinds:

| `state` | Renders as | `command` is |
|---|---|---|
| `on` / `off` | a live toggle button | the command that flips it |
| `add` | a text box + **Add** button | a **template** containing `{}`, replaced by what the user types |
| `item` | one list entry with a **✕** | the command that *removes* that entry |
| anything else | plain informational text | ignored |

Together `add` and `item` make an editable list. The chat plugin reports its watched names
that way — one `add` row (`chat watch {}`) plus an `item` row per name (`chat unwatch Goran`)
— so the whole thing is editable from the panel without typing a command.

Every command runs through the normal input pipeline, so **your own alias handles it** and
the panel never learns what a channel or a watched name is. One trap worth knowing: an
`item`'s command must genuinely *remove*. If your add command is a setter rather than a
toggle, reusing it for the ✕ gives you a button that silently does nothing.

Re-publish the rows from every place the settings change and once at load, and persist the
flag in `scrye.store` — whether a phone buzzes is a preference about the player, not about
one session. Needs `state.write` (and `notifications.show` for the notifying itself). The
convention is voluntary, which is why the panel still admits that non-reporting plugins may
notify on their own.

### HUD panels
`scrye.addPanel{ ... }` contributes a declarative panel. The host renders it and keeps bound widgets in sync with state.

```lua
scrye.addPanel{
  title = "My Panel",
  width = 300,
  accent = "#5A93D4",     -- title + border color (optional)
  background = "#101418", -- panel fill (optional)
  color = "#D6DEE8",      -- default text color for widgets (optional)
  widgets = { ... },      -- OR tabs = { { title=, widgets={...} }, ... }
}
```

Content is either a flat `widgets` list **or** a set of `tabs`.

`solo = true` *(1.22)* keeps the panel out of [books](#books--several-panels-in-one-place): the
user cannot stack it with others. Use it for a panel that must stay in view, like the chat
panel's channel list and input; most panels should leave it off, so the user can decide.

`pane = "Chats"` *(1.28)* puts the panel **inside that capture pane** instead of on the HUD. The pane's
tab gets a **⚙** that opens it beside the pane's lines, or under them where the pane is narrow. Use it
for the settings of what the pane shows. Widgets and tabs work as usual; there is no title strip,
nothing to drag or roll up, and a `row` whose widgets do not fit puts them under each other. While no
pane of that name is open the panel is not drawn, so declare the pane in your manifest's
[`panes`](#declaring-capture-panes--panes-api-111). An older Scrye ignores the field and floats the
panel, and the companion always lists it among the panels.

`attention = "plugin.my-plugin.news"` *(1.30)* names a state path that says **something happened
here**. When a new value is set there while the panel can't be seen - behind another page of a book,
or rolled up - its tab or title lights up until the user opens it. The value is never shown, so
anything that differs each time will do (a time, a counter); setting `""` puts the light out. Keep it
for things worth looking at now: a tab that is always lit says nothing. An older Scrye ignores the field.

## HUD widget reference

Each widget is a table with a `type`. Common fields: `text` (a label/prefix), `bind` (a state path to display), `color` (a `#RRGGBB` override).

| `type` | What it shows | Key fields |
|---|---|---|
| `label` | Static (or bound) text. | `text`, or `bind`; `color` |
| `value` | A prefix plus a live value. | `text` (prefix), `bind`; `color` |
| `text` | A multi‑line monospaced block (reports/tables). | `bind`; `color` |
| `gauge` | A labeled bar; auto‑colors cyan→amber→red by ratio unless `color` set. | `text`, `value`, `max` (state paths or numbers); `color`; `dim = true` (darken toward black as the value falls, using `color` as the base hue — green when unset — instead of the ratio ramp) |
| `progress` | A labeled bar with an explicit color. | `text`, `value`, `max`; `color` |
| `button` | A clickable button. | `text`, `action = function() ... end`, `onRightClick = function() ... end` *(1.9)*, `color` *(1.13 — colours the label, so a button can show the STATE of what it controls)* |
| `buttonrow` | Several buttons side by side (equal width). | `buttons = { {text=, action=, onRightClick=, color=}, ... }` |
| `input` | An inline text field; **Enter** or the **Set** button submits. | `text` (label), `bind` (seed value), `onSubmit = function(text) ... end`, `width = N` *(1.23 — the field is N characters wide and sits beside its Set button; the labels of a panel's sized inputs share a column so the boxes line up. Unset, it stretches across the row)* |
| `colorgrid` | A clickable grid of characters, colored by a palette. | `bind` (grid string), `palette = { ["#"]="#RRGGBB", ... }`, `onClick = function(col, row, ch) ... end`, `onHover = function(col, row, ch) ... end` *(1.6)*, `onRightClick = function(col, row, ch) ... end` *(1.9)*, `onDrag = function(dcol, drow) ... end` *(1.25)*, `onWheel = function(col, row, way) ... end` *(1.25)*, `weave = true` *(1.7 — even cells are tiles, odd cells draw `-` `\|` `/` `\` `x` as thin connector lines)*, `icons = { ["char"] = "glyph", ... }` *(1.8 — micro-icons; see the glyph vocabulary above)*, `cell = N` *(1.8 — cell-size ceiling in px, default 12, clamped 3–64)*, `style = "rooms"` *(1.27 — with `weave`: bordered rooms and connectors on a framed ground)* |
| `list` | A dynamic list of rows: `label`, or `label \t value` with the value right‑aligned and dimmed. Grows and shrinks with the bound value. | `bind`; `separator` (default tab); `color` |
| `table` | The same rows split into columns, with optional headers and per‑column alignment. | `bind`, `columns = {...}`, `align = "llr"`, `separator`; `color` |
| `barlist` | A list of labelled bars from one bound value — a compact way to show several quantities against a common maximum. Rows are `label \t caption \t value \t max \t refined [\t tooltip [\t stages]]`; anything else in the bound value draws as plain text, so headers still work. | `bind`; `color` |
| `row` | A horizontal container *(1.8)*: its children lay out side by side at their measured widths, the escape hatch from the panel's vertical stack. | `widgets = { ... }` (ordinary widget tables) |
| `scene3d` | *(1.24)* A map in 3D: points and the lines between them, which the user turns (drag), tilts (drag up/down), pans (Shift+drag or middle drag) and zooms (wheel); a double-click on empty space resets the view. Its one child is its **2D stand-in**, drawn whenever the bound scene is empty — that is how a plugin offers a 2D/3D setting without rebuilding its panel — and always on the mobile companion. | `bind` (the scene, JSON — bind it to a path ending in `.scene3d`, which is kept off the companion's link), `palette` (char → colour, as for `colorgrid`), `height = N` (px, default 320), `widgets = { <the 2D stand-in> }`, `onClick = function(id, index) ... end`, `onHover = function(id, index) ... end` (`""` when the pointer leaves the points), `onRightClick = function(id, index) ... end` (may return a menu, as on a `colorgrid`) |
| `section` | *(1.26)* A heading for the widgets under it: the text in small capitals in the panel's accent, a rule after it, and an optional short note at the far right. | `text`, `bind` (the note, optional), `value` (optional: a state path - the heading is hidden while that state is empty, so a block that comes and goes takes its heading along), `color` |
| `meters` | *(1.26)* A stack of labelled bars from one bound value, the caption to the right of each bar. Rows are `label \t value \t max \t caption \t from \t to \t caption colour`: `max` defaults to 100, one colour is a solid bar, two a gradient that runs along the whole track (so the colour at the tip says how far along the bar is), none the theme accent. A value over the maximum is a full bar; the caption is yours and says the real figure. | `bind` |
| `stats` | *(1.26)* Tiles of a dim label over a value. Rows are `label \t value \t colour \t have/of`; a blank line starts a new row of tiles, and the tiles of one row share the width (a row with more than fit wraps). A `have/of` field (`0/5`) puts the value beside the label and a row of dots under them, `have` filled - at most twelve. | `bind`, `style = "compact"` (one-line tiles, label left and value right, for long lists of small counts) |
| `entries` | *(1.26)* Rows of `title \t note \t badge \t badge colour \t title colour`. With no `style` a row is a heading: a large title, the note under it, the badge as a pill at the right. `"card"` is one raised line a row (title, note, pill). `"compact"` is a striped list with the badge as a coloured dot and its word - or, with no badge colour, as a plain figure. In the card and compact looks a line that starts with `# ` is a heading over the rows after it, and one that starts with `> ` is a sub-row of the row above, drawn indented - a list in groups from one bound value. A line that starts with `| ` is text under the row above: one piece of markup in the fixed-width face, every run in its own colour and every link its own, wrapped to the panel - a report that opens under a row. | `bind`, `style`, `onRowClick = function(title, index)`, and `onRowMenu = function(title, index)` returns a right‑click menu for the row, as on a table (a field's own `rclick=`/`menu=` link wins where the pointer is on it). A title or note written in several colours keeps each stretch's own (`@{success}460d@{}  @{error}10 timber@{}`); a badge takes the colour of its first words |

**The `scene3d` scene** is a JSON object; every field is optional and anything malformed is
dropped rather than refused:

```
{ "nodes": [ [id, x, y, z, "c", size], ... ],  -- x east, y north, z up (a level); size 1 = normal
  "links": [ [i, j, "c"], ... ],               -- i, j: 0-based indexes into nodes
  "focus": i,       -- the node the view follows (you); a new focus drops the user's pan
  "level": z,       -- nodes on other levels are dimmed
  "view": n,        -- change it to reset the camera (a Center button)
  "zscale": 3,      -- how far apart levels are drawn, in grid steps
  "yaw": 35 }       -- degrees the view starts and resets turned by (1.27; 0 = north straight up)
```

A node's `id` is what the callbacks hear (`""` = not clickable); `"c"` is a palette character.
The view is orthographic, so rooms at the back are the same size as rooms at the front.

```lua
local P = "plugin." .. scrye.id .. "."
local grid = { type = "colorgrid", bind = P .. "grid", palette = PAL, weave = true }
scrye.addPanel{ title = "Map", widgets = {
  scrye.api and { type = "scene3d", bind = P .. "scene3d", palette = PAL, height = 300,
                  onClick = function(id) walk_to(tonumber(id)) end,
                  widgets = { grid } }
             or grid } }
-- 3D on: scrye.setState(P .. "scene3d", scrye.json.encode{ nodes = ..., links = ..., focus = ... })
-- 3D off: scrye.setState(P .. "scene3d", "")   -- the grid shows again
```

Notes:

- **Dynamic content** flows through `bind` + `setState`: the *set* of widgets is fixed when the panel is built, but their bound content updates live. `list` and `table` are single widgets whose **row count follows the bound value**, so a variable‑length collection needs neither a `text` blob nor a `colorgrid`.
- **To change the widgets themselves, call `scrye.addPanel` again with the same `title`.** The host replaces that panel in place rather than adding a second one: the canvas position and any drag survive, the companion replaces it by the same id, and the old panel's state watches and button callbacks are retired for you. This is the escape hatch for things a plugin cannot know at load — a gauge's *label* is fixed at build time, so a HUD whose stats are named differently per character (per guild, per class) rebuilds once when it finds out rather than trying to relabel in place. Rebuilds are cheap but not free: do it when the *shape* changes, not on every update.
- **If you're reaching for `string.format` and padding, use `table`.** Composing aligned columns in Lua is what `text` widgets forced; the host measures columns for you, and the mobile companion renders a real table rather than pre‑padded text that wraps badly on a phone.
- **Inline markup in `text` widgets renders on both hosts** — colours, `bold`/`underline`/`italic`, and `click=`/`prompt=` runs are tappable links on the companion, dispatched through the same input pipeline as the desktop (plugin aliases get first refusal). The one exception: the `inverse` flag is desktop‑only — the companion ignores it rather than guessing at base colours it only inherits.
- `value`/`max` on gauges/progress accept a **state path** or a **literal number** (e.g. `max = 100`).
- `colorgrid` `onClick` gives you the clicked cell's `col`, `row`, and character — map that back to your data.
- `colorgrid` `onHover` *(1.6)* fires when the pointer moves onto a **different** cell (never per pixel), and once with `(-1, -1, "")` when it leaves the grid so you can clear whatever you were previewing. Hover is desktop-only — the companion's touch screen never fires it — so use it to *enrich* (a room-name readout beside the map), never for anything `onClick` can't also reach.
- `colorgrid` `onDrag` and `onWheel` *(1.25)*. While the user drags the grid with the left button, `onDrag(dcol, drow)` reports how far the pointer has moved since the last call, in whole tiles counted in the grid's own indices (a `weave` grid's tile is two indices, so its steps come in twos); right and down are positive, so to make the contents follow the pointer, move your view the *other* way. A grid with `onDrag` fires its `onClick` when the button is **released**, and only if the pointer stayed put — a drag is never a click. `onWheel(col, row, way)` fires once per wheel notch with the cell under the pointer (`-1, -1` between rows) and `way` = `"+"` (away from the user: zoom in) or `"-"`; while a grid has it, the wheel over the grid is the grid's and does not scroll the panel. Both are desktop-only, like `onHover`: the phone never fires them, so a plugin should offer the same through a button or a command. The automapper's flat map uses them to drag and zoom.
- **`onRightClick` *(1.9)* is a second action, not a variant of the first.** A right-click runs it and `onClick` does *not* also fire; a left click runs `onClick` and never this. It works on `colorgrid` (same `col, row, ch` as `onClick`), `button` and `buttonrow` (no arguments). Unlike `onHover` it may gate real behaviour, because the companion maps a **long-press (~500 ms)** onto it — so anything reachable by right-click on the desktop is reachable by touch on the phone. Use it for the secondary thing a cell or button obviously affords: left-click a map square to travel there, right-click to inspect it.
- **Behaviour change in 1.9:** colorgrid cell clicks used to fire `onClick` on *any* pointer button, so a right-click silently ran it. Left click now runs `onClick` and nothing else. If a plugin relied on that, it was relying on an accident.
- **`barlist` bars can show a quality breakdown, not just a fill.** Past `max`, the `refined` field splits the fill into raw (amber, left) and refined (green, right). The optional seventh field takes that further: `qty,pct;qty,pct;…` **rawest first** draws one segment per stage — width is how many units sit at that quality, colour is where that quality falls on the amber→green ramp — so the intermediate stages are visible instead of averaged into one split. A row without it renders exactly as before. The sixth field is a hover tooltip (`\n` becomes a line break); the phone can't fire hover, so don't put anything essential only there.
- `input` seeds its field from `bind`; refresh it by `setState`‑ing that key.
- `table` sizes each column to its widest cell. `align` takes one character per column — `l`, `r`, `c` — and right‑aligning numeric columns is worth doing; without it a table of quantities reads worse than the blob it replaced.
- Rows with too few cells render blank in the missing columns, so a "nothing here" row can just be one cell.

### Example — a `table` widget

```lua
local P = "plugin." .. scrye.id .. "."

scrye.setState(P .. "cargo", table.concat({
  "Iron\t120\t18g",
  "Timber\t80\t7g",
  "Silk\t12\t240g",
}, "\n"))

scrye.addPanel{
  title = "Cargo",
  widgets = {
    { type = "table", bind = P .. "cargo",
      columns = { "Good", "Qty", "Price" }, align = "lrr" },
  },
}
```

## Colours and theme tokens

Everywhere a colour is accepted — a widget's `color`, a panel's `accent` / `background` / `color`,
and `colorgrid` palette values — you can pass either a `#RRGGBB` literal **or a semantic token**:

```lua
{ type = "label", text = "Low fuel", color = "warning" }
```

| Token | Meaning |
|---|---|
| `accent` | The scheme's accent — headings, emphasis |
| `text` | Primary body text |
| `dim` | Secondary text, captions, units |
| `bg`, `panel`, `panelalt`, `inset` | Surfaces, increasingly recessed |
| `line` | Borders and separators |
| `success` | Good / healthy / complete |
| `warning` | Caution — worth a look, not broken |
| `error` | Bad / failed / critical |
| `info` | Neutral informational highlight |

**Prefer tokens over literals.** A literal like `"#202020"` hard‑codes one colour scheme into a
client that ships eight including a light one, and the mobile companion has its own palette — the
same token resolves correctly in all of them, a literal doesn't. Tokens are part of the API and
won't be renamed without a major version bump.

Tokens follow the scheme **live**: switching colour scheme re‑resolves every token‑derived
brush in place — panel accents, widget colours, colorgrid palettes, and the `@{...}` markup
inside text widgets all repaint immediately, no reload needed. (Brushes are still immutable
under the hood — the theme change swaps in freshly resolved ones on the UI thread.) Hex
literals are, of course, unaffected — which is one more reason to prefer tokens.

An unrecognised colour name falls back to the theme default rather than rendering something
arbitrary — so a typo shows as "unstyled", not as an invisible widget.

## State namespaces you'll see

- `plugin.<id>.*` — your own published state (bind widgets here).
- `character.*` — vitals, mirrored from MIP (or GMCP) so a HUD binds to one spelling whatever the source: `character.health.current`/`.max`, `character.spell.current`/`.max`, `character.gold.a`/`.amax` and `character.gold.b`/`.bmax` (the two guild‑point slots), plus `character.gline1`/`.gline2`, the guild's own status lines.
- `character.gline1.raw` / `character.gline2.raw` — the same lines **before** their colour tags are stripped. Display the plain ones; parse the raw ones. See below.
- `enemy.name`, `enemy.health` — current target.
- Game‑specific feeds — on 3Scapes every guild's MIP key/value feed lands under `vik.*` (`vik.daler`, `vik.wstock`, `vik.carts`, `vik.buildings`, …), readable by any plugin via `scrye.getState("vik.<key>")` and watchable with `scrye.watch("vik", fn)`. The prefix is historical — the Viking guild was first to use the carrier, not the only one.
- `mip.<tag>` — the raw payload of a MIP frame type Scrye has no decoder for, so a plugin can use a feed the client hasn't learned yet. Run `.mip fields` to see which tags a character receives.

## When a plugin misbehaves

Scrye watches what plugins cost and whether they work, because everything a plugin does on an
output line runs **synchronously on the session loop** — a slow plugin is not slow in isolation,
it delays that world's output.

- **Slow callbacks.** A single call over 50 ms is reported in the world output with the plugin's
  name and its running average, then rate‑limited to one message per plugin per 30 s so a slow
  plugin can't flood the output it's already slowing down. The Plugins panel shows a running
  count and the worst case.
- **Repeated failures.** Errors in a callback are caught and printed (one bad plugin never takes
  down line processing), but they're also counted. A plugin is unloaded, with the reason, after
  **ten failures in a row**, or **thirty within a minute** even if it succeeds in between — the
  second rule catches a plugin that fails on every other line, which the streak alone never
  did. A plugin that throws on one odd line now and then is left alone.
- **Error lines are limited.** A failing plugin prints its first three errors in any minute;
  after that one line says it keeps failing, and its next error after the minute says how many
  were not shown. The Plugins panel always has the latest one.
- **Getting it back.** Quarantine isn't persisted, so reconnecting clears it. Pressing **Reload**
  wipes the plugin's error history and gives it a clean run — that's the button to press after
  you've fixed the script.

If the Plugins panel shows a plugin that simply won't turn on, check the row: an API‑range
mismatch is reported there explicitly rather than looking like a plugin that quietly does nothing.

### Where the time goes — `.profile`

The 50 ms warning only speaks when one call is slow, and only names the plugin. `.profile`
answers the next question: which handler, and was it the script or something it asked Scrye to
do. Every callback into a plugin, every `scrye.*` call out of it and every trigger or alias
pattern tried against a line is timed, all the time.

| Command | What it does |
|---|---|
| `.profile` | A line per plugin, then the 15 costliest rows. |
| `.profile 30` / `.profile all` | More rows, or every row. |
| `.profile <text>` | Only rows whose plugin or name contains the text: `.profile 3s-map`, `.profile addPanel`, `.profile onGmcp Room.Info`. A number can follow: `.profile 3s-map 30`. |
| `.profile reset` | Zero everything and measure from now. |
| `.profile off` / `on` | Stop and start measuring. Off keeps what was gathered. |

```
* plugin profile: 1567 ms in plugins over 12m 30s = 0.21% of the time
*   plugin              total     script     client      match
*   3s-map-gmcp        912 ms     301 ms     588 ms    23.0 ms
*   3s-compendium      655 ms     540 ms    98.0 ms    17.0 ms
*   top 15 of 212 by own time:
*         own  with calls     calls        avg        max  where
*      512 ms      512 ms       340    1.5 ms    9.2 ms  3s-map-gmcp  scrye.addPanel
*      301 ms      889 ms       341    2.6 ms   14.1 ms  3s-map-gmcp  onGmcp Room.Info
*   ...
```

How to read it:

- **script / client / match** split a plugin's time into its own Lua, the `scrye.*` calls it
  made, and Scrye matching its patterns. A plugin that is mostly *client* is asking for
  something expensive (rebuilding a panel on every message, writing the store in a loop); one
  that is mostly *script* has the cost in its own code; *match* is the price of its patterns.
- **own** is the time spent in that row and nowhere deeper; **with calls** includes everything
  it set off. In the example the `Room.Info` handler took 889 ms in all, but 588 of that was
  the calls it made. Own times add up to the header's total, so nothing is counted twice.
- **Rows are named by what tells them apart:** `onGmcp` by package, `onChannel` by channel,
  `watch` by path, `on:<event>` by event, `trigger` and `alias` by pattern, timers by their
  interval (`every 0.5s`), `load` for running the entry script. `match trigger <pattern>` is
  the matching of that pattern, tried on every line; `trigger <pattern>` is its `run`
  callback, counted only when it matched.
- **The numbers run since the world opened** (or the last reset, or the plugin's last reload).
  To read one fight: `.profile reset`, fight, `.profile`.

Measuring costs about 75 ns per span, which for a hundred triggers is some 8 µs per line.
`.profile off` removes even that. JavaScript plugins get the handler and match rows but not the
per-`scrye.*` split (their own time includes the client calls); wasm plugins are not profiled.

## Installing, reloading, packaging

- **Install:** from the [catalogue](#the-catalogue), or drop the plugin folder into `%APPDATA%/Scrye/plugins/` and enable it for a character in the Plugins panel.
- **Reload:** after editing the script, click **Reload** — it re‑reads from disk live.
- **Share:** zip the plugin folder and name it `<something>.scryeplugin` — the `plugin.json` must be at the archive root or inside a single top-level folder. The recipient drops the file straight into their plugins folder and presses **↻**: Scrye extracts it to `<plugins>/<id>/` and deletes the archive. A plain `.zip` still works if they unzip it themselves.

## Lua gotchas (worth knowing)

Scrye runs real Lua 5.4 (it used the managed MoonSharp engine before; that engine's quirks — stale uninitialized locals, "pattern too complex" aborts — are gone). What's left is ordinary Lua-and-Scrye knowledge:

- **Integers are real (5.4).** `math.floor` returns an integer, `7 // 2` is `3`, and `string.format("%d", x)` **errors** if `x` has a fractional part — `math.floor` it first (this was silently truncated on the old engine).
- **Runaway loops abort.** Every callback runs under an instruction budget (~200M VM instructions, a few hundred ms). An accidental `while true do end` raises "exceeded its execution budget" instead of freezing the client, and repeated offenders quarantine like any erroring plugin.
- **Memory is capped at 256 MB** per plugin (since 1.10.7 — the same as a JavaScript plugin). A table that grows forever stops with "not enough memory - the plugin reached its 256 MB memory limit" in the callback that crossed it; the plugin keeps running, and repeated failures quarantine it. Nothing a real plugin keeps comes near it.
- **Timers tick at 250 ms** (since API 1.6). Fractional seconds work down to 0.25; don't rely on anything finer.
- **Colors are `#RRGGBB` strings.** The host builds thread‑safe brushes for you; just pass hex.
- **State is strings.** Numbers come back as text — `tonumber(...)` them.

## A complete example

A tiny plugin that watches your HP, warns when it's low, adds an `hp` command, and shows a gauge:

`plugin.json`
```json
{
  "id": "hp-watch",
  "name": "HP Watch",
  "version": "1.0.0",
  "author": "You",
  "description": "Low-HP warning + a gauge",
  "mudIds": ["*"],
  "entry": "main.lua",
  "lang": "lua",
  "enabled": true
}
```

`main.lua`
```lua
local P = "plugin." .. scrye.id .. "."

-- warn once when HP drops below 30%
local warned = false
scrye.watch("character.health.current", function()
  local cur = tonumber(scrye.getState("character.health.current")) or 0
  local max = tonumber(scrye.getState("character.health.max")) or 1
  local pct = max > 0 and (cur * 100 / max) or 100
  scrye.setState(P .. "hpline", string.format("HP %d/%d (%d%%)", cur, max, math.floor(pct)))
  if pct < 30 and not warned then
    warned = true
    scrye.notify("Low HP!")
    scrye.sound("beep")
  elseif pct >= 30 then
    warned = false
  end
end)

-- an alias: typing "hp" prints the current line
scrye.addAlias{
  pattern = "^hp$", regex = true,
  run = function() scrye.print(scrye.getState(P .. "hpline")) end,
}

-- a small HUD panel with a live gauge and the text line
scrye.addPanel{
  title = "HP Watch",
  width = 240,
  accent = "#D6524E",
  widgets = {
    { type = "gauge", text = "HP",
      value = "character.health.current", max = "character.health.max" },
    { type = "value", text = "", bind = P .. "hpline", color = "#E0A830" },
  },
}
```

Reload it, and you get a gauge, an `hp` command, and a low‑HP warning — a good template to build from.

---

*Scrye is a clean‑room successor to MUSHclient. If you're porting a MUSHclient plugin: miniwindows become `scrye.addPanel`, `SetVariable`/`GetVariable` config becomes `scrye.store`, `DoAfterSpecial` becomes `scrye.after`, `Send`/`Note` become `scrye.send`/`scrye.print`, and inputboxes become `input` widgets or `atrade`-style commands.*
