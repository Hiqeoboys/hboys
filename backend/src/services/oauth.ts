import { randomBytes, scryptSync, timingSafeEqual } from 'node:crypto';
import { OAuth2Client } from 'google-auth-library';
import { SignJWT, createRemoteJWKSet, jwtVerify } from 'jose';
import type { AppEnv } from '../config/env.js';

export interface VerifiedOAuthIdentity {
  provider: 'google' | 'apple';
  subject: string;
  email: string | null;
  emailVerified: boolean;
  fullName: string | null;
  avatarUrl: string | null;
}

export interface OAuthVerifier {
  verifyGoogleIdToken(idToken: string): Promise<VerifiedOAuthIdentity>;
  verifyAppleIdToken(idToken: string): Promise<VerifiedOAuthIdentity>;
  exchangeGoogleCode(code: string, redirectUri: string): Promise<VerifiedOAuthIdentity>;
}

const googleClient = new OAuth2Client();
const appleJwks = createRemoteJWKSet(new URL('https://appleid.apple.com/auth/keys'));

export function createOAuthVerifier(env: AppEnv): OAuthVerifier {
  return {
    async verifyGoogleIdToken(idToken: string): Promise<VerifiedOAuthIdentity> {
      if (env.googleClientIds.length === 0) {
        throw new Error('GOOGLE_OAUTH_NOT_CONFIGURED');
      }
      const ticket = await googleClient.verifyIdToken({
        idToken,
        audience: env.googleClientIds,
      });
      const payload = ticket.getPayload();
      if (!payload || !payload.sub) {
        throw new Error('INVALID_GOOGLE_TOKEN');
      }
      return {
        provider: 'google',
        subject: payload.sub,
        email: payload.email ?? null,
        emailVerified: payload.email_verified ?? false,
        fullName: payload.name ?? null,
        avatarUrl: payload.picture ?? null,
      };
    },

    async verifyAppleIdToken(idToken: string): Promise<VerifiedOAuthIdentity> {
      if (env.appleClientIds.length === 0) {
        throw new Error('APPLE_OAUTH_NOT_CONFIGURED');
      }
      const { payload } = await jwtVerify(idToken, appleJwks, {
        algorithms: ['RS256'],
        issuer: 'https://appleid.apple.com',
        audience: env.appleClientIds,
      });
      if (!payload.sub || typeof payload.sub !== 'string') {
        throw new Error('INVALID_APPLE_TOKEN');
      }
      return {
        provider: 'apple',
        subject: payload.sub,
        email: typeof payload.email === 'string' ? payload.email : null,
        emailVerified:
          payload.email_verified === true || payload.email_verified === 'true',
        fullName: null,
        avatarUrl: null,
      };
    },

    async exchangeGoogleCode(
      code: string,
      redirectUri: string,
    ): Promise<VerifiedOAuthIdentity> {
      const clientId = env.googleClientIds[0];
      if (!clientId || !env.GOOGLE_OAUTH_CLIENT_SECRET) {
        throw new Error('GOOGLE_OAUTH_WEB_NOT_CONFIGURED');
      }
      const body = new URLSearchParams({
        code,
        client_id: clientId,
        client_secret: env.GOOGLE_OAUTH_CLIENT_SECRET,
        redirect_uri: redirectUri,
        grant_type: 'authorization_code',
      });
      const res = await fetch('https://oauth2.googleapis.com/token', {
        method: 'POST',
        headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
        body: body.toString(),
      });
      if (!res.ok) {
        throw new Error(`GOOGLE_CODE_EXCHANGE_FAILED_${res.status}`);
      }
      const json = (await res.json()) as { id_token?: string };
      if (!json.id_token) {
        throw new Error('GOOGLE_NO_ID_TOKEN');
      }
      return this.verifyGoogleIdToken(json.id_token);
    },
  };
}

export function hashScryptPassword(plain: string): string {
  const salt = randomBytes(16).toString('hex');
  const derived = scryptSync(plain, salt, 64).toString('hex');
  return `scrypt$${salt}$${derived}`;
}

export function verifyScryptPassword(plain: string, storedHash: string | null): boolean {
  if (!storedHash) return false;
  const parts = storedHash.split('$');
  if (parts.length !== 3 || parts[0] !== 'scrypt') return false;
  const [, salt, expectedHex] = parts;
  if (!salt || !expectedHex) return false;
  try {
    const derived = scryptSync(plain, salt, 64);
    const expected = Buffer.from(expectedHex, 'hex');
    if (derived.length !== expected.length) return false;
    return timingSafeEqual(derived, expected);
  } catch {
    return false;
  }
}

const stateEnc = new TextEncoder();

export interface OAuthStateClaims {
  provider: 'google' | 'apple';
  redirectTo: string;
  mode: 'login' | 'link';
  linkUserId?: string;
}

export async function signOAuthState(
  claims: OAuthStateClaims,
  env: AppEnv,
): Promise<string> {
  return new SignJWT({
    provider: claims.provider,
    redirectTo: claims.redirectTo,
    mode: claims.mode,
    linkUserId: claims.linkUserId ?? null,
  })
    .setProtectedHeader({ alg: 'HS256' })
    .setIssuer(env.JWT_ISSUER)
    .setAudience('hiqeo-oauth-state')
    .setIssuedAt()
    .setExpirationTime('10m')
    .sign(stateEnc.encode(env.JWT_REFRESH_SECRET));
}

export async function verifyOAuthState(
  token: string,
  env: AppEnv,
): Promise<OAuthStateClaims> {
  const { payload } = await jwtVerify(token, stateEnc.encode(env.JWT_REFRESH_SECRET), {
    algorithms: ['HS256'],
    issuer: env.JWT_ISSUER,
    audience: 'hiqeo-oauth-state',
  });
  return {
    provider: payload.provider === 'apple' ? 'apple' : 'google',
    redirectTo: typeof payload.redirectTo === 'string' ? payload.redirectTo : '',
    mode: payload.mode === 'link' ? 'link' : 'login',
    linkUserId:
      typeof payload.linkUserId === 'string' ? payload.linkUserId : undefined,
  };
}
