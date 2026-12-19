import assert from 'node:assert/strict';
import test from 'node:test';
import { validateAcademicEmail } from '../services/email.js';
import {
  decodeJejakCursor,
  rankJejakCandidates,
  type JejakFeedCandidate,
} from '../services/jejakRanker.js';
import {
  computeHikeLeaderboardEligibility,
  countWords,
  hasFullPlusSocial,
  isActivePlus,
  isLeaderboardPlusEligible,
  isLifetimePlan,
  normalizeUsername,
} from '../utils/plus.js';
import { isValidSessionDistance } from '../utils/sessionDistance.js';

test('Plus tier gating covers free, starter, student, student_alam, alam_monthly, annual, and expiry', () => {
  const future = new Date(Date.now() + 86_400_000).toISOString();
  const past = new Date(Date.now() - 86_400_000).toISOString();

  assert.equal(isActivePlus({ is_plus: false, plus_plan_id: 'free', plus_expires_at: future }), false);
  assert.equal(isActivePlus({ is_plus: true, plus_plan_id: 'free', plus_expires_at: future }), false);
  assert.equal(isActivePlus({ is_plus: true, plus_plan_id: 'starter', plus_expires_at: future }), true);
  assert.equal(isActivePlus({ is_plus: true, plus_plan_id: 'alam_monthly', plus_expires_at: future }), true);
  assert.equal(isActivePlus({ is_plus: true, plus_plan_id: 'student_alam', plus_expires_at: past }), false);

  assert.equal(isLeaderboardPlusEligible({ is_plus: true, plus_plan_id: 'starter', plus_expires_at: future }), false);
  assert.equal(isLeaderboardPlusEligible({ is_plus: true, plus_plan_id: 'alam_monthly', plus_expires_at: future }), false);
  assert.equal(isLeaderboardPlusEligible({ is_plus: false, plus_plan_id: 'annual', plus_expires_at: future }), false);
  assert.equal(isLeaderboardPlusEligible({ is_plus: true, plus_plan_id: '', plus_expires_at: future }), false);
  assert.equal(isLeaderboardPlusEligible({ is_plus: true, plus_plan_id: null, plus_expires_at: future }), false);

  for (const plan of [
    'student',
    'student_annual',
    'student_yearly',
    'student_alam',
    'mahasiswa',
    'mahasiswa_tahunan',
    'pelajar',
    'pelajar_tahunan',
    'plus_student_annual',
    'annual',
    'tahunan',
    'yearly',
    'plus_annual',
    'plus_yearly',
  ]) {
    assert.equal(
      isLeaderboardPlusEligible({ is_plus: true, plus_plan_id: plan, plus_expires_at: future }),
      true,
      `Expected plan ${plan} to be eligible`,
    );
  }

  // Ultima / Lifetime tidak boleh gugur karena plus_expires_at null atau terlewat
  for (const lifetimePlan of ['ultima', 'lifetime', 'founding', 'plus_ultima']) {
    assert.equal(isLifetimePlan(lifetimePlan), true);
    assert.equal(isActivePlus({ is_plus: true, plus_plan_id: lifetimePlan, plus_expires_at: null }), true);
    assert.equal(isActivePlus({ is_plus: true, plus_plan_id: lifetimePlan, plus_expires_at: past }), true);
    assert.equal(hasFullPlusSocial({ is_plus: true, plus_plan_id: lifetimePlan, plus_expires_at: past }), true);
    assert.equal(isLeaderboardPlusEligible({ is_plus: true, plus_plan_id: lifetimePlan, plus_expires_at: past }), true);
  }
});

test('Session minimum distance validator enforces hiking > 1000m and jogging >= 500m', () => {
  assert.equal(isValidSessionDistance('hiking', 999), false);
  assert.equal(isValidSessionDistance('hiking', 1000), false);
  assert.equal(isValidSessionDistance('hiking', 1001), true);
  assert.equal(isValidSessionDistance('jogging', 499), false);
  assert.equal(isValidSessionDistance('jogging', 500), true);
  assert.equal(isValidSessionDistance('jogging', 501), true);
  assert.equal(isValidSessionDistance('hiking', 0), false);
  assert.equal(isValidSessionDistance('jogging', Number.NaN), false);
});

test('Hike leaderboard validation enforces dynamic start/summit tolerances, 40% distance, and > 1000m minimum', () => {
  const shortTrailTooShort = computeHikeLeaderboardEligibility({
    activityType: 'hiking',
    reachedSummit: true,
    trailDistanceM: 1000,
    startDistanceM: 140,
    summitDistanceM: 90,
    distanceM: 1000,
  });
  assert.equal(shortTrailTooShort.startToleranceM, 150);
  assert.equal(shortTrailTooShort.summitToleranceM, 100);
  assert.equal(shortTrailTooShort.leaderboardEligible, false);

  const shortTrailValid = computeHikeLeaderboardEligibility({
    activityType: 'hiking',
    reachedSummit: true,
    trailDistanceM: 1000,
    startDistanceM: 140,
    summitDistanceM: 90,
    distanceM: 1001,
  });
  assert.equal(shortTrailValid.startToleranceM, 150);
  assert.equal(shortTrailValid.summitToleranceM, 100);
  assert.equal(shortTrailValid.leaderboardEligible, true);

  const missedStart = computeHikeLeaderboardEligibility({
    activityType: 'hiking',
    reachedSummit: true,
    trailDistanceM: 10000,
    startDistanceM: 1100, // max clamp is 1000m
    summitDistanceM: 100,
    distanceM: 9000,
  });
  assert.equal(missedStart.startToleranceM, 1000);
  assert.equal(missedStart.summitToleranceM, 350);
  assert.equal(missedStart.leaderboardEligible, false);

  const jogging = computeHikeLeaderboardEligibility({
    activityType: 'jogging',
    reachedSummit: true,
    trailDistanceM: 5000,
    startDistanceM: 0,
    summitDistanceM: 0,
    distanceM: 5000,
  });
  assert.equal(jogging.leaderboardEligible, false);
});

test('Jejak smart ranker applies affinity, decay, author diversity, and cursor pagination', () => {
  const now = Date.now();
  const candidates: JejakFeedCandidate[] = [
    {
      id: 'p1',
      authorId: 'u_spam',
      likesCount: 5,
      commentsCount: 2,
      createdAtMs: now - 1_000_000,
      isFriend: false,
      sharesCommunity: false,
      authorHasPlus: true,
      matchesMountain: false,
    },
    {
      id: 'p2',
      authorId: 'u_spam',
      likesCount: 5,
      commentsCount: 2,
      createdAtMs: now - 1_100_000,
      isFriend: false,
      sharesCommunity: false,
      authorHasPlus: true,
      matchesMountain: false,
    },
    {
      id: 'p3',
      authorId: 'u_friend',
      likesCount: 10,
      commentsCount: 4,
      createdAtMs: now - 500_000,
      isFriend: true,
      sharesCommunity: true,
      authorHasPlus: true,
      matchesMountain: true,
    },
  ];

  const page1 = rankJejakCandidates(candidates, { nowMs: now, limit: 2 });
  assert.equal(page1.ranked.length, 2);
  assert.equal(page1.ranked[0].item.id, 'p3');
  assert.ok(page1.nextCursor);

  const page2 = rankJejakCandidates(candidates, {
    nowMs: now,
    limit: 2,
    cursor: decodeJejakCursor(page1.nextCursor ?? undefined),
  });
  assert.equal(page2.ranked.length, 1);
  assert.equal(page2.ranked[0].item.id, 'p2');
  assert.equal(page2.nextCursor, null);
});

test('Word counter, username normalizer, and Indonesian academic email validation', () => {
  assert.equal(countWords('satu dua   tiga\nempat'), 4);
  assert.equal(normalizeUsername('a.n.j.1.n.g'), 'anjing');

  const valid = validateAcademicEmail('Budi.Santoso+spam@mail.ugm.ac.id', 'pepper123');
  assert.equal(valid.normalizedEmail, 'budi.santoso@mail.ugm.ac.id');
  assert.equal(valid.domain, 'mail.ugm.ac.id');

  assert.throws(() => validateAcademicEmail('user@gmail.com', 'pepper123'));
  assert.throws(() => validateAcademicEmail('dosen1@staff.ui.ac.id', 'pepper123'));
});
