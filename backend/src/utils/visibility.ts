import type { DbPoolLike } from '../db/pool.js';

export type Visibility = 'everyone' | 'friends' | 'none';

// Potongan SQL di bawah hanya menerima nama kolom atau parameter ($1), tidak pernah masukan pengguna.

/** ISO 8601 UTC dengan mikrodetik, supaya aman dipakai lagi sebagai kursor. */
export const isoUtcSql = (column: string): string =>
  `to_char(${column} AT TIME ZONE 'utc', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"')`;

/** Centang resmi: akun resmi atau admin. Setiap baris profil yang dikirim ke aplikasi wajib memakainya, bukan `is_official` mentah. */
export const officialSql = (profile: string): string =>
  `(${profile}.is_official OR ${profile}.role = 'admin')`;

/** Blokir berlaku dua arah: keduanya tidak saling melihat, siapa pun yang memblokir. */
export const blockedSql = (a: string, b: string): string =>
  `EXISTS (
     SELECT 1 FROM public.user_blocks ub
     WHERE (ub.blocker_id = ${a} AND ub.blocked_id = ${b})
        OR (ub.blocker_id = ${b} AND ub.blocked_id = ${a})
   )`;

/** Satu arah, untuk ruang bersama seperti komunitas: hanya yang memblokir berhenti melihat pesannya. */
export const blockedBy = (blocker: string, other: string): string =>
  `EXISTS (
     SELECT 1 FROM public.user_blocks ub
     WHERE ub.blocker_id = ${blocker} AND ub.blocked_id = ${other}
   )`;

export const friendsSql = (a: string, b: string): string =>
  `EXISTS (
     SELECT 1 FROM public.friendships f
     WHERE f.status = 'accepted'
       AND ((f.requester_id = ${a} AND f.addressee_id = ${b})
         OR (f.addressee_id = ${a} AND f.requester_id = ${b}))
   )`;

/** Satu-satunya aturan siapa yang boleh melihat Jejak. Butuh alias `jp` (jejak_posts) dan `p` (profil penulis). */
export const canSeeJejakSql = (viewer: string): string =>
  `(
     jp.author_id = ${viewer}
     OR (
       p.jejak_visibility <> 'none'
       AND NOT ${blockedSql(viewer, 'jp.author_id')}
       AND (
         (jp.visibility = 'public' AND p.jejak_visibility = 'everyone')
         OR ${friendsSql(viewer, 'jp.author_id')}
       )
     )
   )`;

/** Setelan visibilitas akun (statistik atau Jejak) terhadap satu pengunjung. Blokir diperiksa terpisah lewat [blockBetween]. */
export async function canView(
  db: DbPoolLike,
  viewerId: string,
  ownerId: string,
  visibility: Visibility,
): Promise<boolean> {
  if (ownerId === viewerId || visibility === 'everyone') return true;
  if (visibility !== 'friends') return false;
  const fr = await db.query<{ status: string }>(
    `SELECT status FROM public.friendships
     WHERE least(requester_id, addressee_id) = least($1::uuid, $2::uuid)
       AND greatest(requester_id, addressee_id) = greatest($1::uuid, $2::uuid)
       AND status = 'accepted'
     LIMIT 1`,
    [viewerId, ownerId],
  );
  return fr.rows.length > 0;
}

export async function blockBetween(
  db: DbPoolLike,
  viewerId: string,
  otherId: string,
): Promise<{ byViewer: boolean; byOther: boolean }> {
  if (viewerId === otherId) return { byViewer: false, byOther: false };
  const res = await db.query<{ blocker_id: string }>(
    `SELECT blocker_id FROM public.user_blocks
     WHERE (blocker_id = $1 AND blocked_id = $2) OR (blocker_id = $2 AND blocked_id = $1)`,
    [viewerId, otherId],
  );
  return {
    byViewer: res.rows.some((r) => r.blocker_id === viewerId),
    byOther: res.rows.some((r) => r.blocker_id === otherId),
  };
}
