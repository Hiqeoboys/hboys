import type { FastifyInstance } from 'fastify';
import { verifyAccessToken } from '../services/jwt.js';
import type { AppDeps } from './deps.js';

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const MAX_WS_COMMUNITY_SUBS = 25;

export async function registerWsRoutes(
  app: FastifyInstance,
  deps: AppDeps,
): Promise<void> {
  app.get('/v1/ws', { websocket: true }, async (socket, request) => {
    const origin = request.headers.origin;
    if (
      origin &&
      deps.env.corsAllowedOrigins.length > 0 &&
      !deps.env.corsAllowedOrigins.includes(origin)
    ) {
      socket.close(4003, 'FORBIDDEN_ORIGIN');
      return;
    }

    const header = request.headers.authorization;
    const rawToken =
      header?.toLowerCase().startsWith('bearer ') ? header.slice(7).trim() : null;

    if (!rawToken) {
      socket.close(4001, 'AUTH_REQUIRED');
      return;
    }

    let userId: string;
    let tokenIat: number | undefined;
    try {
      const claims = await verifyAccessToken(rawToken, deps.env);
      userId = claims.sub;
      tokenIat = claims.iat;
    } catch {
      socket.close(4001, 'INVALID_TOKEN');
      return;
    }

    const userCheck = await deps.db.query<{ sessions_revoked_after?: string | Date | null }>(
      `SELECT sessions_revoked_after FROM public.profiles WHERE id = $1 LIMIT 1`,
      [userId],
    );
    if (userCheck.rows.length === 0) {
      socket.close(4001, 'ACCOUNT_NOT_FOUND');
      return;
    }

    const dbRevokedRaw = userCheck.rows[0]?.sessions_revoked_after;
    const dbRevokedMs =
      dbRevokedRaw instanceof Date
        ? dbRevokedRaw.getTime()
        : dbRevokedRaw
          ? Date.parse(String(dbRevokedRaw))
          : NaN;
    let revokedAfterSec = Number.isFinite(dbRevokedMs) ? Math.floor(dbRevokedMs / 1000) : null;
    try {
      const redisRevoked = await deps.redis.get(`auth:revoked_after:${userId}`);
      if (redisRevoked) {
        const parsed = Number.parseInt(redisRevoked, 10);
        if (Number.isFinite(parsed)) {
          revokedAfterSec = revokedAfterSec !== null ? Math.max(revokedAfterSec, parsed) : parsed;
        }
      }
    } catch {
      // non-fatal redis fallback to DB revocation timestamp
    }
    if (revokedAfterSec !== null && (typeof tokenIat !== 'number' || tokenIat <= revokedAfterSec)) {
      socket.close(4001, 'SESSION_REVOKED');
      return;
    }

    const sub = deps.redis.duplicate?.();
    const channels = new Set<string>([`user:${userId}`]);

    const onMessage = (channel: unknown, payload: unknown) => {
      if (typeof channel === 'string' && typeof payload === 'string' && channels.has(channel)) {
        if (socket.readyState === 1) {
          socket.send(payload);
        }
      }
    };

    if (sub && typeof sub.subscribe === 'function' && typeof sub.on === 'function') {
      sub.on('message', onMessage);
      await sub.subscribe(`user:${userId}`);
    }

    const heartbeat = setInterval(() => {
      if (socket.readyState === 1) {
        socket.ping();
      }
    }, 30_000);

    socket.on('message', async (raw: Buffer | string) => {
      try {
        const msg = JSON.parse(raw.toString()) as {
          type?: string;
          communityId?: string;
        };
        if (msg.type === 'ping') {
          socket.send(JSON.stringify({ event: 'pong', ts: Date.now() }));
          return;
        }
        if (msg.type === 'subscribe_community' && typeof msg.communityId === 'string') {
          const cid = msg.communityId.trim();
          if (!UUID_RE.test(cid)) return;
          const ch = `community:${cid}`;
          if (!channels.has(ch) && channels.size - 1 >= MAX_WS_COMMUNITY_SUBS) {
            return;
          }
          const check = await deps.db.query(
            `SELECT 1
             FROM public.communities c
             WHERE c.id = $1
               AND (
                 c.owner_id = $2
                 OR EXISTS (
                   SELECT 1 FROM public.community_members cm
                   WHERE cm.community_id = c.id AND cm.user_id = $2
                 )
                 OR EXISTS (
                   SELECT 1 FROM public.community_room_visits crv
                   WHERE crv.community_id = c.id AND crv.user_id = $2
                 )
               )
             LIMIT 1`,
            [cid, userId],
          );
          if (check.rows.length > 0) {
            channels.add(ch);
            await sub?.subscribe?.(ch);
          }
          return;
        }
        if (msg.type === 'unsubscribe_community' && typeof msg.communityId === 'string') {
          const cid = msg.communityId.trim();
          if (!UUID_RE.test(cid)) return;
          const ch = `community:${cid}`;
          channels.delete(ch);
          await sub?.unsubscribe?.(ch);
        }
      } catch {
        // ignore malformed websocket client message
      }
    });

    socket.on('close', async () => {
      clearInterval(heartbeat);
      try {
        await sub?.quit?.();
      } catch {
        // ignore
      }
    });
  });
}
