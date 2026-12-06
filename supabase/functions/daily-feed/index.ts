// Alcanza Trade Desk: daily feed.
// Every morning (pg_cron, see 06-daily-feed.sql) this fetches currency rates, mandi prices and trade news,
// stores them in market_rates / news_items, and writes the day's suggestions into insights.
// Optional secret: DATA_GOV_IN_KEY (free key from data.gov.in) turns on Agmarknet mandi prices.
import { createClient } from "jsr:@supabase/supabase-js@2";

const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });
const CORS = { "Access-Control-Allow-Origin": "*", "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type" };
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
  return { currencies: by("currency").map(r => r.value), watch: by("price_watch"), feeds: by("news_feed"), keywords: by("news_keyword").map(r => String(r.value).toLowerCase()) };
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

async function fetchPrices(day: string, watch: any[]) {
  const key = (Deno.env.get("DATA_GOV_IN_KEY") || "").trim();
  if (!key) return { skipped: "Add the DATA_GOV_IN_KEY secret to turn on mandi prices" };
  let n = 0; const errors: string[] = [];
  for (const w of watch) {
    const commodity = w.meta?.commodity || w.value;
    try {
      const u = new URL("https://api.data.gov.in/resource/9ef84268-d588-465a-a308-a864a43d0070");
      u.searchParams.set("api-key", key); u.searchParams.set("format", "json"); u.searchParams.set("limit", "200");
      u.searchParams.set("filters[commodity]", commodity); if (w.meta?.state) u.searchParams.set("filters[state]", w.meta.state);
      const j = await getJSON(u.toString());
      const rows = (j.records || []).filter((x: any) => +x.modal_price > 0).map((x: any) => {
        const [dd, mm, yy] = String(x.arrival_date || "").split("/");
        return { day, kind: "price", key: `${commodity}|${x.market}|${x.variety}`, label: `${w.label || commodity}${x.variety && x.variety !== "Other" ? " " + x.variety : ""} · ${x.market}, ${x.state}`, value: r2(+x.modal_price / 100), unit: "₹/kg",
          meta: { watch: w.value, commodity, variety: x.variety, market: x.market, district: x.district, state: x.state, min: r2(+x.min_price / 100), max: r2(+x.max_price / 100), arrival: yy ? `${yy}-${mm}-${dd}` : null }, source: "Agmarknet via data.gov.in", url: "https://agmarknet.gov.in" };
      });
      if (rows.length) { const { error } = await db.from("market_rates").upsert(rows); if (error) throw error; n += rows.length; }
    } catch (e) { errors.push(`${commodity}: ${String((e as Error).message).split(key).join("***").replace(/https?:\/\/\S+/g, "data.gov.in")}`); }
  }
  return { rows: n, errors, key_looks_valid: /^[0-9a-f]{40,}$/i.test(key) };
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
    db.from("web_enquiries").select("id,company,name,status,created_at"), db.from("market_rates").select("day,kind,key,label,value,meta").gte("day", addDays(day, -10)),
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
  const watchKeys = [...new Set(R.filter(r => r.kind === "price").map(r => r.meta?.watch))].filter(Boolean);
  for (const w of watchKeys) {
    const avg = (d: string) => { const xs = R.filter(r => r.kind === "price" && r.meta?.watch === w && r.day === d).map(r => +r.value); return xs.length ? xs.reduce((a, b) => a + b, 0) / xs.length : 0; };
    const days = [...new Set(R.filter(r => r.kind === "price" && r.meta?.watch === w).map(r => r.day))].sort();
    const base = days.filter(d => d <= addDays(day, -5))[0] || days.filter(d => d < day).pop(); if (!base) continue;
    const now = avg(day), then = avg(base); const ch = pct(now, then); if (!now || Math.abs(ch) < 5) continue;
    add("price_move", w, `${w} mandi price ${ch > 0 ? "up" : "down"} ${Math.abs(ch).toFixed(0)}% since ${base}`, `Average ₹${now.toFixed(0)}/kg across reporting markets (was ₹${then.toFixed(0)}/kg). ${ch > 0 ? "Lock supplier prices for confirmed orders and review FOB quotes." : "A good moment to buy stock or sharpen quotes."}`, ch > 0 ? "warn" : "good", "#insights");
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
