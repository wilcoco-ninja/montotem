import { serviceClient } from "../_shared/clients.ts";
import {
  verifyPayment,
  verifyWebhookSignature,
} from "../_shared/moneroo.ts";
import { json } from "../_shared/http.ts";

const PAYMENT_ID = /^[A-Za-z0-9_\-]{4,64}$/;

function asRecord(value: unknown): Record<string, unknown> | null {
  return value !== null && typeof value === "object" && !Array.isArray(value)
    ? value as Record<string, unknown>
    : null;
}

Deno.serve(async (req: Request) => {
  if (req.method !== "POST") return json({ error: "method_not_allowed" }, 405);

  const secret = Deno.env.get("MONEROO_WEBHOOK_SECRET");
  if (!secret) {
    console.error("moneroo-webhook: MONEROO_WEBHOOK_SECRET manquant");
    return json({ error: "not_configured" }, 500);
  }

  const rawBody = await req.text();
  const signature = req.headers.get("x-moneroo-signature") ?? "";
  if (!await verifyWebhookSignature(secret, rawBody, signature)) {
    return json({ error: "unauthorized" }, 403);
  }

  let body: Record<string, unknown>;
  try {
    const parsed = asRecord(JSON.parse(rawBody) as unknown);
    if (!parsed) return json({ error: "invalid_request" }, 400);
    body = parsed;
  } catch {
    return json({ error: "invalid_request" }, 400);
  }

  const event = typeof body.event === "string" ? body.event : "";

  if (event !== "payment.success" && event !== "payment.failed" && event !== "payment.cancelled") {
    return json({ received: true, status: "ignored" });
  }

  const data = asRecord(body.data);
  const paymentId = typeof data?.id === "string" ? data.id : "";
  if (!PAYMENT_ID.test(paymentId)) return json({ error: "invalid_request" }, 400);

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

  const { data: intent, error: intentError } = await db
    .from("moneroo_payments")
    .select("reference, montant_fcfa, devise, status")
    .eq("moneroo_payment_id", paymentId)
    .maybeSingle();
  if (intentError) {
    console.error("moneroo-webhook: lecture du paiement", intentError);
    return json({ error: "payment_lookup_failed" }, 500);
  }
  if (!intent?.reference) {
    // La fonction d'initiation n'a pas encore rattaché l'identifiant :
    // Moneroo rechargera (3 tentatives, 10 min d'écart).
    return json({ received: true, status: "unmatched" }, 202);
  }

  if (["succeeded", "failed", "cancelled"].includes(intent.status)) {
    return json({ received: true, status: "duplicate" });
  }

  if (tx.reference !== intent.reference) {
    const { error } = await db.rpc("echouer_recharge_moneroo", {
      p_reference: intent.reference,
      p_raison: "reference_externe_invalide",
      p_raw: tx.raw,
    });
    if (error) {
      console.error("moneroo-webhook: rejet référence externe", error);
      return json({ error: "payment_reconciliation_failed" }, 500);
    }
    return json({ received: true, status: "rejected" });
  }

  if (tx.status === "PENDING") {
    return json({ error: "payment_not_final" }, 503);
  }

  if (tx.status === "FAILED") {
    const { error } = await db.rpc("echouer_recharge_moneroo", {
      p_reference: intent.reference,
      p_raison: event === "payment.cancelled"
        ? "annule_confirme_par_fournisseur"
        : "echec_confirme_par_fournisseur",
      p_raw: tx.raw,
    });
    if (error) {
      console.error("moneroo-webhook: enregistrement de l'échec", error);
      return json({ error: "payment_reconciliation_failed" }, 500);
    }
    return json({ received: true, status: "failed" });
  }

  const expectedCurrency = String(intent.devise ?? "").trim().toUpperCase();
  if (tx.currency !== expectedCurrency) {
    const { error } = await db.rpc("echouer_recharge_moneroo", {
      p_reference: intent.reference,
      p_raison: "devise_invalide",
      p_raw: tx.raw,
    });
    if (error) {
      console.error("moneroo-webhook: rejet devise", error);
      return json({ error: "payment_reconciliation_failed" }, 500);
    }
    return json({ received: true, status: "rejected" });
  }

  const { data: result, error } = await db.rpc("confirmer_recharge_moneroo", {
    p_reference: intent.reference,
    p_moneroo_id: paymentId,
    p_montant: tx.amount,
    p_raw: tx.raw,
  });
  if (error) {
    console.error("moneroo-webhook: confirmation", error);
    return json({ error: "activation_failed" }, 500);
  }

  if (result === "montant_invalide") {
    return json({ received: true, status: "rejected" });
  }
  if (result !== "creditee" && result !== "deja_traite") {
    console.error("moneroo-webhook: résultat de confirmation inattendu", result);
    return json({ error: "activation_failed" }, 500);
  }
  return json({ received: true, status: "processed" });
});
