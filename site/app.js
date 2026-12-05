"use strict";
// Listing of banksia's national datasets and their state files. Data: catalog.json,
// built by R/catalog.R from the store itself. (After hypertidy/thelist-opendata's site.)

const state = { items: [], q: "", ds: "", st: "", sort: "title", open: null, cat: null, stac: {} };
const PORTOLAN = "https://browser.portolan-sdi.org/#/external/";
fetch("stac-paths.json").then((r) => (r.ok ? r.json() : {})).then((p) => { state.stac = p || {}; if (state.cat) { cards(); render(); } }).catch(() => {});
const $ = (s, el = document) => el.querySelector(s);
const esc = (s) => String(s ?? "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
const fmtInt = (n) => (n == null ? "" : Number(n).toLocaleString("en-AU"));
function fmtBytes(b) {
  if (b == null) return "";
  const u = ["B", "KB", "MB", "GB", "TB"]; let i = 0; let v = b;
  while (v >= 1000 && i < u.length - 1) { v /= 1000; i++; }
  return (v >= 100 || i === 0 ? v.toFixed(0) : v.toFixed(1)) + " " + u[i];
}
const stacUrl = (ds) => state.stac[ds] ? new URL("stac/" + state.stac[ds], location.href) : null;

// ---- load --------------------------------------------------------------------
fetch("catalog.json").then((r) => r.json()).then((cat) => {
  state.cat = cat;
  state.items = cat.items.map((it) => ({
    ...it,
    harvested: it.source?.harvested || "",
    hay: [it.title, it.dataset, it.state, it.state_name, it.area, it.path, it.geometry, it.source?.url, it.source?.licence,
          ...(it.columns || []).map((c) => c[0])].join(" ").toLowerCase(),
  }));
  const total = state.items.reduce((a, i) => a + (i.bytes || 0), 0);
  // CAPAD's COM (Commonwealth waters), EXT (external territories) and JBT are not states: counted apart
  const scope = (d) => { const n = d.states.filter((s) => !["COM", "EXT", "JBT"].includes(s)).length, k = d.states.length - n;
    return `${n} states` + (k ? `, Commonwealth waters and territories` : ""); };
  // the ABS's statistical area levels (mesh blocks up to GCCSAs) in one clause, not six
  const ASGS = ["meshblocks", "sa1", "sa2", "sa3", "sa4", "gccsa"];
  const asgs = cat.datasets.filter((d) => ASGS.includes(d.id));
  const clauses = cat.datasets.filter((d) => !ASGS.includes(d.id)).map((d) => `<b>${fmtInt(d.rows)}</b> ${esc(d.noun)} (${esc(d.title.toLowerCase())}, ${scope(d)})`);
  if (asgs.length) clauses.push(`<b>${fmtInt(asgs.reduce((a, d) => a + d.rows, 0))}</b> statistical areas (the ABS's, mesh blocks to GCCSAs, ${scope(asgs[0])})`);
  $("#stats").innerHTML = clauses.join(" and ")
    + `; <b>${state.items.length}</b> GeoParquet files, <b>${fmtBytes(total)}</b> in all.`;
  $("#meta").textContent = `Catalogue generated ${cat.generated.slice(0, 10)} from the store at ${cat.https}.`;
  $("#ds").innerHTML = [`<button type="button" data-v="" aria-pressed="true">All</button>`,
    ...cat.datasets.map((d) => `<button type="button" data-v="${esc(d.id)}" aria-pressed="false">${esc(d.title)}</button>`)].join("");
  const states = [...new Set(state.items.map((i) => i.state))].sort();
  $("#state").innerHTML = `<option value="">All</option>` + states.map((s) => `<option value="${s}">${s}</option>`).join("");
  const sp = new URLSearchParams(location.search);
  if (sp.get("q")) { $("#q").value = sp.get("q"); state.q = sp.get("q").trim().toLowerCase(); }
  if (sp.get("d")) setDs(sp.get("d"));
  if (sp.get("s")) { state.st = sp.get("s").toUpperCase(); $("#state").value = state.st; }
  const h = decodeURIComponent(location.hash.slice(1));
  if (h && state.items.some((i) => i.path === h)) state.open = h;
  cards(); render();
  if (state.open) requestAnimationFrame(() => document.getElementById(rowId(state.open))?.scrollIntoView({ block: "start" }));
}).catch((e) => { $("#list").innerHTML = `<p class="empty">Could not load catalog.json (${esc(e.message)}).</p>`; });

// ---- dataset cards ----------------------------------------------------------------
// the states, and where a state's files are per council (Queensland's zones) which councils
function where(d) {
  return d.states.map((st) => {
    const a = state.items.filter((i) => i.dataset === d.id && i.state === st && i.area).map((i) => i.area).sort();
    return a.length ? `${st} (${a.length} councils: ${a.join(", ")})` : st;
  }).join(", ");
}
function cards() {
  const cat = state.cat;
  $("#datasets").innerHTML = cat.datasets.map((d) => {
    const su = stacUrl(d.id);
    const view = d.view.split("/").pop();
    const setup = `INSTALL httpfs; LOAD httpfs;
SET s3_region = 'us-west-2'; SET s3_url_style = 'path';
SET VARIABLE dest = '${cat.s3}/${d.id}';${d.classes ? `
SET VARIABLE classes = '${d.classes}';` : ""}
-- download ${view} first (it reads the files in place)
.read ${view}
SELECT state, count(*) FROM ${d.view_name || d.id + "_core"} GROUP BY ALL;`;
    return `<article class="card">
      <img src="stac/${esc(d.id)}/thumbnail.png" alt="Map of where the ${esc(d.noun)} are" onerror="this.style.visibility='hidden'">
      <div>
        <h2>${esc(d.title)}</h2>
        <p>${fmtInt(d.rows)} ${esc(d.noun)}: ${esc(where(d))}. ${fmtBytes(d.bytes)}.</p>
        <p>${esc(d.description)}</p>
        <div class="links"><a href="${esc(d.readme)}">README</a><a href="${esc(d.view)}">core view</a>${d.classes ? `<a href="${esc(d.classes)}">class crosswalk</a>` : ""}${d.parcel_link ? `<a href="${esc(d.parcel_link)}">parcel link</a>` : ""}${d.links ? `<a href="${esc(d.links)}">LGA-locality links</a>` : ""}${su ? `<a href="${esc(su.href)}">STAC</a><a href="${esc(PORTOLAN + su.host + su.pathname)}">map</a>` : ""}</div>
      </div>
      <details><summary>Every state at once, with the same columns (DuckDB)</summary><pre><code>${esc(setup)}</code></pre></details>
    </article>`;
  }).join("");
}

// ---- controls -----------------------------------------------------------------
function setDs(v) {
  state.ds = v;
  for (const x of $("#ds").querySelectorAll("button")) x.setAttribute("aria-pressed", String(x.dataset.v === v));
}
$("#q").addEventListener("input", (e) => { state.q = e.target.value.trim().toLowerCase(); render(); });
$("#ds").addEventListener("click", (e) => { const b = e.target.closest("button"); if (!b) return; setDs(b.dataset.v); render(); });
$("#state").addEventListener("change", (e) => { state.st = e.target.value; render(); });
$("#sort").addEventListener("change", (e) => { state.sort = e.target.value; render(); });
window.addEventListener("hashchange", () => {
  const h = decodeURIComponent(location.hash.slice(1));
  if (h !== state.open && state.items.some((i) => i.path === h)) { state.open = h; render(); document.getElementById(rowId(h))?.scrollIntoView({ block: "start" }); }
});

// ---- list -----------------------------------------------------------------------
const rowId = (path) => "d-" + path.replace(/[^a-z0-9]+/gi, "-");
function filtered() {
  const terms = state.q.split(/\s+/).filter(Boolean);
  const xs = state.items.filter((i) => (!state.ds || i.dataset === state.ds) && (!state.st || i.state === state.st) &&
    terms.every((t) => i.hay.includes(t)));
  const s = state.sort;
  xs.sort((a, b) => s === "title" ? a.title.localeCompare(b.title)
    : s === "harvested" ? String(b.harvested).localeCompare(String(a.harvested))
    : (b[s] ?? -1) - (a[s] ?? -1));
  return xs;
}
function render() {
  const xs = filtered();
  const list = $("#list");
  if (!xs.length) { list.innerHTML = `<p class="empty">No files match.</p>`; return; }
  list.innerHTML = xs.map((it) => {
    const open = it.path === state.open;
    return `<div class="row${open ? " open" : ""}" role="listitem" id="${rowId(it.path)}">
      <button class="row-head" type="button" aria-expanded="${open}" data-path="${esc(it.path)}">
        <span class="name"><span class="title">${esc(it.title)}</span><br><span class="code mono">${esc(it.path)}</span></span>
        <span class="num">${fmtInt(it.rows)} rows</span>
        <span class="num">${fmtBytes(it.bytes)}</span>
        <span class="badges"><span class="badge vector">${esc((it.geometry || "vector").replace(/^Multi/, ""))}</span></span>
      </button>
      ${open ? detail(it) : ""}
    </div>`;
  }).join("");
  for (const b of list.querySelectorAll(".row-head")) b.addEventListener("click", () => {
    const p = b.dataset.path;
    state.open = state.open === p ? null : p;
    history.replaceState(null, "", state.open ? "#" + encodeURIComponent(state.open) : location.pathname + location.search);
    render();
    if (state.open) document.getElementById(rowId(p))?.scrollIntoView({ block: "nearest" });
  });
  wireDetail();
}

// ---- detail ----------------------------------------------------------------------
function urls(it) {
  const https = `${state.cat.https}/${it.path}`;
  return { https, s3: `${state.cat.s3}/${it.path}`, vsicurl: `/vsicurl/${https}` };
}
function crsHow(s) {
  // the 7-parameter conformal transformation alone: offshore, or beyond the grid
  if (s.ct && /::8048$/.test(s.ct)) return `moved from ${s.request_crs} by EPSG:8048 (conformal-only 7-parameter transformation), named explicitly: offshore or beyond the ICSM grid`;
  // a 'ct' without the grid only unprojects (Web Mercator holding GDA2020 coordinates)
  if (s.ct && !/hgridshift|8447/.test(s.ct)) return `held in ${s.request_crs} with GDA2020 coordinates (checked against the GDA2020 cadastre), so only unprojected`;
  if (s.ct && /webmerc/.test(s.ct)) return `held in ${s.request_crs} with GDA94 coordinates (checked against the GDA2020 cadastre), so unprojected and moved by the ICSM conformal + distortion grid (EPSG:8447's)`;
  if (s.ct) return `moved from ${s.request_crs} by EPSG:8447 (ICSM conformal + distortion grid), named explicitly` +
    (s.ct2 ? `; beyond the grid (${s.ct2_where}) by EPSG:${s.ct2.replace(/.*::/, "")}` : "");
  if (s.native_crs === s.request_crs) return `served in ${s.request_crs}`;
  return `stored in ${s.native_crs}; the service's ${s.request_crs} output checked against EPSG:8447`;
}
function detail(it) {
  const u = urls(it), s = it.source || {};
  const facts = [
    ["Geometry", esc(it.geometry || "")], ["Rows", fmtInt(it.rows)], ["Columns", fmtInt(it.columns?.length)],
    ["CRS", `${esc(it.crs)} (GDA2020); ${esc(crsHow(s))}`],
    ["Extent", `<span class="mono">${it.bbox.map((v) => (+v).toFixed(3)).join(", ")}</span>`],
    ["Size", fmtBytes(it.bytes)],
    ["Source", `<a href="${esc(s.url)}">${esc(s.url)}</a> (${esc(s.route)})`],
    ["Harvested", `${esc((s.harvested || "").slice(0, 10))}: ${fmtInt(s.rows)} rows, service count ${fmtInt(s.service_count)}, ${fmtInt(s.distinct_keys)} distinct <span class="mono">${esc(s.key)}</span>`],
    ["Licence", esc(s.licence)],
  ];
  const su = stacUrl(it.dataset);
  if (su) {
    const sid = it.stac_id || `${it.dataset}-${it.state.toLowerCase()}`;
    const iu = new URL(`${sid}/${sid}.json`, su);
    facts.push(["STAC", `<a href="${esc(PORTOLAN + su.host + su.pathname)}">open in the Portolan Browser</a> · <a href="${esc(iu.href)}">item</a>`]);
  }
  const cols = it.columns?.length ? `<section><h3>Columns (the custodian's)</h3>${it.columns.length > 24
      ? `<details class="more"><summary>Show ${it.columns.length} columns</summary>${colList(it)}</details>` : colList(it)}</section>` : "";
  const snips = snippets(it, u);
  return `<div class="detail">
    <div class="detail-top">
      <div>
        <dl class="facts">${facts.map(([k, v]) => `<dt>${k}</dt><dd>${v}</dd>`).join("")}</dl>
        ${s.notes ? `<p class="note">${esc(s.notes)}</p>` : ""}
      </div>
      ${locator(it)}
    </div>
    <section><h3>Read it in place</h3><div class="urls">
      ${urlRow("HTTPS", u.https)}${urlRow("S3", u.s3)}${urlRow("GDAL", u.vsicurl)}
    </div></section>
    <section><h3>Examples</h3>
      <div class="tabs" role="tablist">${snips.map((x, i) => `<button type="button" role="tab" aria-selected="${i === 0}" data-i="${i}">${esc(x.tool)}</button>`).join("")}</div>
      ${snips.map((x, i) => `<div class="snippet" role="tabpanel" data-i="${i}"${i ? " hidden" : ""}>
        <pre><code>${esc(x.code)}</code></pre><button class="copy" type="button" data-copy="${esc(x.code)}">Copy</button>
        ${x.hint ? `<p class="hint">${esc(x.hint)}</p>` : ""}</div>`).join("")}
    </section>
    ${cols}
    <section><h3>Attribution</h3><div class="cite"><span>${esc(s.licence)}</span><button class="copy" type="button" data-copy="${esc(s.licence)}">Copy</button></div></section>
  </div>`;
}
const urlRow = (label, v) => `<div class="url"><span>${label}</span><code>${esc(v)}</code><button class="copy" type="button" data-copy="${esc(v)}">Copy</button></div>`;
const colList = (it) => `<ul class="cols">${it.columns.map(([n, t]) => `<li><span class="mono">${esc(n)}</span> <span class="t">${esc(t)}</span></li>`).join("")}</ul>`;

function locator(it) {
  const c = state.cat, ob = c.outline_bbox;   // Albers km
  if (!c.outline || !ob) return "";
  const pad = 60, vb = [ob[0] - pad, -ob[3] - pad, ob[2] - ob[0] + 2 * pad, ob[3] - ob[1] + 2 * pad];
  let ext = "";
  const b = it.bbox_albers;
  if (b) {
    const x0 = Math.max(b[0], vb[0]), x1 = Math.min(b[2], vb[0] + vb[2]);
    const y0 = Math.max(-b[3], vb[1]), y1 = Math.min(-b[1], vb[1] + vb[3]);
    if (x1 > x0 && y1 > y0) {
      const w = Math.max(x1 - x0, 40), h = Math.max(y1 - y0, 40);
      ext = `<rect class="ext" x="${x0 - (w - (x1 - x0)) / 2}" y="${y0 - (h - (y1 - y0)) / 2}" width="${w}" height="${h}" rx="4"/>`;
    }
  }
  return `<figure style="margin:0"><img class="locator" src="stac/${esc(it.dataset)}/${esc(it.stac_id || it.dataset + "-" + it.state.toLowerCase())}/thumbnail.png" alt="Map of the ${esc(it.title)} data" onerror="this.remove()">
      <svg class="locator" viewBox="${vb.join(" ")}" role="img" aria-label="Extent of the data on a map of Australia">
      <path class="land" d="${c.outline}"/>${ext}</svg>
      <figcaption class="locator-cap">${b ? "the data, and its extent" : "extent not available"}</figcaption></figure>`;
}

function wireDetail() {
  const d = $(".row.open .detail"); if (!d) return;
  for (const t of d.querySelectorAll(".tabs button")) t.addEventListener("click", () => {
    for (const x of d.querySelectorAll(".tabs button")) x.setAttribute("aria-selected", String(x === t));
    for (const p of d.querySelectorAll(".snippet")) p.hidden = p.dataset.i !== t.dataset.i;
  });
  for (const b of d.querySelectorAll(".copy")) b.addEventListener("click", async () => {
    try { await navigator.clipboard.writeText(b.dataset.copy); b.textContent = "Copied"; b.classList.add("done"); }
    catch { b.textContent = "Select and copy"; }
    setTimeout(() => { b.textContent = "Copy"; b.classList.remove("done"); }, 1600);
  });
}

// ---- snippets: one tab per tool, each with a real 10 km window at the state's capital (or the council's centre) ----
function snippets(it, u) {
  const w = it.window, wl = w.join(", "), bb = "geometry_bbox";
  const place = it.place || { VIC: "Melbourne", NSW: "Sydney", QLD: "Brisbane", SA: "Adelaide", WA: "Perth", TAS: "Hobart", ACT: "Canberra", NT: "Darwin",
    OT: "Jervis Bay", JBT: "Jervis Bay", COM: "Green Island", EXT: "Norfolk Island" }[it.state];
  const stem = it.path.split("/").pop().replace(/\.parquet$/, "");
  return [
    { tool: "DuckDB", code: `INSTALL httpfs; LOAD httpfs;

SELECT * FROM read_parquet('${u.https}') LIMIT 10;

-- a 10 km window in ${place} (GDA2020 longitude, latitude): the bbox
-- column lets DuckDB skip row groups without reading geometry
SELECT count(*) FROM read_parquet('${u.https}')
WHERE ${bb}.xmax > ${w[0]} AND ${bb}.xmin < ${w[2]}
  AND ${bb}.ymax > ${w[1]} AND ${bb}.ymin < ${w[3]};

-- s3:// works too, after: SET s3_region = 'us-west-2'; SET s3_url_style = 'path';` },
    { tool: "GDAL", code: `gdal vector info --summary ${u.vsicurl}

# a 10 km window in ${place}
gdal vector filter --bbox ${w.join(",")} ${u.vsicurl} ${stem}_window.gpkg

# GDAL before 3.11: ogrinfo -so -al ${u.vsicurl}
#                   ogr2ogr -spat ${w.join(" ")} ${stem}_window.gpkg ${u.vsicurl}`,
      hint: "Set AWS_NO_SIGN_REQUEST=YES to use /vsis3/ paths instead of /vsicurl/." },
    { tool: "R", code: `library(gdalraster)
v <- new(GDALVector, "${u.vsicurl}")
v$getFeatureCount()
v$setSpatialFilterRect(c(${wl}))   # 10 km window in ${place}
d <- v$fetch(-1)   # data frame, geometry as WKB
v$close()
plot(wk::wkb(d$geometry, crs = "EPSG:7844"))` },
    { tool: "Python", code: `import geopandas as gpd

# 10 km window in ${place}; GeoPandas >= 1.0 uses the bbox column
gdf = gpd.read_parquet("${u.https}", bbox=(${wl}))

# or through GDAL (pyogrio)
gdf = gpd.read_file("${u.vsicurl}", bbox=(${wl}))`,
      hint: "read_parquet over HTTPS needs fsspec and aiohttp installed." },
    { tool: "QGIS", code: `Layer > Add Layer > Add Vector Layer...
  Source type: Protocol: HTTP(S), cloud, etc.
  Type:        HTTP/HTTPS/FTP
  URI:         ${u.https}

(or paste ${u.vsicurl} as the file name)` },
  ];
}
