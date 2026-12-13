const MONEROO_API = "https://api.moneroo.io/v1";

export interface VerifiedPayment {
  id: string;
  /** SUCCESS, FAILED ou PENDING — mappé depuis data.status de l'API Moneroo. */
  status: "SUCCESS" | "FAILED" | "PENDING";
  amount: number;
  currency: string;
  reference: string;
  raw: Record<string, unknown>;
}

export interface InitializedPayment {
  id: string;
  checkoutUrl: string | null;
  raw: Record<string, unknown>;
}

export class MonerooInitializationError extends Error {
  constructor(message: string, readonly definitive: boolean) {
    super(message);
    this.name = "MonerooInitializationError";
  }
}

function asRecord(value: unknown): Record<string, unknown> | null {
  return value !== null && typeof value === "object" && !Array.isArray(value)
    ? value as Record<string, unknown>
    : null;
}

function dataOf(raw: unknown): Record<string, unknown> {
  const data = asRecord(asRecord(raw)?.data);
  return data ?? {};
}

function asPositiveInt(value: unknown): number | null {
  return typeof value === "number" && Number.isSafeInteger(value) && value > 0
    ? value
    : null;
}

function currencyCode(value: unknown): string | null {
  const code = typeof value === "string"
    ? value
    : asRecord(value)?.code;
  return typeof code === "string" && code.trim()
    ? code.trim().toUpperCase()
    : null;
}

function secretKey(): string {
  const key = Deno.env.get("MONEROO_SECRET_KEY");
  if (!key) {
    throw new MonerooInitializationError("moneroo_not_configured", true);
  }
  return key;
}

export function parseVerifiedPayment(
  raw: unknown,
  expectedPaymentId: string,
): VerifiedPayment {
  const response = asRecord(raw);
  const data = dataOf(raw);
  const id = typeof data.id === "string" ? data.id : "";
  if (!response || !id || id !== expectedPaymentId) {
    throw new Error("moneroo_verify_payment_id_mismatch");
  }

  const amount = asPositiveInt(data.amount);
  const currency = currencyCode(data.currency);
  const metadata = asRecord(data.metadata);
  const reference = typeof metadata?.reference === "string"
    ? metadata.reference.trim()
    : "";
  if (amount === null || !currency || !reference) {
    throw new Error("moneroo_verify_invalid_payment_details");
  }

  const statusValue = typeof data.status === "string"
    ? data.status.toLowerCase()
    : "";
  const status = statusValue === "success"
    ? "SUCCESS"
    : statusValue === "failed" || statusValue === "cancelled"
    ? "FAILED"
    : "PENDING";

  return { id, status, amount, currency, reference, raw: response };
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
  return parseVerifiedPayment(await res.json(), paymentId);
}

async function hmacSha256Hex(secret: string, payload: string): Promise<string> {
  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const signature = await crypto.subtle.sign(
    "HMAC",
    key,
    new TextEncoder().encode(payload),
  );
  return Array.from(new Uint8Array(signature))
    .map((byte) => byte.toString(16).padStart(2, "0"))
    .join("");
}

function safeEqual(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let difference = 0;
  for (let index = 0; index < a.length; index++) {
    difference |= a.charCodeAt(index) ^ b.charCodeAt(index);
  }
  return difference === 0;
}

/** Valide le HMAC documenté par Moneroo sur le corps brut ou sa forme JSON canonique. */
export async function verifyWebhookSignature(
  secret: string,
  rawPayload: string,
  receivedSignature: string,
): Promise<boolean> {
  const received = receivedSignature.toLowerCase();
  if (!/^[0-9a-f]{64}$/.test(received)) return false;

  if (safeEqual(received, await hmacSha256Hex(secret, rawPayload))) return true;

  try {
    const parsed: unknown = JSON.parse(rawPayload);
    const canonicalPayload = JSON.stringify(parsed);
    return safeEqual(received, await hmacSha256Hex(secret, canonicalPayload));
  } catch {
    return false;
  }
}

/** Initialisation d'un paiement : POST /v1/payments/initialize — renvoie
 * l'identifiant Moneroo et l'URL de checkout à ouvrir côté client. */
export async function initializePayment(
  payload: Record<string, unknown>,
): Promise<InitializedPayment> {
  const key = secretKey();
  let res: Response;
  try {
    res = await fetch(`${MONEROO_API}/payments/initialize`, {
      method: "POST",
      headers: {
        Authorization: `Bearer ${key}`,
        "Content-Type": "application/json",
        Accept: "application/json",
      },
      body: JSON.stringify(payload),
    });
  } catch {
    throw new MonerooInitializationError("moneroo_init_transport_unknown", false);
  }
  if (!res.ok) {
    throw new MonerooInitializationError(
      `moneroo_init_${res.status}`,
      res.status >= 400 && res.status < 500,
    );
  }

  let raw: unknown;
  try {
    raw = await res.json();
  } catch {
    throw new MonerooInitializationError("moneroo_init_invalid_response", false);
  }
  const response = asRecord(raw);
  if (!response) {
    throw new MonerooInitializationError("moneroo_init_invalid_response", false);
  }
  const data = dataOf(raw);
  const id = typeof data.id === "string" ? data.id : "";
  if (!/^[A-Za-z0-9_-]{4,64}$/.test(id)) {
    throw new MonerooInitializationError("moneroo_init_sans_id", false);
  }
  const checkoutUrl = typeof data.checkout_url === "string"
    ? data.checkout_url
    : null;
  if (checkoutUrl) {
    try {
      if (new URL(checkoutUrl).protocol !== "https:") {
        throw new Error("moneroo_init_checkout_url_invalide");
      }
    } catch {
      throw new MonerooInitializationError(
        "moneroo_init_checkout_url_invalide",
        false,
      );
    }
  }
  return { id, checkoutUrl, raw: response };
}
