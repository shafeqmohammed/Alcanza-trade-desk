// Alcanza Trade Desk: read a bill or receipt (photo or PDF) and return its GST details.
// Called from the app when someone uploads a bill on an expense or a purchase bill. The app then fills the form and
// asks the person to check every field before saving, and cross-checks the bill against what was entered.
// Needs the ANTHROPIC_API_KEY secret (Edge Functions > Secrets). Deploy with verify_jwt on: only signed-in staff can call it.
//
// Body: { data: base64, mime: "image/jpeg" | "image/png" | "image/webp" | "application/pdf" }
//   or  { attachmentId: uuid }  to read a file that is already attached (the user must be able to see that attachment).
import { createClient } from "jsr:@supabase/supabase-js@2";
import Anthropic from "npm:@anthropic-ai/sdk@1.21.0";
import { betaZodOutputFormat } from "npm:@anthropic-ai/sdk@1.21.0/helpers/beta/zod";
import { z } from "npm:zod@3.25.76/v4";

const URL_ = Deno.env.get("SUPABASE_URL")!;
const admin = createClient(URL_, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });
const CORS = { "Access-Control-Allow-Origin": "*", "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-region" };
const json = (b: unknown, status = 200) => new Response(JSON.stringify(b), { status, headers: { ...CORS, "Content-Type": "application/json" } });
const IMG = ["image/jpeg", "image/png", "image/webp", "image/gif"];
const MAX_IMG = 3_700_000, MAX_PDF = 20_000_000;
const friendly = (m: string) => /credit balance is too low/i.test(m) ? "Bill reading is paused: the Anthropic account has no credit. Add credit at console.anthropic.com > Plans & Billing." : /invalid x-api-key|authentication_error/i.test(m) ? "Bill reading is paused: the ANTHROPIC_API_KEY in Supabase is not valid." : m;

const num = z.number().nullable();
const Bill = z.object({
  readable: z.boolean(),
  docKind: z.enum(["tax_invoice", "bill_of_supply", "cash_receipt", "fuel_or_toll_receipt", "other"]),
  vendorName: z.string().nullable(),
  vendorGstin: z.string().nullable(),
  vendorAddress: z.string().nullable(),
  buyerName: z.string().nullable(),
  buyerGstin: z.string().nullable(),
  billNo: z.string().nullable(),
  billDate: z.string().nullable(),
  placeOfSupply: z.string().nullable(),
  currency: z.string().nullable(),
  items: z.array(z.object({ desc: z.string(), hsn: z.string().nullable(), qty: num, unit: z.string().nullable(), rate: num, taxRate: num, amount: num })),
  taxable: num,
  cgst: num,
  sgst: num,
  igst: num,
  cess: num,
  otherCharges: num,
  roundOff: num,
  total: num,
  paymentMode: z.string().nullable(),
  unclear: z.array(z.string()),
  notes: z.string().nullable(),
});

const SYSTEM = `You read Indian bills, tax invoices and receipts for the accounts team of a small trading company in Kerala.
Copy what is printed. Never guess or calculate a value that is not on the bill: use null when a field is missing, cut off or unreadable, and add that field's name to "unclear" when you are not sure of a value you did copy.
- billDate as YYYY-MM-DD (Indian bills write the day first: 05/04/2026 is 5 April 2026).
- GSTINs exactly as printed, 15 characters, upper case. vendorGstin is the seller's; buyerGstin is the GSTIN in the "bill to" / buyer section, if any.
- Amounts are plain numbers in the bill's currency, without symbols or commas. taxable is the value before tax. cgst, sgst, igst and cess are the tax amounts (not the rates). total is the final amount payable on the bill.
- items: one entry per line item, with the tax rate in percent when printed (for a line with CGST 9% + SGST 9% the taxRate is 18).
- placeOfSupply: the state named on the bill, if any. paymentMode: cash, UPI, card and so on, if printed.
- readable is false only when the file is not a bill or cannot be read at all.`;

Deno.serve(async req => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  try {
    // Health check, no sign-in needed and no cost: is the ANTHROPIC_API_KEY secret set and accepted?
    if (new URL(req.url).searchParams.get("ping") === "1") {
      const k = (Deno.env.get("ANTHROPIC_API_KEY") || "").trim();
      if (!k) return json({ ok: false, keySet: false });
      try { const m = await new Anthropic({ apiKey: k, timeout: 20_000 }).models.retrieve("claude-opus-5-5"); return json({ ok: true, keySet: true, model: m.id }); }
      catch (e) { return json({ ok: false, keySet: true, error: friendly((e as Error).message).slice(0, 200) }); }
    }
    const auth = req.headers.get("Authorization") || "";
    const user = createClient(URL_, Deno.env.get("SUPABASE_ANON_KEY")!, { global: { headers: { Authorization: auth } }, auth: { persistSession: false } });
    const { data: who } = await user.auth.getUser(auth.replace(/^Bearer\s+/i, ""));
    if (!who?.user) return json({ ok: false, error: "Sign in first." }, 401);
    const { data: staff } = await user.rpc("is_staff");
    if (staff !== true) return json({ ok: false, error: "Your login is not active for the Trade Desk." }, 403);

    const key = (Deno.env.get("ANTHROPIC_API_KEY") || "").trim();
    if (!key) return json({ ok: false, code: "no_key", error: "Bill reading is not switched on yet: the ANTHROPIC_API_KEY secret is missing in Supabase." }, 503);

    const body = await req.json();
    let mime = String(body.mime || ""), b64 = String(body.data || "");
    if (body.attachmentId) {
      // RLS on the user's own client decides whether they may see this file
      const { data: row, error } = await user.from("attachments").select("id,mime,size,orig_path,kind,preview_pages").eq("id", body.attachmentId).maybeSingle();
      if (error || !row) return json({ ok: false, error: "File not found." }, 404);
      let path = row.orig_path; mime = row.mime || "";
      if (IMG.includes(mime) && row.size > MAX_IMG) { path = `preview/${row.id}/p1.jpg`; mime = "image/jpeg"; } // big photo: use the 2000px copy
      const { data: blob, error: e2 } = await admin.storage.from("vault").download(path);
      if (e2 || !blob) return json({ ok: false, error: "Couldn't open the file." }, 500);
      const buf = new Uint8Array(await blob.arrayBuffer());
      let s = ""; for (let i = 0; i < buf.length; i += 0x8000) s += String.fromCharCode(...buf.subarray(i, i + 0x8000));
      b64 = btoa(s);
    }
    if (mime === "image/jpg") mime = "image/jpeg";
    const isPdf = mime === "application/pdf";
    if (!isPdf && !IMG.includes(mime)) return json({ ok: false, error: "Use a photo (JPG, PNG) or a PDF of the bill." }, 400);
    const size = Math.floor(b64.length * 3 / 4);
    if (!size || size > (isPdf ? MAX_PDF : MAX_IMG)) return json({ ok: false, error: isPdf ? "The PDF is too large (20 MB at most)." : "The photo is too large." }, 400);

    const client = new Anthropic({ apiKey: key, timeout: 110_000 });
    const file = isPdf
      ? { type: "document" as const, source: { type: "base64" as const, media_type: "application/pdf" as const, data: b64 } }
      : { type: "image" as const, source: { type: "base64" as const, media_type: mime as "image/jpeg", data: b64 } };
    const res = await client.beta.messages.parse({
      model: "claude-opus-5-5",
      max_tokens: 8000,
      betas: ["server-side-fallback-2026-07-01"],
      fallbacks: "default",
      output_config: { effort: "medium", format: betaZodOutputFormat(Bill) },
      system: SYSTEM,
      messages: [{ role: "user", content: [file, { type: "text", text: "Read this bill." }] }],
    });
    if (res.stop_reason === "refusal" || !res.parsed_output) return json({ ok: false, error: "The bill could not be read (" + res.stop_reason + ")." }, 422);
    return json({ ok: true, model: res.model, bill: res.parsed_output });
  } catch (e) {
    return json({ ok: false, error: friendly((e as Error).message) }, 500);
  }
});
