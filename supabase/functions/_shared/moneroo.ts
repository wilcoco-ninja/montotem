const MONEROO_API = "https://api.moneroo.io/v1";

export interface VerifiedPayment {
  /** SUCCESS, FAILED ou PENDING — mappé depuis data.status de l'API Moneroo. */
  status: "SUCCESS" | "FAILED" | "PENDING";
  amount: number | null;
  currency: string | null;
  raw: Record<string, unknown>;
}

export interface InitializedPayment {
  id: string;
  checkoutUrl: string | null;
  raw: Record<string, unknown>;
}

// deno-lint-ignore no-explicit-any
function asPositiveInt(value: any): number | null {
  const n = Number(value);
  return Number.isFinite(n) && n > 0 ? Math.round(n) : null;
}

function secretKey(): string {
  const key = Deno.env.get("MONEROO_SECRET_KEY");
  if (!key) throw new Error("moneroo_not_configured");
  return key;
}

// deno-lint-ignore no-explicit-any
function dataOf(raw: Record<string, unknown>): Record<string, any> {
  return raw?.data && typeof raw.data === "object" ? (raw.data as Record<string, any>) : {};
}

/** Revérification serveur : GET /v1/payments/{id}/verify — le contenu d'un
 * webhook n'est jamais cru (recommandation officielle Moneroo). */
export async function verifyPayment(paymentId: string): Promise<VerifiedPayment> {
  const res = await fetch(
    `${MONEROO_API}/payments/${encodeURIComponent(paymentId)}/verify`,
    {
      headers: {
        Authorization: `Bearer ${secretKey()}`,
        Accept: "application/json",
      },
    },
  );
  if (!res.ok) throw new Error(`moneroo_verify_${res.status}`);
  const raw = (await res.json()) as Record<string, unknown>;
  const data = dataOf(raw);
  const status = String(data.status ?? "").toLowerCase();
  return {
    status: status === "success"
      ? "SUCCESS"
      : status === "failed"
      ? "FAILED"
      : "PENDING",
    amount: asPositiveInt(data.amount),
    currency: typeof data.currency === "string" ? data.currency : null,
    raw,
  };
}

/** Initialisation d'un paiement : POST /v1/payments/initialize — renvoie
 * l'identifiant Moneroo et l'URL de checkout à ouvrir côté client. */
export async function initializePayment(
  payload: Record<string, unknown>,
): Promise<InitializedPayment> {
  const res = await fetch(`${MONEROO_API}/payments/initialize`, {
    method: "POST",
    headers: {
      Authorization: `Bearer ${secretKey()}`,
      "Content-Type": "application/json",
      Accept: "application/json",
    },
    body: JSON.stringify(payload),
  });
  if (!res.ok) throw new Error(`moneroo_init_${res.status}`);
  const raw = (await res.json()) as Record<string, unknown>;
  const data = dataOf(raw);
  const id = typeof data.id === "string" ? data.id : "";
  if (!id) throw new Error("moneroo_init_sans_id");
  const checkoutUrl = typeof data.checkout_url === "string"
    ? data.checkout_url
    : null;
  return { id, checkoutUrl, raw };
}
