import { authenticatedUser, serviceClient } from "../_shared/clients.ts";
import { initializePayment } from "../_shared/moneroo.ts";
import { json, preflight, readJson } from "../_shared/http.ts";
import { createClient, SupabaseClient } from "npm:@supabase/supabase-js@2";

const MONTANT_MIN = 500;
const MONTANT_MAX = 1000000;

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
  const n = Number(value);
  return Number.isFinite(n) && n > 0 ? Math.round(n) : null;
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
  if (amount === null || amount < MONTANT_MIN || amount > MONTANT_MAX) {
    return json({ error: "montant_invalide" }, 400);
  }

  // Le JWT de l'appelant est transmis au RPC : auth.uid() y identifie le
  // prestataire, le kill switch est relu côté serveur.
  const { data: intent, error: intentError } = await userClient(jwt)
    .rpc("initier_recharge_moneroo", { p_amount: amount });

  if (intentError || !intent || intent.length === 0) {
    const message = intentError?.message ?? "intent_vide";
    console.error("moneroo-initiate-recharge: RPC", intentError ?? message);
    if (message.includes("PAIEMENT_DESACTIVE")) return json({ error: "paiement_desactive" }, 403);
    if (message.includes("PAS_PRESTATAIRE")) return json({ error: "pas_prestataire" }, 403);
    if (message.includes("RECHARGE_EN_COURS")) return json({ error: "recharge_en_cours" }, 409);
    if (message.includes("MONTANT_INVALIDE")) return json({ error: "montant_invalide" }, 400);
    return json({ error: "internal_error" }, 500);
  }

  const reference = String(intent[0].reference ?? "");
  const montant = asPositiveInt(intent[0].montant_fcfa) ?? amount;
  if (!reference) return json({ error: "internal_error" }, 500);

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
    await db.rpc("echouer_recharge_moneroo", {
      p_reference: reference,
      p_raison: "initialisation_moneroo_impossible",
      p_raw: null,
    });
    return json({ error: "provider_unreachable" }, 502);
  }

  const { error: updateError } = await db
    .from("moneroo_payments")
    .update({
      moneroo_payment_id: payment.id,
      checkout_url: payment.checkoutUrl,
      status: "pending",
    })
    .eq("reference", reference);
  if (updateError) {
    console.error("moneroo-initiate-recharge: rattachement paiement", updateError);
    return json({ error: "internal_error" }, 500);
  }

  return json({
    reference,
    montant_fcfa: montant,
    checkout_url: payment.checkoutUrl,
  });
});
