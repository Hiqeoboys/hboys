---
name: mobile-reliability-profiling
description: Audit and eliminate memory leaks, GPS/sensor battery drain, foreground-service timer drift, Drift/SQLite migration issues, and app-lifecycle crashes in Flutter apps.
---

# Mobile Reliability & Lifecycle Profiling Skill

Use this skill to hunt stability issues that only surface during long outdoor tracking sessions, low-battery states, background execution, or app restarts.

## Audit Areas
1. **Stream, Timer & Controller Leaks:** Audit every `StreamSubscription` (GPS, compass, pedometer, connectivity, WebSocket), `Timer`, `AnimationController`, `TextEditingController`, and `ScrollController` for guaranteed cancellation/disposal and guard against `setState()` after `mounted == false`.
2. **Foreground Service & Timer Drift:** Verify tracking timer, pause/resume accumulator, and foreground notification share a single monotonic source of truth and remain synchronized when the screen locks or app goes to background.
3. **GPS Jitter & Battery Efficiency:** Check location accuracy filters, distance filters, and auto-complete radius checks (e.g., 10m finish threshold) so single noisy GPS spikes do not cause false completions or distance jumps.
4. **Offline Persistence & Force-Close Recovery:** Verify active sessions and unsynced finished hikes survive process death (`onDestroy` / OOM kill) in local Drift/SQLite storage and auto-recover cleanly on next launch.
5. **Drift/SQLite Migration Safety:** Verify schema version bumps and `onUpgrade` paths so existing users upgrading APKs never lose offline maps or hike history.

## Output Format
Provide a severity-ranked list (`Critical / High / Medium / Low`) with exact `file:line`, failure scenario, and concrete patch verification via `flutter analyze` and `flutter test`.
