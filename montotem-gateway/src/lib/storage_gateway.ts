export type StorageCategory = 'profile' | 'identity' | 'vehicle';

export type GatewayEnv = {
  SUPABASE_URL?: string;
  SUPABASE_ANON_KEY?: string;
  FILES?: R2Bucket;
  ALLOWED_ORIGINS?: string;
};

export type SessionUser = {
  id: string;
  app_metadata?: Record<string, unknown>;
  user_metadata?: Record<string, unknown>;
};

export type VerifiedSession = {
  user: SessionUser;
};

export type DetectedContentType =
  | 'image/jpeg'
  | 'image/png'
  | 'application/pdf';

export const SECURITY_HEADERS: Record<string, string> = {
  'Cache-Control': 'private, no-store',
  'X-Content-Type-Options': 'nosniff',
  'Referrer-Policy': 'no-referrer',
  'Content-Security-Policy': "default-src 'none'; sandbox"
};

const CATEGORY_LIMITS: Record<StorageCategory, number> = {
  profile: 5 * 1024 * 1024,
  identity: 8 * 1024 * 1024,
  vehicle: 5 * 1024 * 1024
};

export const CATEGORY_QUOTA = 20;

export function categoryLimit(category: StorageCategory): number {
  return CATEGORY_LIMITS[category];
}

export function contentLengthExceeds(
  request: Request,
  category: StorageCategory
): boolean {
  const value = request.headers.get('content-length');
  if (!value) return false;
  const length = Number(value);
  if (!Number.isSafeInteger(length) || length < 0) return false;
  return length > categoryLimit(category);
}

export type LimitedReadResult =
  | { ok: true; bytes: Uint8Array }
  | { ok: false; code: 'file_too_large' };

export async function readLimitedStream(
  body: ReadableStream<Uint8Array>,
  category: StorageCategory
): Promise<LimitedReadResult> {
  const reader = body.getReader();
  const chunks: Uint8Array[] = [];
  let total = 0;

  try {
    while (true) {
      const result = await reader.read();
      if (result.done) break;

      total += result.value.byteLength;
      if (total > categoryLimit(category)) {
        await reader.cancel();
        return { ok: false, code: 'file_too_large' };
      }
      chunks.push(result.value);
    }
  } finally {
    reader.releaseLock();
  }

  const bytes = new Uint8Array(total);
  let offset = 0;
  for (const chunk of chunks) {
    bytes.set(chunk, offset);
    offset += chunk.byteLength;
  }
  return { ok: true, bytes };
}

export async function readLimitedBody(
  request: Request,
  category: StorageCategory
): Promise<LimitedReadResult> {
  if (!request.body) return { ok: true, bytes: new Uint8Array() };
  return readLimitedStream(request.body, category);
}

export function hasReachedQuota(count: number): boolean {
  return count >= CATEGORY_QUOTA;
}

export function isCategory(value: string): value is StorageCategory {
  return value === 'profile' || value === 'identity' || value === 'vehicle';
}

export function parseAllowedOrigins(value: string | undefined): Set<string> {
  if (!value) return new Set();
  return new Set(
    value
      .split(',')
      .map((origin) => origin.trim())
      .filter((origin) => origin.length > 0)
  );
}

export function corsHeaders(
  origin: string | null,
  allowedOriginsValue: string | undefined
): Headers {
  const headers = new Headers();
  if (
    origin &&
    parseAllowedOrigins(allowedOriginsValue).has(origin)
  ) {
    headers.set('Access-Control-Allow-Origin', origin);
    headers.set('Vary', 'Origin');
  }
  headers.set('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
  headers.set('Access-Control-Allow-Headers', 'Authorization, Content-Type');
  headers.set('Access-Control-Max-Age', '600');
  return headers;
}

export function responseJson(
  status: number,
  code: string,
  origin: string | null = null,
  allowedOriginsValue: string | undefined = undefined
): Response {
  return new Response(JSON.stringify({ error: code }), {
    status,
    headers: {
      'Content-Type': 'application/json',
      ...SECURITY_HEADERS,
      ...Object.fromEntries(corsHeaders(origin, allowedOriginsValue))
    }
  });
}

export function extractBearer(request: Request): string | null {
  const authorization = request.headers.get('authorization') ?? '';
  if (!authorization.startsWith('Bearer ')) return null;
  const token = authorization.slice(7).trim();
  return token.length > 0 && token.length <= 4096 ? token : null;
}

export async function verifySupabaseSession(
  env: GatewayEnv,
  request: Request
): Promise<VerifiedSession | null> {
  const token = extractBearer(request);
  const base = (env.SUPABASE_URL ?? '').replace(/\/+$/, '');
  const apikey = env.SUPABASE_ANON_KEY ?? '';
  if (!token || !base || !apikey) return null;

  try {
    const userResponse = await fetch(`${base}/auth/v1/user`, {
      headers: {
        apikey,
        Authorization: `Bearer ${token}`
      }
    });
    if (!userResponse.ok) return null;

    const user = (await userResponse.json()) as SessionUser;
    if (!user.id) return null;
    return { user };
  } catch {
    return null;
  }
}

export function canReadFile(
  session: VerifiedSession,
  ownerUid: string
): boolean {
  return session.user.id === ownerUid;
}

export async function detectContent(
  category: StorageCategory,
  bytes: Uint8Array
): Promise<DetectedContentType | null> {
  if (bytes.length < 4) return null;

  const jpeg =
    bytes[0] === 0xff &&
    bytes[1] === 0xd8 &&
    bytes[2] === 0xff;
  if (jpeg) return 'image/jpeg';

  const png =
    bytes[0] === 0x89 &&
    bytes[1] === 0x50 &&
    bytes[2] === 0x4e &&
    bytes[3] === 0x47 &&
    bytes[4] === 0x0d &&
    bytes[5] === 0x0a &&
    bytes[6] === 0x1a &&
    bytes[7] === 0x0a;
  if (png) return 'image/png';

  if (category === 'identity') {
    const header = new TextDecoder('ascii').decode(bytes.slice(0, 5));
    if (header === '%PDF-') return 'application/pdf';
  }

  return null;
}

export function validateUpload(
  category: StorageCategory,
  bytes: Uint8Array,
  detectedType: DetectedContentType | null
):
  | { ok: true; detectedType: DetectedContentType }
  | { ok: false; code: 'empty_file' | 'file_too_large' | 'type_refused' } {
  if (bytes.length === 0) return { ok: false, code: 'empty_file' };
  if (bytes.length > CATEGORY_LIMITS[category]) {
    return { ok: false, code: 'file_too_large' };
  }
  if (!detectedType) return { ok: false, code: 'type_refused' };
  if (category !== 'identity' && detectedType === 'application/pdf') {
    return { ok: false, code: 'type_refused' };
  }
  return { ok: true, detectedType };
}

export function randomFilename(detectedType: string): string {
  const extension =
    detectedType === 'image/jpeg'
      ? 'jpg'
      : detectedType === 'image/png'
        ? 'png'
        : 'pdf';
  return `${crypto.randomUUID()}.${extension}`;
}

export function storageKey(
  uid: string,
  category: StorageCategory,
  filename: string
): string {
  return `users/${uid}/${category}/${filename}`;
}
