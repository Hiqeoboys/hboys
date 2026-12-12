export interface JejakFeedCandidate {
  id: string;
  authorId: string;
  likesCount: number;
  commentsCount: number;
  createdAtMs: number;
  isFriend: boolean;
  sharesCommunity: boolean;
  authorHasPlus: boolean;
  matchesMountain: boolean;
}

export interface RankedJejakEntry<T extends JejakFeedCandidate> {
  item: T;
  score: number;
}

export interface JejakCursorPayload {
  lastScore: number;
  lastCreatedAtMs: number;
  lastId: string;
}

/**
 * Menghitung skor mentah post Jejak:
 * - Time decay: meluruh seiring umur postingan (half-life ~18 jam)
 * - Engagement velocity: like (1.5x) & komentar (3x) per umur postingan
 * - Afinitas sosial: teman dekat (+1.25), anggota komunitas sama (+0.75), Plus (+0.45), gunung filter (+0.35)
 */
export function computeJejakBaseScore(
  candidate: JejakFeedCandidate,
  nowMs: number,
): number {
  const ageHours = Math.max(0.05, (nowMs - candidate.createdAtMs) / 3_600_000);
  const timeDecay = 1 / Math.pow(1 + ageHours / 18, 1.35);
  const engagementVelocity =
    (Math.max(0, candidate.likesCount) * 1.5 +
      Math.max(0, candidate.commentsCount) * 3.0) /
    Math.pow(ageHours + 1.0, 0.7);
  const affinityBoost =
    (candidate.isFriend ? 1.25 : 0) +
    (candidate.sharesCommunity ? 0.75 : 0) +
    (candidate.authorHasPlus ? 0.45 : 0) +
    (candidate.matchesMountain ? 0.35 : 0);

  return timeDecay * 2.5 + Math.log1p(engagementVelocity) * 1.2 + affinityBoost;
}

/**
 * Meranking kandidat dan menerapkan penalti diversitas author (0.65 ^ kemunculan author)
 * agar satu akun tidak mendominasi feed secara berturut-turut.
 */
export function rankJejakCandidates<T extends JejakFeedCandidate>(
  candidates: T[],
  options: { nowMs?: number; limit?: number; cursor?: JejakCursorPayload | null } = {},
): { ranked: Array<RankedJejakEntry<T>>; nextCursor: string | null } {
  const nowMs = options.nowMs ?? Date.now();
  const limit = Math.min(50, Math.max(1, options.limit ?? 20));
  const pool = candidates.map((item) => ({
    item,
    baseScore: computeJejakBaseScore(item, nowMs),
  }));

  const selected: Array<RankedJejakEntry<T>> = [];
  const authorCounts = new Map<string, number>();

  while (pool.length > 0 && selected.length < candidates.length) {
    let bestIdx = 0;
    let bestEffective = -Infinity;

    for (let i = 0; i < pool.length; i++) {
      const entry = pool[i];
      const seenCount = authorCounts.get(entry.item.authorId) ?? 0;
      const diversityMultiplier = Math.pow(0.65, seenCount);
      const effective = entry.baseScore * diversityMultiplier;

      if (
        effective > bestEffective ||
        (effective === bestEffective &&
          entry.item.createdAtMs > pool[bestIdx].item.createdAtMs)
      ) {
        bestEffective = effective;
        bestIdx = i;
      }
    }

    const [picked] = pool.splice(bestIdx, 1);
    authorCounts.set(
      picked.item.authorId,
      (authorCounts.get(picked.item.authorId) ?? 0) + 1,
    );
    selected.push({ item: picked.item, score: Number(bestEffective.toFixed(6)) });
  }

  let filtered = selected;
  if (options.cursor) {
    const c = options.cursor;
    filtered = selected.filter(
      (e) =>
        e.score < c.lastScore ||
        (e.score === c.lastScore &&
          (e.item.createdAtMs < c.lastCreatedAtMs ||
            (e.item.createdAtMs === c.lastCreatedAtMs && e.item.id < c.lastId))),
    );
  }

  const page = filtered.slice(0, limit);
  const hasMore = filtered.length > limit;
  const last = page.at(-1);
  const nextCursor =
    hasMore && last
      ? encodeJejakCursor({
          lastScore: last.score,
          lastCreatedAtMs: last.item.createdAtMs,
          lastId: last.item.id,
        })
      : null;

  return { ranked: page, nextCursor };
}

export function encodeJejakCursor(payload: JejakCursorPayload): string {
  return Buffer.from(JSON.stringify(payload), 'utf8').toString('base64url');
}

export function decodeJejakCursor(raw: string | undefined): JejakCursorPayload | null {
  if (!raw) return null;
  try {
    const parsed = JSON.parse(Buffer.from(raw, 'base64url').toString('utf8'));
    if (
      typeof parsed?.lastScore === 'number' &&
      typeof parsed?.lastCreatedAtMs === 'number' &&
      typeof parsed?.lastId === 'string'
    ) {
      return parsed as JejakCursorPayload;
    }
    return null;
  } catch {
    return null;
  }
}
