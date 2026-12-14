#!/usr/bin/env python3
"""Generate docs/solo-duplicate-review.html — pick ONE icon per duplicate-app group.

Groups come from docs/solo-duplicate-groups.json (registry names for the same app,
Solo artwork, plus perceptual/name-variant matches). For each group the page
shows every candidate's current Grad duotone; pick one (or "keep separate"). Solo canonicals ideally match the Grad choices.
Choices persist in localStorage and can be exported as JSON
(solo-duplicate-choices.json): drop it in the repo root or paste in chat and the
losers will be removed from the registry and linked to the chosen canonical.

    python3 docs/make-duplicate-review.py
"""
import hashlib
import json
import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "docs" / "solo-duplicate-review.html"
GROUPS = ROOT / "docs" / "solo-duplicate-groups.json"


def _mix(c1, c2, t):
    def p(c):
        c = c.lstrip("#")
        return tuple(int(c[i:i + 2], 16) for i in (0, 2, 4))
    a, b = p(c1), p(c2)
    return "#" + "".join(f"{round(a[i] + (b[i] - a[i]) * t):02x}" for i in range(3))


def load_palette():
    css = (pathlib.Path.home() / ".config/matugen/matugen-colors.css").read_text(errors="ignore")
    v = dict(re.findall(r"--([\w-]+):\s*(#[0-9a-fA-F]{6})", css))
    primary = v.get("primary", "#cfbfee")
    on_primary = v.get("on_primary", "#362a4f")
    bg = v.get("background", _mix(on_primary, "#000000", 0.55))
    text = v.get("on_surface", _mix(primary, "#ffffff", 0.55))
    return {
        "BG": bg,
        "PANEL": v.get("surface_container", _mix(on_primary, primary, 0.16)),
        "PANEL2": v.get("surface_container_low", _mix(bg, on_primary, 0.35)),
        "LINE": v.get("surface_variant", _mix(primary, on_primary, 0.4)),
        "ACCENT": primary,
        "TEXT": text,
        "DIM": v.get("on_surface_variant", _mix(text, bg, 0.45)),
        "ONACCENT": on_primary,
    }


def load_cases():
    text = (ROOT / "grad_icon.sh").read_text()
    return dict(re.findall(r'^\s*([A-Za-z0-9_.\-]+)\)\s+flags="([^"]*)"', text, re.M))


def main():
    groups = json.loads(GROUPS.read_text())
    cases = load_cases()
    pal = load_palette()
    data = []
    for gi, members in enumerate(groups):
        suggested = min(members, key=lambda n: (len(n), n))
        cands = []
        for n in members:
            svg = ROOT / "Material-Solo" / "apps" / "scalable" / f"{n}.svg"
            ident = ""
            if svg.exists() and not svg.is_symlink():
                ident = hashlib.md5(svg.read_bytes()).hexdigest()[:8]
            cands.append({
                "name": n,
                "tune": cases.get(n, ""),
                "suggested": n == suggested,
                "samefile": ident, "grad": (str((ROOT / "Material-Grad" / "apps" / "scalable" / f"{n}.svg").resolve().stem) if (ROOT / "Material-Grad" / "apps" / "scalable" / f"{n}.svg").exists() else ""),
            })
        data.append({
            "id": f"g{gi}",
            "title": ", ".join(members),
            "suggested": suggested,
            "candidates": cands,
        })
    html = TEMPLATE
    for k, val in pal.items():
        html = html.replace(f"/*{k}*/", val)
    html = html.replace("/*__DATA__*/", json.dumps(data))
    html = html.replace("__COUNT__", str(len(data)))
    OUT.write_text(html)
    print(f"wrote {OUT} ({len(data)} groups, {sum(len(g['candidates']) for g in data)} icons)")


TEMPLATE = r"""<!doctype html>
<html lang="en"><head><meta charset="utf-8"><title>Solo duplicate icons — pick one per app</title>
<style>
:root{--bg:/*BG*/;--panel:/*PANEL*/;--panel2:/*PANEL2*/;--line:/*LINE*/;--accent:/*ACCENT*/;--text:/*TEXT*/;--dim:/*DIM*/;--onaccent:/*ONACCENT*/}
body{background:var(--bg);color:var(--text);font:14px system-ui,sans-serif;margin:0;padding:16px}
h1{font-size:19px;margin:4px 0 2px} .sub{color:var(--dim);margin-bottom:12px}
.bar{position:sticky;top:0;background:var(--bg);padding:8px 0;z-index:5;border-bottom:1px solid var(--line)}
button{background:var(--accent);color:var(--onaccent);border:0;border-radius:8px;padding:8px 14px;font-weight:600;cursor:pointer;margin-right:8px}
button.secondary{background:var(--panel2);color:var(--text);border:1px solid var(--line)}
#progress{color:var(--dim)}
.group{background:var(--panel);border:1px solid var(--line);border-radius:12px;padding:12px;margin:14px 0}
.group h2{font-size:13px;margin:0 0 8px;color:var(--dim);word-break:break-all}
.group.answered{border-color:var(--accent)}
.grid{display:flex;flex-wrap:wrap;gap:10px}
.card{background:var(--panel2);border:1px solid var(--line);border-radius:10px;padding:8px;width:170px}
.card img{width:100%;height:118px;object-fit:contain;background:rgba(0,0,0,.18);border-radius:8px}
.card .nm{font-weight:600;font-size:12px;word-break:break-all;margin:6px 0 2px}
.card .tune{font-size:10px;color:var(--dim);word-break:break-all;min-height:13px}
.card .same{font-size:10px;color:var(--dim)}
.card label{display:flex;gap:6px;align-items:center;margin-top:6px;cursor:pointer;font-size:12px}
.star{color:var(--accent)}
</style></head><body>
<h1>Solo duplicate icons — pick one per app</h1>
<div class="sub">Same app under several names, each with its own duotone. Pick the keeper per group
(or “keep separate”); the rest will be removed from the registry and linked to your choice.
★ = shortest name (suggested). __COUNT__ groups.</div>
<div class="bar">
<button id="export">Export choices (solo-duplicate-choices.json)</button>
<button id="copy" class="secondary">Copy JSON</button>
<span id="progress"></span>
</div>
<div id="groups"></div>
<script>
const DATA = /*__DATA__*/;
const KEY = "solo-duplicate-review-v1";
let state = {};
try { state = JSON.parse(localStorage.getItem(KEY) || "{}"); } catch(e) { state = {}; }
const root = document.getElementById("groups");
const progress = document.getElementById("progress");
function save(){ localStorage.setItem(KEY, JSON.stringify(state)); }
function refresh(){
  let done = 0;
  DATA.forEach(g => { if (state[g.id]) done++; document.getElementById(g.id)?.classList.toggle("answered", !!state[g.id]); });
  progress.textContent = done + " / " + DATA.length + " groups answered";
}
DATA.forEach(g => {
  const sec = document.createElement("section");
  sec.className = "group"; sec.id = g.id;
  const h = document.createElement("h2");
  h.textContent = "#" + g.id + "  " + g.title;
  sec.appendChild(h);
  const grid = document.createElement("div"); grid.className = "grid";
  g.candidates.forEach(c => {
    const card = document.createElement("div"); card.className = "card";
    const img = document.createElement("img");
    img.src = "../Material-Solo/apps/scalable/" + c.name + ".svg";
    img.alt = c.name; img.loading = "lazy";
    card.appendChild(img);
    const nm = document.createElement("div"); nm.className = "nm";
    nm.textContent = c.name + (c.suggested ? " ★" : "");
    card.appendChild(nm);
    const tn = document.createElement("div"); tn.className = "tune"; tn.textContent = c.tune;
    card.appendChild(tn);
    const sm = document.createElement("div"); sm.className = "same";
    sm.textContent = (c.samefile ? "file " + c.samefile : "") + (c.grad ? " · Grad: " + c.grad : "");
    card.appendChild(sm);
    const lab = document.createElement("label");
    const radio = document.createElement("input");
    radio.type = "radio"; radio.name = g.id; radio.value = c.name;
    if (state[g.id] === c.name) radio.checked = true;
    radio.addEventListener("change", () => { state[g.id] = c.name; save(); refresh(); });
    lab.appendChild(radio); lab.appendChild(document.createTextNode("use this icon"));
    card.appendChild(lab);
    grid.appendChild(card);
  });
  const keep = document.createElement("label");
  keep.style.cssText = "display:flex;gap:6px;align-items:center;margin-top:8px;cursor:pointer";
  const kr = document.createElement("input");
  kr.type = "radio"; kr.name = g.id; kr.value = "__keep__";
  if (state[g.id] === "__keep__") kr.checked = true;
  kr.addEventListener("change", () => { state[g.id] = "__keep__"; save(); refresh(); });
  keep.appendChild(kr); keep.appendChild(document.createTextNode("keep separate (no dedupe)"));
  sec.appendChild(grid); sec.appendChild(keep);
  root.appendChild(sec);
});
function choicesJSON(){
  const out = {};
  DATA.forEach(g => { if (state[g.id] && state[g.id] !== "__keep__") out[g.id] = {group: g.candidates.map(c=>c.name), choice: state[g.id]}; });
  return JSON.stringify(out, null, 2);
}
document.getElementById("export").addEventListener("click", () => {
  const blob = new Blob([choicesJSON()], {type: "application/json"});
  const a = document.createElement("a");
  a.href = URL.createObjectURL(blob); a.download = "solo-duplicate-choices.json"; a.click();
});
document.getElementById("copy").addEventListener("click", async () => {
  try { await navigator.clipboard.writeText(choicesJSON()); } catch(e) {}
});
refresh();
</script></body></html>
"""

if __name__ == "__main__":
    main()
