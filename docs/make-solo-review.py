#!/usr/bin/env python3
"""Generate docs/solo-review.html — one-by-one Solo-vs-source match review.

Every icon name in Material-Solo/apps/scalable/ gets a card showing the
vendored source artwork its Grad canonical was built from (left) next to
the Solo silhouette (right). Automated alpha-mask metrics are embedded:

- raw precision/recall/IoU at face value (framing included)
- bbox-aligned precision/recall/IoU (shape only, framing normalized)

Severe audit signals are pre-ticked (Solo drawing well outside the source
shape, blank renders, gross aspect mismatch). Judging glyph-only
silhouettes (high precision, low recall), framing, and subject match is
left to the reviewer. Selections persist in localStorage
(solo-review-v1) and export as solo-feedback.json / a copyable summary.

Run from the repository root:

    python3 docs/make-solo-review.py
"""
import json
import pathlib
import re
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "docs" / "solo-review.html"
SOLO_DIR = ROOT / "Material-Solo" / "apps" / "scalable"
GRAD_DIR = ROOT / "Material-Grad" / "apps" / "scalable"
SRC_DIR = ROOT / "sources"
SIZE = 48


def load_palette():
    """Current Matugen palette (for GUI colors), with sane fallbacks."""
    css_path = pathlib.Path.home() / ".config/matugen/matugen-colors.css"
    vars_ = {}
    if css_path.exists():
        vars_ = dict(re.findall(r"--([\w-]+):\s*(#[0-9a-fA-F]{6})",
                                css_path.read_text(errors="ignore")))
    primary = vars_.get("primary", "#ffb5a0")
    on_primary = vars_.get("on_primary", "#5f1500")

    def mix(a, b, t):
        ca = tuple(int(a[i:i + 2], 16) for i in (1, 3, 5))
        cb = tuple(int(b[i:i + 2], 16) for i in (1, 3, 5))
        return "#" + "".join(
            f"{round(x + (y - x) * t):02x}" for x, y in zip(ca, cb))

    background = vars_.get("background", mix(on_primary, "#000000", 0.55))
    text = vars_.get("on_surface", mix(primary, "#ffffff", 0.55))
    return {
        "BG": background,
        "PANEL": vars_.get("surface_container", mix(on_primary, primary, 0.16)),
        "PANEL2": vars_.get("surface_container_low",
                            mix(background, on_primary, 0.35)),
        "LINE": vars_.get("surface_variant", mix(primary, on_primary, 0.4)),
        "ACCENT": primary,
        "TEXT": text,
        "DIM": vars_.get("on_surface_variant", mix(text, background, 0.45)),
        "ONACCENT": on_primary,
        "HEADERBG": background + "ee",
        "PALETTE": f"primary {primary} / on_primary {on_primary}",
    }


def canon_of(name):
    gp = GRAD_DIR / f"{name}.svg"
    if gp.exists():
        return gp.resolve().stem
    if (SRC_DIR / f"{name}.svg").exists():
        return name
    return None


def render(path, out):
    subprocess.run(["rsvg-convert", "-w", str(SIZE), "-h", str(SIZE),
                    str(path), "-o", str(out)], capture_output=True)


def mask_of(png):
    import numpy as np
    from PIL import Image
    if not png.exists():
        return None
    a = np.array(Image.open(png).convert("RGBA"))
    return a[:, :, 3] > 64


def bbox(m):
    import numpy as np
    ys, xs = np.where(m)
    if len(xs) == 0:
        return None
    return int(xs.min()), int(ys.min()), int(xs.max()) + 1, int(ys.max()) + 1


def resize_mask(m, size=SIZE):
    import numpy as np
    from PIL import Image
    im = Image.fromarray((m.astype("uint8") * 255))
    im = im.resize((size, size), Image.NEAREST)
    return np.array(im) > 127


def pr_iou(sm, cm):
    inter = int((sm & cm).sum())
    ss, cs = int(sm.sum()), int(cm.sum())
    prec = round(inter / ss, 3) if ss else 0.0
    rec = round(inter / cs, 3) if cs else 0.0
    union = ss + cs - inter
    iou = round(inter / union, 3) if union else 1.0
    return prec, rec, iou


def audit_card(name, canon, solo_png, src_png):
    card = {"name": name, "canon": canon, "prefill": []}
    sm = mask_of(solo_png)
    cm = mask_of(src_png) if canon else None
    if sm is None or cm is None or bbox(sm) is None or bbox(cm) is None:
        card.update({"prec": None, "rec": None, "iou": None,
                     "aprec": None, "arec": None, "aiou": None,
                     "prefill": ["blank"]})
        return card
    prec, rec, iou = pr_iou(sm, cm)
    sb, cb = bbox(sm), bbox(cm)
    sc = sm[sb[1]:sb[3], sb[0]:sb[2]]
    cc = cm[cb[1]:cb[3], cb[0]:cb[2]]
    aprec, arec, aiou = pr_iou(resize_mask(sc), resize_mask(cc))
    card.update({"prec": prec, "rec": rec, "iou": iou,
                 "aprec": aprec, "arec": arec, "aiou": aiou})
    sw, sh = sb[2] - sb[0], sb[3] - sb[1]
    cw, ch = cb[2] - cb[0], cb[3] - cb[1]
    a_solo = sw / max(1, sh)
    a_src = cw / max(1, ch)
    aspect_ratio = max(a_solo, a_src) / max(0.01, min(a_solo, a_src))
    prefill = []
    if aprec < 0.60:
        prefill.append("shape")
    if aspect_ratio > 2.2 or (iou < 0.35 and aiou >= 0.70):
        prefill.append("framing")
    card["prefill"] = prefill
    return card


def solo_resolved_stem(name):
    p = SOLO_DIR / f"{name}.svg"
    return p.resolve().stem if p.exists() else name


def group_names(names):
    """Group alias names sharing (Grad canonical, resolved Solo file).

    One card per group: every name in a group has byte-identical Solo
    artwork (usually a symlink) built from the same source, so checking
    the representative once covers the whole group. The representative
    prefers the canonical name itself, then the Solo file's own stem.
    """
    groups = {}
    for n in names:
        key = (canon_of(n), solo_resolved_stem(n))
        groups.setdefault(key, []).append(n)
    reps = []
    for (canon, solo_stem), members in sorted(groups.items()):
        members = sorted(members)
        rep = canon if canon in members else (
            solo_stem if solo_stem in members else members[0])
        reps.append((rep, canon, solo_stem, members))
    return reps


def main():
    names = sorted(p.stem for p in SOLO_DIR.glob("*.svg"))
    reps = group_names(names)
    canons = sorted({c for _, c, _, _ in reps if c})
    print(f"solo names: {len(names)}, unique checks: {len(reps)}, "
          f"distinct sources: {len(canons)}", file=sys.stderr)
    with tempfile.TemporaryDirectory(prefix="solo-review-") as td:
        td = pathlib.Path(td)
        jobs = [(SOLO_DIR / f"{rep}.svg", td / "solo" / f"{rep}.png")
                for rep, _, _, _ in reps]
        jobs += [(SRC_DIR / f"{c}.svg", td / "src" / f"{c}.png")
                 for c in canons if (SRC_DIR / f"{c}.svg").exists()]
        for _, out in jobs:
            out.parent.mkdir(parents=True, exist_ok=True)
        with ThreadPoolExecutor(max_workers=8) as ex:
            list(ex.map(lambda j: render(j[0], j[1]), jobs))
        cards = []
        for rep, canon, solo_stem, members in reps:
            card = audit_card(rep, canon,
                              td / "solo" / f"{rep}.png",
                              td / "src" / f"{canon}.png"
                              if canon else td / "src" / "-.png")
            card["aliases"] = members
            card["solo_stem"] = solo_stem
            cards.append(card)
    html = TEMPLATE.replace("/*__DATA__*/", json.dumps(cards)).replace(
        "__COUNT__", str(len(cards)))
    for key, value in load_palette().items():
        html = html.replace(f"__{key}__", value)
    OUT.write_text(html)
    prefilled = sum(1 for c in cards if c["prefill"])
    print(f"wrote {OUT} ({len(cards)} icons, {OUT.stat().st_size} bytes, "
          f"{prefilled} pre-flagged)")


TEMPLATE = r"""<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<title>Materialicious Solo-vs-source review</title>
<style>
  :root { --bg:__BG__; --panel:__PANEL__; --panel2:__PANEL2__; --line:__LINE__; --accent:__ACCENT__; --text:__TEXT__; --dim:__DIM__; --onaccent:__ONACCENT__; }
  * { box-sizing:border-box; }
  body { margin:0; background:var(--bg); color:var(--text); font:15px system-ui, sans-serif; }
  header { position:sticky; top:0; z-index:5; background:__HEADERBG__; border-bottom:1px solid var(--line); padding:12px 18px; }
  h1 { font-size:17px; margin:0 0 4px; color:var(--accent); }
  .sub { color:var(--dim); font-size:13px; margin-bottom:10px; }
  .bar { display:flex; flex-wrap:wrap; gap:8px; align-items:center; }
  input[type=search] { background:var(--panel); color:var(--text); border:1px solid var(--line); border-radius:8px; padding:7px 10px; min-width:220px; }
  button { background:var(--panel); color:var(--text); border:1px solid var(--line); border-radius:8px; padding:7px 12px; cursor:pointer; }
  button:hover { border-color:var(--accent); }
  button.primary { background:var(--accent); color:var(--onaccent); font-weight:700; border-color:var(--accent); }
  .chip { border-radius:999px; padding:5px 11px; font-size:13px; }
  .chip.on { background:var(--accent); color:var(--onaccent); border-color:var(--accent); font-weight:700; }
  #stats { color:var(--dim); font-size:13px; margin-left:auto; }
  #stats b { color:var(--accent); }
  main { padding:16px; }
  .grid { display:grid; grid-template-columns:repeat(auto-fill,minmax(270px,1fr)); gap:12px; }
  .card { background:var(--panel); border:1px solid var(--line); border-radius:12px; padding:10px; }
  .card.flagged { border-color:var(--accent); box-shadow:0 0 0 1px var(--accent) inset; }
  .card.perfect { border-color:#7fb069; box-shadow:0 0 0 1px #7fb069 inset; }
  .perfect-badge { position:relative; }
  .perfect-badge::after { content:"✓ MATCH"; position:absolute; top:8px; right:8px; background:#7fb069; color:#14160e; font-size:11px; font-weight:800; padding:3px 8px; border-radius:999px; }
  .pair { display:grid; grid-template-columns:1fr 1fr; gap:8px; }
  .pair figure { margin:0; }
  .pair img { width:100%; height:132px; object-fit:contain; background:var(--panel2); border-radius:8px; }
  .pair figcaption { color:var(--dim); font-size:11px; text-align:center; margin-top:3px; }
  .name { font-weight:700; font-size:13px; word-break:break-all; margin:8px 0 2px; }
  .meta { color:var(--dim); font-size:11px; margin-bottom:6px; }
  .audit { font-size:11px; color:var(--dim); margin:2px 0 8px; }
  .audit.bad { color:#ffb4ab; }
  fieldset { border:0; padding:0; margin:0 0 8px; display:grid; grid-template-columns:1fr 1fr; gap:4px 8px; }
  label { font-size:13px; display:flex; gap:6px; align-items:center; cursor:pointer; }
  input[type=checkbox] { width:16px; height:16px; accent-color:var(--accent); }
  .note { width:100%; background:var(--bg); color:var(--text); border:1px solid var(--line); border-radius:8px; padding:6px 8px; font-size:13px; }
  .help { color:var(--dim); font-size:13px; max-width:900px; margin:0 18px 14px; line-height:1.5; }
  .help code { color:var(--accent); }
  #toast { position:fixed; bottom:18px; left:50%; transform:translateX(-50%); background:var(--accent); color:var(--onaccent); padding:10px 18px; border-radius:10px; font-weight:700; display:none; z-index:9; }
</style>
</head>
<body>
<header>
  <h1>Materialicious — Solo vs source review (__COUNT__ icons)</h1>
  <div class="sub">Left: vendored source artwork (Grad canonical). Right: Solo silhouette. Alias names sharing identical Solo artwork + source are grouped into one card (aliases listed under the name). Tick what doesn't match, then export/copy.</div>
  <div class="bar">
    <input type="search" id="q" placeholder="Search icon name…">
    <button class="chip on" data-filter="all">All</button>
    <button class="chip" data-filter="flagged">Flagged</button>
    <button class="chip" data-filter="unflagged">Unflagged</button>
    <button class="chip" data-filter="auditbad">Audit-flagged</button>
    <button class="chip" data-filter="shape">Shape mismatch</button>
    <button class="chip" data-filter="subject">Wrong subject</button>
    <button class="chip" data-filter="framing">Misaligned/framing</button>
    <button class="chip" data-filter="missing">Missing details</button>
    <button class="chip" data-filter="blank">Blank/broken</button>
    <button class="chip" data-filter="perfect">✓ Match</button>
    <button class="chip" data-filter="nonperfect">Non-match</button>
    <button class="chip" data-filter="nonselected">Non-selected</button>
    <span id="stats"></span>
  </div>
  <div class="bar" style="margin-top:10px">
    <button id="export" class="primary">Export JSON</button>
    <button id="copy">Copy summary</button>
    <button id="audit">Reset to audit flags</button>
    <button id="clear">Clear all ticks</button>
  </div>
</header>
<p class="help">Checks save automatically in this browser (localStorage) — reload-safe.
Export downloads <code>solo-feedback.json</code>; put it in
<code>~/Projects/materialicious/</code> and tell the agent, or paste its contents in chat.
Metrics: raw alpha-mask precision/recall/IoU face value, then bbox-aligned (shape only).
High precision + low recall usually means a glyph-only silhouette of a tiled source.</p>
<main><div class="grid" id="grid"></div></main>
<div id="toast"></div>
<script>
const ICONS = /*__DATA__*/;
const ISSUES = [["shape","Shape mismatch"],["subject","Wrong subject"],["framing","Misaligned/framing"],["missing","Missing details"],["blank","Blank/broken"]];
const KEY = "solo-review-v1";
let state = {};
try { state = JSON.parse(localStorage.getItem(KEY) || "{}"); } catch(e) { state = {}; }
function save() { localStorage.setItem(KEY, JSON.stringify(state)); }
function entry(name) { return state[name] || {issues:[], note:"", perfect:false}; }
function auditFlags(name) { const c = ICONS.find(i=>i.name===name); return c ? c.prefill : []; }
const ISSUE_KEYS = ISSUES.map(i => i[0]);
function ensure(name) {
  if (!state[name]) state[name] = {issues:auditFlags(name).slice(), note:"", perfect:false};
  if (state[name].perfect === undefined) state[name].perfect = false;
  state[name].issues = (state[name].issues || []).filter(x => ISSUE_KEYS.includes(x));
  if (state[name].perfect) state[name].note = "";
  return state[name];
}
ICONS.forEach(c => ensure(c.name));
save();

const grid = document.getElementById("grid");
function fmt(v) { return v === null || v === undefined ? "?" : Number(v).toFixed(2); }
function render(filter="all", q="") {
  grid.innerHTML = "";
  let shown = 0;
  for (const c of ICONS) {
    const e = ensure(c.name);
    const flagged = e.issues.length > 0 || e.note.trim() !== "";
    if (filter === "flagged" && !flagged) continue;
    if (filter === "unflagged" && flagged && !e.perfect) continue;
    if (filter === "auditbad" && !c.prefill.length) continue;
    if (filter === "perfect" && !e.perfect) continue;
    if (filter === "nonperfect" && e.perfect) continue;
    if (filter === "nonselected" && (flagged || e.perfect)) continue;
    if (ISSUE_KEYS.includes(filter) && !e.issues.includes(filter)) continue;
    if (q && !c.name.toLowerCase().includes(q) && !(c.canon || "").toLowerCase().includes(q) && !(c.aliases || []).join(" ").toLowerCase().includes(q)) continue;
    shown++;
    const card = document.createElement("div");
    card.className = "card" + (flagged ? " flagged" : "") + (e.perfect ? " perfect perfect-badge" : "");
    const pair = document.createElement("div"); pair.className = "pair";
    const mk = (src, cap) => {
      const fig = document.createElement("figure");
      const im = document.createElement("img");
      im.src = src; im.alt = cap; im.loading = "lazy"; im.decoding = "async";
      const fc = document.createElement("figcaption"); fc.textContent = cap;
      fig.appendChild(im); fig.appendChild(fc); return fig;
    };
    if (c.canon) pair.appendChild(mk("../sources/" + c.canon + ".svg", "source"));
    pair.appendChild(mk("../Material-Solo/apps/scalable/" + c.name + ".svg", "solo"));
    card.appendChild(pair);
    const nm = document.createElement("div"); nm.className = "name"; nm.textContent = c.name; card.appendChild(nm);
    const meta = document.createElement("div"); meta.className = "meta";
    meta.textContent = (c.canon && c.canon !== c.name ? "source: " + c.canon + " · " : "") +
      `raw p${fmt(c.prec)}/r${fmt(c.rec)}/iou${fmt(c.iou)} · aligned p${fmt(c.aprec)}/r${fmt(c.arec)}/iou${fmt(c.aiou)}` +
      ((c.aliases && c.aliases.length > 1) ? ` · +${c.aliases.length - 1} alias${c.aliases.length > 2 ? "es" : ""}: ` +
        c.aliases.filter(a => a !== c.name).join(", ") : "");
    card.appendChild(meta);
    const au = document.createElement("div");
    const bad = c.prefill.length > 0;
    au.className = "audit" + (bad ? " bad" : "");
    au.textContent = "audit: " + (bad ? c.prefill.join(", ") : "OK");
    card.appendChild(au);
    const fs = document.createElement("fieldset");
    for (const [val,label] of ISSUES) {
      const lab = document.createElement("label");
      const cb = document.createElement("input"); cb.type = "checkbox"; cb.checked = e.issues.includes(val);
      cb.onchange = () => {
        const cur = ensure(c.name);
        if (cb.checked) { if (!cur.issues.includes(val)) cur.issues.push(val); cur.perfect = false; }
        else { cur.issues = cur.issues.filter(x => x !== val); }
        save(); render(currentFilter, currentQ);
      };
      lab.appendChild(cb); lab.appendChild(document.createTextNode(label));
      fs.appendChild(lab);
    }
    card.appendChild(fs);
    const plab = document.createElement("label");
    plab.style.cssText = "font-weight:700; color:#7fb069; margin-bottom:8px; display:flex;";
    const pcb = document.createElement("input"); pcb.type = "checkbox"; pcb.checked = !!e.perfect;
    pcb.onchange = () => {
      const cur = ensure(c.name);
      cur.perfect = pcb.checked;
      if (pcb.checked) { cur.issues = []; cur.note = ""; }
      save(); render(currentFilter, currentQ);
    };
    plab.appendChild(pcb); plab.appendChild(document.createTextNode("✓ Match"));
    card.appendChild(plab);
    const note = document.createElement("input");
    note.className = "note"; note.placeholder = "Note (optional)…"; note.value = e.note || "";
    note.oninput = () => { ensure(c.name).note = note.value; save(); updateStats(); };
    card.appendChild(note);
    grid.appendChild(card);
  }
  updateStats(shown);
}
function flaggedList() {
  return ICONS.filter(c => { const e = ensure(c.name); return e.issues.length || e.note.trim(); })
    .map(c => ({icon:c.name, aliases:c.aliases, canon:c.canon, issues:ensure(c.name).issues, note:ensure(c.name).note.trim(),
                prec:c.prec, rec:c.rec, iou:c.iou, aprec:c.aprec, arec:c.arec, aiou:c.aiou, prefill:c.prefill}));
}
function perfectList() {
  const out = [];
  for (const c of ICONS) if (ensure(c.name).perfect) out.push(...(c.aliases && c.aliases.length ? c.aliases : [c.name]));
  return out;
}
function perfectReps() {
  return ICONS.filter(c => ensure(c.name).perfect)
    .map(c => c.aliases && c.aliases.length > 1 ? `${c.name} (+${c.aliases.length - 1})` : c.name);
}
function updateStats(shown) {
  const f = flaggedList().length;
  const p = perfectList().length;
  document.getElementById("stats").innerHTML =
    `showing <b>${shown ?? ICONS.length}</b> · flagged <b>${f}</b> · ✓ match <b>${p}</b> / ${ICONS.length}`;
}
function toast(msg) {
  const t = document.getElementById("toast"); t.textContent = msg; t.style.display = "block";
  setTimeout(() => t.style.display = "none", 2400);
}
let currentFilter = "all", currentQ = "";
document.querySelectorAll(".chip").forEach(b => b.onclick = () => {
  document.querySelectorAll(".chip").forEach(x => x.classList.remove("on"));
  b.classList.add("on"); currentFilter = b.dataset.filter; render(currentFilter, currentQ);
});
document.getElementById("q").oninput = e => { currentQ = e.target.value.toLowerCase(); render(currentFilter, currentQ); };
document.getElementById("export").onclick = () => {
  const payload = {exported_at: new Date().toISOString(), palette:"__PALETTE__", selections: flaggedList(), perfect: perfectList()};
  const a = document.createElement("a");
  a.href = URL.createObjectURL(new Blob([JSON.stringify(payload, null, 2)], {type:"application/json"}));
  a.download = "solo-feedback.json"; a.click();
  toast(`Exported ${payload.selections.length} flagged icons`);
};
document.getElementById("copy").onclick = async () => {
  const lines = flaggedList().map(s => `- ${s.icon}${s.aliases && s.aliases.length > 1 ? " (+" + s.aliases.filter(a => a !== s.icon).join(", ") + ")" : ""}: ${s.issues.join(", ") || "note"}${s.note ? " — " + s.note : ""}`);
  const perf = perfectList();
  const perfReps = perfectReps();
  await navigator.clipboard.writeText("Solo issues to fix:\n" + (lines.join("\n") || "- (none flagged)") +
    "\n\n✓ Match (" + perf.length + " names / " + perfReps.length + " checks): " + (perfReps.join(", ") || "- (none)"));
  toast("Summary copied — paste it in chat");
};
document.getElementById("audit").onclick = () => {
  ICONS.forEach(c => { state[c.name] = {issues: auditFlags(c.name).slice(), note:"", perfect:false}; });
  save(); render(currentFilter, currentQ); toast("Reset to audit flags");
};
document.getElementById("clear").onclick = () => {
  ICONS.forEach(c => { state[c.name] = {issues:[], note:"", perfect:false}; });
  save(); render(currentFilter, currentQ); toast("Cleared");
};
render();
</script>
</body>
</html>
"""

if __name__ == "__main__":
    main()
