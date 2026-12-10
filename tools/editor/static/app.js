// The atlas page (content editor phase 3). Plain JS, no build step: the
// server does the thinking (tools/editor/atlas.py), this draws what it says.
//
// Routes live in the address bar's #, so the back button and bookmarks work:
//   #perk            a tab          #perk/parry     an entry
//   #search/<query>  a search       #gaps #coverage #changed #help

const $ = (sel) => document.querySelector(sel);
const esc = (s) => String(s ?? "").replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]));

async function api(name, params = {}) {
  const qs = new URLSearchParams(params).toString();
  const r = await fetch(`/api/${name}${qs ? "?" + qs : ""}`);
  const body = await r.json();
  if (!r.ok) throw new Error(body.error || r.statusText);
  return body;
}

let KINDS = [];
let GLOSSARY = {};
let currentKind = null;
let currentList = [];

// ── tokens: {words|ref} → colored, with a hover (spec 5.4) ──────────────────
const TOKEN = /\{([^{}|]+)\|([^{}|]+)\}/g;

function renderTokens(text) {
  let out = "", last = 0;
  for (const m of String(text ?? "").matchAll(TOKEN)) {
    out += esc(text.slice(last, m.index));
    const [, words, ref] = m;
    const [head, rest] = ref.includes(":") ? [ref.slice(0, ref.indexOf(":")), ref.slice(ref.indexOf(":") + 1)] : ["", ref];
    if (head === "status") {
      const own = rest.startsWith("technique:") || rest.startsWith("item:");
      out += own ? `<span class="tok keyword" title="${esc(rest)}">${esc(words)}</span>`
                 : `<a class="tok keyword" href="#status/${encodeURIComponent(rest)}" title="status ${esc(rest)}">${esc(words)}</a>`;
    } else if (head === "term") {
      out += `<span class="tok keyword" title="${esc(GLOSSARY[rest] || rest)}">${esc(words)}</span>`;
    } else {
      out += `<span class="tok value" title="${esc(ref)}">${esc(words)}</span>`;
    }
    last = m.index + m[0].length;
  }
  return out + esc(String(text ?? "").slice(last));
}

// ── the data as an indented tree ───────────────────────────────────────────
function tree(v, top = true) {
  if (Array.isArray(v)) {
    if (!v.length) return `<span class="b">[]</span>`;
    if (v.every((x) => typeof x !== "object" || x === null)) return v.map(leaf).join(", ");
    return `<ul class="tree${top ? " top" : ""}">${v.map((x, i) => `<li><span class="k">${i}</span> ${tree(x, false)}</li>`).join("")}</ul>`;
  }
  if (v && typeof v === "object") {
    const keys = Object.keys(v).filter((k) => !k.startsWith("_"));
    if (!keys.length) return `<span class="b">{}</span>`;
    return `<ul class="tree${top ? " top" : ""}">${keys.map((k) => `<li><span class="k">${esc(k)}</span>: ${tree(v[k], false)}</li>`).join("")}</ul>`;
  }
  return leaf(v);
}
function leaf(x) {
  if (typeof x === "number") return `<span class="n">${x}</span>`;
  if (typeof x === "string") return `<span class="s">${esc(x)}</span>`;
  return `<span class="b">${esc(JSON.stringify(x))}</span>`;
}

const link = (e) => `<a href="#${e.kind}/${encodeURIComponent(e.id)}">${esc(e.name)}</a> <small>${esc(e.kind)}</small>`;
const links = (arr) => arr.length ? `<ul class="links">${arr.map((e) => `<li>${link(e)}</li>`).join("")}</ul>` : `<p class="hint">nothing</p>`;
const stateBadge = (s) => s ? `<span class="state ${esc(s)}">${esc(s)}</span>` : "";

// ── tabs and the side list ─────────────────────────────────────────────────
function drawTabs() {
  $("#tabs").innerHTML = KINDS.map((k) =>
    `<a href="#${k.kind}" data-kind="${k.kind}" class="${k.kind === currentKind ? "on" : ""}">${esc(k.label)}<small>${k.count}</small></a>`).join("");
}

async function openKind(kind) {
  if (kind !== currentKind) {
    currentKind = kind;
    currentList = await api("list", { kind });
    $("#filter").value = "";
  }
  drawTabs();
  drawList();
}

function drawList(selected) {
  const f = $("#filter").value.toLowerCase();
  const groups = new Map();
  for (const e of currentList) {
    if (f && !e.id.toLowerCase().includes(f) && !e.name.toLowerCase().includes(f)) continue;
    if (!groups.has(e.group)) groups.set(e.group, []);
    groups.get(e.group).push(e);
  }
  const sel = selected ?? decodeURIComponent(location.hash.split("/")[1] || "");
  let html = "";
  for (const [g, arr] of [...groups].sort((a, b) => a[0].localeCompare(b[0]))) {
    if (g) html += `<h4>${esc(g)}</h4>`;
    arr.sort((a, b) => a.name.localeCompare(b.name));
    html += arr.map((e) => `<a href="#${currentKind}/${encodeURIComponent(e.id)}" class="${e.id === sel ? "on" : ""}"><span>${esc(e.name)}</span>${stateBadge(e.state)}</a>`).join("");
  }
  $("#list").innerHTML = html || `<p class="hint" style="padding:0 .8em">nothing</p>`;
}

// ── one entry ──────────────────────────────────────────────────────────────
async function showEntry(kind, id) {
  await openKind(kind);
  drawList(id);
  const e = await api("entry", { kind, id });
  const kindInfo = KINDS.find((k) => k.kind === kind);
  let html = `<h2>${esc(e.name)}</h2>
    <div class="meta">${esc(kindInfo.label)} · <code>${esc(e.id)}</code> · ${esc(e.file)} ${stateBadge(e.state)}${e.read_only ? " · read-only" : ""}</div>`;
  if (kindInfo.rules) {
    html += `<h3>Description</h3><div class="text">${renderTokens(e.description)}</div>`;
    if (e.draft !== undefined && e.draft !== e.description)
      html += `<h3>Generated draft</h3><div class="text draft">${renderTokens(e.draft)}</div>`;
  } else if (e.description) {
    html += `<h3>Description</h3><div class="text">${renderTokens(e.description)}</div>`;
  }
  if (e.flavor || kindInfo.rules) html += `<h3>Flavor</h3><div class="text flavor">${esc(e.flavor)}</div>`;
  if (e.problems && e.problems.length)
    html += `<h3>Problems</h3><ul class="problems">${e.problems.map((p) => `<li>${esc(p)}</li>`).join("")}</ul>`;
  html += `<h3>Uses</h3>${links(e.uses)}<h3>Used by</h3>${links(e.used_by)}`;
  html += `<h3>Data</h3>${tree(e.data)}`;
  html += `<details><summary>raw JSON</summary><pre>${esc(JSON.stringify(e.data, null, 2))}</pre></details>`;
  html += `<details id="diffbox"><summary>what changed since HEAD</summary><div></div></details>`;
  $("#pane").innerHTML = html;
  $("#diffbox").addEventListener("toggle", async (ev) => {
    if (!ev.target.open) return;
    const d = await api("diff", { kind, id });
    const same = JSON.stringify(d.head) === JSON.stringify(d.now);
    ev.target.querySelector("div").innerHTML = same ? `<p class="hint">unchanged</p>` :
      `<div class="diff"><div><h3>HEAD</h3><pre>${esc(JSON.stringify(d.head, null, 2))}</pre></div><div><h3>now</h3><pre>${esc(JSON.stringify(d.now, null, 2))}</pre></div></div>`;
  });
}

async function showKind(kind) {
  await openKind(kind);
  const k = KINDS.find((x) => x.kind === kind);
  $("#pane").innerHTML = `<h2>${esc(k.label)}</h2><p class="meta">${k.count} entries · ${esc(k.files.join(", "))}${k.read_only ? " · read-only" : ""}</p>
    <p class="hint">Pick an entry on the left.${k.rules ? " The badge is the description's state: none, untriaged, generated, hand-written, stale." : ""}</p>`;
}

// ── search, gaps, coverage, changed ────────────────────────────────────────
function hitList(hits) {
  const by = new Map();
  for (const h of hits) { if (!by.has(h.kind)) by.set(h.kind, []); by.get(h.kind).push(h); }
  return [...by].map(([k, arr]) => `<h3>${esc(KINDS.find((x) => x.kind === k)?.label || k)} (${arr.length})</h3>${links(arr)}`).join("");
}

async function showSearch(q) {
  $("#q").value = q;
  const r = await api("search", { q });
  $("#pane").innerHTML = `<h2>Search</h2><p class="meta"><code>${esc(q)}</code> · ${r.hits.length}${r.truncated ? "+" : ""} entries</p>${hitList(r.hits)}`;
}

async function showGaps() {
  const g = await api("gaps");
  let html = `<h2>Gaps</h2>`;
  html += `<h3>Realms</h3><table><tr><th>realm</th><th>events</th><th>enemies</th><th>encounters</th><th>quests</th><th>map</th></tr>${
    g.realms.map((r) => `<tr><td><a href="#world/${r.id}">${esc(r.name)}</a></td>${["events", "enemies", "encounters", "quests"].map((c) => `<td class="${r[c] ? "" : "zero"}">${r[c]}</td>`).join("")}<td class="${r.map ? "" : "zero"}">${r.map ? "yes" : "no"}</td></tr>`).join("")}</table>`;
  html += `<h3>Problems the checks report (${g.problems.length})</h3>${g.problems.length ? `<ul class="problems">${g.problems.map((p) => `<li>${esc(p)}</li>`).join("")}</ul>` : `<p class="hint">none</p>`}`;
  html += `<h3>Descriptions, by state</h3><table><tr><th>kind</th>${["none", "untriaged", "generated", "hand-written", "stale"].map((s) => `<th>${s}</th>`).join("")}</tr>${
    Object.entries(g.descriptions).map(([k, st]) => `<tr><td><a href="#${k}">${esc(k)}</a></td>${["none", "untriaged", "generated", "hand-written", "stale"].map((s) =>
      `<td>${st[s] ? `<a href="#search/${encodeURIComponent(`kind:${k} state:${s}`)}">${st[s].length}</a>` : 0}</td>`).join("")}</tr>`).join("")}</table>`;
  html += `<h3>Perks that are only a description, by the system they wait on (${g.perks_waiting.reduce((n, x) => n + x.entries.length, 0)})</h3>`;
  html += g.perks_waiting.map((w) => `<details><summary>${esc(w.system)} (${w.entries.length})</summary>${links(w.entries)}</details>`).join("");
  html += `<h3>Statuses nothing names (${g.statuses_unused.length})</h3>${links(g.statuses_unused)}`;
  html += `<h3>Statuses that do the same thing (${g.duplicate_statuses.length})</h3>${g.duplicate_statuses.length ?
    `<ul>${g.duplicate_statuses.map((grp) => `<li>${grp.map((n) => `<a href="#status/${encodeURIComponent(n)}">${esc(n)}</a>`).join(" = ")}</li>`).join("")}</ul>` : `<p class="hint">none</p>`}`;
  $("#pane").innerHTML = html;
}

function grid(gr, kindForRow) {
  return `<table><tr><th>${esc(gr.row)} \\ ${esc(gr.col)}</th>${gr.cols.map((c) => `<th>${esc(c)}</th>`).join("")}<th>all</th></tr>${
    gr.rows.map((r) => `<tr><td>${esc(r.name)}</td>${r.cells.map((n, i) => `<td class="${n ? "" : "zero"}">${n ?
      `<a href="#search/${encodeURIComponent(kindForRow(r.name, gr.cols[i]))}">${n}</a>` : ""}</td>`).join("")}<td>${r.cells.reduce((a, b) => a + b, 0)}</td></tr>`).join("")}</table>`;
}

async function showCoverage() {
  const c = await api("coverage");
  $("#pane").innerHTML = `<h2>Coverage</h2><p class="hint">Empty cells are holes. A number searches for what is in the cell.</p>
    <h3>Spells per school per level</h3>${grid(c.spells, (s, l) => `kind:spell schools=${s.toLowerCase()} level=${l}`)}
    <h3>Perks per skill per required level</h3>${grid(c.perks, (s, l) => `kind:perk skill=${s} required_level=${l}`)}
    <h3>Statuses per category</h3><table>${c.statuses.map((r) => `<tr><td><a href="#search/${encodeURIComponent(`kind:status categories=${r.category}`)}">${esc(r.category)}</a></td><td>${r.count}</td></tr>`).join("")}</table>`;
}

async function showChanged() {
  const c = await api("changed");
  $("#pane").innerHTML = `<h2>What changed</h2><p class="meta">since the last commit (HEAD)</p>
    ${c.files.length ? `<h3>Files</h3><ul>${c.files.map((f) => `<li><code>${esc(f)}</code></li>`).join("")}</ul>` : `<p class="hint">Nothing in resources/data has changed.</p>`}
    ${c.entries.length ? `<h3>Entries (${c.entries.length})</h3><table><tr><th>entry</th><th>kind</th><th>change</th><th>fields</th></tr>${
      c.entries.map((e) => `<tr><td>${e.change === "removed" ? esc(e.id) : `<a href="#${e.kind}/${encodeURIComponent(e.id)}">${esc(e.name)}</a>`}</td><td>${esc(e.kind)}</td><td>${e.change}</td><td>${esc(e.fields.join(", "))}</td></tr>`).join("")}</table>` : ""}`;
}

function showHelp() {
  $("#pane").innerHTML = `<h2>Help</h2>
  <p>The atlas reads <code>resources/data</code> and writes nothing (editing is phase 4). It reads the files again whenever they change, so an edit made in <code>CONTENT.md</code> and synced, or in the JSON, shows on the next click.</p>
  <h3>Search</h3><p>Every term must match. It searches the data, not the wording.</p>
  <ul><li><code>fire</code> an id, name, field or value containing "fire"</li>
  <li><code>op:damage</code> a field <code>op</code> anywhere whose value contains "damage"; <code>op=damage</code> exactly</li>
  <li><code>trigger:</code> anything with a field <code>trigger</code></li>
  <li><code>kind:perk</code> one tab only</li>
  <li><code>ref:Burning</code> anything that names Burning</li>
  <li><code>state:stale</code> by description state</li></ul>
  <p>Examples: <a href="#search/op%3Adamage%20type%3Dfire">op:damage type=fire</a> ·
  <a href="#search/stat%3Dstamina%20op%3Dmodify">stat=stamina op=modify</a> ·
  <a href="#search/kind%3Aperk%20flanked">kind:perk flanked</a></p>
  <h3>Tokens</h3><p><span class="tok value">yellow</span> is a number the game will show live; <span class="tok keyword">blue</span> a status or a glossary term. Hover for what it points at.</p>`;
}

// ── routing ────────────────────────────────────────────────────────────────
async function route() {
  const h = location.hash.slice(1);
  const [head, ...rest] = h.split("/");
  const arg = decodeURIComponent(rest.join("/"));
  try {
    if (head === "search") return await showSearch(arg);
    if (head === "gaps") return await showGaps();
    if (head === "coverage") return await showCoverage();
    if (head === "changed") return await showChanged();
    if (head === "help") return showHelp();
    if (KINDS.some((k) => k.kind === head)) return arg ? await showEntry(head, arg) : await showKind(head);
    location.hash = "#perk";
  } catch (err) {
    $("#pane").innerHTML = `<h2>Error</h2><pre>${esc(err.message)}</pre>`;
  }
}

async function start() {
  [KINDS, GLOSSARY] = await Promise.all([api("kinds"), api("glossary")]);
  drawTabs();
  $("#filter").addEventListener("input", () => drawList());
  $("#searchform").addEventListener("submit", (ev) => {
    ev.preventDefault();
    location.hash = "#search/" + encodeURIComponent($("#q").value.trim());
  });
  window.addEventListener("hashchange", route);
  route();
}

start();
