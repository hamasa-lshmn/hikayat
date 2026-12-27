import { neon } from '@neondatabase/serverless';

export interface RateLimitBinding {
  limit(options: { key: string }): Promise<{ success: boolean }>;
}

export interface Env {
  NEON_DATABASE_URL: string;
  HIKAYAT_MEDIA: R2Bucket;
  JOIN_RATE_LIMITER?: RateLimitBinding;
  API_RATE_LIMITER?: RateLimitBinding;
}

const MAX_JSON_BYTES = 64 * 1024; // 64 KB
const MAX_PHOTO_BYTES = 5 * 1024 * 1024; // 5 MB
const MAX_AUDIO_BYTES = 15 * 1024 * 1024; // 15 MB

const UUID_RE =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const SHA256_RE = /^[0-9a-f]{64}$/;

// Per-isolate fallback sliding-window rate limiter when CF Rate Limit bindings
// are not attached.
const buckets = new Map<string, { count: number; resetAt: number }>();

async function checkRateLimit(
  env: Env,
  req: Request,
  bucketName: 'join' | 'api',
  maxRequests: number,
  windowMs: number
): Promise<boolean> {
  const ip =
    req.headers.get('CF-Connecting-IP') ??
    req.headers.get('X-Forwarded-For')?.split(',')[0]?.trim() ??
    'unknown';
  const key = `${bucketName}:${ip}`;

  const cfLimiter =
    bucketName === 'join' ? env.JOIN_RATE_LIMITER : env.API_RATE_LIMITER;
  if (cfLimiter) {
    const res = await cfLimiter.limit({ key });
    return res.success;
  }

  const now = Date.now();
  const entry = buckets.get(key);
  if (!entry || now >= entry.resetAt) {
    if (buckets.size > 10_000) {
      for (const [k, v] of buckets) {
        if (now >= v.resetAt) buckets.delete(k);
      }
    }
    buckets.set(key, { count: 1, resetAt: now + windowMs });
    return true;
  }
  if (entry.count >= maxRequests) {
    return false;
  }
  entry.count += 1;
  return true;
}

function json(data: unknown, status = 200): Response {
  return new Response(JSON.stringify(data), {
    status,
    headers: {
      'Content-Type': 'application/json; charset=utf-8',
      'Cache-Control': 'private, no-store',
      'X-Content-Type-Options': 'nosniff',
    },
  });
}

function mapRpcError(errorCode: string): number {
  switch (errorCode) {
    case 'token':
      return 401;
    case 'forbidden':
    case 'removed':
    case 'cannot_remove_owner':
      return 403;
    case 'notfound':
    case 'code':
      return 404;
    case 'already_member':
      return 409;
    case 'expired':
      return 410;
    case 'too_large':
      return 413;
    default:
      return 400;
  }
}

function bearerToken(req: Request): string | null {
  const auth = req.headers.get('Authorization') ?? '';
  if (!auth.startsWith('Bearer ')) return null;
  const token = auth.slice(7).trim();
  if (token.length < 32 || token.length > 128) return null;
  return token;
}

async function readJsonBody<T>(req: Request): Promise<T> {
  const contentLen = Number(req.headers.get('Content-Length') ?? '0');
  if (Number.isFinite(contentLen) && contentLen > MAX_JSON_BYTES) {
    throw new HttpError(413, 'too_large');
  }
  const bytes = await readBoundedBytes(req, MAX_JSON_BYTES);
  const text = new TextDecoder().decode(bytes);
  try {
    return JSON.parse(text) as T;
  } catch {
    throw new HttpError(400, 'invalid_json');
  }
}

async function readBoundedBytes(
  req: Request,
  maxBytes: number
): Promise<Uint8Array> {
  const contentLen = Number(req.headers.get('Content-Length') ?? '0');
  if (Number.isFinite(contentLen) && contentLen > maxBytes) {
    throw new HttpError(413, 'too_large');
  }
  const stream = req.body;
  if (!stream) {
    throw new HttpError(400, 'empty_body');
  }
  const reader = stream.getReader();
  const chunks: Uint8Array[] = [];
  let total = 0;
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      if (!value) continue;
      total += value.byteLength;
      if (total > maxBytes) {
        await reader.cancel();
        throw new HttpError(413, 'too_large');
      }
      chunks.push(value);
    }
  } finally {
    reader.releaseLock();
  }
  if (total === 0) {
    throw new HttpError(400, 'empty_body');
  }
  const out = new Uint8Array(total);
  let offset = 0;
  for (const chunk of chunks) {
    out.set(chunk, offset);
    offset += chunk.byteLength;
  }
  return out;
}

async function sha256Hex(bytes: Uint8Array): Promise<string> {
  const digest = await crypto.subtle.digest('SHA-256', bytes);
  return Array.from(new Uint8Array(digest))
    .map((b) => b.toString(16).padStart(2, '0'))
    .join('');
}

function decodeBase64Utf8(headerValue: string | null, maxChars: number): string | null {
  if (!headerValue) return null;
  const trimmed = headerValue.trim();
  if (!trimmed) return null;
  if (trimmed.length > maxChars * 4) {
    throw new HttpError(400, 'header_too_large');
  }
  try {
    const bin = atob(trimmed);
    const bytes = new Uint8Array(bin.length);
    for (let i = 0; i < bin.length; i++) {
      bytes[i] = bin.charCodeAt(i);
    }
    const text = new TextDecoder('utf-8', { fatal: true }).decode(bytes);
    return text.slice(0, maxChars);
  } catch {
    throw new HttpError(400, 'invalid_header_encoding');
  }
}

function decodeBase64Bytes(b64: string): Uint8Array {
  const bin = atob(b64);
  const bytes = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) {
    bytes[i] = bin.charCodeAt(i);
  }
  return bytes;
}

function parseOptionalInt(
  headerValue: string | null,
  min: number,
  max: number
): number | null {
  if (headerValue == null || headerValue.trim() === '') return null;
  const n = Number(headerValue);
  if (!Number.isInteger(n) || n < min || n > max) {
    throw new HttpError(400, 'invalid_number');
  }
  return n;
}

class HttpError extends Error {
  constructor(public readonly status: number, public readonly code: string) {
    super(code);
  }
}

type RpcResult = Record<string, unknown>;

async function callRpc(
  env: Env,
  query: string,
  params: unknown[]
): Promise<RpcResult> {
  const sql = neon(env.NEON_DATABASE_URL);
  const rows = (await sql.query(query, params)) as Array<{ r: RpcResult }>;
  const res = rows[0]?.r;
  if (!res || typeof res !== 'object') {
    throw new HttpError(502, 'rpc_empty');
  }
  return res;
}

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    try {
      const url = new URL(request.url);
      const path = url.pathname;
      const method = request.method.toUpperCase();

      if (method === 'GET' && path === '/health') {
        return json({ ok: true });
      }

      if (!env.NEON_DATABASE_URL) {
        return json({ error: 'server_not_configured' }, 503);
      }

      // General API rate limit: 120 requests / minute / IP.
      if (!(await checkRateLimit(env, request, 'api', 120, 60_000))) {
        return json({ error: 'rate_limited' }, 429);
      }

      // POST /v1/albums — create shared album
      if (method === 'POST' && path === '/v1/albums') {
        if (!(await checkRateLimit(env, request, 'join', 10, 5 * 60_000))) {
          return json({ error: 'rate_limited' }, 429);
        }
        const body = await readJsonBody<{
          name?: string;
          pubkey?: string;
          title?: string;
          side?: string;
        }>(request);
        const r = await callRpc(
          env,
          'select public.hk_create_album($1, $2, $3, $4) as r',
          [
            body.name ?? '',
            body.pubkey ?? '',
            body.title ?? '',
            body.side ?? 'family',
          ]
        );
        if (typeof r.error === 'string') {
          return json(r, mapRpcError(r.error));
        }
        return json(r, 201);
      }

      // POST /v1/albums/join — join shared album by invite code
      if (method === 'POST' && path === '/v1/albums/join') {
        // Strict brute-force limit on invite codes: 10 attempts / 5 min / IP.
        if (!(await checkRateLimit(env, request, 'join', 10, 5 * 60_000))) {
          return json({ error: 'rate_limited' }, 429);
        }
        const body = await readJsonBody<{
          code?: string;
          name?: string;
          pubkey?: string;
          existing_token?: string | null;
        }>(request);
        const r = await callRpc(
          env,
          'select public.hk_join($1, $2, $3, $4) as r',
          [
            body.code ?? '',
            body.name ?? '',
            body.pubkey ?? '',
            body.existing_token ?? null,
          ]
        );
        if (typeof r.error === 'string') {
          return json(r, mapRpcError(r.error));
        }
        return json(r, 200);
      }

      // All /v1/album/* routes require a valid Bearer device token.
      const token = bearerToken(request);
      if (!token) {
        return json({ error: 'token' }, 401);
      }

      // GET /v1/album/state
      if (method === 'GET' && path === '/v1/album/state') {
        const r = await callRpc(env, 'select public.hk_state($1) as r', [token]);
        if (typeof r.error === 'string') {
          return json(r, mapRpcError(r.error));
        }
        return json(r, 200);
      }

      // POST /v1/album/photos — binary photo upload -> R2 + Neon metadata
      if (method === 'POST' && path === '/v1/album/photos') {
        const expectedSha = (request.headers.get('X-Hikayat-Sha256') ?? '')
          .trim()
          .toLowerCase();
        if (!SHA256_RE.test(expectedSha)) {
          return json({ error: 'invalid_sha256' }, 400);
        }
        const width = parseOptionalInt(
          request.headers.get('X-Hikayat-Width'),
          0,
          20000
        );
        const height = parseOptionalInt(
          request.headers.get('X-Hikayat-Height'),
          0,
          20000
        );
        const caption = decodeBase64Utf8(
          request.headers.get('X-Hikayat-Caption-B64'),
          1000
        );
        const takenAtRaw = request.headers.get('X-Hikayat-Taken-At')?.trim();
        const takenAt =
          takenAtRaw && !Number.isNaN(Date.parse(takenAtRaw))
            ? new Date(takenAtRaw).toISOString()
            : null;

        const who = await callRpc(env, 'select public.hk_whoami($1) as r', [
          token,
        ]);
        if (typeof who.error === 'string') {
          return json(who, mapRpcError(who.error));
        }
        const albumId = String(who.album_id);

        const bytes = await readBoundedBytes(request, MAX_PHOTO_BYTES);
        const actualSha = await sha256Hex(bytes);
        if (actualSha !== expectedSha) {
          return json({ error: 'hash_mismatch' }, 400);
        }

        const key = `albums/${albumId}/photos/${actualSha}.jpg`;
        const contentType =
          request.headers.get('Content-Type')?.split(';')[0]?.trim() ||
          'image/jpeg';

        await env.HIKAYAT_MEDIA.put(key, bytes, {
          httpMetadata: { contentType },
          customMetadata: { sha256: actualSha, albumId },
        });

        const r = await callRpc(
          env,
          'select public.hk_add_photo($1, $2, $3, $4, $5, $6::timestamptz, $7, $8, $9) as r',
          [
            token,
            actualSha,
            width,
            height,
            caption,
            takenAt,
            key,
            bytes.byteLength,
            null,
          ]
        );
        if (typeof r.error === 'string') {
          await env.HIKAYAT_MEDIA.delete(key);
          return json(r, mapRpcError(r.error));
        }
        return json(r, 201);
      }

      // GET /v1/album/photos/:id — binary photo download from R2
      const photoMatch = /^\/v1\/album\/photos\/([^/]+)$/.exec(path);
      if (photoMatch) {
        const photoId = photoMatch[1]!;
        if (!UUID_RE.test(photoId)) {
          return json({ error: 'invalid_id' }, 400);
        }

        if (method === 'GET') {
          const r = await callRpc(
            env,
            'select public.hk_get_photo($1, $2::uuid) as r',
            [token, photoId]
          );
          if (typeof r.error === 'string') {
            return json(r, mapRpcError(r.error));
          }

          const key = typeof r.recovery_key === 'string' ? r.recovery_key : '';
          const sha = typeof r.sha256 === 'string' ? r.sha256 : '';
          if (key && key !== 'inline') {
            const obj = await env.HIKAYAT_MEDIA.get(key);
            if (!obj) {
              return json({ error: 'media_missing' }, 404);
            }
            return new Response(obj.body, {
              status: 200,
              headers: {
                'Content-Type': obj.httpMetadata?.contentType ?? 'image/jpeg',
                'X-Hikayat-Sha256': sha,
                'Cache-Control': 'private, no-store',
                'X-Content-Type-Options': 'nosniff',
              },
            });
          }

          if (typeof r.blob_b64 === 'string' && r.blob_b64.length > 0) {
            const bytes = decodeBase64Bytes(r.blob_b64);
            return new Response(bytes, {
              status: 200,
              headers: {
                'Content-Type': 'image/jpeg',
                'X-Hikayat-Sha256': sha,
                'Cache-Control': 'private, no-store',
                'X-Content-Type-Options': 'nosniff',
              },
            });
          }

          return json({ error: 'media_missing' }, 404);
        }

        if (method === 'DELETE') {
          const r = await callRpc(
            env,
            'select public.hk_delete_photo($1, $2::uuid) as r',
            [token, photoId]
          );
          if (typeof r.error === 'string') {
            return json(r, mapRpcError(r.error));
          }
          const keysToDelete: string[] = [];
          if (typeof r.recovery_key === 'string' && r.recovery_key !== 'inline') {
            keysToDelete.push(r.recovery_key);
          }
          if (Array.isArray(r.story_keys)) {
            for (const k of r.story_keys) {
              if (typeof k === 'string' && k !== 'inline') {
                keysToDelete.push(k);
              }
            }
          }
          if (keysToDelete.length > 0) {
            await env.HIKAYAT_MEDIA.delete(keysToDelete);
          }
          return json({ deleted: true, id: photoId }, 200);
        }
      }

      // POST /v1/album/stories — binary voice story upload -> R2 + Neon metadata
      if (method === 'POST' && path === '/v1/album/stories') {
        const expectedSha = (request.headers.get('X-Hikayat-Sha256') ?? '')
          .trim()
          .toLowerCase();
        if (!SHA256_RE.test(expectedSha)) {
          return json({ error: 'invalid_sha256' }, 400);
        }
        const durationMs = parseOptionalInt(
          request.headers.get('X-Hikayat-Duration-Ms'),
          1,
          3_600_000
        );
        if (durationMs == null) {
          return json({ error: 'invalid_duration' }, 400);
        }
        const photoIdRaw = request.headers.get('X-Hikayat-Photo-Id')?.trim();
        const photoId = photoIdRaw && photoIdRaw.length > 0 ? photoIdRaw : null;
        if (photoId && !UUID_RE.test(photoId)) {
          return json({ error: 'invalid_photo_id' }, 400);
        }
        const title = decodeBase64Utf8(
          request.headers.get('X-Hikayat-Title-B64'),
          200
        );
        const peaksB64 = request.headers.get('X-Hikayat-Peaks-B64')?.trim() || null;
        if (peaksB64 && peaksB64.length > 12_000) {
          return json({ error: 'invalid_peaks' }, 400);
        }

        const who = await callRpc(env, 'select public.hk_whoami($1) as r', [
          token,
        ]);
        if (typeof who.error === 'string') {
          return json(who, mapRpcError(who.error));
        }
        const albumId = String(who.album_id);

        const bytes = await readBoundedBytes(request, MAX_AUDIO_BYTES);
        const actualSha = await sha256Hex(bytes);
        if (actualSha !== expectedSha) {
          return json({ error: 'hash_mismatch' }, 400);
        }

        const key = `albums/${albumId}/stories/${actualSha}.m4a`;
        const contentType =
          request.headers.get('Content-Type')?.split(';')[0]?.trim() ||
          'audio/mp4';

        await env.HIKAYAT_MEDIA.put(key, bytes, {
          httpMetadata: { contentType },
          customMetadata: { sha256: actualSha, albumId },
        });

        const r = await callRpc(
          env,
          'select public.hk_add_story($1, $2::uuid, $3, $4, $5, $6, $7, $8, $9) as r',
          [
            token,
            photoId,
            title,
            durationMs,
            peaksB64,
            actualSha,
            key,
            bytes.byteLength,
            null,
          ]
        );
        if (typeof r.error === 'string') {
          await env.HIKAYAT_MEDIA.delete(key);
          return json(r, mapRpcError(r.error));
        }
        return json(r, 201);
      }

      // GET/DELETE /v1/album/stories/:id
      const storyMatch = /^\/v1\/album\/stories\/([^/]+)$/.exec(path);
      if (storyMatch) {
        const storyId = storyMatch[1]!;
        if (!UUID_RE.test(storyId)) {
          return json({ error: 'invalid_id' }, 400);
        }

        if (method === 'GET') {
          const r = await callRpc(
            env,
            'select public.hk_get_story($1, $2::uuid) as r',
            [token, storyId]
          );
          if (typeof r.error === 'string') {
            return json(r, mapRpcError(r.error));
          }

          const key = typeof r.storage_key === 'string' ? r.storage_key : '';
          const sha = typeof r.sha256 === 'string' ? r.sha256 : '';
          if (key && key !== 'inline') {
            const obj = await env.HIKAYAT_MEDIA.get(key);
            if (!obj) {
              return json({ error: 'media_missing' }, 404);
            }
            return new Response(obj.body, {
              status: 200,
              headers: {
                'Content-Type': obj.httpMetadata?.contentType ?? 'audio/mp4',
                'X-Hikayat-Sha256': sha,
                'Cache-Control': 'private, no-store',
                'X-Content-Type-Options': 'nosniff',
              },
            });
          }

          if (typeof r.audio_b64 === 'string' && r.audio_b64.length > 0) {
            const bytes = decodeBase64Bytes(r.audio_b64);
            return new Response(bytes, {
              status: 200,
              headers: {
                'Content-Type': 'audio/mp4',
                'X-Hikayat-Sha256': sha,
                'Cache-Control': 'private, no-store',
                'X-Content-Type-Options': 'nosniff',
              },
            });
          }

          return json({ error: 'media_missing' }, 404);
        }

        if (method === 'DELETE') {
          const r = await callRpc(
            env,
            'select public.hk_delete_story($1, $2::uuid) as r',
            [token, storyId]
          );
          if (typeof r.error === 'string') {
            return json(r, mapRpcError(r.error));
          }
          if (typeof r.storage_key === 'string' && r.storage_key !== 'inline') {
            await env.HIKAYAT_MEDIA.delete(r.storage_key);
          }
          return json({ deleted: true, id: storyId }, 200);
        }
      }

      // POST /v1/album/rotate-code — owner-only invite code rotation
      if (method === 'POST' && path === '/v1/album/rotate-code') {
        const r = await callRpc(env, 'select public.hk_rotate_code($1) as r', [
          token,
        ]);
        if (typeof r.error === 'string') {
          return json(r, mapRpcError(r.error));
        }
        return json(r, 200);
      }

      // DELETE /v1/album/members/:id — owner-only member removal
      const memberMatch = /^\/v1\/album\/members\/([^/]+)$/.exec(path);
      if (memberMatch && method === 'DELETE') {
        const memberId = memberMatch[1]!;
        if (!UUID_RE.test(memberId)) {
          return json({ error: 'invalid_id' }, 400);
        }
        const r = await callRpc(
          env,
          'select public.hk_remove_member($1, $2::uuid) as r',
          [token, memberId]
        );
        if (typeof r.error === 'string') {
          return json(r, mapRpcError(r.error));
        }
        return json(r, 200);
      }

      return json({ error: 'not_found' }, 404);
    } catch (err) {
      if (err instanceof HttpError) {
        return json({ error: err.code }, err.status);
      }
      return json({ error: 'internal_error' }, 500);
    }
  },
};
