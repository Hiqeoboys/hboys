/**
 * Satu sumber konstanta & validator jarak minimum aktivitas di backend:
 * - Pendakian (`hiking`): valid hanya jika `distanceM > 1000` (melebihi 1 km).
 * - Jogging (`jogging`): valid jika `distanceM >= 500` (minimal 500 m).
 */
export const MIN_HIKING_DISTANCE_EXCLUSIVE_M = 1000;
export const MIN_JOGGING_DISTANCE_INCLUSIVE_M = 500;
export const SESSION_DISTANCE_TOO_SHORT_CODE = 'SESSION_DISTANCE_TOO_SHORT';

export function isValidSessionDistance(
  activityType: string,
  distanceM: number,
): boolean {
  if (!Number.isFinite(distanceM) || distanceM <= 0) {
    return false;
  }
  if (activityType === 'jogging') {
    return distanceM >= MIN_JOGGING_DISTANCE_INCLUSIVE_M;
  }
  return distanceM > MIN_HIKING_DISTANCE_EXCLUSIVE_M;
}

export function getSessionDistanceErrorMessage(activityType: string): string {
  if (activityType === 'jogging') {
    return 'Jarak sesi jogging minimal 500 m agar dapat disimpan.';
  }
  return 'Jarak sesi pendakian minimal melebihi 1 km (lebih dari 1.000 m) agar dapat disimpan.';
}
