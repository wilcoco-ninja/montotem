import type { RequestHandler } from './$types';
import { env } from 'cloudflare:workers';
import {
  contentLengthExceeds,
  corsHeaders,
  detectContent,
  hasReachedQuota,
  isCategory,
  randomFilename,
  readLimitedBody,
  responseJson,
  storageKey,
  validateUpload,
  verifySupabaseSession,
  type GatewayEnv,
  type LimitedReadResult
} from '../../../../../lib/storage_gateway';

function r2Headers(
  origin: string | null,
  allowedOriginsValue: string | undefined
): Headers {
  const headers = corsHeaders(origin, allowedOriginsValue);
  headers.set('Cache-Control', 'private, no-store');
  headers.set('X-Content-Type-Options', 'nosniff');
  return headers;
}

export const OPTIONS: RequestHandler = async ({ request }) => {
  const origin = request.headers.get('origin');
  const gatewayEnv = env as unknown as GatewayEnv;
  return new Response(null, {
    status: 204,
    headers: r2Headers(origin, gatewayEnv.ALLOWED_ORIGINS)
  });
};

export const POST: RequestHandler = async ({ params, request }) => {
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
  if (!isCategory(category)) {
    return responseJson(
      400,
      'category_refused',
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

  if (contentLengthExceeds(request, category)) {
    return responseJson(
      413,
      'file_too_large',
      origin,
      gatewayEnv.ALLOWED_ORIGINS
    );
  }

  const prefix = `users/${session.user.id}/${category}/`;
  try {
    const listing = await gatewayEnv.FILES.list({ prefix, limit: 20 });
    if (hasReachedQuota(listing.objects.length)) {
      return responseJson(
        409,
        'quota_exceeded',
        origin,
        gatewayEnv.ALLOWED_ORIGINS
      );
    }
  } catch {
    return responseJson(
      502,
      'storage_unreachable',
      origin,
      gatewayEnv.ALLOWED_ORIGINS
    );
  }

  let readResult: LimitedReadResult;
  try {
    readResult = await readLimitedBody(request, category);
  } catch {
    return responseJson(
      400,
      'invalid_body',
      origin,
      gatewayEnv.ALLOWED_ORIGINS
    );
  }
  if (!readResult.ok) {
    return responseJson(
      413,
      readResult.code,
      origin,
      gatewayEnv.ALLOWED_ORIGINS
    );
  }
  const bytes = readResult.bytes;

  const detectedType = await detectContent(category, bytes);
  const validation = validateUpload(category, bytes, detectedType);
  if (!validation.ok) {
    const status =
      validation.code === 'file_too_large'
        ? 413
        : validation.code === 'type_refused'
          ? 415
          : 400;
    return responseJson(
      status,
      validation.code,
      origin,
      gatewayEnv.ALLOWED_ORIGINS
    );
  }

  const filename = randomFilename(validation.detectedType);
  const key = storageKey(session.user.id, category, filename);

  try {
    await gatewayEnv.FILES.put(key, bytes, {
      httpMetadata: { contentType: validation.detectedType }
    });
  } catch {
    return responseJson(
      502,
      'storage_unreachable',
      origin,
      gatewayEnv.ALLOWED_ORIGINS
    );
  }

  const headers = r2Headers(origin, gatewayEnv.ALLOWED_ORIGINS);
  headers.set('Content-Type', 'application/json');
  return new Response(JSON.stringify({ key, category }), {
    status: 201,
    headers
  });
};
