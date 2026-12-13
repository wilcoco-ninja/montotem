import { authenticatedUser, serviceClient } from "../_shared/clients.ts";
import {
  initializePayment,
  MonerooInitializationError,
} from "../_shared/moneroo.ts";
import { json, preflight, readJson } from "../_shared/http.ts";
import { createClient, SupabaseClient } from "npm:@supabase/supabase-js@2";

const MONTANT_MIN = 500;
const MONTANT_MAX = 1000000;
const IDEMPOTENCY_KEY = /^[A-Za-z0-9._:-]{16,120}$/;

function userClient(jwt: string): SupabaseClient {
  const url = Deno.env.get("SUPABASE_URL");
  const key = Deno.env.get("SUPABASE_ANON_KEY");
  if (!url || !key) throw new Error("supabase_env_missing");
  return createClient(url, key, {
    auth: { persistSession: false, autoRefreshToken: false },
    global: { headers: { Authorization: `Bearer ${jwt}` } },
  });
}

function asPositiveInt(value: unknown): number | null {
  return typeof value === "number" && Number.isSafeInteger(value) && value > 0
    ? value
    : null;
}

Deno.serve(async (req: Request) => {
  const early = preflight(req);
  if (early) return early;
  if (req.method !== "POST") return json({ error: "method_not_allowed" }, 405);

  const db = serviceClient();

  const authHeader = req.headers.get("Authorization") ?? "";
  const jwt = authHeader.startsWith("Bearer ") ? authHeader.slice(7) : "";
  const user = await authenticatedUser(req, db);
  if (!user || !jwt) return json({ error: "unauthorized" }, 401);

  const body = await readJson(req);
  const amount = asPositiveInt(body?.amount);
  const idempotencyKey = typeof body?.idempotency_key === "string"
    ? body.idempotency_key.trim()
    : "";
  if (amount === null || amount < MONTANT_MIN || amount > MONTANT_MAX) {
    return json({ error: "montant_invalide" }, 400);
  }
  if (!IDEMPOTENCY_KEY.test(idempotencyKey)) {
    return json({ error: "idempotency_key_invalid" }, 400);
  }

  // Le JWT de l'appelant est transmis au RPC : auth.uid() y identifie le
  // prestataire, le kill switch est relu côté serveur.
  const { data: intent, error: intentError } = await userClient(jwt)
    .rpc("initier_recharge_moneroo", {
      p_amount: amount,
      p_idempotency_key: idempotencyKey,
    });

  if (intentError || !intent || intent.length === 0) {
    const message = intentError?.message ?? "intent_vide";
    console.error("moneroo-initiate-recharge: RPC", intentError ?? message);
    if (message.includes("PAIEMENT_DESACTIVE")) return json({ error: "paiement_desactive" }, 403);
    if (message.includes("PAS_PRESTATAIRE")) return json({ error: "pas_prestataire" }, 403);
    if (message.includes("RECHARGE_EN_COURS")) return json({ error: "recharge_en_cours" }, 409);
    if (message.includes("INITIALIZATION_IN_PROGRESS")) {
      return json({ error: "initialisation_en_cours" }, 409);
    }
    if (message.includes("IDEMPOTENCY_KEY_REUSED")) {
      return json({ error: "idempotency_key_reused" }, 409);
    }
    if (message.includes("IDEMPOTENCY_KEY_ALREADY_FINAL")) {
      return json({ error: "idempotency_key_final" }, 409);
    }
    if (message.includes("MONTANT_INVALIDE")) return json({ error: "montant_invalide" }, 400);
    return json({ error: "internal_error" }, 500);
  }

  const reference = String(intent[0].reference ?? "");
  const montant = asPositiveInt(intent[0].montant_fcfa);
  if (!reference || montant === null) {
    console.error("moneroo-initiate-recharge: intention invalide", intent[0]);
    return json({ error: "internal_error" }, 500);
  }

  const existingPaymentId = typeof intent[0].moneroo_payment_id === "string"
    ? intent[0].moneroo_payment_id
    : "";
  const existingCheckoutUrl = typeof intent[0].checkout_url === "string"
    ? intent[0].checkout_url
    : "";
  if (intent[0].already_initialized === true) {
    if (!existingPaymentId || !existingCheckoutUrl) {
      console.error("moneroo-initiate-recharge: paiement idempotent incomplet");
      return json({ error: "initialisation_en_cours" }, 409);
    }
    return json({
      reference,
      montant_fcfa: montant,
      checkout_url: existingCheckoutUrl,
    });
  }

  // Client Moneroo : identité du profil (email de repli documenté, l'API
  // Moneroo exige email + prénom + nom).
  const { data: profil } = await db
    .from("profiles")
    .select("first_name, last_name, email")
    .eq("id", user.id)
    .maybeSingle();
  const email = typeof profil?.email === "string" && profil.email.includes("@")
    ? profil.email
    : `paiement+${reference.toLowerCase()}@montotem.app`;
  const firstName = (profil?.first_name as string | null)?.trim() || "Prestataire";
  const lastName = (profil?.last_name as string | null)?.trim() || "MonTotem";

  const payload: Record<string, unknown> = {
    amount: montant,
    currency: "XOF",
    description: `Recharge wallet MONTOTEM ${reference}`,
    customer: { email, first_name: firstName, last_name: lastName },
    metadata: { reference },
  };
  const returnUrl = Deno.env.get("MONEROO_RETURN_URL");
  if (returnUrl) payload.return_url = returnUrl;

  let payment;
  try {
    payment = await initializePayment(payload);
  } catch (e) {
    console.error("moneroo-initiate-recharge: Moneroo injoignable", e);
    if (e instanceof MonerooInitializationError && e.definitive) {
      const { error } = await db.rpc("echouer_recharge_moneroo", {
        p_reference: reference,
        p_raison: "initialisation_refusee_par_fournisseur",
        p_raw: null,
      });
      if (error) {
        console.error("moneroo-initiate-recharge: libération de l'intention", error);
        return json({ error: "internal_error" }, 500);
      }
    }
    // A transport failure may happen after Moneroo created the payment. Keep
    // the intent locked rather than risk creating a second charge on retry.
    return json({ error: "provider_unreachable" }, 502);
  }
  if (!payment.checkoutUrl) {
    console.error("moneroo-initiate-recharge: URL checkout absente", payment.id);
    return json({ error: "initialisation_incomplete" }, 502);
  }

  const { error: updateError } = await db
    .from("moneroo_payments")
    .update({
      moneroo_payment_id: payment.id,
      checkout_url: payment.checkoutUrl,
      status: "pending",
    })
    .eq("reference", reference)
    .is("moneroo_payment_id", null);
  if (updateError) {
    console.error("moneroo-initiate-recharge: rattachement paiement", updateError);
    return json({ error: "internal_error" }, 500);
  }

  const { data: storedPayment, error: storedPaymentError } = await db
    .from("moneroo_payments")
    .select("moneroo_payment_id, checkout_url")
    .eq("reference", reference)
    .maybeSingle();
  if (storedPaymentError || storedPayment?.moneroo_payment_id !== payment.id) {
    console.error(
      "moneroo-initiate-recharge: rattachement non confirmé",
      storedPaymentError,
    );
    return json({ error: "internal_error" }, 500);
  }

  return json({
    reference,
    montant_fcfa: montant,
    checkout_url: storedPayment.checkout_url,
  });
});
