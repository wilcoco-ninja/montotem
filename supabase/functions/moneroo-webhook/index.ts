import { serviceClient } from "../_shared/clients.ts";
import { verifyPayment } from "../_shared/moneroo.ts";
import { json } from "../_shared/http.ts";

const PAYMENT_ID = /^[A-Za-z0-9_\-]{4,64}$/;

function safeEqual(a: string, b: string): boolean {
  const ea = new TextEncoder().encode(a);
  const eb = new TextEncoder().encode(b);
  if (ea.length !== eb.length) return false;
  let diff = 0;
  for (let i = 0; i < ea.length; i++) diff |= ea[i] ^ eb[i];
  return diff === 0;
}

/** HMAC-SHA256 hexadécimal du payload (doc officielle Moneroo). */
async function hmacSha256Hex(secret: string, payload: string): Promise<string> {
  const encoded = new TextEncoder().encode(payload);
  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const signature = await crypto.subtle.sign("HMAC", key, encoded);
  return Array.from(new Uint8Array(signature))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

Deno.serve(async (req: Request) => {
  if (req.method !== "POST") return json({ error: "method_not_allowed" }, 405);

  const secret = Deno.env.get("MONEROO_WEBHOOK_SECRET");
  if (!secret) {
    console.error("moneroo-webhook: MONEROO_WEBHOOK_SECRET manquant");
    return json({ error: "not_configured" }, 500);
  }

  // La signature couvre le corps BRUT (représentation PHP de la doc). Par
  // prudence, la représentation re-sérialisée (exemple Node de la doc) est
  // aussi acceptée : elle peut différer si Moneroo insère des espaces.
  const rawBody = await req.text();
  const received = req.headers.get("x-moneroo-signature") ?? "";
  const signatureBrut = await hmacSha256Hex(secret, rawBody);
  let signatureReserialisee = signatureBrut;
  let body: Record<string, unknown> | null = null;
  try {
    body = JSON.parse(rawBody) as Record<string, unknown>;
    signatureReserialisee = await hmacSha256Hex(secret, JSON.stringify(body));
  } catch {
    return json({ error: "invalid_request" }, 400);
  }
  const attendu = received.toLowerCase();
  if (!safeEqual(attendu, signatureBrut) && !safeEqual(attendu, signatureReserialisee)) {
    return json({ error: "unauthorized" }, 403);
  }

  const event = typeof body?.event === "string" ? body.event : "";
  // deno-lint-ignore no-explicit-any
  const data = (body?.data && typeof body.data === "object" ? body.data : {}) as Record<string, any>;
  const paymentId = String(data.id ?? "");
  if (!PAYMENT_ID.test(paymentId)) return json({ error: "invalid_request" }, 400);

  if (event !== "payment.success" && event !== "payment.failed" && event !== "payment.cancelled") {
    return json({ received: true, status: "ignored" });
  }

  // Le contenu du webhook n'est jamais cru : la transaction est revérifiée
  // auprès de l'API Moneroo (recommandation officielle « Always Re-query »).
  let tx;
  try {
    tx = await verifyPayment(paymentId);
  } catch (e) {
    console.error("moneroo-webhook: vérification impossible", e);
    return json({ error: "provider_unreachable" }, 502); // Moneroo rejouera
  }

  const db = serviceClient();

  const { data: intent } = await db
    .from("moneroo_payments")
    .select("reference")
    .eq("moneroo_payment_id", paymentId)
    .maybeSingle();
  if (!intent?.reference) {
    // La fonction d'initiation n'a pas encore rattaché l'identifiant :
    // Moneroo rechargera (3 tentatives, 10 min d'écart).
    return json({ received: true, status: "unmatched" }, 202);
  }

  if (tx.status === "FAILED" || event === "payment.cancelled") {
    await db.rpc("echouer_recharge_moneroo", {
      p_reference: intent.reference,
      p_raison: event === "payment.cancelled" ? "annule_par_le_client" : "fournisseur_echec",
      p_raw: tx.raw,
    });
    return json({ received: true, status: "failed" });
  }
  if (tx.status !== "SUCCESS") return json({ received: true, status: "pending" });

  const { error } = await db.rpc("confirmer_recharge_moneroo", {
    p_reference: intent.reference,
    p_moneroo_id: paymentId,
    p_montant: tx.amount,
    p_raw: tx.raw,
  });
  if (error) {
    console.error("moneroo-webhook: confirmation", error);
    return json({ error: "activation_failed" }, 500);
  }
  return json({ received: true, status: "processed" });
});
