// The atlas page (content editor phase 3). Plain JS, no build step: the
// server does the thinking (tools/editor/atlas.py), this draws what it says.
//
// Routes live in the address bar's #, so the back button and bookmarks work:
//   #perk            a tab          #perk/parry     an entry
//   #search/<query>  a search       #gaps #coverage #changed #help
//   #review/<kind>   the review queue for one kind
//
// Saving (phase 4) posts to the server, which checks every save with
// validate_data.py and puts the files back if it fails.

const $ = (sel) => document.querySelector(sel);
const esc = (s) => String(s ?? "").replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]));

async function api(name, params = {}) {
  const qs = new URLSearchParams(params).toString();
  const r = await fetch(`/api/${name}${qs ? "?" + qs : ""}`);
  const body = await r.json();
  if (!r.ok) throw new Error(body.error || r.statusText);
  return body;
}

async function post(name, body) {
  const r = await fetch(`/api/${name}`, {
    method: "POST", body: JSON.stringify(body),
    headers: { "Content-Type": "application/json", "X-Six-Worlds": "1" },
  });
  const out = await r.json();
  if (!r.ok) { const e = new Error(out.error || r.statusText); e.details = out.details || []; throw e; }
  return out;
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
// With `editable`, every number is an input that remembers its path; the
// rest of the structure is the effect builder's (phase 5).
function tree(v, top = true, path = [], editable = false) {
  if (Array.isArray(v)) {
    if (!v.length) return `<span class="b">[]</span>`;
    if (v.every((x) => typeof x !== "object" || x === null))
      return v.map((x, i) => leaf(x, [...path, i], editable)).join(", ");
    return `<ul class="tree${top ? " top" : ""}">${v.map((x, i) => `<li><span class="k">${i}</span> ${tree(x, false, [...path, i], editable)}</li>`).join("")}</ul>`;
  }
  if (v && typeof v === "object") {
    const keys = Object.keys(v).filter((k) => !k.startsWith("_"));
    if (!keys.length) return `<span class="b">{}</span>`;
    return `<ul class="tree${top ? " top" : ""}">${keys.map((k) => `<li><span class="k">${esc(k)}</span>: ${tree(v[k], false, [...path, k], editable)}</li>`).join("")}</ul>`;
  }
  return leaf(v, path, editable);
}
function leaf(x, path = [], editable = false) {
  if (typeof x === "number" && editable)
    return `<input class="num" type="number" step="any" value="${x}" data-old="${x}" data-path="${esc(JSON.stringify(path))}">`;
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
  const ed = e.editable;
  const data = kind === "item_table" ? { table: e.data.table } : e.data;
  const hasDesc = kindInfo.rules || "description" in (e.data || {}) || kind === "glossary";
  const hasFlavor = kindInfo.rules || "flavor" in (e.data || {});
  let html = `<h2>${esc(e.name)}</h2>
    <div class="meta">${esc(kindInfo.label)} · <code>${esc(e.id)}</code> · ${esc(e.file)} ${stateBadge(e.state)}${e.read_only ? " · read-only (edit its writing in CONTENT.md)" : ""}</div>
    <div id="msg"></div>`;
  if (e.state === "stale")
    html += `<div class="banner">The description was written for the data as it was. Is it still true?
      <button data-review="still_true">Still true</button> <button data-review="take">Take the draft</button> or rewrite it below.</div>`;
  if (e.state === "untriaged")
    html += `<div class="banner">Untriaged: written before the generator.
      <button data-review="keep">Keep it</button> <button data-review="take">Take the draft</button>
      <button data-review="to_flavor">Move it to flavor, take the draft</button></div>`;
  if (hasDesc) {
    html += `<h3>Description</h3>`;
    if (ed) html += `<textarea id="desc" rows="4">${esc(e.description)}</textarea><div class="text preview" id="descprev">${renderTokens(e.description)}</div>`;
    else html += `<div class="text">${renderTokens(e.description)}</div>`;
  }
  if (e.draft !== undefined && e.draft !== e.description)
    html += `<h3>Generated draft ${ed ? `<button id="usedraft">use it</button>` : ""}</h3><div class="text draft">${renderTokens(e.draft)}</div>`;
  if (hasFlavor) {
    html += `<h3>Flavor</h3>`;
    html += ed ? `<textarea id="flavor" rows="3">${esc(e.flavor)}</textarea>` : `<div class="text flavor">${esc(e.flavor)}</div>`;
  }
  if (e.problems && e.problems.length)
    html += `<h3>Problems</h3><ul class="problems">${e.problems.map((p) => `<li>${esc(p)}</li>`).join("")}</ul>`;
  html += `<h3>Data</h3>${kind === "glossary" ? `<p class="hint">A glossary term is its explanation.</p>` : tree(data, true, [], ed)}`;
  if (ed) html += `<p class="savebar"><button id="save" class="primary">Save</button> <span class="hint">numbers, description and flavor; the checks run before anything is kept</span></p>`;
  html += `<h3>Uses</h3>${links(e.uses)}<h3>Used by</h3>${links(e.used_by)}`;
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
  if (!ed) return;
  const desc = $("#desc");
  if (desc) desc.addEventListener("input", () => { $("#descprev").innerHTML = renderTokens(desc.value); });
  if ($("#usedraft")) $("#usedraft").addEventListener("click", () => { desc.value = e.draft; desc.dispatchEvent(new Event("input")); });
  for (const b of document.querySelectorAll("[data-review]"))
    b.addEventListener("click", () => act(() => post("review", { kind, id, version: e.version, action: b.dataset.review })));
  $("#save").addEventListener("click", () => {
    const changes = {};
    if (desc && desc.value !== e.description) changes.description = desc.value;
    const fl = $("#flavor");
    if (fl && fl.value !== e.flavor) changes.flavor = fl.value;
    const numbers = [];
    for (const inp of document.querySelectorAll("input.num")) {
      if (inp.value === inp.dataset.old) continue;
      if (inp.value.trim() === "" || isNaN(Number(inp.value))) { message(`"${inp.value}" is not a number`, true); return; }
      numbers.push({ path: JSON.parse(inp.dataset.path), value: Number(inp.value) });
    }
    if (numbers.length) changes.numbers = numbers;
    if (!Object.keys(changes).length) { message("nothing changed"); return; }
    act(() => post("save", { kind, id, version: e.version, changes }));
  });
}

function message(text, bad = false, details = []) {
  const m = $("#msg");
  if (!m) return;
  m.className = bad ? "banner bad" : "banner";
  m.innerHTML = esc(text) + (details.length ? `<ul>${details.map((d) => `<li>${esc(d)}</li>`).join("")}</ul>` : "");
}

// Run a save, then redraw the entry (and the list's badges) from the server.
async function act(fn) {
  try {
    const r = await fn();
    currentKind = null;           // reload the side list
    await route();
    const said = [`Saved${r.written.length ? ": " + r.written.join(", ") : ""}.`, r.state ? `The description is ${r.state}.` : ""];
    message(said.join(" "), false, r.warnings || []);
  } catch (err) {
    message(err.message, true, err.details || []);
  }
}

async function showKind(kind) {
  await openKind(kind);
  const k = KINDS.find((x) => x.kind === kind);
  $("#pane").innerHTML = `<h2>${esc(k.label)}</h2><p class="meta">${k.count} entries · ${esc(k.files.join(", "))}${k.read_only ? " · read-only" : ""}</p>
    <p class="hint">Pick an entry on the left.${k.rules ? " The badge is the description's state: none, untriaged, generated, hand-written, stale." : ""}</p>`;
}

// ── the review queue (spec 5.8) ────────────────────────────────────────────
// One untriaged description at a time, beside its draft. Nothing in bulk.
async function showReview(kind, skip = 0) {
  const r = await api("review", { kind });
  const tabs = Object.entries(r.counts).map(([k, n]) =>
    `<a href="#review/${k}" class="${k === kind ? "on" : ""}">${esc(k)} <small>${n}</small></a>`).join(" ");
  let html = `<h2>Review queue</h2><p class="meta">Each description written before the generator, beside the draft.
    Keep it (it becomes hand-written), take the draft, or move it to flavor and take the draft.</p>
    <p class="reviewtabs">${tabs}</p><div id="msg"></div>`;
  const e = r.entries[skip % Math.max(1, r.entries.length)];
  if (!e) { $("#pane").innerHTML = html + `<p class="hint">Nothing left to review here.</p>`; return; }
  html += `<h3><a href="#${kind}/${encodeURIComponent(e.id)}">${esc(e.name)}</a> <small class="hint">${skip + 1} of ${r.entries.length}</small></h3>`;
  if (e.waits_on) html += `<p class="banner">Description-only: it waits on <b>${esc(e.waits_on)}</b> (TODO §14). The text is the design; keep it.</p>`;
  html += `<div class="diff"><div><h3>Now</h3><div class="text">${renderTokens(e.description)}</div></div>
    <div><h3>Draft</h3><div class="text draft">${renderTokens(e.draft)}</div></div></div>
    <h3>Flavor</h3><div class="text flavor">${esc(e.flavor)}</div>
    <p class="savebar"><button data-a="keep">Keep</button> <button data-a="take">Take the draft</button>
    <button data-a="to_flavor">Move to flavor, take the draft</button>
    <a href="#${kind}/${encodeURIComponent(e.id)}">edit by hand</a> · <a href="#review/${kind}/${skip + 1}">skip</a></p>`;
  $("#pane").innerHTML = html;
  for (const b of document.querySelectorAll("[data-a]"))
    b.addEventListener("click", async () => {
      try {
        const out = await post("review", { kind, id: e.id, version: e.version, action: b.dataset.a });
        await showReview(kind, skip);
        message(`${e.name}: saved, ${out.state}.`, false, out.warnings || []);
      } catch (err) { message(err.message, true, err.details || []); }
    });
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
  <p>The editor reads <code>resources/data</code> and reads it again whenever a file changes. It edits numbers, descriptions and flavor; the rest of an entry's structure waits for the effect builder.</p>
  <h3>Saving</h3><p>A save first brings in edits made in <code>CONTENT.md</code>, then writes the entry, runs <code>validate_data.py</code>, and puts everything back if that finds a problem. Then <code>CONTENT.md</code> is updated to match. Git is the undo: <b>Changed</b> lists what a commit would hold.</p>
  <p>A description that is its generated draft stays generated: change a number and the text follows. Anything else you write is hand-written, recorded against the data it describes; change that data and it goes stale until you say it is still true or rewrite it. A stale description fails <code>verify_all.sh</code>.</p>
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
    if (head === "review") return await showReview(rest[0] || "perk", Number(rest[1] || 0));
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
  $("#importmd").addEventListener("click", importContentMd);
  $("#searchform").addEventListener("submit", (ev) => {
    ev.preventDefault();
    location.hash = "#search/" + encodeURIComponent($("#q").value.trim());
  });
  window.addEventListener("hashchange", route);
  route();
  setInterval(checkContentMd, 5000);
}

// CONTENT.md edited in Obsidian while the editor is open: say so. Its edits
// come in on the next save anyway (the server syncs first).
async function checkContentMd() {
  try {
    const s = await api("status");
    $("#contentmd").hidden = !s.content_md_changed;
  } catch (_) { /* the server stopped: nothing to say */ }
}

async function importContentMd() {
  try {
    const r = await post("sync", {});
    $("#contentmd").hidden = true;
    if (r.conflicts.length || r.message) alert("CONTENT.md and the data disagree; run tools/content_sync.py.\n" + (r.message || r.conflicts.join("\n")));
    currentKind = null;
    route();
  } catch (err) { alert(err.message); }
}

start();
