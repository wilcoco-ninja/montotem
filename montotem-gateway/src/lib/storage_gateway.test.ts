import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import test from 'node:test';
import {
  canReadFile,
  categoryLimit,
  contentLengthExceeds,
  detectContent,
  hasReachedQuota,
  parseAllowedOrigins,
  readLimitedStream,
  validateUpload,
  verifySupabaseSession,
  type GatewayEnv,
  type VerifiedSession
} from './storage_gateway.ts';

test('wrangler configure les bons Workers et buckets R2', async () => {
  const wrangler = await readFile(
    new URL('../../wrangler.jsonc', import.meta.url),
    'utf8'
  );
  assert.equal(wrangler.includes('"name": "montotem-gateway-staging"'), true);
  assert.equal(wrangler.includes('"bucket_name": "montotem-staging"'), true);
  assert.equal(wrangler.includes('"name": "montotem-gateway"'), true);
  assert.equal(wrangler.includes('"bucket_name": "montotem"'), true);
});

test('route envoi utilise uniquement le corps brut', async () => {
  const route = await readFile(
    new URL('../routes/api/v1/files/[category]/+server.ts', import.meta.url),
    'utf8'
  );
  assert.equal(route.includes('multipart/form-data'), false);
  assert.equal(route.includes('readLimitedBody(request, category)'), true);
});

test('bindings lus depuis cloudflare:workers, pas platform.env', async () => {
  const routePaths = [
    '../routes/api/v1/files/[category]/+server.ts',
    '../routes/api/v1/files/[category]/[filename]/+server.ts',
    '../routes/api/v1/kyc-document/[filename]/+server.ts'
  ];

  for (const routePath of routePaths) {
    const route = await readFile(new URL(routePath, import.meta.url), 'utf8');
    assert.equal(
      route.includes("import { env } from 'cloudflare:workers'"),
      true,
      `${routePath} doit importer env depuis cloudflare:workers`
    );
    assert.equal(
      route.includes('platform?.env'),
      false,
      `${routePath} ne doit pas lire platform.env`
    );
  }
});

test('réponses 200 de lecture portent le CSP sandbox', async () => {
  const routePaths = [
    '../routes/api/v1/files/[category]/[filename]/+server.ts',
    '../routes/api/v1/kyc-document/[filename]/+server.ts'
  ];

  for (const routePath of routePaths) {
    const route = await readFile(new URL(routePath, import.meta.url), 'utf8');
    assert.equal(
      route.includes("default-src 'none'; sandbox"),
      true,
      `${routePath} doit définir Content-Security-Policy`
    );
  }
});

test('sans session refuse', async () => {
  const env: GatewayEnv = {
    SUPABASE_URL: 'https://supabase.test',
    SUPABASE_ANON_KEY: 'public-key'
  };
  const session = await verifySupabaseSession(
    env,
    new Request('https://gateway.test/api/v1/files/profile')
  );
  assert.equal(session, null);
});

test('lecture autorisée uniquement pour le propriétaire', () => {
  const session: VerifiedSession = {
    user: { id: '11111111-1111-1111-1111-111111111111' }
  };
  assert.equal(
    canReadFile(session, '11111111-1111-1111-1111-111111111111'),
    true
  );
  assert.equal(
    canReadFile(session, '22222222-2222-2222-2222-222222222222'),
    false
  );
});

test('type refusé', async () => {
  const bytes = new Uint8Array([0x25, 0x50, 0x44, 0x46, 0x2d]);
  const detected = await detectContent('profile', bytes);
  assert.equal(detected, null);
  const result = validateUpload('profile', bytes, detected);
  assert.equal(result.ok, false);
  if (result.ok) assert.fail('PDF doit être refusé pour profile');
  assert.equal(result.code, 'type_refused');
});

test('type non reconnu est refusé avant envoi', async () => {
  const gif = new TextEncoder().encode('GIF89a');
  const detected = await detectContent('identity', gif);
  assert.equal(detected, null);
  const result = validateUpload('identity', gif, detected);
  assert.equal(result.ok, false);
  if (result.ok) assert.fail('GIF doit être refusé');
  assert.equal(result.code, 'type_refused');
});

test('succès JPEG profile et PDF identity', async () => {
  const jpeg = new Uint8Array([0xff, 0xd8, 0xff, 0xe0]);
  assert.equal(await detectContent('profile', jpeg), 'image/jpeg');
  assert.deepEqual(validateUpload('profile', jpeg, 'image/jpeg'), {
    ok: true,
    detectedType: 'image/jpeg'
  });

  const pdf = new Uint8Array([0x25, 0x50, 0x44, 0x46, 0x2d]);
  assert.equal(await detectContent('identity', pdf), 'application/pdf');
  assert.deepEqual(validateUpload('identity', pdf, 'application/pdf'), {
    ok: true,
    detectedType: 'application/pdf'
  });
});

test('Content-Length dépasse la limite avant lecture', () => {
  const request = new Request('https://gateway.test/api/v1/files/profile', {
    method: 'POST',
    headers: { 'Content-Length': String(categoryLimit('profile') + 1) },
    body: new Uint8Array([0xff, 0xd8, 0xff])
  });
  assert.equal(contentLengthExceeds(request, 'profile'), true);
});

test('lecture streaming refuse dès le dépassement et annule le flux', async () => {
  let cancelled = false;
  let pullCount = 0;
  const stream = new ReadableStream<Uint8Array>({
    pull(controller) {
      if (pullCount === 0) {
        pullCount += 1;
        controller.enqueue(new Uint8Array(categoryLimit('vehicle')));
      } else {
        controller.enqueue(new Uint8Array([0xff]));
      }
    },
    cancel() {
      cancelled = true;
    }
  });
  const result = await readLimitedStream(stream, 'vehicle');
  assert.equal(result.ok, false);
  if (result.ok) assert.fail('Le flux doit être refusé');
  assert.equal(result.code, 'file_too_large');
  assert.equal(cancelled, true);
});

test('quota refuse à 20 fichiers par utilisateur et catégorie', () => {
  assert.equal(hasReachedQuota(19), false);
  assert.equal(hasReachedQuota(20), true);
  assert.equal(hasReachedQuota(21), true);
});

test('origines CORS proviennent de la configuration séparée par virgules', () => {
  const staging = parseAllowedOrigins(
    'http://localhost:8080, http://localhost:8081'
  );
  assert.equal(staging.has('http://localhost:8080'), true);
  assert.equal(staging.has('http://localhost:8081'), true);
  assert.equal(staging.has('https://example.com'), false);

  const production = parseAllowedOrigins('https://montotem.vercel.app');
  assert.equal(production.has('https://montotem.vercel.app'), true);
  assert.equal(production.has('http://localhost:8080'), false);
});
