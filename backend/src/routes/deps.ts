import type { AppEnv } from '../config/env.js';
import type { DbPoolLike } from '../db/pool.js';
import type { AuthGuards } from '../middleware/auth.js';
import type { RedisLike } from '../redis/client.js';
import type { OAuthVerifier } from '../services/oauth.js';
import type { R2Service } from '../services/r2.js';
import type { SecurityMonitorService } from '../services/securityMonitor.js';

export interface AppDeps {
  env: AppEnv;
  db: DbPoolLike;
  adminDb: DbPoolLike;
  adminDbIsolated: boolean;
  redis: RedisLike;
  r2: R2Service;
  oauth: OAuthVerifier;
  guards: AuthGuards;
  securityMonitor: SecurityMonitorService;
}
