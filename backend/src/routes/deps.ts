import type { AppEnv } from '../config/env.js';
import type { DbPoolLike } from '../db/pool.js';
import type { AuthGuards } from '../middleware/auth.js';
import type { RedisLike } from '../redis/client.js';
import type { OAuthVerifier } from '../services/oauth.js';
import type { R2Service } from '../services/r2.js';

export interface AppDeps {
  env: AppEnv;
  db: DbPoolLike;
  redis: RedisLike;
  r2: R2Service;
  oauth: OAuthVerifier;
  guards: AuthGuards;
}
