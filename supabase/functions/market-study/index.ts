// Alcanza Trade Desk: daily market study.
// Runs after the daily feed (pg_cron, see 14-market-study.sql). For every watched product it compares India and
// Dubai prices, trends, the India-to-Dubai landed cost, news and the pipeline, and writes one "daily" record into
// the studies table with concrete suggestions. If the ANTHROPIC_API_KEY secret is set, Claude also writes a short
// analyst view from the same numbers; without it the rule-based study still runs.
import { createClient } from "jsr:@supabase/supabase-js@2";
import Anthropic from "npm:@anthropic-ai/sdk@1.21.0";
import { betaZodOutputFormat } from "npm:@anthropic-ai/sdk@1.21.0/helpers/beta/zod";
import { z } from "npm:zod@3.25.76/v4";

const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });
const CORS = { "Access-Control-Allow-Origin": "*", "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-region" };
const istDay = (d = new Date()) => new Date(d.getTime() + 5.5 * 3600e3).toISOString().slice(0, 10);
const addDays = (day: string, n: number) => { const d = new Date(day + "T00:00:00Z"); d.setUTCDate(d.getUTCDate() + n); return d.toISOString().slice(0, 10); };
const r0 = (n: number) => Math.round(n), r1 = (n: number) => Math.round(n * 10) / 10;
const pct = (a: number, b: number) => (a && b ? ((a - b) / b) * 100 : null);
const mean = (xs: number[]) => (xs.length ? xs.reduce((a, b) => a + b, 0) / xs.length : 0);
const fmtPct = (n: number | null) => (n == null ? "–" : `${n > 0 ? "+" : ""}${r1(n)}%`);
const inr = (n: number) => "₹" + Math.round(n).toLocaleString("en-IN");

async function allPrices(since: string) {
  const out: any[] = [];
  for (let i = 0; i < 20; i++) {
    const { data, error } = await db.from("market_rates").select("day,kind,key,label,value,unit,meta,source").eq("kind", "price").gte("day", since).order("day").order("key").range(i * 1000, i * 1000 + 999);
    if (error) throw error; out.push(...(data || [])); if ((data || []).length < 1000) break;
  }
  return out;
}

// Daily average per product, region and unit (coconut per nut is turned into per kg with kgPerNut)
function series(P: any[], watch: string, region: "IN" | "AE", kgPerNut: number) {
  const by: Record<string, number[]> = {};
  for (const r of P) {
    if ((r.meta?.watch || "") !== watch || (r.meta?.region || "IN") !== region) continue;
    let v = +r.value; const u = r.unit || "";
    if (/nut/.test(u)) v = v / kgPerNut; else if (!/kg/.test(u)) continue;
    (by[r.day] = by[r.day] || []).push(v);
  }
  return Object.entries(by).sort().map(([d, xs]) => ({ day: d, v: mean(xs), n: xs.length }));
}
function stats(s: { day: string; v: number; n: number }[], day: string) {
  const upto = s.filter(x => x.day <= day); const last = upto[upto.length - 1]; if (!last) return null;
  const at = (n: number) => upto.filter(x => x.day <= addDays(last.day, -n)).pop();
  const w = at(7), m = at(28); const last30 = upto.filter(x => x.day >= addDays(last.day, -30)).map(x => x.v);
  const lo = Math.min(...last30), hi = Math.max(...last30);
  return { day: last.day, now: last.v, quotes: last.n, ch7: w ? pct(last.v, w.v) : null, ch30: m ? pct(last.v, m.v) : null, lo30: lo, hi30: hi, pos30: hi > lo ? (last.v - lo) / (hi - lo) : null, days: upto.length };
}

// Rough India-to-Dubai landed cost per kg from the team's shipping-tool defaults (Settings > tools)
function landedPerKg(buyInr: number, T: any, usdInr: number) {
  const qtyKg = (+T.qty || 14) * 1000;
  const fixed = (+T.inland || 0) + (+T.cha || 0) + (+T.docs || 0) + (+T.lab || 0) + (+T.dClear || 0);
  const goods = buyInr * (1 + (+T.loss || 0) / 100) + (+T.pack || 0) + (+T.clean || 0);
  const fob = goods + fixed / qtyKg;
  const cif = fob + ((+T.frt || 0) * usdInr) / qtyKg + fob * ((+T.insr || 0) / 100);
  const duty = cif * ((+T.dDuty || 5) / 100);
  return { fob, cif, landed: cif + duty };
}

const KEYWORDS: Record<string, string[]> = {
  "Black pepper": ["pepper"], "Dry Chillies": ["chilli", "chili", "teja", "guntur"], "Coconut": ["coconut", "copra"], "Copra": ["copra", "coconut"],
  "Cashewnuts": ["cashew"], "Onion": ["onion"], "Cardamoms": ["cardamom"], "Turmeric": ["turmeric"], "Ginger(Dry)": ["ginger"], "Garlic": ["garlic"],
};

const AiSchema = z.object({
  summary: z.string(),
  products: z.array(z.object({ product: z.string(), view: z.string(), action: z.string(), timing: z.string(), confidence: z.enum(["Low", "Medium", "High"]) })),
  actions: z.array(z.string()),
  risks: z.array(z.string()),
  outlook: z.string(),
});

async function claudeView(facts: unknown) {
  const key = (Deno.env.get("ANTHROPIC_API_KEY") || "").trim(); if (!key) return { skipped: "no ANTHROPIC_API_KEY secret" };
  const client = new Anthropic({ apiKey: key, timeout: 120_000 });
  const res = await client.beta.messages.parse({
    model: "claude-opus-5-5",
    max_tokens: 16000,
    betas: ["server-side-fallback-2026-07-01"],
    fallbacks: "default",
    output_config: { effort: "medium", format: betaZodOutputFormat(AiSchema) },
    system: "You are the trade analyst for Alcanza Global Exim, a small exporter based in Kerala, India, with an office in Dubai. It exports black pepper, dry red chilli (Teja S17), semi-husked coconut, cashew and onion to the UAE and the Gulf, and distributes locally in Kerala. Work only from the numbers and headlines you are given. Say plainly when data is missing or thin. Give concrete, practical moves (buy, hold, quote, push offers to a market, wait) with timing. Keep every field short: the summary at most 3 sentences, each product view and action at most 2 sentences, at most 5 actions and 4 risks. Prices are ₹/kg unless stated.",
    messages: [{ role: "user", content: "Today's facts as JSON:\n" + JSON.stringify(facts) }],
  });
  if (res.stop_reason === "refusal" || !res.parsed_output) return { error: "no analysis returned (" + res.stop_reason + ")" };
  return { ok: true, model: res.model, ...res.parsed_output };
}

async function run(day: string) {
  const since = addDays(day, -40);
  const [P, fx, set, look, enq, news] = await Promise.all([
    allPrices(since),
    db.from("market_rates").select("key,value,day").eq("kind", "fx").in("key", ["USD", "AED"]).order("day", { ascending: false }).limit(10),
    db.from("app_settings").select("key,value").in("key", ["tool_defaults", "study"]),
    db.from("lookups").select("value,label,sort,active").eq("list", "price_watch"),
    db.from("enquiries").select("id,data"),
    db.from("news_items").select("title,source,link,day").gte("day", addDays(day, -7)).order("day", { ascending: false }).limit(300),
  ]);
  const rate = (k: string) => +((fx.data || []).find(r => r.key === k)?.value || 0);
  const usd = rate("USD") || 90, aed = rate("AED") || 24.5;
  const S = Object.fromEntries((set.data || []).map(r => [r.key, r.value || {}]));
  const T = S.tool_defaults || {}, cfg = S.study || {};
  const kgPerNut = +cfg.kgPerNut || 0.52, window = +cfg.exportWindowPct || 15, moveAlert = +cfg.moveAlertPct || 5;
  const labels: Record<string, string> = {}; const order: Record<string, number> = {}; const off = new Set<string>();
  (look.data || []).forEach(l => { labels[l.value] = l.label || l.value; order[l.value] = l.sort ?? 50; if (l.active === false) off.add(l.value); });
  P.forEach(r => { const w = r.meta?.watch; if (w && !labels[w]) labels[w] = r.meta?.wlabel || w; });
  const watches = [...new Set([...Object.keys(labels)])].filter(w => !off.has(w)).sort((a, b) => (order[a] ?? 50) - (order[b] ?? 50));
  const openEnq = (enq.data || []).map(e => e.data || {}).filter(e => !["won", "lost", "paid"].includes(e.stage || "enquiry"));
  const N = news.data || [];

  const products: any[] = []; const allActions: { text: string; weight: number }[] = []; const risks: string[] = [];
  for (const w of watches) {
    const label = labels[w] || w;
    const ind = stats(series(P, w, "IN", kgPerNut), day), dxb = stats(series(P, w, "AE", kgPerNut), day);
    if (!ind && !dxb) continue;
    const kw = KEYWORDS[w] || [label.toLowerCase().split(/[\s(]/)[0]];
    const hits = N.filter(n => kw.some(k => n.title.toLowerCase().includes(k))).slice(0, 4).map(n => ({ title: n.title, source: n.source, link: n.link, day: n.day }));
    const deals = openEnq.filter(e => kw.some(k => JSON.stringify([e.title, e.product, e.notes]).toLowerCase().includes(k)));
    const sug: { text: string; tone: string; weight: number }[] = []; const signals: string[] = []; let score = 5;
    let lc: any = null, spread: number | null = null;
    if (ind) {
      signals.push(`India ${inr(ind.now)}/kg (${ind.quotes} quote${ind.quotes > 1 ? "s" : ""}), 7 days ${fmtPct(ind.ch7)}, 30 days ${fmtPct(ind.ch30)}`);
      if (ind.ch7 != null && ind.ch7 <= -moveAlert || (ind.pos30 != null && ind.pos30 <= 0.25 && ind.days >= 10)) { sug.push({ text: `Buy or lock supplier stock for ${label}: India price is ${ind.ch7 != null && ind.ch7 < 0 ? "down " + fmtPct(ind.ch7) + " this week" : "near its 30-day low"} at ${inr(ind.now)}/kg.`, tone: "good", weight: 3 }); score += 1; }
      if (ind.ch7 != null && ind.ch7 >= moveAlert) { sug.push({ text: `${label} India price is up ${fmtPct(ind.ch7)} this week. Keep quote validity short (3 days) and lock supplier prices before confirming orders.`, tone: "warn", weight: 3 }); risks.push(`${label} buying price rising fast (${fmtPct(ind.ch7)} in 7 days).`); }
      lc = landedPerKg(ind.now, T, usd);
    }
    if (dxb) {
      signals.push(`Dubai wholesale AED ${dxb.now.toFixed(2)}/kg ≈ ${inr(dxb.now * aed)}/kg, 7 days ${fmtPct(dxb.ch7)}`);
      if (dxb.ch7 != null && dxb.ch7 >= 8) { sug.push({ text: `Dubai ${label} prices are up ${fmtPct(dxb.ch7)} this week. Good moment to push offers to UAE wholesalers.`, tone: "good", weight: 2 }); score += 1; }
      if (dxb.ch7 != null && dxb.ch7 <= -8) { sug.push({ text: `Dubai ${label} prices fell ${fmtPct(dxb.ch7)} this week. Hold new UAE shipments until they recover.`, tone: "warn", weight: 2 }); score -= 1; }
    }
    if (lc && dxb) {
      const dInr = dxb.now * aed; spread = pct(dInr, lc.landed);
      signals.push(`Landed in Dubai about ${inr(lc.landed)}/kg (FOB ${inr(lc.fob)}), so the gap to Dubai wholesale is ${fmtPct(spread)}`);
      if (spread != null && spread >= window) { sug.push({ text: `Export window open for ${label} to Dubai: wholesale ${inr(dInr)}/kg against about ${inr(lc.landed)}/kg landed (${fmtPct(spread)}). Send offers to UAE buyers this week.`, tone: "good", weight: 5 }); score += 3; }
      else if (spread != null && spread >= 0) { sug.push({ text: `${label} to Dubai is thin: only ${fmtPct(spread)} over landed cost. Sell only on firm orders, or target buyers who pay above wholesale.`, tone: "info", weight: 1 }); }
      else if (spread != null) { sug.push({ text: `${label} doesn't pay to Dubai today: landed cost ${inr(lc.landed)}/kg is above wholesale ${inr(dInr)}/kg. Sell in India or look at other markets.`, tone: "bad", weight: 2 }); score -= 2; }
    } else if (ind && !dxb) signals.push("No free Dubai price for this product yet.");
    else if (dxb && !ind) signals.push("No India price yet (needs the data.gov.in key for mandi prices).");
    if (deals.length) { sug.push({ text: `${deals.length} open enquir${deals.length > 1 ? "ies" : "y"} for ${label}: re-check their prices against today's ${ind ? inr(ind.now) + "/kg India" : "market"} rate.`, tone: "info", weight: 2 }); }
    if (hits.length) signals.push(`${hits.length} news item${hits.length > 1 ? "s" : ""} this week`);
    score = Math.max(1, Math.min(10, score));
    products.push({ watch: w, label, india: ind && { ...ind, now: r0(ind.now), lo30: r0(ind.lo30), hi30: r0(ind.hi30) }, dubai: dxb && { ...dxb, nowAed: Math.round(dxb.now * 100) / 100, nowInr: r0(dxb.now * aed) }, landed: lc && { fob: r0(lc.fob), cif: r0(lc.cif), landed: r0(lc.landed) }, spread: spread == null ? null : r1(spread), signals, suggestions: sug.sort((a, b) => b.weight - a.weight), score, news: hits, openDeals: deals.length });
    sug.forEach(s => allActions.push({ text: s.text, weight: s.weight + (s.tone === "good" ? 1 : 0) }));
  }
  const missing = watches.filter(w => !products.some(p => p.watch === w)).map(w => labels[w] || w);
  const actions = allActions.sort((a, b) => b.weight - a.weight).map(a => a.text).slice(0, 6);
  const best = products.filter(p => p.spread != null).sort((a, b) => b.spread - a.spread)[0];
  const summary = products.length
    ? `${products.length} product${products.length > 1 ? "s" : ""} with live prices today.${best ? ` Best India-to-Dubai gap: ${best.label} at ${fmtPct(best.spread)} over landed cost.` : ""} ${actions[0] || "No strong signal today: prices are steady."}`
    : "No prices were fetched in the last weeks, so there is nothing to study yet.";
  if (missing.length) risks.push(`No price data for ${missing.join(", ")}. Add the data.gov.in key for India mandi prices.`);

  const facts = { day, fx: { inrPerUsd: usd, inrPerAed: aed }, assumptions: { containerMT: +T.qty || 14, freightUsd: +T.frt || 0, uaeDutyPct: +T.dDuty || 5, kgPerCoconut: kgPerNut }, products: products.map(p => ({ product: p.label, india: p.india, dubai: p.dubai, landedInDubai: p.landed, gapPct: p.spread, openEnquiries: p.openDeals, news: p.news.map((n: any) => n.title) })), missingPrices: missing, otherHeadlines: N.slice(0, 15).map(n => n.title) };
  let ai: any = null;
  try { ai = await claudeView(facts); } catch (e) { ai = { error: String((e as Error).message).slice(0, 200) }; }
  const hasAi = ai && ai.ok;

  const rec = {
    kind: "daily", day, title: `Daily market study · ${new Date(day + "T00:00:00Z").toLocaleDateString("en-GB", { day: "numeric", month: "short", year: "numeric", timeZone: "UTC" })}`,
    product: "All watched products", market: "India and Dubai", method: hasAi ? "daily+claude" : "daily",
    summary: hasAi ? ai.summary : summary, ruleSummary: summary,
    pricing: products.map(p => `${p.label}: ${p.signals.join("; ")}`).join("\n"),
    opportunities: products.flatMap(p => p.suggestions.filter((s: any) => s.tone === "good").map((s: any) => s.text)).slice(0, 8),
    actions: hasAi ? ai.actions.slice(0, 6) : actions, risks: (hasAi ? [...ai.risks, ...risks] : risks).slice(0, 6).join("\n"),
    outlook: hasAi ? ai.outlook : "", products, ai: hasAi ? { model: ai.model, products: ai.products } : (ai?.error ? { error: ai.error } : null),
    score: products.length ? Math.round(mean(products.map(p => p.score))) : "", confidence: products.length >= 3 ? "Medium" : "Low",
    assumptions: facts.assumptions, fx: facts.fx, generatedAt: new Date().toISOString(),
  };
  const { error } = await db.from("studies").upsert({ id: `daily-${day}`, data: rec, updated_at: new Date().toISOString() }); if (error) throw error;
  // Keep 90 days of daily studies
  const old = await db.from("studies").select("id").like("id", "daily-%").lt("id", `daily-${addDays(day, -90)}`);
  if ((old.data || []).length) await db.from("studies").delete().in("id", old.data!.map(r => r.id));
  return { products: products.length, actions: rec.actions.length, ai: hasAi ? "ok" : (ai?.skipped || ai?.error || "off") };
}

Deno.serve(async req => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  try {
    // At most one study every 30 minutes, whoever calls (the Claude step costs money)
    const day = istDay();
    const { data: cur } = await db.from("studies").select("data").eq("id", `daily-${day}`).maybeSingle();
    const at = Date.parse(cur?.data?.generatedAt || "");
    if (at && Date.now() - at < 30 * 60e3) return new Response(JSON.stringify({ ok: true, throttled: true, generatedAt: cur!.data.generatedAt }), { headers: { ...CORS, "Content-Type": "application/json" } });
    const out = await run(day);
    return new Response(JSON.stringify({ ok: true, ...out }), { headers: { ...CORS, "Content-Type": "application/json" } });
  } catch (e) {
    return new Response(JSON.stringify({ ok: false, error: (e as Error).message }), { status: 500, headers: { ...CORS, "Content-Type": "application/json" } });
  }
});
