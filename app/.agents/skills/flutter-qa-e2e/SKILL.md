---
name: flutter-qa-e2e
description: Autonomous QA, static analysis, unit/widget/integration testing, Android ADB emulator/device testing, GPS & offline-sync simulation, and responsive UI verification for Flutter mobile apps.
---

# Flutter Autonomous QA & E2E Testing Skill

Use this skill whenever tasked with testing a Flutter application autonomously, hunting functional bugs, verifying UI responsiveness across screen sizes, validating background/GPS/offline behavior, or running pre-release QA before building a release APK/IPA.

## Hard Guardrails
1. **Zero Production Pollution:** Never write test sessions, SOS triggers, chat messages, or fake uploads to production APIs. Always use unit mocks, `fake_async`, local test containers, or staging endpoints.
2. **Evidence First:** Every reported bug must include exact `file:line`, reproduction steps (or failing test), expected vs. actual behavior, and severity (`Critical`, `High`, `Medium`, `Low`).
3. **No Secret Exposure:** Never print `.env` values, API keys, JWTs, or private keys in test logs or reports.
4. **Test-First Fix Loop:** For every `Critical` or `High` bug found, write a failing unit/widget test first to lock reproduction, apply the fix, and re-run until all tests pass.

## Phase 1: Static Health & Resource Leak Audit
Run from the Flutter project directory (`app/`):
- `flutter analyze`
- `flutter test`
- Audit `StreamSubscription`, `Timer`, `AnimationController`, `ScrollController`, and `TextEditingController` cleanup in `dispose()`.
- Audit `WidgetsBindingObserver` lifecycle handling (`paused`, `resumed`, `detached`) for background tracking and foreground notifications.
- Audit timer math: active/moving time must subtract total paused duration or accumulate active ticks only—never raw `now - startedAt`.
- Audit Drift/SQLite migrations, JSON null-safety, and idempotent offline sync keys.

## Phase 2: Automated Widget, Edge-Case & Responsive Matrix
Write or run targeted tests covering:
1. **Narrow Viewport & Font Scaling:** Test `Size(320, 568)` and `Size(360, 640)` with `TextScaler.linear(1.35)` and `1.5`. Fail on any `RenderFlex overflowed` or clipped slider labels.
2. **Theme & Contrast Parity:** Verify clean-install default theme and contrast over gradient cards across Dark and Light themes.
3. **Timer Determinism (`fake_async`):** Start -> +60s -> Pause -> +300s -> Resume -> +30s. Assert `movingDuration == 90s` and notification time matches UI 1:1.
4. **Offline Queue & Expired JWT:** Complete session offline, advance beyond JWT TTL (>15m), trigger auto-retry and manual retry. Assert token refresh precedes submission and retries are idempotent.
5. **Quota & Parser Edge Cases:** Verify boundary limits (1 offline map limit + delete-then-redownload; 3x Strava import limit) and malformed/empty/oversized `.gpx`/`.tcx`/`.fit` inputs.

## Phase 3: Live Device / Emulator E2E Execution (ADB)
Check `adb devices`. If a device/emulator is connected:
1. Run `flutter test integration_test/` if present.
2. Simulate GPS approach (e.g. 25m -> 15m -> 9m) via `adb emu geo fix <lon> <lat> <alt>` on emulator to verify auto-complete radius and jitter safety.
3. Simulate offline/online toggle via `adb shell svc wifi disable && adb shell svc data disable`, complete action, re-enable, and verify automatic recovery sync.
4. Test background/resume via `adb shell input keyevent 3`, wait 10-30s, return to app, verify notification sync and pause integrity.
5. Capture errors and screenshots:
   - `adb logcat -d *:E | grep -iE "flutter|FATAL|AndroidRuntime|ANR|Exception"`
   - `adb exec-out screencap -p > build/qa_screencap.png`
If no device is connected, note `ADB: No device attached` and maximize Phase 1 & Phase 2 coverage.

## Phase 4: Verification & Output Format
Re-run `flutter analyze` and `flutter test` until 0 errors and 100% pass. Report:
- **Execution Summary** (commands run, pass/fail counts, ADB status)
- **Bug & Issue Table** (`ID | Severity | Area | File:Line | Root Cause | Status`)
- **Added Automated Tests**
- **Remaining Manual Checks** (physical hardware only)