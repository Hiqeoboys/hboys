import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

/// Layanan pemantauan error dan crash offline-first berbasis Sentry.
///
/// Jika `SENTRY_DSN` kosong (mis. build lokal tanpa `--dart-define=SENTRY_DSN=...`),
/// pengiriman event dimatikan bersih tanpa memblokir atau menjatuhkan aplikasi.
class HiqeoMonitoring {
  HiqeoMonitoring._();

  static const String _defineDsn = String.fromEnvironment('SENTRY_DSN');
  static const String _redacted = '[REDACTED]';

  static bool _enabled = false;
  static String? _environmentOverride;

  static bool get isEnabled => _enabled;

  static String get environment =>
      _environmentOverride ?? (kReleaseMode ? 'production' : 'development');

  static const Set<String> _sensitiveExactKeys = <String>{
    'password',
    'passwd',
    'pwd',
    'secret',
    'private_key',
    'privatekey',
    'passphrase',
    'token',
    'fcm',
    'authorization',
    'cookie',
    'cookies',
    'jwt',
    'bearer',
    'apikey',
    'api_key',
    'refresh_token',
    'access_token',
    'id_token',
    'session_id',
    'chat_message',
    'message_content',
    'chat_content',
    'message_excerpt',
    'reply_to_content',
    'message_body',
    'text_message',
    'content',
    'caption',
    'emergency_message',
    'email',
    'phone',
    'phone_e164',
    'lat',
    'lon',
    'lng',
    'latitude',
    'longitude',
    'birth_date',
    'student_id_number',
  };

  static const List<String> _sensitiveKeyFragments = <String>[
    'password',
    'passwd',
    'secret',
    'private_key',
    'privatekey',
    'passphrase',
    'fcm_token',
    'fcmtoken',
    'access_token',
    'refresh_token',
    'id_token',
    'api_key',
    'apikey',
    'authorization',
    'cookie',
    'chat_message',
    'message_content',
    'chat_content',
    'message_excerpt',
    'reply_to_content',
    'message_body',
    'text_message',
    'emergency_message',
    'email',
    'phone_e164',
    'birth_date',
    'student_id',
  ];

  static final RegExp _bearerRegex = RegExp(
    r'Bearer\s+[A-Za-z0-9\-._~+/]+=*',
    caseSensitive: false,
  );
  static final RegExp _jwtRegex = RegExp(
    r'eyJ[A-Za-z0-9_-]{8,}\.eyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]+',
  );
  static final RegExp _supabaseKeyRegex = RegExp(
    r'\b(?:sb_secret|sbp)_[A-Za-z0-9_-]+',
  );
  static final RegExp _discordWebhookRegex = RegExp(
    r'https://(?:canary\.|ptb\.)?discord(?:app)?\.com/api/webhooks/[0-9]+/[A-Za-z0-9_-]+',
    caseSensitive: false,
  );
  static final RegExp _telegramBotRegex = RegExp(
    r'\bbot\d{6,}:[A-Za-z0-9_-]{20,}',
  );
  static final RegExp _oauthCodeRegex = RegExp(
    r'([?&]code=)[^&\s#]+',
    caseSensitive: false,
  );
  static final RegExp _emailRegex = RegExp(
    r'[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}',
    caseSensitive: false,
  );
  static final RegExp _e164PhoneRegex = RegExp(r'\+[1-9][0-9]{7,14}\b');
  static final RegExp _kvSecretRegex = RegExp(
    r'(password|passwd|pwd|secret|fcm_?token|access_?token|refresh_?token|id_?token|api_?key|authorization|token)(\s*[:=]\s*)(?:"[^"]*"|'
    r"'[^']*'|[^\s,&;"
    r"']+)",
    caseSensitive: false,
  );

  /// Menginisialisasi Sentry (bila DSN tersedia) lalu menjalankan [appRunner].
  static Future<void> initAndRun({
    required FutureOr<void> Function() appRunner,
    String? dsnOverride,
    String? environmentOverride,
  }) async {
    final cleanEnv = environmentOverride?.trim();
    if (cleanEnv != null && cleanEnv.isNotEmpty) {
      _environmentOverride = cleanEnv;
    }
    final dsn = (dsnOverride ?? _defineDsn).trim();
    if (dsn.isEmpty) {
      _enabled = false;
      WidgetsFlutterBinding.ensureInitialized();
      await appRunner();
      return;
    }

    var runnerInvoked = false;
    try {
      await SentryFlutter.init(
        (options) {
          options.dsn = dsn;
          options.enableAutoSessionTracking = true;
          options.attachStacktrace = true;
          options.environment = environment;
          options.tracesSampleRate = 0.05;
          options.maxCacheItems = 30;
          options.sendDefaultPii = false;
          options.beforeSend = scrubSentryEvent;
          options.beforeSendTransaction = scrubSentryTransaction;
        },
        appRunner: () async {
          _enabled = true;
          runnerInvoked = true;
          await appRunner();
        },
      );
    } catch (error) {
      if (kDebugMode) {
        debugPrint('HiqeoMonitoring.initAndRun fallback: $error');
      }
      _enabled = false;
      if (!runnerInvoked) {
        WidgetsFlutterBinding.ensureInitialized();
        await appRunner();
      }
    }
  }

  static final Set<String> _defaultContextKeys = <String>{
    SentryApp.type,
    SentryDevice.type,
    SentryOperatingSystem.type,
    SentryRuntime.listType,
    SentryRuntime.type,
    SentryGpu.type,
    SentryBrowser.type,
    SentryCulture.type,
    SentryTraceContext.type,
    SentryResponse.type,
    SentryFeedback.type,
    SentryFeatureFlags.type,
  };

  static bool _isNonFatalNetworkError(SentryEvent event) {
    const networkTypes = <String>{
      'SocketException',
      'TimeoutException',
      'ClientException',
      'HandshakeException',
      'AuthRetryableFetchException',
    };
    final throwable = event.throwable;
    if (throwable != null) {
      if (throwable is TimeoutException) return true;
      final typeName = throwable.runtimeType.toString();
      for (final target in networkTypes) {
        if (typeName.contains(target)) return true;
      }
    }
    final exceptions = event.exceptions;
    if (exceptions != null) {
      for (final ex in exceptions) {
        final exType = ex.type ?? '';
        for (final target in networkTypes) {
          if (exType.contains(target)) return true;
        }
      }
    }
    return false;
  }

  /// Penyaring privasi sebelum event dikirim ke Sentry: menghapus kata sandi,
  /// token auth/FCM, header sensitif, email/IP, serta isi pesan obrolan pribadi,
  /// dan membuang error jaringan offline non-fatal agar kuota tetap hemat.
  static SentryEvent? scrubSentryEvent(SentryEvent event, Hint hint) {
    if (_isNonFatalNetworkError(event)) {
      return null;
    }
    final user = event.user;
    SentryUser? scrubbedUser;
    if (user != null) {
      final cleanId = user.id?.trim();
      final cleanUsername = user.username?.trim();
      final safeTier = user.data?['tier']?.toString().trim();
      final hasId = cleanId != null && cleanId.isNotEmpty;
      final hasUsername = cleanUsername != null && cleanUsername.isNotEmpty;
      if (hasId || hasUsername) {
        scrubbedUser = SentryUser(
          id: hasId ? cleanId : null,
          username: hasUsername ? cleanUsername : null,
          data: (safeTier != null && safeTier.isNotEmpty)
              ? <String, dynamic>{'tier': safeTier}
              : null,
        );
      }
    }

    final req = event.request;
    final scrubbedRequest = req == null
        ? null
        : SentryRequest(
            url: req.url == null ? null : _scrubUrl(req.url!),
            method: req.method,
            queryString:
                req.queryString == null ? null : scrubText(req.queryString!),
            cookies: null,
            fragment: req.fragment == null ? null : scrubText(req.fragment!),
            apiTarget: req.apiTarget,
            data: req.data == null ? null : _scrubDynamic(req.data),
            headers: _scrubStringMap(req.headers),
            env: _scrubStringMap(req.env),
          );

    final scrubbedTags =
        event.tags == null ? null : _scrubStringMap(event.tags!);

    final srcCtx = event.contexts;
    final scrubbedContexts = Contexts(
      device: srcCtx.device,
      operatingSystem: srcCtx.operatingSystem,
      runtimes: srcCtx.runtimes,
      app: srcCtx.app,
      browser: srcCtx.browser,
      gpu: srcCtx.gpu,
      culture: srcCtx.culture,
      trace: srcCtx.trace,
      response: srcCtx.response,
      feedback: srcCtx.feedback,
      flags: srcCtx.flags,
    );
    for (final entry in srcCtx.entries) {
      final key = entry.key;
      final val = entry.value;
      if (_defaultContextKeys.contains(key) || val == null) continue;
      if (_isSensitiveKey(key)) {
        scrubbedContexts[key] = <String, dynamic>{'value': _redacted};
      } else if (val is Map) {
        scrubbedContexts[key] = scrubMap(Map<String, Object?>.from(val));
      } else {
        scrubbedContexts[key] = _scrubDynamic(val);
      }
    }

    final scrubbedBreadcrumbs = event.breadcrumbs
        ?.map<Breadcrumb>(
          (b) => Breadcrumb(
            message: b.message == null ? null : scrubText(b.message!),
            timestamp: b.timestamp,
            category: b.category,
            data: b.data == null ? null : scrubMap(b.data!),
            level: b.level,
            type: b.type,
          ),
        )
        .toList(growable: false);

    final msg = event.message;
    final scrubbedMessage = msg == null
        ? null
        : SentryMessage(
            scrubText(msg.formatted),
            template: msg.template == null ? null : scrubText(msg.template!),
            params: msg.params?.map(_scrubDynamic).toList(growable: false),
          );

    final scrubbedExceptions = event.exceptions
        ?.map<SentryException>(
          (ex) => SentryException(
            type: ex.type,
            value: ex.value == null ? null : scrubText(ex.value!),
            module: ex.module,
            stackTrace: ex.stackTrace,
            mechanism: ex.mechanism,
            threadId: ex.threadId,
            throwable: ex.throwable,
          ),
        )
        .toList(growable: false);

    // ignore: deprecated_member_use
    final rawExtra = event.extra;
    final scrubbedExtra = rawExtra == null ? null : scrubMap(rawExtra);

    // Construct a fresh SentryEvent (instead of copyWith) so cleared nullable
    // fields like `user` can become `null` without `?? this.user` fallback.
    return SentryEvent(
      eventId: event.eventId,
      timestamp: event.timestamp,
      modules: event.modules,
      tags: scrubbedTags,
      // ignore: deprecated_member_use
      extra: scrubbedExtra,
      fingerprint: event.fingerprint,
      breadcrumbs: scrubbedBreadcrumbs,
      exceptions: scrubbedExceptions,
      threads: event.threads,
      sdk: event.sdk,
      platform: event.platform,
      logger: event.logger,
      serverName: event.serverName,
      release: event.release,
      dist: event.dist,
      environment: event.environment,
      message: scrubbedMessage,
      transaction: event.transaction,
      throwable: event.throwableMechanism,
      level: event.level,
      culprit: event.culprit,
      user: scrubbedUser,
      contexts: scrubbedContexts,
      request: scrubbedRequest,
      debugMeta: event.debugMeta,
      type: event.type,
    );
  }

  /// Penyaring privasi untuk transaction/trace sebelum dikirim ke Sentry.
  static SentryTransaction? scrubSentryTransaction(
    SentryTransaction transaction,
    Hint hint,
  ) {
    final scrubbed = scrubSentryEvent(transaction, hint);
    if (scrubbed == null) return null;

    transaction
      ..user = scrubbed.user
      ..request = scrubbed.request
      ..tags = scrubbed.tags
      ..breadcrumbs = scrubbed.breadcrumbs
      // ignore: deprecated_member_use
      ..extra = scrubbed.extra
      ..transaction = transaction.transaction == null
          ? null
          : scrubText(transaction.transaction!);

    final customKeys = transaction.contexts.keys
        .where((key) => !_defaultContextKeys.contains(key))
        .toList(growable: false);
    for (final key in customKeys) {
      if (scrubbed.contexts.containsKey(key)) {
        transaction.contexts[key] = scrubbed.contexts[key];
      }
    }
    return transaction;
  }

  /// Menyelaraskan konteks pengguna aktif ke scope Sentry (hanya `id`, `username`, `tier`).
  static void setUserContext({
    required String id,
    String? username,
    String? tier,
  }) {
    if (!_enabled) return;
    final cleanId = id.trim();
    if (cleanId.isEmpty) return;
    final cleanUsername = username?.trim().replaceFirst(RegExp(r'^@+'), '');
    final cleanTier = (tier != null && tier.trim().isNotEmpty)
        ? tier.trim().toLowerCase()
        : 'free';
    unawaited(_applyUserContext(
      id: cleanId,
      username: (cleanUsername != null && cleanUsername.isNotEmpty)
          ? cleanUsername
          : null,
      tier: cleanTier,
    ));
  }

  static Future<void> _applyUserContext({
    required String id,
    required String? username,
    required String tier,
  }) async {
    try {
      await Sentry.configureScope((scope) async {
        await scope.setUser(
          SentryUser(
            id: id,
            username: username,
            data: <String, dynamic>{'tier': tier},
          ),
        );
        await scope.setTag('tier', tier);
      });
    } catch (_) {}
  }

  /// Menghapus konteks pengguna saat keluar akun atau menghapus akun.
  static void clearUserContext() {
    if (!_enabled) return;
    unawaited(_clearUserContextAsync());
  }

  static Future<void> _clearUserContextAsync() async {
    try {
      await Sentry.configureScope((scope) async {
        await scope.setUser(null);
        await scope.removeTag('tier');
      });
    } catch (_) {}
  }

  /// Mencatat error/exception non-fatal ke Sentry (disimpan lokal saat offline
  /// hingga maksimal `maxCacheItems` dan dikirim otomatis saat sinyal kembali).
  static Future<void> captureException(
    Object error,
    StackTrace? stackTrace, {
    String? context,
    Map<String, Object?>? extras,
  }) async {
    if (!_enabled) return;
    try {
      await Sentry.captureException(
        error,
        stackTrace: stackTrace,
        withScope: (scope) async {
          final cleanContext = context?.trim();
          if (cleanContext != null && cleanContext.isNotEmpty) {
            await scope.setTag('hiqeo.context', cleanContext);
          }
          if (extras != null && extras.isNotEmpty) {
            await scope.setContexts('hiqeo_extras', scrubMap(extras));
          }
        },
      );
    } catch (_) {}
  }

  /// Menambahkan breadcrumb navigasi ringan untuk layar utama.
  static void addNavigationBreadcrumb(
    String routeName, {
    Map<String, Object?>? data,
  }) {
    if (!_enabled) return;
    final cleanRoute = routeName.trim();
    if (cleanRoute.isEmpty) return;
    unawaited(
      Sentry.addBreadcrumb(
        Breadcrumb(
          category: 'navigation',
          type: 'navigation',
          message: cleanRoute,
          data: data == null ? null : scrubMap(data),
        ),
      ),
    );
  }

  /// Observer navigasi ringan (hanya breadcrumb perpindahan layar, tanpa
  /// auto-transaction berat untuk menjaga performa perangkat low-spec).
  static NavigatorObserver navigatorObserver() =>
      SentryNavigatorObserver(enableAutoTransactions: false);

  static Map<String, dynamic> scrubMap(Map<String, Object?> input) {
    final out = <String, dynamic>{};
    for (final entry in input.entries) {
      if (_isSensitiveKey(entry.key)) {
        out[entry.key] = _redacted;
      } else {
        out[entry.key] = _scrubDynamic(entry.value);
      }
    }
    return out;
  }

  static Map<String, String> _scrubStringMap(Map<String, String> input) {
    final out = <String, String>{};
    for (final entry in input.entries) {
      out[entry.key] =
          _isSensitiveKey(entry.key) ? _redacted : scrubText(entry.value);
    }
    return out;
  }

  static dynamic _scrubDynamic(dynamic value) {
    if (value == null) return null;
    if (value is String) return scrubText(value);
    if (value is Map) {
      return scrubMap(<String, Object?>{
        for (final entry in value.entries) entry.key.toString(): entry.value,
      });
    }
    if (value is List) {
      return value.map(_scrubDynamic).toList(growable: false);
    }
    return value;
  }

  static String _scrubUrl(String url) {
    final qIdx = url.indexOf('?');
    if (qIdx < 0) return scrubText(url);
    final base = url.substring(0, qIdx);
    final query = url.substring(qIdx + 1);
    return '${scrubText(base)}?${scrubText(query)}';
  }

  static String scrubText(String input) {
    var out = input;
    out = out.replaceAll(_bearerRegex, 'Bearer $_redacted');
    out = out.replaceAll(_jwtRegex, '[REDACTED_JWT]');
    out = out.replaceAll(_supabaseKeyRegex, '[REDACTED_SECRET]');
    out = out.replaceAll(_discordWebhookRegex, '[REDACTED_WEBHOOK]');
    out = out.replaceAll(_telegramBotRegex, '[REDACTED_BOT_TOKEN]');
    out = out.replaceAllMapped(
      _oauthCodeRegex,
      (m) => '${m.group(1)}$_redacted',
    );
    out = out.replaceAll(_emailRegex, '[REDACTED_EMAIL]');
    out = out.replaceAll(_e164PhoneRegex, '[REDACTED_PHONE]');
    out = out.replaceAllMapped(
      _kvSecretRegex,
      (m) => '${m.group(1)}${m.group(2)}$_redacted',
    );
    return out;
  }

  static bool _isSensitiveKey(String rawKey) {
    final normalized = rawKey.trim().toLowerCase().replaceAll('-', '_');
    if (normalized.isEmpty) return false;
    if (_sensitiveExactKeys.contains(normalized)) return true;
    if (normalized.endsWith('_token') ||
        normalized.endsWith('_secret') ||
        normalized.endsWith('_password')) {
      return true;
    }
    for (final fragment in _sensitiveKeyFragments) {
      if (normalized.contains(fragment)) return true;
    }
    return false;
  }
}
