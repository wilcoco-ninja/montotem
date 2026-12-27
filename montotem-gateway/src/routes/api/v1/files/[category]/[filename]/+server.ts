import type { RequestHandler } from './$types';
import { env } from 'cloudflare:workers';
import {
  canReadFile,
  corsHeaders,
  isCategory,
  responseJson,
  storageKey,
  verifySupabaseSession,
  type GatewayEnv
} from '../../../../../../lib/storage_gateway';

const UUID =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const FILENAME = /^[A-Za-z0-9][A-Za-z0-9._-]{0,119}$/;

export const OPTIONS: RequestHandler = async ({ request }) => {
  const origin = request.headers.get('origin');
  const gatewayEnv = env as unknown as GatewayEnv;
  const headers = corsHeaders(origin, gatewayEnv.ALLOWED_ORIGINS);
  headers.set('Cache-Control', 'private, no-store');
  return new Response(null, { status: 204, headers });
};

export const GET: RequestHandler = async ({
  params,
  url,
  request
}) => {
  const origin = request.headers.get('origin');
  const gatewayEnv = env as unknown as GatewayEnv;
  if (
    origin &&
    !corsHeaders(origin, gatewayEnv.ALLOWED_ORIGINS).has('Access-Control-Allow-Origin')
  ) {
    return responseJson(
      403,
      'origin_refused',
      origin,
      gatewayEnv.ALLOWED_ORIGINS
    );
  }

  const category = params.category ?? '';
  const filename = params.filename ?? '';
  const owner = url.searchParams.get('owner') ?? '';
  if (!isCategory(category) || !UUID.test(owner) || !FILENAME.test(filename)) {
    return responseJson(
      400,
      'invalid_request',
      origin,
      gatewayEnv.ALLOWED_ORIGINS
    );
  }

  if (!gatewayEnv.FILES) {
    return responseJson(
      500,
      'gateway_not_configured',
      origin,
      gatewayEnv.ALLOWED_ORIGINS
    );
  }

  const session = await verifySupabaseSession(gatewayEnv, request);
  if (!session) {
    return responseJson(401, 'unauthorized', origin, gatewayEnv.ALLOWED_ORIGINS);
  }
  if (!canReadFile(session, owner.toLowerCase())) {
    return responseJson(403, 'forbidden', origin, gatewayEnv.ALLOWED_ORIGINS);
  }

  const key = storageKey(owner.toLowerCase(), category, filename);
  let object: R2ObjectBody | null;
  try {
    object = await gatewayEnv.FILES.get(key);
  } catch {
    return responseJson(
      502,
      'storage_unreachable',
      origin,
      gatewayEnv.ALLOWED_ORIGINS
    );
  }
  if (!object) {
    return responseJson(404, 'not_found', origin, gatewayEnv.ALLOWED_ORIGINS);
  }

  const headers = corsHeaders(origin, gatewayEnv.ALLOWED_ORIGINS);
  headers.set('Cache-Control', 'private, no-store');
  headers.set('Content-Type', object.httpMetadata?.contentType ?? 'application/octet-stream');
  headers.set('Content-Disposition', 'inline');
  headers.set('X-Content-Type-Options', 'nosniff');
  headers.set('Referrer-Policy', 'no-referrer');
  headers.set('Content-Security-Policy', "default-src 'none'; sandbox");

  return new Response(object.body, { status: 200, headers });
};
