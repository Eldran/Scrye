namespace Scrye.Companion.Server.Client;

/// <summary>
/// The companion app's behaviour. Served as <c>/app.js</c> rather than inlined so the
/// service worker can cache it separately and so it can be parse-checked in isolation.
/// </summary>
internal static class AppScript
{
    internal const string Js = """
(() => {
'use strict';

const $ = id => document.getElementById(id);
const store = {
  // localStorage for both. The token is a credential, but this is a personal phone behind
  // a private tailnet, and forcing a re-type every launch is the bigger risk: it pushes
  // toward shorter, weaker tokens. Over the tailnet it is usually not needed at all.
  get token() { return localStorage.getItem('scrye.token') || ''; },
  set token(v) { localStorage.setItem('scrye.token', v); },
  get session() { return localStorage.getItem('scrye.session') || ''; },
  set session(v) { localStorage.setItem('scrye.session', v); },
};

// Set from /whoami: true when the tailnet proxy already vouched for us and no token is
// needed. Checked before connecting so the app never asks for a credential it will not use.
let tokenRequired = true;

let ws = null;
let sessionId = null;
const sessions = new Map();     // sessionId -> {sessionId, connected, character, world}, desktop order
let lastSeq = -1;
let state = {};                 // path -> {kind, text}
let atBottom = true;
let reconnectDelay = 1000;
let manualClose = false;

// ---- output rendering -------------------------------------------------------

const out = $('out');
const MAX_NODES = 3000;         // a phone will not scroll a 50k-line DOM; the desktop keeps history

out.addEventListener('scroll', () => {
  // Only autoscroll when the user is already at the bottom, so reading back through a
  // fight is not yanked away by every new line.
  atBottom = out.scrollHeight - out.scrollTop - out.clientHeight < 40;
});

function trim() {
  while (out.childNodes.length > MAX_NODES) out.removeChild(out.firstChild);
}

function scroll() {
  if (atBottom) out.scrollTop = out.scrollHeight;
}

function styleOf(st) {
  let css = '';
  if (st.fg) css += `color:${st.fg};`;
  if (st.bg && st.bg !== '#000000') css += `background:${st.bg};`;
  const f = (st.flags || '').toLowerCase();
  if (f.includes('bold')) css += 'font-weight:700;';
  if (f.includes('italic')) css += 'font-style:italic;';
  // text-decoration is one property: underline and strikeout have to be combined into a
  // single declaration or the second one silently wins.
  const deco = [];
  if (f.includes('underline')) deco.push('underline');
  if (f.includes('strikeout')) deco.push('line-through');
  if (deco.length) css += `text-decoration:${deco.join(' ')};`;
  return css;
}

// The URL as an absolute http(s) string, or null for anything else (javascript:, data:,
// relative junk). Resolved against a fixed base so a relative string cannot sneak through.
function safeUrl(s) {
  try {
    const u = new URL(String(s), 'http://invalid.invalid/');
    if (u.hostname === 'invalid.invalid') return null;
    return u.protocol === 'http:' || u.protocol === 'https:' ? u.href : null;
  } catch { return null; }
}

function buildLine(line, table) {
  const div = document.createElement('div');
  for (const span of line.spans) {
    const st = table[span.s] || {};
    let el;
    const url = span.link && span.link.isUrl ? safeUrl(span.link.action) : null;
    if (span.link && span.link.isUrl && !url) {
      // A MUD "URL" that is not http(s) — javascript:, data:, file: — is shown as plain
      // text. As an href it would run script on this origin, where the token lives.
      el = document.createElement('span');
    } else if (span.link) {
      el = document.createElement('a');
      el.className = 'mxp';
      el.href = 'javascript:void 0';
      if (url) {
        el.href = url;
        el.target = '_blank';
        el.rel = 'noopener noreferrer';
      } else {
        // MXP actions are authored by the MUD, so they are sent as a LINK, which the desktop
        // submits literally and never runs through its client commands (design §7.4).
        // Like the desktop, a multi-command SEND ("a|b") fires its first command.
        el.addEventListener('click', ev => {
          ev.preventDefault();
          if (span.link.prompt) { $('cmd').value = span.link.action; $('cmd').focus(); }
          else sendLink(span.link.action.split('|')[0]);
        });
      }
    } else {
      el = document.createElement('span');
    }
    el.textContent = span.text;
    const css = styleOf(st);
    if (css) el.style.cssText += css;
    div.appendChild(el);
  }
  return div;
}

function applyBatch(msg) {
  const table = msg.styles || [];
  const frag = document.createDocumentFragment();
  let promptLine = null;

  for (const line of msg.lines || []) {
    // Already shown: after a subscribe/resume the desktop replays live frames it held while
    // building the answer, and some of those lines are also in the snapshot/replay itself.
    if (line.sequence <= lastSeq) continue;
    lastSeq = line.sequence;
    // Prompts are pinned below the output instead of appended, so the last one stays
    // visible rather than scrolling off — the single biggest readability win on a phone.
    if (line.prompt) { promptLine = line; continue; }
    frag.appendChild(buildLine(line, table));
  }

  out.appendChild(frag);
  trim();
  scroll();

  if (promptLine) {
    const p = $('prompt');
    p.innerHTML = '';
    p.appendChild(buildLine(promptLine, table));
    p.classList.add('show');
  }
}

function note(text, cls) {
  const d = document.createElement('div');
  d.className = cls || 'sys';
  d.textContent = text;
  out.appendChild(d);
  trim();
  scroll();
}

// ---- vitals -----------------------------------------------------------------

// Common GMCP/MIP shapes. The desktop publishes whatever the MUD sends, so the client
// looks for the usual suspects rather than demanding one spelling.
const VITALS = [
  { label:'HP', value:['char.vitals.hp','character.health','char.hp'],
                max:['char.vitals.maxhp','character.maxhealth','char.maxhp'] },
  { label:'MP', value:['char.vitals.mp','character.mana','char.mp'],
                max:['char.vitals.maxmp','character.maxmana','char.maxmp'] },
];

function num(paths) {
  for (const p of paths) {
    const v = state[p];
    if (v !== undefined) { const n = parseFloat(v.text); if (!isNaN(n)) return n; }
  }
  return null;
}

function renderVitals() {
  const host = $('vitals');
  let html = '';
  for (const v of VITALS) {
    const cur = num(v.value), max = num(v.max);
    if (cur === null) continue;
    const pct = max && max > 0 ? Math.max(0, Math.min(100, (cur / max) * 100)) : 100;
    const cls = pct < 25 ? ' bad' : pct < 50 ? ' warn' : '';
    html += `<span class="vital"><b>${v.label}</b>`
          + `<span class="meter${cls}"><i style="width:${pct}%"></i></span></span>`;
  }
  host.innerHTML = html;
}




// ---- Web Push ---------------------------------------------------------------
//
// §7.2: notifications while the app is closed, with no hosted component — the desktop
// itself is the VAPID application server. Everything here is opt-in and behind a button,
// because a page that asks for notification permission on load gets denied by reflex.

function isStandalone() {
  // Guarded: this runs at load, and an exception here would take the whole app down over
  // a cosmetic capability check.
  try {
    if (window.matchMedia && window.matchMedia('(display-mode: standalone)').matches) return true;
  } catch { /* ignore */ }
  return window.navigator.standalone === true;
}

async function pushState() {
  const box = $('notifystate');
  if (!('serviceWorker' in navigator) || !('PushManager' in window)) {
    // Two very different causes land here, and telling the user the wrong one wastes their
    // time. On iOS a *browser tab* looks exactly like this — the API only appears once the
    // app is on the home screen — so an un-installed iOS browser gets the install advice.
    // Everywhere else (Android grants push to an ordinary tab) a missing API means the
    // browser genuinely lacks it, and "add to home screen" would be a wild goose chase.
    const iOS = /iPad|iPhone|iPod/.test(navigator.userAgent) ||
                (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1);
    box.textContent = (iOS && !isStandalone())
      ? 'Add Scrye to your home screen first — iOS only allows notifications for installed apps.'
      : 'Push is not supported by this browser.';
    $('notify').disabled = true;
    return;
  }
  if (Notification.permission === 'denied') {
    box.textContent = 'Notifications are blocked in system settings.';
    $('notify').disabled = true;
    return;
  }
  const reg = await navigator.serviceWorker.ready;
  const sub = await reg.pushManager.getSubscription();
  box.textContent = sub ? 'Notifications are on for this device.' : 'Notifications are off.';
  $('notify').textContent = sub ? 'Disable notifications' : 'Enable notifications';
  $('notify').disabled = false;
}

// applicationServerKey wants raw bytes, not the base64url string the server sends.
function b64urlToBytes(s) {
  const pad = '='.repeat((4 - (s.length % 4)) % 4);
  const raw = atob((s + pad).replace(/-/g, '+').replace(/_/g, '/'));
  return Uint8Array.from(raw, c => c.charCodeAt(0));
}

async function toggleNotifications() {
  const box = $('notifystate');
  try {
    const reg = await navigator.serviceWorker.ready;
    const existing = await reg.pushManager.getSubscription();

    if (existing) {
      send({ type:'push.unsubscribe', endpoint: existing.endpoint });
      await existing.unsubscribe();
      await pushState();
      return;
    }

    // Must be called from a user gesture — this is why it lives behind the button.
    const perm = await Notification.requestPermission();
    if (perm !== 'granted') { await pushState(); return; }

    const { key } = await (await fetch('/push-key', { cache:'no-store' })).json();
    const sub = await reg.pushManager.subscribe({
      userVisibleOnly: true,                 // required; iOS revokes silent subscriptions
      applicationServerKey: b64urlToBytes(key),
    });

    const j = sub.toJSON();
    send({ type:'push.subscribe', endpoint: sub.endpoint, p256dh: j.keys.p256dh, auth: j.keys.auth });
    await pushState();
  } catch (e) {
    box.textContent = 'Could not enable notifications: ' + (e && e.message ? e.message : e);
  }
}

// ---- chat / capture panes ---------------------------------------------------
//
// Driven entirely by the desktop's own trigger routing (`output.pane`). The filtering
// rules already exist there; duplicating them here as regexes would guarantee drift, and
// would miss gagged lines the desktop hides from main output but routes to a pane.

const panes = new Map();         // pane name -> { lines: [DocumentFragment-able nodes], unread }
let activePane = null;
const PANE_MAX = 500;

function paneState(name) {
  if (!panes.has(name)) panes.set(name, { nodes: [], unread: 0 });
  return panes.get(name);
}

function addPaneLines(name, msg) {
  const p = paneState(name);
  const table = msg.styles || [];
  const showing = activePane === name && $('chat').classList.contains('show');

  for (const line of msg.lines || []) {
    p.nodes.push(buildLine(line, table));
    if (p.nodes.length > PANE_MAX) p.nodes.shift();
    if (!showing) p.unread++;
  }

  if (activePane === null) activePane = name;
  if (activePane === name) renderPaneLines();
  renderPaneTabs();
  updateChatBadge();
}

function renderPaneTabs() {
  const host = $('chatpanes');
  host.replaceChildren();
  for (const [name, p] of panes) {
    const b = el('button', name === activePane ? 'on' : null);
    b.appendChild(document.createTextNode(name));
    if (p.unread > 0) b.appendChild(el('span', 'n', String(p.unread)));
    b.addEventListener('click', () => selectPane(name));
    host.appendChild(b);
  }
}

function renderPaneLines() {
  const host = $('chatlines');
  host.replaceChildren();
  const p = activePane && panes.get(activePane);
  if (!p || p.nodes.length === 0) {
    host.appendChild(el('div', null, '')).appendChild(
      el('span', 'w-note', activePane ? 'Nothing here yet.'
        : 'No capture panes yet — a trigger has to route lines to one.'));
    return;
  }
  // Nodes are reused rather than rebuilt: they were already styled once on arrival.
  for (const n of p.nodes) host.appendChild(n);
  host.scrollTop = host.scrollHeight;
}

function selectPane(name) {
  activePane = name;
  const p = panes.get(name);
  if (p) p.unread = 0;
  renderPaneTabs();
  renderPaneLines();
  updateChatBadge();
}

function updateChatBadge() {
  let total = 0;
  for (const [, p] of panes) total += p.unread;
  $('tab-chat').innerHTML = 'Chat' + (total ? ` <span class="badge">${total}</span>` : '');
}

function clearPanes() {
  panes.clear();
  activePane = null;
  renderPaneTabs();
  renderPaneLines();
  updateChatBadge();
}

// ---- HUD panels -------------------------------------------------------------
//
// The design's headline claim (§2): panels are *data*, so the phone renders the same
// PanelSpec the desktop does rather than a second UI built by hand. Colours and thresholds
// below mirror HudViewModel/BarListView deliberately — a gauge that reads "warning" on the
// desktop must not read "healthy" here.

const panels = new Map();        // panelId -> spec
const binders = new Map();       // state path -> [fn(value)]
const panelTab = new Map();      // panelId -> selected tab index

const GAUGE_HEALTHY = '#35c4d6', GAUGE_WARN = '#e0a830', GAUGE_CRIT = '#e05050';
const BAR_REFINED = '#46b45a', BAR_RAW = '#e0a020';
// Quality ramp raw -> refined, the same five stops BarListView uses on the desktop, so a
// refinery bar looks the same on both. Ends are BAR_RAW / BAR_REFINED.
const BAR_RAMP = ['#e0a020', '#d9b32a', '#c6c433', '#8fbe41', '#46b45a'];
function qualityColour(pct) {
  const t = Math.max(0, Math.min(1, (pct || 0) / 100)) * (BAR_RAMP.length - 1);
  const i = Math.min(BAR_RAMP.length - 2, Math.floor(t)), k = t - i;
  const a = parseInt(BAR_RAMP[i].slice(1), 16), b = parseInt(BAR_RAMP[i + 1].slice(1), 16);
  const mix = s => Math.round(((a >> s) & 255) + (((b >> s) & 255) - ((a >> s) & 255)) * k);
  return `rgb(${mix(16)},${mix(8)},${mix(0)})`;
}

// Semantic theme tokens (Scrye.Core.Plugins.ThemeToken). A plugin colour is either a #RRGGBB
// literal or one of these names; the name resolves against whichever host is rendering, so the
// SAME spec follows the desktop colour scheme there and the phone's palette here. Values come
// from the stylesheet's custom properties rather than being duplicated in JS, so restyling the
// PWA does not require touching this file.
const THEME_VARS = {
  accent: '--accent', text: '--fg', dim: '--dim', bg: '--bg', panel: '--panel',
  panelalt: '--tok-panelalt', inset: '--tok-inset', line: '--line',
  success: '--tok-ok', warning: '--warn', error: '--bad', info: '--tok-info',
};

let themeCache = null;

// Resolve a plugin colour string to something CSS accepts, or '' when it names nothing we know
// (so the caller leaves the element's inherited colour alone rather than painting it wrong).
function colour(v) {
  if (!v) return '';
  const s = String(v).trim();
  // Hex only: anything else after '#' would be pasted into cssText (CSS injection).
  if (s[0] === '#') return /^#[0-9a-f]{3,8}$/i.test(s) ? s : '';
  if (!themeCache) themeCache = getComputedStyle(document.documentElement);
  const varName = THEME_VARS[s.toLowerCase()];
  if (!varName) return '';
  return (themeCache.getPropertyValue(varName) || '').trim();
}

// ---- plugin colour markup ---------------------------------------------------
//
// The same @{spec}text@{} grammar Scrye.Core.Text.Markup defines, because a text widget's
// bound state arrives EXACTLY as the plugin composed it — the desktop parses it into
// coloured, clickable runs, and before this parser the phone showed the raw markup instead.
// Rules mirrored from Markup.cs: "@@" is a literal '@', "@{}" closes the innermost style
// (styles nest on a stack), a malformed or over-long token renders literally rather than
// eating text, an unknown colour name keeps the current colour, and click=/prompt= take the
// REST of the spec verbatim (commands legitimately contain commas and spaces). The one
// deliberate omission is the "inverse" flag: it needs resolved base colours, and here the
// base is whatever the DOM inherits — so it is ignored rather than guessed.

const MARKUP_SPEC_MAX = 256;   // same cap as Markup.MaxSpecLength, same reason

// "@{...}" at position i -> [spec, indexPastBrace], or null when it is not a token.
function markupToken(s, i) {
  if (s[i] !== '@' || s[i + 1] !== '{') return null;
  const close = s.indexOf('}', i + 2);
  if (close < 0 || close - (i + 2) > MARKUP_SPEC_MAX) return null;
  return [s.slice(i + 2, close), close + 1];
}

// Apply one spec ("colour", "colour/bg", ",bold", "...,click=cmd") to a copy of cur.
function markupApply(cur, spec) {
  const st = { fg: cur.fg, bg: cur.bg, bold: cur.bold, underline: cur.underline,
               italic: cur.italic, link: cur.link };

  // click=/prompt= first — only at the start or right after a comma, value runs to the end.
  let cut = -1, verb = 0, prompt = false;
  for (let i = 0; i < spec.length; i++) {
    if (i !== 0 && spec[i - 1] !== ',') continue;
    if (spec.startsWith('click=', i)) { cut = i; verb = 6; break; }
    if (spec.startsWith('prompt=', i)) { cut = i; verb = 7; prompt = true; break; }
  }
  if (cut >= 0) {
    const cmd = spec.slice(cut + verb).trim();
    if (cmd) st.link = { action: cmd, prompt };
    spec = cut === 0 ? '' : spec.slice(0, cut).replace(/,+$/, '');
  }

  const parts = spec.split(',');
  const word = parts[0].trim();
  if (word) {
    const slash = word.indexOf('/');
    const fore = slash >= 0 ? word.slice(0, slash).trim() : word;
    const back = slash >= 0 ? word.slice(slash + 1).trim() : '';
    if (fore) { const c = colour(fore); if (c) st.fg = c; }
    if (back) { const c = colour(back); if (c) st.bg = c; }
  }
  for (let i = 1; i < parts.length; i++) {
    switch (parts[i].trim().toLowerCase()) {
      case 'bold': case 'b':      st.bold = true; break;
      case 'underline': case 'u': st.underline = true; break;
      case 'italic': case 'i':    st.italic = true; break;
      // unknown flags (and 'inverse') are ignored, like an unknown colour
    }
  }
  return st;
}

// One line of markup -> a div of styled spans/links. Markup state does not carry across
// newlines (each line parses fresh), matching StyledTextView — a missing @{} costs one
// line its colour, not the rest of the report.
function markupLine(line) {
  const div = el('div');
  if (line.indexOf('@') < 0) { div.textContent = line || '\u00A0'; return div; }

  const base = { fg: '', bg: '', bold: false, underline: false, italic: false, link: null };
  const stack = [];
  let cur = base, buf = '';

  const flush = () => {
    if (!buf) return;
    let node;
    if (cur.link) {
      const link = cur.link;
      node = el('a', 'mk');
      node.href = 'javascript:void 0';
      node.addEventListener('click', ev => {
        ev.preventDefault();
        // click= goes out as a link, exactly like clicking the run on the desktop HUD
        // (HandleCommandLink): submitted literally, because the text may come from MUD-fed
        // state and must not reach the desktop's '.' client commands.
        if (link.prompt) { $('cmd').value = link.action; $('cmd').focus(); }
        else sendLink(link.action);
      });
    } else {
      node = el('span');
    }
    node.textContent = buf;
    let css = '';
    if (cur.fg) css += `color:${cur.fg};`;
    if (cur.bg) css += `background:${cur.bg};`;
    if (cur.bold) css += 'font-weight:700;';
    if (cur.underline) css += 'text-decoration:underline;';
    if (cur.italic) css += 'font-style:italic;';
    if (css) node.style.cssText = css;
    div.appendChild(node);
    buf = '';
  };

  let i = 0;
  while (i < line.length) {
    if (line[i] === '@' && line[i + 1] === '@') { buf += '@'; i += 2; continue; }
    const tok = markupToken(line, i);
    if (tok) {
      flush();
      cur = tok[0].length === 0
        ? (stack.length ? stack.pop() : base)
        : (stack.push(cur), markupApply(cur, tok[0]));
      i = tok[1];
      continue;
    }
    buf += line[i]; i++;
  }
  flush();
  if (!div.childNodes.length) div.textContent = '\u00A0';   // blank line keeps its height
  return div;
}

function renderMarkup(host, text) {
  const frag = document.createDocumentFragment();
  for (const line of String(text ?? '').split('\n')) frag.appendChild(markupLine(line));
  host.replaceChildren(frag);
}

// A palette (char -> colour) with every value resolved once, for colorgrid.
function resolvePalette(p) {
  if (!p) return p;
  const out = {};
  for (const k of Object.keys(p)) out[k] = colour(p[k]) || p[k];
  return out;
}

function bind(path, fn) {
  if (!path) return;
  if (!binders.has(path)) binders.set(path, []);
  binders.get(path).push(fn);
  fn(stateText(path));            // seed, exactly as BindText does
}

const stateText = p => (state[p] ? state[p].text : '');

// A row's field into an element: plain words as they are, markup (colour, click=) through
// the same markupLine the text widget uses, so a link in a row works as it does in text.
function rich(node, text) {
  const t = String(text || '');
  if (t.indexOf('@') < 0) { node.textContent = t; return; }
  node.replaceChildren(...markupLine(t).childNodes);
}

// Mirrors BindNumber: a numeric string that is NOT a known state path is a literal
// (`max = 100`), otherwise it is a path to watch.
function bindNumber(pathOrLiteral, fn) {
  if (!pathOrLiteral) return;
  const asNum = parseFloat(pathOrLiteral);
  if (!isNaN(asNum) && !(pathOrLiteral in state)) { fn(asNum); return; }
  bind(pathOrLiteral, v => fn(parseFloat(v) || 0));
}

function el(tag, cls, text) {
  const e = document.createElement(tag);
  if (cls) e.className = cls;
  if (text !== undefined) e.textContent = text;
  return e;
}

function gaugeColour(ratio, spec, dim) {
  const resolved = colour(spec);
  if (dim) {
    const base = resolved || '#46b45a';
    const b = 0.30 + 0.70 * ratio;          // brightness 30% empty -> 100% full
    const n = parseInt(base.slice(1), 16);
    const r = Math.round(((n >> 16) & 255) * b);
    const g = Math.round(((n >> 8) & 255) * b);
    const bl = Math.round((n & 255) * b);
    return `rgb(${r},${g},${bl})`;
  }
  if (resolved) return resolved;
  return ratio >= 0.5 ? GAUGE_HEALTHY : ratio >= 0.25 ? GAUGE_WARN : GAUGE_CRIT;
}

function buildBarList(rows) {
  const host = el('div', 'barlist');
  for (const raw of (rows || '').split('\n')) {
    if (!raw.trim()) continue;
    const parts = raw.split('\t');
    // label \t caption \t value \t max \t refined [\t tooltip [\t stages]] — anything else
    // is plain text, so headers and "none" rows still show, matching BarListView.
    if (parts.length < 4) { host.appendChild(el('div', 'barrow', raw)); continue; }
    const [label, caption, v, m, ref] = parts;
    const max = parseFloat(m) || 0, val = parseFloat(v) || 0, refined = parseFloat(ref) || 0;
    const row = el('div', 'barrow');
    const top = el('div', 'top');
    top.appendChild(el('b', null, label));
    top.appendChild(el('span', null, caption));
    row.appendChild(top);
    const track = el('div', 'track');
    const pct = x => max > 0 ? Math.max(0, Math.min(100, (x / max) * 100)) : 0;
    // Seventh field: "qty,pct;..." rawest first -> one segment per quality stage, coloured
    // by how far along the ramp that stage is. Widths are normalised over the stage total
    // so they tile the fill exactly. Without it, the old two-colour split.
    const stages = (parts[6] || '').split(';')
      .map(s => s.split(','))
      .filter(g => g.length === 2 && parseFloat(g[0]) > 0)
      .map(g => ({ qty: parseFloat(g[0]), q: parseFloat(g[1]) || 0 }));
    const totalQty = stages.reduce((n, s) => n + s.qty, 0);
    if (totalQty > 0) {
      for (const s of stages) {
        const seg = el('i');
        seg.style.width = pct(val) * (s.qty / totalQty) + '%';
        seg.style.background = qualityColour(s.q);
        track.appendChild(seg);
      }
    } else {
      // raw enters on the left, refined comes out on the right -- same direction as the
      // desktop bar, which this used to have backwards.
      const refPart = Math.min(refined, val);
      const a = el('i'); a.style.width = pct(val - refPart) + '%'; a.style.background = BAR_RAW;
      const g = el('i'); g.style.width = pct(refPart) + '%'; g.style.background = BAR_REFINED;
      track.appendChild(a); track.appendChild(g);
    }
    row.appendChild(track);
    host.appendChild(row);
  }
  return host;
}

// Secondary activation (plugin API 1.9's onRightClick). A phone has no right button, so a
// long press stands in for one -- that is what lets a plugin put real behaviour behind it
// instead of the enrich-only rule that binds onHover. A desktop browser hitting the same
// client uses the real thing via 'contextmenu'.
//
// The returned function reports whether the secondary just fired AND clears the flag, so the
// primary click handler can swallow the click a touch release synthesises. 'contextmenu'
// deliberately does not set it: a right-click emits no click event to swallow, and arming the
// flag there would eat the user's next left click.
const LONG_PRESS_MS = 500;
const LONG_PRESS_SLOP = 10;   // px of drift allowed before it reads as a scroll, not a press
function onSecondary(node, fire) {
  let timer = null, sx = 0, sy = 0, fired = false;
  const cancel = () => { if (timer) { clearTimeout(timer); timer = null; } };
  node.addEventListener('contextmenu', e => { e.preventDefault(); fire(); });
  node.addEventListener('pointerdown', e => {
    if (e.pointerType === 'mouse') return;              // a mouse gets the real context menu
    cancel(); fired = false; sx = e.clientX; sy = e.clientY;
    timer = setTimeout(() => {
      timer = null; fired = true;
      if (navigator.vibrate) navigator.vibrate(15);     // the press landed, without a menu to show it
      fire();
    }, LONG_PRESS_MS);
  });
  node.addEventListener('pointermove', e => {
    if (timer && (Math.abs(e.clientX - sx) > LONG_PRESS_SLOP
               || Math.abs(e.clientY - sy) > LONG_PRESS_SLOP)) cancel();
  });
  node.addEventListener('pointerup', cancel);
  node.addEventListener('pointercancel', () => { cancel(); fired = false; });
  return () => { const f = fired; fired = false; return f; };
}

function buildGrid(text, palette, panelId, action, contextAction) {
  const host = el('div', 'grid');
  const lines = (text || '').split('\n');
  for (let r = 0; r < lines.length; r++) {
    const row = el('div');
    const chars = [...lines[r]];
    for (let c = 0; c < chars.length; c++) {
      const ch = chars[c];
      const cell = el('span', null, ch);
      const colour = palette && palette[ch];
      if (colour) cell.style.color = colour;
      if (action || contextAction) {
        // Coordinates go back verbatim; only the plugin knows what a cell means.
        cell.style.cursor = 'pointer';
        cell.dataset.c = String(c);
        cell.dataset.r = String(r);
        const secondary = contextAction
          ? onSecondary(cell, () => send({ type:'hud.cell', sessionId, panelId,
                                           action: contextAction, col:c, row:r, ch }))
          : null;
        if (action) cell.addEventListener('click', () => {
          if (secondary && secondary()) return;         // the long press already answered
          send({ type:'hud.cell', sessionId, panelId, action, col:c, row:r, ch });
        });
      }
      row.appendChild(cell);
    }
    host.appendChild(row);
  }
  return host;
}

function buildTable(rows, sep, cols, align, dimTrail, fg) {
  const table = el('table', dimTrail ? 'w-table dimtrail' : 'w-table');
  if (fg) table.style.color = fg;
  const cls = i => {
    const a = (align[i] || 'l').toLowerCase();
    return a === 'r' ? 'a-r' : a === 'c' ? 'a-c' : null;
  };

  if (cols) {
    const head = el('tr');
    cols.forEach((c, i) => head.appendChild(el('th', cls(i), c)));
    const thead = el('thead');
    thead.appendChild(head);
    table.appendChild(thead);
  }

  const body = el('tbody');
  // Trailing blank lines are dropped so a plugin ending its composed value with a newline
  // doesn't leave an empty row (matching DataTableView).
  const lines = (rows || '').split('\n');
  while (lines.length && !lines[lines.length - 1].trim()) lines.pop();
  const width = cols ? cols.length : lines.reduce((n, l) => Math.max(n, l.split(sep).length), 0);

  for (const line of lines) {
    const cells = line.split(sep);
    const tr = el('tr');
    for (let i = 0; i < width; i++) tr.appendChild(el('td', cls(i), cells[i] ?? ''));
    body.appendChild(tr);
  }
  table.appendChild(body);
  return table;
}

function buildWidget(panelId, w, panelFg) {
  const type = (w.type || 'label').toLowerCase();
  const fg = colour(w.color || panelFg);

  switch (type) {
    case 'button':
    case 'buttonrow': {
      const box = el('div', 'w-buttons');
      const kids = type === 'button' ? [w] : (w.children || []);
      for (const b of kids) {
        const btn = el('button', null, b.text || 'Button');
        const secondary = b.contextAction
          ? onSecondary(btn, () => send({ type:'hud.action', sessionId, panelId,
                                          action: b.contextAction }))
          : null;
        if (b.action) btn.addEventListener('click', () => {
          if (secondary && secondary()) return;         // the long press already answered
          send({ type:'hud.action', sessionId, panelId, action: b.action });
        });
        else if (!b.contextAction) btn.disabled = true;
        box.appendChild(btn);
      }
      return box;
    }

    case 'gauge':
    case 'progress': {
      const box = el('div', 'w-gauge');
      const cap = el('div', 'cap');
      cap.appendChild(el('span', null, w.text || ''));
      const readout = el('span', null, '');
      cap.appendChild(readout);
      box.appendChild(cap);
      const bar = el('div', 'bar');
      const fill = el('i');
      bar.appendChild(fill);
      box.appendChild(bar);

      let val = 0, max = 100;
      const paint = () => {
        const ratio = max > 0 ? Math.max(0, Math.min(1, val / max)) : 0;
        fill.style.width = (ratio * 100) + '%';
        // progress honours an explicit colour only; gauge falls back to the ramp.
        fill.style.background = type === 'progress'
          ? (colour(w.color) || GAUGE_HEALTHY)
          : gaugeColour(ratio, w.color, !!w.dim);
        readout.textContent = `${Math.round(val)}/${Math.round(max)}`;
      };
      bindNumber(w.value, v => { val = v; paint(); });
      bindNumber(w.max, v => { max = v <= 0 ? 1 : v; paint(); });
      paint();
      return box;
    }

    case 'value': {
      const e = el('div', 'w-label');
      if (fg) e.style.color = fg;
      bind(w.bind, v => { e.textContent = (w.text || '') + v; });
      return e;
    }

    case 'text': {
      const e = el('div', 'w-text');
      if (fg) e.style.color = fg;
      // Parsed, not textContent: text widgets carry the plugin colour markup, and the
      // click= runs in a report ARE its buttons (the market/raid/stepper reports).
      bind(w.bind, v => renderMarkup(e, v));
      return e;
    }

    // scene3d (API 1.24): the phone always shows the 2D stand-in, the widget's first child -
    // the scene itself is desktop-only state and never arrives here.
    case 'scene3d': {
      const kid = (w.children || [])[0];
      return kid ? buildWidget(panelId, kid, panelFg) : el('div');
    }

    // row (API 1.8): children side by side — the Sea chart + its resolve box. Wrapping is
    // allowed because a phone is narrower than the panel the author sized against.
    case 'row': {
      const box = el('div', 'w-row');
      for (const c of w.children || []) box.appendChild(buildWidget(panelId, c, panelFg));
      return box;
    }

    case 'barlist': {
      const host = el('div');
      bind(w.bind, v => { host.replaceChildren(buildBarList(v)); });
      return host;
    }

    case 'colorgrid': {
      const host = el('div');
      const pal = resolvePalette(w.palette);
      bind(w.bind, v => { host.replaceChildren(buildGrid(v, pal, panelId, w.action, w.contextAction)); });
      return host;
    }

    // list and table are the same renderer, as on the desktop: a list is a headerless
    // two-column table whose trailing column is dimmed and right-aligned.
    case 'list':
    case 'table': {
      const host = el('div');
      const sep = w.separator || '\t';
      const cols = Array.isArray(w.columns) && w.columns.length ? w.columns : null;
      const align = w.align || (type === 'list' ? 'lr' : '');
      const dimTrail = type === 'list';
      bind(w.bind, v => { host.replaceChildren(buildTable(v, sep, cols, align, dimTrail, fg)); });
      return host;
    }

    case 'input': {
      const box = el('div', 'w-input');
      if (w.text) box.appendChild(el('div', 'w-label', w.text));

      const row = el('div', 'w-inputrow');
      const field = document.createElement('input');
      field.type = 'text';
      field.autocomplete = 'off';
      field.autocapitalize = 'off';
      field.spellcheck = false;
      field.enterKeyHint = 'send';

      const submit = () => {
        if (!w.action) return;
        send({ type:'hud.submit', sessionId, panelId, action: w.action, text: field.value });
      };

      const go = el('button', null, 'Set');
      if (w.action) go.addEventListener('click', submit); else go.disabled = true;
      field.addEventListener('keydown', e => { if (e.key === 'Enter') { e.preventDefault(); submit(); } });

      // The bind path seeds the field and tracks it, matching the desktop. Skip the update
      // while the field has focus, so a state echo cannot overwrite what is being typed.
      bind(w.bind, v => { if (document.activeElement !== field) field.value = v; });

      row.appendChild(field);
      row.appendChild(go);
      box.appendChild(row);
      return box;
    }

    // ---- API 1.26: section / meters / stats / entries, the same row formats as the desktop
    case 'section': {
      const box = el('div');
      box.style.cssText = 'display:flex;align-items:center;gap:8px;margin:10px 0 4px';
      const t = el('span', null, (w.text || '').toUpperCase());
      t.style.cssText = 'font-size:11px;font-weight:600;letter-spacing:.08em';
      t.style.color = colour(w.color) || 'var(--accent)';
      const rule = el('span'); rule.style.cssText = 'flex:1;height:1px;background:currentColor;opacity:.25';
      const note = el('span'); note.style.cssText = 'font-size:11px;opacity:.7';
      box.append(t, rule, note);
      if (w.bind) bind(w.bind, v => { note.textContent = v; });
      // `value` names the state the heading stands over; empty state, no heading
      if (w.value) { box.style.display = 'none'; bind(w.value, v => { box.style.display = String(v || '').trim() ? 'flex' : 'none'; }); }
      return box;
    }

    case 'meters': {
      const host = el('div');
      bind(w.bind, v => {
        const rows = String(v || '').split('\n').filter(l => l.trim()).map(l => l.split('\t'));
        host.replaceChildren(...rows.map(f => {
          const row = el('div');
          row.style.cssText = 'display:grid;grid-template-columns:minmax(0,34%) 1fr auto;gap:8px;align-items:center;margin:3px 0';
          const max = parseFloat(f[2]) > 0 ? parseFloat(f[2]) : 100;
          const frac = Math.max(0, Math.min(1, (parseFloat(f[1]) || 0) / max));
          const lab = el('span'); rich(lab, f[0]); lab.style.cssText = 'font-size:12px;opacity:.7;overflow:hidden;text-overflow:ellipsis;white-space:nowrap';
          const bar = el('span'); bar.style.cssText = 'display:block;height:9px;border-radius:5px;background:rgba(127,127,127,.2);overflow:hidden';
          const fill = el('i');
          const from = colour((f[4] || '').trim()) || 'var(--accent)', to = colour((f[5] || '').trim());
          // the gradient spans the track; the fill is a window onto it
          fill.style.cssText = 'display:block;height:100%;width:' + (frac * 100) + '%;border-radius:5px;background-size:' + (frac > 0 ? 100 / frac : 100) + '% 100%';
          fill.style.backgroundImage = 'linear-gradient(90deg,' + from + ',' + (to || from) + ')';
          bar.appendChild(fill);
          const cap = el('span'); rich(cap, f[3]); cap.style.cssText = 'font:12px ui-monospace,monospace';
          const cc = colour((f[6] || '').trim()); if (cc) cap.style.color = cc;
          row.append(lab, bar, cap);
          return row;
        }));
      });
      return host;
    }

    case 'stats': {
      const host = el('div');
      const compact = w.style === 'compact';
      bind(w.bind, v => {
        const groups = String(v || '').split(/\n[ \t]*\n/).map(g => g.split('\n').filter(l => l.trim()).map(l => l.split('\t'))).filter(g => g.length);
        host.replaceChildren(...groups.map(g => {
          const row = el('div');
          row.style.cssText = 'display:grid;gap:5px;margin:5px 0;grid-template-columns:repeat(auto-fit,minmax(' + (compact ? 110 : 80) + 'px,1fr))';
          for (const f of g) {
            const tile = el('div');
            tile.style.cssText = 'background:rgba(127,127,127,.14);border-radius:5px;padding:5px 8px;min-width:0'
              + (compact ? ';display:flex;justify-content:space-between;gap:6px' : '');
            const lab = el('div'); rich(lab, f[0]); lab.style.cssText = 'font-size:11px;opacity:.7;overflow:hidden;text-overflow:ellipsis;white-space:nowrap';
            const pips = /^\s*(\d+)\/(\d+)\s*$/.exec(f[3] || '');
            const val = el('div'); rich(val, f[1]);
            if (pips && !compact) val.append('   ' + '●'.repeat(Math.min(+pips[1], +pips[2], 12)) + '○'.repeat(Math.max(0, Math.min(+pips[2], 12) - +pips[1])));
            val.style.cssText = 'font:600 13px ui-monospace,monospace;white-space:nowrap';
            const vc = colour((f[2] || '').trim()); if (vc) val.style.color = vc;
            tile.append(lab, val);
            row.appendChild(tile);
          }
          return row;
        }));
      });
      return host;
    }

    case 'entries': {
      const host = el('div');
      const look = w.style || '';
      bind(w.bind, v => {
        // '# ' is a heading over the rows after it, '> ' a sub-row of the row above (card and
        // compact looks); the stripe starts over under each heading
        let n = 0;
        const rows = String(v || '').split('\n').filter(l => l.trim()).map(l => {
          const kind = look && l.startsWith('# ') ? 'h' : (look && l.startsWith('> ') ? 's' : (look && l.startsWith('| ') ? 't' : 'r'));
          return { kind, text: l.slice(2), f: (kind === 'r' ? l : l.slice(2)).split('\t') };
        });
        host.replaceChildren(...rows.map(({ kind, f, text }) => {
          if (kind === 't') {
            // a line of text under the row above: markup as the text widget draws it
            const line = markupLine(text);
            line.style.cssText = 'font:12px ui-monospace,monospace;white-space:pre-wrap;padding:0 8px'
              + ((n - 1) % 2 === 0 && look === 'compact' ? ';background:rgba(127,127,127,.14)' : '');
            return line;
          }
          const row = el('div');
          if (kind === 'h') n = 0;
          const striped = kind === 'r' ? (n++ % 2 === 0) : (kind === 's' && (n - 1) % 2 === 0);
          row.style.cssText = 'display:flex;align-items:center;gap:8px;border-radius:5px;margin:' + (look === 'card' ? '5px 0' : '0')
            + ';padding:' + (look ? (kind === 's' ? '2px 8px 2px 22px' : '5px 8px') : '2px 0')
            + ((kind !== 'h' && (look === 'card' || (look === 'compact' && striped))) ? ';background:rgba(127,127,127,.14)' : '');
          const main = el('div'); main.style.cssText = 'flex:1;min-width:0';
          const title = el('div'); rich(title, f[0]);
          title.style.cssText = kind === 'h' ? 'font-size:12px;font-weight:600;margin-top:6px'
            : (look ? 'font-size:' + (kind === 's' ? 12 : 13) + 'px' + (look === 'card' && kind === 'r' ? ';font-weight:600' : '') : 'font-size:16px;font-weight:600');
          const tc = colour((f[4] || '').trim()); if (tc) title.style.color = tc;
          main.appendChild(title);
          const note = el('div'); rich(note, f[1]); note.style.cssText = 'font-size:12px;opacity:.7';
          if (look) row.append(main, note); else { main.appendChild(note); row.appendChild(main); }
          if ((f[2] || '').trim()) {
            const bc = colour((f[3] || '').trim());
            const badge = el('span'); rich(badge, f[2].trim());
            if (look === 'compact' && bc && kind !== 'h') badge.prepend('● ');
            badge.style.cssText = 'font-size:11px;font-weight:600;white-space:nowrap' + (look === 'compact' ? '' : ';border:1px solid currentColor;border-radius:999px;padding:1px 8px');
            if (bc) badge.style.color = bc;
            row.appendChild(badge);
          }
          return row;
        }));
      });
      return host;
    }

    default: {                       // label
      const e = el('div', 'w-label', w.text || '');
      if (fg) e.style.color = fg;
      if (w.bind) bind(w.bind, v => { e.textContent = v; });
      return e;
    }
  }
}

function buildPanel(panelId, spec) {
  const box = el('div', 'panel');
  const bg = colour(spec.background), ac = colour(spec.accent);
  if (bg) box.style.background = bg;
  if (ac) box.style.borderColor = ac;

  const title = el('h2', null, spec.title || panelId);
  if (ac) { title.style.color = ac; title.style.borderBottomColor = ac; }
  box.appendChild(title);

  const body = el('div', 'body');
  const tabs = spec.tabs || [];

  if (tabs.length > 0) {
    const strip = el('div', 'ptabs');
    let active = panelTab.get(panelId) ?? 0;
    if (active >= tabs.length) active = 0;
    tabs.forEach((t, i) => {
      const b = el('button', i === active ? 'on' : null, t.title || `Tab ${i + 1}`);
      b.addEventListener('click', () => { panelTab.set(panelId, i); renderPanels(); });
      strip.appendChild(b);
    });
    box.appendChild(strip);
    for (const w of tabs[active].widgets || []) body.appendChild(buildWidget(panelId, w, spec.foreground));
  } else {
    for (const w of spec.widgets || []) body.appendChild(buildWidget(panelId, w, spec.foreground));
  }

  box.appendChild(body);
  return box;
}

function renderPanels() {
  // Rebuild wholesale and re-register binders. The widget *set* is fixed once a panel is
  // built (only bound values change), so this only runs when panels themselves change or a
  // tab is switched — not on every state update.
  binders.clear();
  const host = $('panels');
  host.replaceChildren();

  if (panels.size === 0) {
    host.appendChild(el('div', 'w-note', 'No plugin panels for this session.'));
  } else {
    for (const [id, spec] of panels) host.appendChild(buildPanel(id, spec));
  }

  const badge = $('tab-panels');
  badge.innerHTML = 'Panels' + (panels.size ? ` <span class="badge">${panels.size}</span>` : '');
}

function applyStateToPanels(path) {
  const fns = binders.get(path);
  if (!fns) return;
  const v = stateText(path);
  for (const fn of fns) fn(v);
}

function showTab(which) {
  $('panels').classList.toggle('show', which === 'panels');
  $('chat').classList.toggle('show', which === 'chat');
  $('out').classList.toggle('hide', which !== 'out');
  $('tab-out').classList.toggle('on', which === 'out');
  $('tab-chat').classList.toggle('on', which === 'chat');
  $('tab-panels').classList.toggle('on', which === 'panels');

  // Opening Chat clears the badge for whatever pane you land on — you are looking at it.
  if (which === 'chat' && activePane) selectPane(activePane);

  // The command line stays available on every tab: reading a tell and replying should
  // not require switching back to Output first.
}

// ---- command pad ------------------------------------------------------------

const PAD = [
  ['NW','northwest'], ['N','north'], ['NE','northeast'], ['Up','up'],   ['Look','look'], ['Inv','inventory'],
  ['W','west'],       ['—',null],    ['E','east'],       ['Down','down'],['Kill','kill'], ['Flee','flee'],
  ['SW','southwest'], ['S','south'], ['SE','southeast'], ['Get','get all'],['Score','score'],['Rest','rest'],
];

function buildPad() {
  const pad = $('pad');
  for (const [label, cmd] of PAD) {
    const b = document.createElement('button');
    b.textContent = label;
    if (cmd === null) { b.disabled = true; b.style.visibility = 'hidden'; }
    else b.addEventListener('click', () => sendCommand(cmd));
    pad.appendChild(b);
  }
}

// ---- history ----------------------------------------------------------------

const history = [];
let historyIndex = -1;

function recall() {
  if (!history.length) return;
  historyIndex = historyIndex < 0 ? history.length - 1 : Math.max(0, historyIndex - 1);
  $('cmd').value = history[historyIndex];
  $('cmd').focus();
}

// ---- socket -----------------------------------------------------------------

function send(obj) {
  if (ws && ws.readyState === 1) ws.send(JSON.stringify(obj));
}

function sendCommand(command) {
  if (!sessionId) return;
  send({ type:'command.send', sessionId, command });
}

// Tapped MXP/markup links are MUD-authored, so they get their own frame type: the desktop
// submits them literally, never as typed input (no '.' client commands, no '/' console).
// Pad presses are the user's own and go through sendCommand like typing.
function sendLink(command) {
  if (!sessionId || !command) return;
  send({ type:'command.link', sessionId, command });
}

// The desktop dropped frames for us (a slow link overflowed our queue) or restarted the
// world's stream: re-subscribe for a fresh snapshot. At most one every few seconds, so a
// connection that keeps overflowing cannot turn into a snapshot storm.
let resyncTimer = 0, lastResync = 0;
function requestResync() {
  if (resyncTimer) return;
  const wait = Math.max(0, lastResync + 3000 - Date.now());
  resyncTimer = setTimeout(() => {
    resyncTimer = 0;
    lastResync = Date.now();
    if (sessionId) subscribe(sessionId);
  }, wait);
}

function submit() {
  const text = $('cmd').value;
  if (!text) return;
  history.push(text);
  historyIndex = -1;
  $('cmd').value = '';
  sendCommand(text);
}

function handle(msg) {
  switch (msg.type) {
    case 'session.list': {
      sessions.clear();
      for (const s of msg.sessions) sessions.set(s.sessionId, s);
      renderSessions();
      if (store.session && msg.sessions.some(s => s.sessionId === store.session)) {
        $('session').value = store.session;
        subscribe(store.session);      // remembered from last time; go straight in
      } else {
        $('setup').classList.remove('hidden');
      }
      break;
    }
    case 'session.snapshot':
      // Adopt the id the snapshot names. Normally subscribe() already set it, but a
      // snapshot can also arrive as the answer to a resume, and a client that had not
      // yet set sessionId would go on sending commands addressed to null.
      if (msg.sessionId) { sessionId = msg.sessionId; store.session = msg.sessionId; }
      out.innerHTML = '';
      lastSeq = -1;
      state = {};
      for (const s of msg.state || []) state[s.path] = { kind:s.kind, text:s.text };
      panels.clear();
      for (const p of msg.panels || []) panels.set(p.panelId, p.spec);
      renderPanels();
      clearPanes();
      for (const p of msg.panes || []) addPaneLines(p.pane, p);
      // History is not "unread" — it is what you already missed being told about.
      for (const [, st] of panes) st.unread = 0;
      renderPaneTabs();
      updateChatBadge();
      applyBatch(msg.output);
      renderVitals();
      if (msg.session && msg.session.sessionId) sessions.set(msg.session.sessionId, msg.session);
      renderSessions();
      setWho(msg.session);
      $('setup').classList.add('hidden');
      break;
    case 'output.batch':
      applyBatch(msg);
      break;
    case 'session.resync':
      if (msg.sessionId === sessionId) requestResync();
      break;
    case 'output.pane':
      addPaneLines(msg.pane, msg);
      break;
    case 'state.update':
      if (msg.removed) delete state[msg.path];
      else state[msg.path] = { kind:msg.kind, text:msg.text };
      renderVitals();
      applyStateToPanels(msg.path);
      break;
    case 'hud.panel':
      panels.set(msg.panelId, msg.spec);
      renderPanels();
      break;
    case 'hud.panel.removed':
      panels.delete(msg.panelId);
      panelTab.delete(msg.panelId);
      renderPanels();
      break;
    case 'session.state':
      // Sent for every world, not just the watched one, so the pickers stay current: a
      // world opened after this device connected shows up here first.
      sessions.set(msg.sessionId, { sessionId: msg.sessionId, connected: msg.connected,
                                    character: msg.character, world: msg.world });
      renderSessions();
      if (msg.sessionId === sessionId) setWho(msg);
      break;
    case 'error':
      note(`${msg.code}: ${msg.detail}`, 'err');
      if (msg.code === 'unknownSession') {
        // The world was closed on the desktop (a close only ever announces "offline").
        if (sessionId) sessions.delete(sessionId);
        renderSessions();
        $('setup').classList.remove('hidden');
      }
      break;
  }
}

// Both pickers — the setup sheet's dropdown and the switcher under the character name —
// are drawn from the one map, so they cannot disagree.
function renderSessions() {
  const sel = $('session');
  const keep = sel.value;
  sel.innerHTML = '';
  const host = $('switch');
  host.innerHTML = '';
  for (const s of sessions.values()) {
    const name = s.character || s.sessionId;

    const o = document.createElement('option');
    o.value = s.sessionId;
    o.textContent = name + (s.connected ? '' : ' (offline)');
    sel.appendChild(o);

    const b = document.createElement('button');
    if (s.sessionId === sessionId) b.className = 'cur';
    const dot = document.createElement('i');
    if (s.connected) dot.className = 'on';
    b.appendChild(dot);
    b.appendChild(document.createTextNode(name));
    if (s.world && s.world !== name) {
      const w = document.createElement('span');
      w.textContent = s.world;
      b.appendChild(w);
    }
    b.addEventListener('click', () => {
      host.classList.add('hidden');
      if (s.sessionId !== sessionId) subscribe(s.sessionId);
    });
    host.appendChild(b);
  }
  if (sessions.has(sessionId)) sel.value = sessionId;
  else if (sessions.has(keep)) sel.value = keep;

  const multi = sessions.size > 1;
  $('who').classList.toggle('multi', multi);
  if (!multi) host.classList.add('hidden');
}

function setWho(s) {
  $('who').textContent = (s.character || s.sessionId) + (s.connected ? '' : ' — offline');
}

function subscribe(id) {
  sessionId = id;
  store.session = id;
  send({ type:'session.subscribe', sessionId: id });
}

function connect() {
  manualClose = false;
  const token = store.token;
  if (tokenRequired && !token) { $('setup').classList.remove('hidden'); return; }

  const scheme = location.protocol === 'https:' ? 'wss' : 'ws';
  // The tailnet identity header rides along with the handshake automatically; the token is
  // only appended when one exists, so a tailnet client sends no credential at all.
  const qs = token ? `?token=${encodeURIComponent(token)}` : '';
  ws = new WebSocket(`${scheme}://${location.host}/companion${qs}`);

  ws.onopen = () => {
    $('dot').className = 'on';
    reconnectDelay = 1000;
    $('err').textContent = '';
  };

  ws.onmessage = e => {
    let msg;
    try { msg = JSON.parse(e.data); } catch { return; }
    handle(msg);
  };

  ws.onclose = () => {
    $('dot').className = '';
    ws = null;
    if (manualClose) return;
    // Reconnect with backoff, then resume from the last sequence seen — the desktop
    // replays the gap, or sends a snapshot when it is too large (design §6).
    setTimeout(reconnect, reconnectDelay);
    reconnectDelay = Math.min(reconnectDelay * 2, 30000);
  };

  ws.onerror = () => { $('err').textContent = 'connection failed — check the token'; };
}

function reconnect() {
  connect();
  const waitThenResume = () => {
    if (!ws) return;
    if (ws.readyState !== 1) { setTimeout(waitThenResume, 100); return; }
    if (sessionId) send({ type:'session.resume', sessionId, lastReceivedSequence: lastSeq });
  };
  setTimeout(waitThenResume, 100);
}

// A phone suspends the socket when backgrounded. Coming back to the foreground is the
// moment to check and resume, rather than waiting for a timer to notice.
document.addEventListener('visibilitychange', () => {
  if (document.visibilityState !== 'visible') return;
  if (!ws || ws.readyState > 1) reconnect();
  else if (sessionId) send({ type:'session.resume', sessionId, lastReceivedSequence: lastSeq });
});

// ---- wiring -----------------------------------------------------------------

buildPad();
$('token').value = store.token;

$('go').addEventListener('click', () => {
  store.token = $('token').value.trim();
  const chosen = $('session').value;
  if (ws && ws.readyState === 1) {
    if (chosen) subscribe(chosen);
  } else {
    connect();
  }
});

$('send').addEventListener('click', submit);
$('up').addEventListener('click', recall);
$('cmd').addEventListener('keydown', e => {
  if (e.key === 'Enter') { e.preventDefault(); submit(); }
  if (e.key === 'ArrowUp') { e.preventDefault(); recall(); }
});
$('menu').addEventListener('click', () => $('setup').classList.toggle('hidden'));
// Tap the character name to switch world; a tap anywhere else puts the list away.
$('who').addEventListener('click', e => {
  if (sessions.size < 2) return;
  e.stopPropagation();
  renderSessions();
  $('switch').classList.toggle('hidden');
});
document.addEventListener('click', e => {
  if (!$('switch').contains(e.target)) $('switch').classList.add('hidden');
});
$('notify').addEventListener('click', toggleNotifications);
pushState().catch(() => {});   // never let a capability probe break startup

$('tab-out').addEventListener('click', () => showTab('out'));
$('tab-chat').addEventListener('click', () => showTab('chat'));
$('tab-panels').addEventListener('click', () => showTab('panels'));
renderPanels();
renderPaneTabs();
renderPaneLines();

if ('serviceWorker' in navigator)
  navigator.serviceWorker.register('/sw.js').catch(() => {});

// Ask whether a token is needed before deciding what to show. Reaching the server over
// the tailnet means the proxy already identified us, so there is nothing to type.
fetch('/whoami', { cache: 'no-store' })
  .then(r => r.json())
  .then(w => {
    tokenRequired = w.needsToken;
    if (w.authorized) {
      $('err').textContent = '';
      if (w.login) note(`authenticated as ${w.login} via tailnet`);
      connect();
    } else if (store.token) {
      connect();
    } else {
      $('setup').classList.remove('hidden');
    }
  })
  .catch(() => { if (store.token) connect(); else $('setup').classList.remove('hidden'); });
})();
""";
}
