// Alcanza Trade Desk: daily feed.
// Every morning (pg_cron, see 06-daily-feed.sql) this fetches currency rates, mandi prices and trade news,
// stores them in market_rates / news_items, and writes the day's suggestions into insights.
// Prices: India from Spices Board + Agmarknet (data.gov.in key), Dubai from Al Aweer market.
// Call with header x-region: ap-south-1 (Mumbai) so Indian government sites accept the request.
import { createClient } from "jsr:@supabase/supabase-js@2";

const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });
const CORS = { "Access-Control-Allow-Origin": "*", "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-region" };
const UA = { "User-Agent": "AlcanzaTradeDesk/1.0 (daily feed)" };

const istDay = (d = new Date()) => new Date(d.getTime() + 5.5 * 3600e3).toISOString().slice(0, 10);
const addDays = (day: string, n: number) => { const d = new Date(day + "T00:00:00Z"); d.setUTCDate(d.getUTCDate() + n); return d.toISOString().slice(0, 10); };
const pct = (a: number, b: number) => (b ? ((a - b) / b) * 100 : 0);
const r2 = (n: number) => Math.round(n * 100) / 100;
async function sha1(s: string) { const h = await crypto.subtle.digest("SHA-1", new TextEncoder().encode(s)); return [...new Uint8Array(h)].map(b => b.toString(16).padStart(2, "0")).join(""); }
async function getJSON(url: string) { const r = await fetch(url, { headers: UA, signal: AbortSignal.timeout(25000) }); if (!r.ok) throw new Error(`${r.status} ${url}`); return r.json(); }
async function getText(url: string) { const r = await fetch(url, { headers: UA, signal: AbortSignal.timeout(25000) }); if (!r.ok) throw new Error(`${r.status} ${url}`); return r.text(); }
const decode = (s: string) => s.replace(/<!\[CDATA\[([\s\S]*?)\]\]>/g, "$1").replace(/<[^>]+>/g, "").replace(/&amp;/g, "&").replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&quot;/g, '"').replace(/&#39;|&apos;/g, "'").replace(/&#(\d+);/g, (_, n) => String.fromCharCode(+n)).trim();
const tag = (x: string, t: string) => { const m = x.match(new RegExp(`<${t}[^>]*>([\\s\\S]*?)</${t}>`, "i")); return m ? decode(m[1]) : ""; };

async function lookups() {
  const { data, error } = await db.from("lookups").select("list,value,label,meta,active").in("list", ["currency", "price_watch", "news_feed", "news_keyword"]);
  if (error) throw error;
  const by = (l: string) => (data || []).filter(r => r.list === l && r.active !== false);
  return { currencies: by("currency").map(r => r.value), watch: (data || []).filter(r => r.list === "price_watch"), feeds: by("news_feed"), keywords: by("news_keyword").map(r => String(r.value).toLowerCase()) };
}

async function fetchFx(day: string, currencies: string[]) {
  const j = await getJSON("https://open.er-api.com/v6/latest/USD");
  if (j.result !== "success") throw new Error("FX provider: " + (j["error-type"] || "failed"));
  const inr = j.rates.INR; const rows = [];
  for (const c of new Set(["USD", ...currencies])) {
    if (c === "INR" || !j.rates[c]) continue;
    rows.push({ day, kind: "fx", key: c, label: `₹ per ${c}`, value: Math.round((inr / j.rates[c]) * 10000) / 10000, unit: "INR", meta: { per_usd: j.rates[c], provider_time: j.time_last_update_utc }, source: "ExchangeRate-API (open access)", url: "https://www.exchangerate-api.com" });
  }
  const { error } = await db.from("market_rates").upsert(rows); if (error) throw error;
  return rows.length;
}

// ---------- Market prices: India (Agmarknet, Spices Board) and Dubai (Al Aweer) ----------
// Each price_watch lookup row can carry meta.agm {id, group, states[]}, meta.sb (Spices Board name pattern) and
// meta.ae (Al Aweer name pattern). The built-in defaults below cover Alcanza's products when meta is empty.
const WATCH_DEFAULTS: Record<string, { label: string; agm?: { id: number; group: number; states?: number[] }; sb?: string; ae?: string }> = {
  "Black pepper": { label: "Black pepper", agm: { id: 34, group: 7 }, sb: "pepper" },
  "Dry Chillies": { label: "Dry red chilli", agm: { id: 113, group: 7, states: [2, 32, 16] }, sb: "chill" },
  "Coconut": { label: "Coconut (semi-husked)", agm: { id: 116, group: 7, states: [17, 31, 16] }, ae: "coconut" },
  "Cashewnuts": { label: "Cashew", agm: { id: 33, group: 8 } },
  "Onion": { label: "Onion", agm: { id: 23, group: 6, states: [20, 16] }, ae: "onion|shallot" },
  "Cardamoms": { label: "Cardamom", agm: { id: 36, group: 7 }, sb: "cardamom" },
  "Turmeric": { label: "Turmeric", agm: { id: 35, group: 7, states: [32, 2, 31] }, sb: "turmeric" },
  "Ginger(Dry)": { label: "Ginger", agm: { id: 27, group: 7 }, sb: "ginger", ae: "^ginger" },
  "Copra": { label: "Copra", agm: { id: 111, group: 3, states: [17, 31] } },
  "Garlic": { label: "Garlic", ae: "garlic" },
};
function watchList(rows: any[]) {
  const out = new Map<string, any>();
  for (const [value, d] of Object.entries(WATCH_DEFAULTS)) out.set(value, { value, ...d });
  for (const r of rows) { const d = out.get(r.value) || { value: r.value, label: r.label || r.value }; const m = r.meta || {};
    out.set(r.value, { ...d, label: r.label || d.label, agm: m.agm || d.agm, sb: m.sb ?? d.sb, ae: m.ae ?? d.ae, off: r.active === false }); }
  return [...out.values()].filter(w => !w.off);
}
const BR = { "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Safari/537.36", "Accept": "*/*" };
async function upsertRates(rows: any[]) {
  const seen = new Map<string, any>(); for (const r of rows) seen.set(r.kind + "|" + r.key, r);
  const list = [...seen.values()];
  for (let i = 0; i < list.length; i += 500) { const { error } = await db.from("market_rates").upsert(list.slice(i, i + 500)); if (error) throw error; }
  return list.length;
}
const isoDate = (s: string) => { s = String(s || "").trim(); let m = s.match(/^(\d{4})-(\d{2})-(\d{2})/); if (m) return `${m[1]}-${m[2]}-${m[3]}`;
  m = s.match(/^(\d{1,2})[\/\-.](\d{1,2})[\/\-.](\d{4})/); if (m) return `${m[3]}-${m[2].padStart(2, "0")}-${m[1].padStart(2, "0")}`;
  m = s.match(/^(\d{1,2})[\s\-]([A-Za-z]{3})[a-z]*[\s\-,]+(\d{4})/); const mi = m ? "janfebmaraprmayjunjulaugsepoctnovdec".indexOf(m[2].toLowerCase()) / 3 : -1;
  if (m && mi >= 0) return `${m[3]}-${String(mi + 1).padStart(2, "0")}-${m[1].padStart(2, "0")}`;
  const t = Date.parse(s); return isNaN(t) ? null : new Date(t + 6 * 3600e3).toISOString().slice(0, 10); };
// Agmarknet quotes ₹ per quintal for most goods, ₹ per 1000 nuts for coconut
function perUnit(price: number, unit: string) {
  const u = (unit || "").toLowerCase();
  if (/quintal/.test(u) || !u) return { v: r2(price / 100), unit: "₹/kg" };
  if (/1000|thousand/.test(u)) return { v: r2(price / 1000), unit: "₹/nut" };
  if (/100\s*no/.test(u)) return { v: r2(price / 100), unit: "₹/nut" };
  if (/kg/.test(u)) return { v: r2(price), unit: "₹/kg" };
  return { v: r2(price), unit: "₹ " + unit };
}

// 1. Agmarknet 2.0 direct API. NOT USED: since Dec 2026 it asks for a captcha (TOKEN_OR_CAPTCHA_REQUIRED). Kept for reference.
async function fetchAgmarknet(day: string, watch: any[]) {
  let n = 0; const errors: string[] = []; const all: any[] = [];
  const jobs = watch.filter(w => w.agm?.id).flatMap(w => (w.agm.states?.length ? w.agm.states : [100000]).map((st: number) => ({ w, st })));
  for (const { w, st } of jobs) {
    try {
      const body = { from_date: addDays(day, -4), to_date: day, data_type: "100004", group: String(w.agm.group), commodity: String(w.agm.id),
        state: JSON.stringify([st]), district: "[100001]", market: "[100002]", grade: "[100003]", variety: "[100007]", page: "1", limit: "1000" };
      const r = await fetch("https://api.agmarknet.gov.in/v1/daily-price-arrival/report", { method: "POST", headers: { ...BR, Accept: "application/json", "Content-Type": "application/json", Origin: "https://agmarknet.gov.in", Referer: "https://agmarknet.gov.in/" }, body: JSON.stringify(body), signal: AbortSignal.timeout(30000) });
      if (r.status === 404) continue;
      if (!r.ok) throw new Error(`HTTP ${r.status} ${(await r.text()).replace(/\s+/g, " ").slice(0, 300)}`);
      const j = await r.json(); const rec = j?.data?.records?.[0]; const data = Array.isArray(rec?.data) ? rec.data : [];
      const latest = new Map<string, any>();
      for (const x of data) {
        const price = +(x.model_price ?? x.modal_price ?? 0); if (!(price > 0)) continue;
        const k = `${x.market_name}|${x.variety_name || ""}|${x.grade_name || ""}`; const d = isoDate(x.arrival_date) || day;
        const prev = latest.get(k); if (!prev || prev._d < d) latest.set(k, { ...x, _d: d, _p: price });
      }
      for (const x of latest.values()) {
        const u = perUnit(x._p, x.unit_name_price); const lo = perUnit(+x.min_price || x._p, x.unit_name_price).v, hi = perUnit(+x.max_price || x._p, x.unit_name_price).v;
        all.push({ day, kind: "price", key: `IN|agm|${w.value}|${x.market_name}|${x.variety_name || ""}|${x.grade_name || ""}`,
          label: `${w.label}${x.variety_name && !/other|all/i.test(x.variety_name) ? " " + x.variety_name : ""} · ${x.market_name}, ${x.state_name}`, value: u.v, unit: u.unit,
          meta: { watch: w.value, wlabel: w.label, region: "IN", feed: "agmarknet", commodity: x.cmdt_name, variety: x.variety_name, grade: x.grade_name, market: x.market_name, district: x.district_name, state: x.state_name, min: lo, max: hi, arrival: x._d },
          source: "Agmarknet (Govt of India)", url: "https://agmarknet.gov.in" });
      }
    } catch (e) { errors.push(`${w.value}/${st}: ${String((e as Error).message).slice(0, 320)}`); }
  }
  if (all.length) n = await upsertRates(all);
  return { rows: n, errors };
}

// 1b. Agmarknet mandi prices through data.gov.in (needs the free DATA_GOV_IN_KEY secret; run from Mumbai, data.gov.in refuses Tokyo)
async function fetchDataGov(day: string, watch: any[]) {
  const key = (Deno.env.get("DATA_GOV_IN_KEY") || "").trim();
  if (!/^[0-9a-f]{40,}$/i.test(key)) return { skipped: "Add a valid DATA_GOV_IN_KEY secret (free from data.gov.in) for Agmarknet mandi prices" };
  let n = 0; const errors: string[] = [];
  for (const w of watch.filter(w => w.agm)) {
    const commodity = w.value;
    try {
      const u = new URL("https://api.data.gov.in/resource/9ef84268-d588-465a-a308-a864a43d0070");
      u.searchParams.set("api-key", key); u.searchParams.set("format", "json"); u.searchParams.set("limit", "300"); u.searchParams.set("filters[commodity]", commodity);
      const j = await getJSON(u.toString());
      const rows = (j.records || []).filter((x: any) => +x.modal_price > 0).map((x: any) => ({ day, kind: "price", key: `IN|agm|${w.value}|${x.market}|${x.variety || ""}|${x.grade || ""}`,
        label: `${w.label}${x.variety && x.variety !== "Other" ? " " + x.variety : ""} · ${x.market}, ${x.state}`, value: r2(+x.modal_price / 100), unit: "₹/kg",
        meta: { watch: w.value, wlabel: w.label, region: "IN", feed: "data.gov.in", commodity, variety: x.variety, market: x.market, district: x.district, state: x.state, min: r2(+x.min_price / 100), max: r2(+x.max_price / 100), arrival: isoDate(x.arrival_date) },
        source: "Agmarknet via data.gov.in", url: "https://agmarknet.gov.in" }));
      if (rows.length) n += await upsertRates(rows);
    } catch (e) { errors.push(`${commodity}: ${String((e as Error).message).split(key).join("***").replace(/https?:\/\/\S+/g, "data.gov.in")}`); }
  }
  return { rows: n, errors };
}

// 2. Spices Board of India: current market price table (Kochi and other auction centres)
async function fetchSpicesBoard(day: string, watch: any[]) {
  const html = await (await fetch("https://indianspices.com/marketing/price/domestic/current-market-price.html", { headers: BR, signal: AbortSignal.timeout(30000) }).then(r => { if (!r.ok) throw new Error(`HTTP ${r.status}`); return r; })).text();
  const cell = (c: string) => decode(c).replace(/\s+/g, " ").trim();
  const rows: any[] = [];
  for (const tr of html.split(/<tr[\s>]/i).slice(1)) {
    const tds = [...tr.split(/<\/tr>/i)[0].matchAll(/<td[^>]*>([\s\S]*?)<\/td>/gi)].map(m => cell(m[1]));
    if (tds.length < 7) continue;
    const date = isoDate(tds[0]); const avg = +String(tds[tds.length - 1]).replace(/[^0-9.]/g, ""); if (!date || !(avg > 0)) continue;
    const [, spice, market, state, grade] = tds;
    const w = watch.find(w => w.sb && new RegExp(w.sb, "i").test(spice));
    const lo = +String(tds[tds.length - 3]).replace(/[^0-9.]/g, "") || avg, hi = +String(tds[tds.length - 2]).replace(/[^0-9.]/g, "") || avg;
    rows.push({ day, kind: "price", key: `IN|sb|${spice}|${market}|${grade}`, label: `${spice}${grade && grade !== "-" ? " " + grade : ""} · ${market}`, value: r2(avg), unit: "₹/kg",
      meta: { watch: w?.value || spice, wlabel: w?.label || spice, region: "IN", feed: "spicesboard", commodity: spice, grade, market, state, min: lo, max: hi, arrival: date },
      source: "Spices Board India", url: "https://indianspices.com/marketing/price/domestic/current-market-price.html" });
  }
  return { rows: rows.length ? await upsertRates(rows) : 0 };
}

// 3. Dubai: Al Aweer Central Fruit & Vegetable Market, indicative wholesale AED/kg (alaweerprices.com daily CSV)
async function fetchDubai(day: string, watch: any[]) {
  const csv = await getText("https://alaweerprices.com/api/price-list.csv");
  const fx = await db.from("market_rates").select("value").eq("kind", "fx").eq("key", "AED").order("day", { ascending: false }).limit(1);
  const inrPerAed = +(fx.data?.[0]?.value || 0);
  const parse = (line: string) => { const out: string[] = []; let cur = "", q = false; for (const ch of line) { if (ch === '"') q = !q; else if (ch === "," && !q) { out.push(cur); cur = ""; } else cur += ch; } out.push(cur); return out.map(s => s.trim()); };
  const lines = csv.split(/\r?\n/).filter(Boolean); const head = parse(lines[0]).map(h => h.toLowerCase());
  const ix = (re: RegExp) => head.findIndex(h => re.test(h));
  const iName = ix(/commodity|item|product/), iOrigin = ix(/origin/), iShip = ix(/shipment/), iPack = ix(/pack/), iPrice = ix(/aed/);
  if (iName < 0 || iPrice < 0) throw new Error("Al Aweer list changed format: " + lines[0].slice(0, 120));
  const rows: any[] = [];
  for (const l of lines.slice(1)) {
    const c = parse(l); const name = c[iName]; const v = +String(c[iPrice]).replace(/[^0-9.]/g, ""); if (!name || !(v > 0)) continue;
    const w = watch.find(w => w.ae && new RegExp(w.ae, "i").test(name)); if (!w) continue;
    const origin = iOrigin >= 0 ? c[iOrigin] : "";
    rows.push({ day, kind: "price", key: `AE|aweer|${name}|${origin}`, label: `${name}${origin ? " · " + origin + " origin" : ""}`, value: r2(v), unit: "AED/kg",
      meta: { watch: w.value, wlabel: w.label, region: "AE", feed: "alaweer", commodity: name, origin, shipment: iShip >= 0 ? c[iShip] : null, packing: iPack >= 0 ? c[iPack] : null, market: "Al Aweer, Dubai", inr: inrPerAed ? r2(v * inrPerAed) : null },
      source: "Al Aweer market, Dubai (alaweerprices.com)", url: "https://alaweerprices.com" });
  }
  return { rows: rows.length ? await upsertRates(rows) : 0 };
}

async function fetchPrices(day: string, watchRows: any[]) {
  const watch = watchList(watchRows); const out: Record<string, any> = {};
  const jobs: [string, () => Promise<any>][] = [["india_datagov", () => fetchDataGov(day, watch)], ["india_spicesboard", () => fetchSpicesBoard(day, watch)], ["dubai_alaweer", () => fetchDubai(day, watch)]];
  const errors: string[] = []; let rows = 0;
  await Promise.all(jobs.map(async ([k, f]) => { try { out[k] = await f(); rows += out[k].rows || 0; for (const e of out[k].errors || []) errors.push(`${k} ${e}`); } catch (e) { out[k] = { error: String((e as Error).message).slice(0, 200) }; errors.push(`${k}: ${out[k].error}`); } }));
  return { rows, errors, region: Deno.env.get("SB_REGION") || null, ...out };
}

async function fetchNews(day: string, feeds: any[], keywords: string[]) {
  let n = 0; const errors: string[] = []; const since = Date.now() - 7 * 864e5;
  for (const f of feeds) {
    const url = f.meta?.url; if (!url) continue;
    try {
      const xml = await getText(url);
      const items = xml.split(/<item[\s>]/i).slice(1).map(x => x.split(/<\/item>/i)[0]);
      const rows = [];
      for (const it of items.slice(0, 60)) {
        const title = tag(it, "title"), link = tag(it, "link") || tag(it, "guid"), pub = Date.parse(tag(it, "pubDate")) || Date.now();
        if (!title || pub < since) continue;
        const hay = (title + " " + tag(it, "description")).toLowerCase();
        const hit = keywords.find(k => hay.includes(k));
        if (keywords.length && !hit) continue;
        rows.push({ id: await sha1(link || title), day: istDay(new Date(pub)), title: title.slice(0, 300), link: /^https?:\/\//.test(link) ? link : null, source: f.label || f.value, topic: hit || null, published_at: new Date(pub).toISOString() });
      }
      if (rows.length) { const { error } = await db.from("news_items").upsert(rows, { onConflict: "id", ignoreDuplicates: true }); if (error) throw error; n += rows.length; }
    } catch (e) { errors.push(`${f.value}: ${(e as Error).message}`); }
  }
  return { rows: n, errors };
}

async function buildInsights(day: string) {
  const out: any[] = []; const add = (kind: string, ref: string, title: string, body: string, severity = "info", link = "") => out.push({ day, kind, ref, title, body, severity, link: link || null });
  const [enq, fu, buyers, web, rates] = await Promise.all([
    db.from("enquiries").select("id,data,updated_at"), db.from("followups").select("id,data"), db.from("buyers").select("id,data,updated_at"),
    db.from("web_enquiries").select("id,company,name,status,created_at"), db.from("market_rates").select("day,kind,key,label,value,unit,meta").gte("day", addDays(day, -10)),
  ]);
  const E = enq.data || [], F = fu.data || [], B = buyers.data || [], W = web.data || [], R = rates.data || [];
  const closed = ["won", "lost", "paid"]; const open = E.filter(e => !closed.includes(e.data?.stage || "enquiry"));
  // Currency moves vs the last fetched day
  const fxDays = [...new Set(R.filter(r => r.kind === "fx").map(r => r.day))].sort();
  const prevDay = fxDays.filter(d => d < day).pop();
  for (const r of R.filter(r => r.kind === "fx" && r.day === day)) {
    const p = R.find(x => x.kind === "fx" && x.key === r.key && x.day === prevDay); if (!p) continue;
    const ch = pct(+r.value, +p.value); if (Math.abs(ch) < 0.5) continue;
    const hit = open.filter(e => (e.data?.currency || "USD") === r.key).length;
    add("fx_move", r.key, `${r.key} ${ch > 0 ? "up" : "down"} ${Math.abs(ch).toFixed(1)}% against the rupee`, `Now ₹${(+r.value).toFixed(2)} per ${r.key} (was ₹${(+p.value).toFixed(2)}).${hit ? ` Re-check the price on ${hit} open ${r.key} enquir${hit > 1 ? "ies" : "y"}.` : ""}`, ch > 0 ? "good" : "warn", "#enquiries");
  }
  // Mandi price moves: average of today's markets vs ~7 days back
  const PR = R.filter(r => r.kind === "price" && (r.unit || "₹/kg") === "₹/kg" && (r.meta?.region || "IN") === "IN");
  const watchKeys = [...new Set(PR.map(r => r.meta?.watch))].filter(Boolean);
  for (const w of watchKeys) {
    const avg = (d: string) => { const xs = PR.filter(r => r.meta?.watch === w && r.day === d).map(r => +r.value); return xs.length ? xs.reduce((a, b) => a + b, 0) / xs.length : 0; };
    const days = [...new Set(PR.filter(r => r.meta?.watch === w).map(r => r.day))].sort();
    const wl = PR.find(r => r.meta?.watch === w)?.meta?.wlabel || w;
    const base = days.filter(d => d <= addDays(day, -5))[0] || days.filter(d => d < day).pop(); if (!base) continue;
    const now = avg(day), then = avg(base); const ch = pct(now, then); if (!now || Math.abs(ch) < 5) continue;
    add("price_move", w, `${wl} India price ${ch > 0 ? "up" : "down"} ${Math.abs(ch).toFixed(0)}% since ${base}`, `Average ₹${now.toFixed(0)}/kg across reporting markets (was ₹${then.toFixed(0)}/kg). ${ch > 0 ? "Lock supplier prices for confirmed orders and review FOB quotes." : "A good moment to buy stock or sharpen quotes."}`, ch > 0 ? "warn" : "good", "#insights");
  }
  // Follow-ups overdue / due today
  const due = F.filter(f => f.data?.status !== "Done" && f.data?.due);
  const over = due.filter(f => f.data.due < day), today = due.filter(f => f.data.due === day);
  if (over.length) add("followups_overdue", "", `${over.length} follow-up${over.length > 1 ? "s are" : " is"} overdue`, over.slice(0, 3).map(f => f.data.action).filter(Boolean).join(" · "), "bad", "#followups");
  if (today.length) add("followups_today", "", `${today.length} follow-up${today.length > 1 ? "s" : ""} due today`, today.slice(0, 3).map(f => f.data.action).filter(Boolean).join(" · "), "info", "#followups");
  // Quotes with no movement for a week
  for (const e of open.filter(e => ["quote", "nego"].includes(e.data?.stage) && e.updated_at && e.updated_at.slice(0, 10) <= addDays(day, -7)).slice(0, 5))
    add("chase_quote", e.id, `Chase: ${e.data?.title || "quoted enquiry"}`, `No change since ${e.updated_at.slice(0, 10)}. Send a short follow-up or a revised price.`, "warn", "#enquiries");
  // New website enquiries waiting more than a day
  const waiting = W.filter(w => w.status === "new" && w.created_at.slice(0, 10) < day);
  if (waiting.length) add("web_waiting", "", `${waiting.length} website enquir${waiting.length > 1 ? "ies" : "y"} not answered yet`, waiting.slice(0, 3).map(w => w.company || w.name).filter(Boolean).join(" · "), "bad", "#inbox");
  // Leads going cold
  const cold = B.filter(b => ["Lead", "Contacted"].includes(b.data?.status) && b.updated_at && b.updated_at.slice(0, 10) <= addDays(day, -14));
  if (cold.length) add("cold_leads", "", `${cold.length} buyer lead${cold.length > 1 ? "s" : ""} not touched in 2 weeks`, cold.slice(0, 3).map(b => b.data?.company).filter(Boolean).join(" · "), "info", "#buyers");
  // Export plan, samples and certificates (v1.7 tables; skipped if not set up yet)
  const [ms, smp, certs] = await Promise.all([db.from("milestones").select("id,data"), db.from("samples").select("id,data"), db.from("certificates").select("id,data")]);
  const M = ms.data || [], SM = smp.data || [], C = certs.data || [];
  const msOpen = M.filter(m => !["Done", "Skipped"].includes(m.data?.status));
  const late = msOpen.filter(m => m.data?.due && m.data.due < day);
  if (late.length) add("plan_late", "", `${late.length} plan step${late.length > 1 ? "s are" : " is"} late`, late.slice(0, 3).map(m => m.data.title).filter(Boolean).join(" · "), "bad", "#plan");
  for (const g of msOpen.filter(m => (m.data?.gate === true || m.data?.gate === "true") && m.data?.due)) {
    const left = Math.round((Date.parse(g.data.due) - Date.parse(day)) / 864e5);
    if (left >= 0 && left <= 14) add("plan_gate", g.id, `${left} day${left === 1 ? "" : "s"} to the go / no-go gate`, `${g.data.title}. Everything after it moves if it slips.`, left <= 5 ? "bad" : "warn", "#plan");
  }
  const chase = SM.filter(x => x.data?.direction !== "In" && ["Sent", "Delivered"].includes(x.data?.status) && ((x.data?.feedbackDue && x.data.feedbackDue <= day) || (!x.data?.feedbackDue && x.data?.sentOn && x.data.sentOn <= addDays(day, -7))));
  if (chase.length) add("sample_chase", "", `${chase.length} sample${chase.length > 1 ? "s" : ""} waiting for buyer feedback`, "Ask for a verdict and log it on the sample.", "warn", "#samples");
  const exp = C.filter(c => c.data?.expiresOn && c.data.expiresOn <= addDays(day, 60) && c.data?.status !== "Not needed");
  for (const c of exp.slice(0, 5)) add("cert_expiry", c.id, `${c.data.name} ${c.data.expiresOn < day ? "has expired" : "expires " + c.data.expiresOn}`, "Start the renewal now so shipments are not held up.", c.data.expiresOn < day ? "bad" : "warn", "#certificates");
  const todo = C.filter(c => ["To apply", "To check"].includes(c.data?.status));
  if (todo.length) add("cert_todo", "", `${todo.length} registration${todo.length > 1 ? "s" : ""} still to sort out`, todo.slice(0, 4).map(c => c.data.name).join(" · "), "info", "#certificates");
  // Replace today's automatic suggestions, keeping the ones people already ticked
  const { data: ticked } = await db.from("insights").select("kind,ref").eq("day", day).not("done_at", "is", null);
  const keep = new Set((ticked || []).map(t => t.kind + "|" + t.ref));
  await db.from("insights").delete().eq("day", day).is("done_at", null);
  const fresh = out.filter(o => !keep.has(o.kind + "|" + o.ref));
  if (fresh.length) { const { error } = await db.from("insights").upsert(fresh, { onConflict: "day,kind,ref" }); if (error) throw error; }
  return fresh.length;
}

Deno.serve(async req => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  const day = istDay();
  // At most one run every 15 minutes, whoever calls
  const { data: last } = await db.from("feed_runs").select("started_at,report").order("id", { ascending: false }).limit(1);
  if (last?.[0] && Date.now() - Date.parse(last[0].started_at) < 15 * 60e3)
    return new Response(JSON.stringify({ ok: true, throttled: true, last_run: last[0].started_at }), { headers: { ...CORS, "Content-Type": "application/json" } });
  const { data: run } = await db.from("feed_runs").insert({ report: { day, status: "running" } }).select("id").single();
  const report: Record<string, unknown> = { day };
  let ok = true;
  try {
    const L = await lookups();
    for (const [name, job] of [["fx", () => fetchFx(day, L.currencies)], ["prices", () => fetchPrices(day, L.watch)], ["news", () => fetchNews(day, L.feeds, L.keywords)], ["insights", () => buildInsights(day)]] as const) {
      try { report[name] = await job(); } catch (e) { ok = false; report[name] = { error: (e as Error).message }; }
    }
  } catch (e) { ok = false; report.error = (e as Error).message; }
  await db.from("feed_runs").update({ finished_at: new Date().toISOString(), ok, report }).eq("id", run?.id);
  return new Response(JSON.stringify({ ok, report }), { headers: { ...CORS, "Content-Type": "application/json" } });
});
