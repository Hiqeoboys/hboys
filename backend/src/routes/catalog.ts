import { gzipSync } from 'node:zlib';
import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { cacheGetJson, cacheSetJson } from '../redis/client.js';
import type { AppDeps } from './deps.js';

export async function registerCatalogRoutes(
  app: FastifyInstance,
  deps: AppDeps,
): Promise<void> {
  app.get('/v1/catalog/mountains', async (request, reply) => {
    const parsedQ = z
      .object({
        updated_after: z.string().max(64).optional(),
        q: z.string().max(160).optional(),
      })
      .strict()
      .safeParse(request.query ?? {});
    if (!parsedQ.success) return reply.code(400).send({ code: 'INVALID_QUERY' });
    const q = parsedQ.data;
    if (q.updated_after) {
      const parsed = Date.parse(q.updated_after);
      if (Number.isFinite(parsed)) {
        const res = await deps.db.query(
          `SELECT * FROM public.mountain_trail_guides
           WHERE updated_at > $1::timestamptz
           ORDER BY mountain_name ASC, route_name ASC`,
          [new Date(parsed).toISOString()],
        );
        return { trails: res.rows, cached: false };
      }
    }

    const cacheKey = 'catalog:mountains:all';
    const cached = await cacheGetJson<{ trails: unknown[] }>(deps.redis, cacheKey);
    if (cached) return { ...cached, cached: true };

    const res = await deps.db.query(
      `SELECT * FROM public.mountain_trail_guides
       ORDER BY mountain_name ASC, route_name ASC`,
    );
    const payload = { trails: res.rows };
    await cacheSetJson(deps.redis, cacheKey, payload, 180);
    return { ...payload, cached: false };
  });

  app.get('/v1/catalog/mountains/:trailId', async (request, reply) => {
    const params = z
      .object({ trailId: z.string().regex(/^[a-z0-9_]+$/) })
      .strict()
      .safeParse(request.params);
    if (!params.success) return reply.code(400).send({ code: 'INVALID_TRAIL_ID' });

    const cacheKey = `catalog:mountains:one:${params.data.trailId}`;
    const cached = await cacheGetJson<{ trail: unknown }>(deps.redis, cacheKey);
    if (cached) return { ...cached, cached: true };

    const res = await deps.db.query(
      `SELECT * FROM public.mountain_trail_guides WHERE trail_id = $1 LIMIT 1`,
      [params.data.trailId],
    );
    if (!res.rows[0]) return reply.code(404).send({ code: 'TRAIL_NOT_FOUND' });

    const payload = { trail: res.rows[0] };
    await cacheSetJson(deps.redis, cacheKey, payload, 180);
    return { ...payload, cached: false };
  });

  app.get('/v1/catalog/gpx/:trailId', async (request, reply) => {
    const params = z
      .object({ trailId: z.string().regex(/^[a-z0-9_]+$/) })
      .strict()
      .safeParse(request.params);
    if (!params.success) return reply.code(400).send({ code: 'INVALID_TRAIL_ID' });

    const res = await deps.db.query<{
      trail_id: string;
      mountain_id: string;
      gpx_filename: string;
      gpx_content: string;
      gpx_version: number;
      gpx_checksum: string;
      gpx_size_bytes: number;
      updated_at: string;
    }>(
      `SELECT trail_id, mountain_id, gpx_filename, gpx_content,
              gpx_version, gpx_checksum, gpx_size_bytes, updated_at
       FROM public.trail_gpx_files
       WHERE trail_id = $1
       LIMIT 1`,
      [params.data.trailId],
    );
    const row = res.rows[0];
    if (!row) return reply.code(404).send({ code: 'GPX_NOT_FOUND' });

    const etag = `"${row.gpx_checksum}"`;
    const ifNoneMatch = request.headers['if-none-match'];
    if (
      typeof ifNoneMatch === 'string' &&
      ifNoneMatch
        .split(',')
        .map((s) => s.trim())
        .some((tag) => tag === etag || tag === row.gpx_checksum)
    ) {
      return reply
        .code(304)
        .header('ETag', etag)
        .header('X-Gpx-Version', String(row.gpx_version))
        .header('X-Trail-Id', row.trail_id)
        .send();
    }

    reply
      .header('Content-Type', 'application/gpx+xml; charset=utf-8')
      .header('ETag', etag)
      .header('X-Gpx-Version', String(row.gpx_version))
      .header('X-Trail-Id', row.trail_id)
      .header('Cache-Control', 'public, max-age=3600')
      .header('Vary', 'Accept-Encoding');

    const acceptEncoding = String(request.headers['accept-encoding'] ?? '').toLowerCase();
    if (acceptEncoding.includes('gzip')) {
      const gz = gzipSync(Buffer.from(row.gpx_content, 'utf8'));
      return reply.header('Content-Encoding', 'gzip').send(gz);
    }
    return reply.send(row.gpx_content);
  });

  app.get('/v1/catalog/mountains/:mountainId/gpx', async (request, reply) => {
    const params = z
      .object({ mountainId: z.string().regex(/^[a-z0-9_]+$/) })
      .strict()
      .safeParse(request.params);
    const q = z
      .object({
        include_content: z
          .enum(['true', 'false', '1', '0'])
          .optional()
          .transform((v) => v === 'true' || v === '1'),
      })
      .strict()
      .safeParse(request.query);
    if (!params.success || !q.success) {
      return reply.code(400).send({ code: 'INVALID_MOUNTAIN_ID' });
    }

    const includeContent = q.data.include_content ?? false;
    const cols = includeContent
      ? 'trail_id, mountain_id, gpx_filename, gpx_version, gpx_checksum, gpx_size_bytes, updated_at, gpx_content'
      : 'trail_id, mountain_id, gpx_filename, gpx_version, gpx_checksum, gpx_size_bytes, updated_at';
    const res = await deps.db.query(
      `SELECT ${cols}
       FROM public.trail_gpx_files
       WHERE mountain_id = $1
       ORDER BY trail_id ASC`,
      [params.data.mountainId],
    );
    return { items: res.rows };
  });

  app.get('/v1/catalog/tourism', async (request, reply) => {
    const parsedQ = z
      .object({
        region: z.string().max(120).optional(),
        category: z.string().max(80).optional(),
      })
      .strict()
      .safeParse(request.query ?? {});
    if (!parsedQ.success) return reply.code(400).send({ code: 'INVALID_QUERY' });
    const q = parsedQ.data;
    const region = (q.region ?? '').trim();
    const category = (q.category ?? '').trim();
    const cacheKey = `catalog:tourism:${region || 'all'}:${category || 'all'}`;
    const cached = await cacheGetJson<{ spots: unknown[] }>(deps.redis, cacheKey);
    if (cached) return { ...cached, cached: true };

    const res = await deps.db.query(
      `SELECT * FROM public.tourism_spots
       WHERE is_active = true
         AND ($1 = '' OR lower(region) = lower($1))
         AND ($2 = '' OR lower(category) = lower($2))
       ORDER BY region ASC, name ASC`,
      [region, category],
    );
    const payload = { spots: res.rows };
    await cacheSetJson(deps.redis, cacheKey, payload, 300);
    return { ...payload, cached: false };
  });

  app.get('/v1/weather/route', async (request, reply) => {
    const q = z
      .object({
        lat: z.coerce.number().min(-90).max(90),
        lon: z.coerce.number().min(-180).max(180),
      })
      .strict()
      .safeParse(request.query);
    if (!q.success) {
      return reply.code(400).send({ code: 'INVALID_COORDINATES' });
    }

    const rLat = q.data.lat.toFixed(2);
    const rLon = q.data.lon.toFixed(2);
    const cacheKey = `weather:route:${rLat}:${rLon}`;
    const cached = await cacheGetJson<Record<string, unknown>>(deps.redis, cacheKey);
    if (cached) return { ...cached, cached: true };

    const url = new URL('https://api.open-meteo.com/v1/forecast');
    url.searchParams.set('latitude', String(q.data.lat));
    url.searchParams.set('longitude', String(q.data.lon));
    url.searchParams.set(
      'hourly',
      'temperature_2m,precipitation_probability,precipitation,wind_speed_10m,weather_code',
    );
    url.searchParams.set(
      'daily',
      'weather_code,temperature_2m_max,temperature_2m_min,precipitation_sum',
    );
    url.searchParams.set('timezone', 'Asia/Jakarta');
    url.searchParams.set('forecast_days', '4');

    const res = await fetch(url.toString(), { signal: AbortSignal.timeout(8000) });
    if (!res.ok) {
      return reply.code(502).send({ code: 'WEATHER_UPSTREAM_ERROR' });
    }
    const forecast = (await res.json()) as Record<string, unknown>;
    await cacheSetJson(deps.redis, cacheKey, forecast, 180);
    return { ...forecast, cached: false };
  });
}
