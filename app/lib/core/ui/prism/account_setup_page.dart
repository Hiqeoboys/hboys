import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../design/background/app_background.dart';
import '../../../features/auth/application/account_controller.dart';
import '../../../features/auth/domain/username_policy.dart';
import '../../../infrastructure/api/hiqeo_backend_services.dart';
import 'hiqeo_prism_theme.dart';
import 'piko_companion.dart';

export 'piko_companion.dart' show PikoCompanion, PikoExpression;

/// Halaman pengisian profil baru setelah login pertama Google/Apple,
/// dengan karakter pendamping Piko dan tepat 3 kolom: Username, Nama Lengkap, Tanggal Lahir.
class AccountSetupPage extends StatefulWidget {
  AccountSetupPage({
    super.key,
    AccountController? controller,
    this.nextRoute = '/beranda',
    this.onCompleted,
  })  : _controller =
            controller ??
                HiqeoBackendServices.sharedAccountController ??
                HiqeoBackendServices.createAccountController(),
        _ownsController =
            controller == null &&
                HiqeoBackendServices.sharedAccountController == null;

  final AccountController _controller;
  final bool _ownsController;
  final String nextRoute;
  final VoidCallback? onCompleted;

  @override
  State<AccountSetupPage> createState() => _AccountSetupPageState();
}

class _AccountSetupPageState extends State<AccountSetupPage>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  final TextEditingController _usernameCtrl = TextEditingController();
  final TextEditingController _fullNameCtrl = TextEditingController();
  final FocusNode _usernameFocus = FocusNode();
  final FocusNode _fullNameFocus = FocusNode();
  final FocusNode _birthFocus = FocusNode();

  final ValueNotifier<PikoExpression> _expression =
      ValueNotifier<PikoExpression>(PikoExpression.idle);
  final ValueNotifier<Offset> _gazeOffset =
      ValueNotifier<Offset>(Offset.zero);
  final ValueNotifier<bool> _savingNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<String?> _welcomeNameNotifier =
      ValueNotifier<String?>(null);

  late final AnimationController _idleController;
  late final AnimationController _loadController;
  late final AnimationController _peekController;
  late final AnimationController _shakeController;
  late final AnimationController _hopController;

  DateTime? _selectedBirthDate;
  bool _birthPickerOpen = false;
  String? _usernameError;
  String? _fullNameError;
  String? _birthDateError;
  bool _checkingUsername = false;
  bool? _usernameAvailable;
  bool _usernameCheckFailed = false;
  int _checkGen = 0;
  Timer? _usernameDebounce;
  Timer? _peekTimer;
  bool _submitting = false;

  static const List<String> _bulanNames = <String>[
    'Januari',
    'Februari',
    'Maret',
    'April',
    'Mei',
    'Juni',
    'Juli',
    'Agustus',
    'September',
    'Oktober',
    'November',
    'Desember',
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget._controller.initialize();

    _idleController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3400),
    );
    _loadController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    _peekController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    );
    _shakeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    );
    _hopController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 560),
    );

    final user = widget._controller.user;
    final profile = widget._controller.profile;
    final initialName = profile?.fullName?.trim().isNotEmpty == true
        ? profile!.fullName!.trim()
        : (user?.displayName?.trim() ?? '');
    if (initialName.isNotEmpty) {
      _fullNameCtrl.text = initialName;
    }
    if (profile?.birthDate != null) {
      _selectedBirthDate = profile!.birthDate;
    }

    _usernameFocus.addListener(_onFocusChanged);
    _fullNameFocus.addListener(_onFocusChanged);
    _birthFocus.addListener(_onFocusChanged);
  }

  AppLifecycleState _lifecycleState = AppLifecycleState.resumed;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncIdleTicker();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycleState = state;
    _syncIdleTicker();
  }

  void _syncIdleTicker() {
    final active = mounted &&
        TickerMode.valuesOf(context).enabled &&
        !MediaQuery.disableAnimationsOf(context) &&
        _lifecycleState == AppLifecycleState.resumed;
    if (active) {
      if (!_idleController.isAnimating) {
        _idleController.repeat();
      }
    } else if (_idleController.isAnimating) {
      _idleController.stop();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _usernameDebounce?.cancel();
    _peekTimer?.cancel();
    _usernameFocus
      ..removeListener(_onFocusChanged)
      ..dispose();
    _fullNameFocus
      ..removeListener(_onFocusChanged)
      ..dispose();
    _birthFocus
      ..removeListener(_onFocusChanged)
      ..dispose();
    _usernameCtrl.dispose();
    _fullNameCtrl.dispose();
    _idleController.dispose();
    _loadController.dispose();
    _peekController.dispose();
    _shakeController.dispose();
    _hopController.dispose();
    _expression.dispose();
    _gazeOffset.dispose();
    _savingNotifier.dispose();
    _welcomeNameNotifier.dispose();
    if (widget._ownsController) {
      widget._controller.dispose();
    }
    super.dispose();
  }

  void _onFocusChanged() {
    if (_submitting) return;
    if (_birthFocus.hasFocus || _birthPickerOpen) {
      _enterShyMode();
      return;
    }
    _stopPeekTimer();
    if (_usernameError != null) {
      _expression.value = PikoExpression.cross;
      return;
    }
    if (_usernameFocus.hasFocus) {
      _setReadGaze(_usernameCtrl.text, fieldY: -0.15);
    } else if (_fullNameFocus.hasFocus) {
      _setReadGaze(_fullNameCtrl.text, fieldY: 0.25);
    } else {
      _expression.value = PikoExpression.idle;
      _gazeOffset.value = Offset.zero;
    }
  }

  void _enterShyMode() {
    _expression.value = PikoExpression.shy;
    _gazeOffset.value = const Offset(0, 0.45);
    _startPeekTimer();
  }

  void _startPeekTimer() {
    _peekTimer?.cancel();
    _peekTimer = Timer.periodic(const Duration(milliseconds: 2200), (_) {
      if (!mounted || _expression.value != PikoExpression.shy) return;
      _peekController.forward(from: 0.0).then((_) {
        if (mounted && _expression.value == PikoExpression.shy) {
          _peekController.reverse();
        }
      });
    });
  }

  void _stopPeekTimer() {
    _peekTimer?.cancel();
    _peekTimer = null;
    if (_peekController.value > 0) {
      _peekController.reverse();
    }
  }

  void _setReadGaze(String text, {required double fieldY}) {
    final progress = (text.length / 18.0).clamp(0.0, 1.0);
    _expression.value = PikoExpression.read;
    _gazeOffset.value = Offset(-0.6 + progress * 1.45, fieldY);
  }

  void _onPointerHoverOrDrag(PointerEvent event, Size viewportSize) {
    if (_submitting ||
        _expression.value == PikoExpression.shy ||
        _expression.value == PikoExpression.heart ||
        _expression.value == PikoExpression.load) {
      return;
    }
    final nx = ((event.position.dx / viewportSize.width) * 2.0 - 1.0)
        .clamp(-1.0, 1.0);
    final ny = ((event.position.dy / viewportSize.height) * 2.0 - 0.6)
        .clamp(-1.0, 1.0);
    _gazeOffset.value = Offset(nx, ny);
  }

  void _triggerInvalidUsername({
    required String message,
    bool shake = true,
    bool markUnavailable = true,
  }) {
    setState(() {
      _usernameError = message;
      _usernameAvailable = markUnavailable ? false : null;
      _checkingUsername = false;
      _usernameCheckFailed = !markUnavailable;
    });
    _stopPeekTimer();
    _expression.value = PikoExpression.cross;
    if (shake) {
      _shakeController.forward(from: 0.0);
    }
  }

  void _onUsernameChanged(String raw) {
    _usernameDebounce?.cancel();
    final gen = ++_checkGen;
    if (_birthPickerOpen) {
      setState(() => _birthPickerOpen = false);
    }

    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      setState(() {
        _usernameError = null;
        _checkingUsername = false;
        _usernameAvailable = null;
        _usernameCheckFailed = false;
      });
      _setReadGaze('', fieldY: -0.15);
      return;
    }

    final validation = UsernamePolicy.validate(
      raw,
      userEmail: widget._controller.user?.email,
    );
    if (!validation.isValid) {
      final isOnlyTooShort = validation.charsOk &&
          validation.edgesOk &&
          validation.noDoubleDot &&
          !validation.isReserved &&
          validation.normalized.length < UsernamePolicy.minLength;
      _triggerInvalidUsername(
        message: validation.errorMessage ?? 'Format username tidak sesuai.',
        shake: !isOnlyTooShort,
      );
      return;
    }

    setState(() {
      _usernameError = null;
      _usernameCheckFailed = false;
      _checkingUsername = true;
      _usernameAvailable = null;
    });
    _setReadGaze(validation.normalized, fieldY: -0.15);

    _usernameDebounce = Timer(const Duration(milliseconds: 350), () {
      unawaited(_runAvailabilityCheck(validation.normalized, gen));
    });
  }

  void _retryUsernameCheck() {
    final validation = UsernamePolicy.validate(
      _usernameCtrl.text,
      userEmail: widget._controller.user?.email,
    );
    if (!validation.isValid) {
      _triggerInvalidUsername(
        message: validation.errorMessage ?? 'Format username tidak sesuai.',
      );
      return;
    }
    _usernameDebounce?.cancel();
    final gen = ++_checkGen;
    setState(() {
      _usernameError = null;
      _usernameCheckFailed = false;
      _checkingUsername = true;
      _usernameAvailable = null;
    });
    _setReadGaze(validation.normalized, fieldY: -0.15);
    unawaited(_runAvailabilityCheck(validation.normalized, gen));
  }

  Future<void> _runAvailabilityCheck(String username, int gen) async {
    final result = await widget._controller.checkUsernameAvailability(username);
    if (!mounted || gen != _checkGen) return;
    if (result.available) {
      setState(() {
        _checkingUsername = false;
        _usernameAvailable = true;
        _usernameCheckFailed = false;
        _usernameError = null;
      });
      if (!_birthPickerOpen && !_birthFocus.hasFocus && !_submitting) {
        _setReadGaze(_usernameCtrl.text.trim(), fieldY: -0.15);
      }
      return;
    }

    if (result.reason == 'taken') {
      _triggerInvalidUsername(
        message: 'Username sudah dipakai, coba kombinasi lain.',
      );
      return;
    }
    if (result.reason == 'blocked') {
      _triggerInvalidUsername(
        message: 'Username ini tidak diperbolehkan. Pilih yang lain.',
      );
      return;
    }
    if (result.reason == 'invalid_format') {
      final local = UsernamePolicy.validate(
        _usernameCtrl.text,
        userEmail: widget._controller.user?.email,
      );
      _triggerInvalidUsername(
        message: local.errorMessage ??
            'Hanya boleh huruf kecil, angka, titik (.), atau garis bawah (_).',
      );
      return;
    }

    _triggerInvalidUsername(
      message:
          'Gagal mengecek ketersediaan username. Periksa koneksi lalu coba lagi.',
      shake: false,
      markUnavailable: false,
    );
  }

  void _onFullNameChanged(String raw) {
    setState(() {
      _birthPickerOpen = false;
      _fullNameError = null;
    });
    _setReadGaze(raw, fieldY: 0.25);
  }

  void _toggleBirthDatePicker() {
    if (_submitting) return;
    _usernameFocus.unfocus();
    _fullNameFocus.unfocus();
    _birthFocus.requestFocus();
    setState(() {
      _birthPickerOpen = !_birthPickerOpen;
      _birthDateError = null;
      _selectedBirthDate ??= DateTime(2001, 5, 14);
    });
    if (_birthPickerOpen || _birthFocus.hasFocus) {
      _enterShyMode();
    } else {
      _onFocusChanged();
    }
  }

  void _closeBirthDatePicker() {
    _birthFocus.unfocus();
    setState(() {
      _birthPickerOpen = false;
      _birthDateError = null;
    });
    _onFocusChanged();
  }

  String _formatIndonesianDate(DateTime d) =>
      '${d.day} ${_bulanNames[d.month - 1]} ${d.year}';

  Future<void> _submit() async {
    if (_submitting) return;
    _usernameFocus.unfocus();
    _fullNameFocus.unfocus();
    _birthFocus.unfocus();
    _stopPeekTimer();
    setState(() => _birthPickerOpen = false);

    final rawUsername = _usernameCtrl.text;
    final userEmail = widget._controller.user?.email;
    final usernameVal = UsernamePolicy.validate(
      rawUsername,
      userEmail: userEmail,
    );
    if (!usernameVal.isValid) {
      _triggerInvalidUsername(
        message: usernameVal.errorMessage ?? 'Username wajib diisi.',
      );
      return;
    }
    if (_checkingUsername) return;
    if (_usernameCheckFailed) {
      _retryUsernameCheck();
      return;
    }
    if (_usernameAvailable == false && _usernameError != null) {
      _triggerInvalidUsername(message: _usernameError!);
      return;
    }

    final trimmedName = _fullNameCtrl.text.trim();
    final nameErr = UsernamePolicy.validateDisplayName(
      trimmedName,
      userEmail: userEmail,
    );
    if (nameErr != null) {
      setState(() => _fullNameError = nameErr);
      _shakeController.forward(from: 0.0);
      return;
    }

    if (_selectedBirthDate == null) {
      setState(() => _birthDateError = 'Pilih tanggal lahirmu terlebih dahulu.');
      _shakeController.forward(from: 0.0);
      return;
    }

    setState(() {
      _submitting = true;
      _usernameError = null;
      _fullNameError = null;
      _birthDateError = null;
    });
    _savingNotifier.value = true;
    _expression.value = PikoExpression.load;
    _loadController.repeat();

    final err = await widget._controller.completeOnboardingProfile(
      fullName: trimmedName,
      username: usernameVal.normalized,
      birthDate: _selectedBirthDate,
    );

    if (!mounted) return;
    _loadController.stop();
    _savingNotifier.value = false;

    if (err != null) {
      setState(() => _submitting = false);
      if (err.toLowerCase().contains('username')) {
        _triggerInvalidUsername(message: err);
      } else {
        setState(() => _fullNameError = err);
        _expression.value = PikoExpression.cross;
        _shakeController.forward(from: 0.0);
      }
      return;
    }

    final firstName = trimmedName.split(RegExp(r'\s+')).first;
    _welcomeNameNotifier.value = 'Selamat datang, $firstName';
    _expression.value = PikoExpression.heart;
    _hopController.forward(from: 0.0);

    await Future<void>.delayed(const Duration(milliseconds: 900));
    if (!mounted) return;

    if (widget.onCompleted != null) {
      widget.onCompleted!();
      return;
    }
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      router.go(widget.nextRoute);
    } else if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    final theme = Theme.of(context);
    final mediaSize = MediaQuery.sizeOf(context);
    final now = DateTime.now();
    final minDate = DateTime(1920, 1, 1);
    final maxDate = DateTime(now.year - 10, now.month, now.day);

    return PopScope(
      canPop: false,
      child: Listener(
        onPointerDown: (e) => _onPointerHoverOrDrag(e, mediaSize),
        onPointerMove: (e) => _onPointerHoverOrDrag(e, mediaSize),
        child: AppBackground(
          page: AppBackgroundPage.pengaturan,
          showAura: false,
          child: Scaffold(
            backgroundColor: Colors.transparent,
            body: SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 440),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Text(
                          'Kenalan dulu',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.headlineMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: prism.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Atur akun Hiqeo agar siap dipakai menjelajah.',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: prism.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 16),

                        // Stack karakter Piko duduk di tepi atas kartu utama.
                        Stack(
                          clipBehavior: Clip.none,
                          alignment: Alignment.topCenter,
                          children: <Widget>[
                            Padding(
                              padding: const EdgeInsets.only(top: 108),
                              child: HiqeoTelemetrySurface(
                                key: const ValueKey<String>('piko-setup-card'),
                                borderRadius: 28,
                                padding: const EdgeInsets.fromLTRB(18, 28, 18, 20),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: <Widget>[
                                    // Status Piko (Menyimpan / Selamat datang)
                                    ValueListenableBuilder<String?>(
                                      valueListenable: _welcomeNameNotifier,
                                      builder: (context, welcomeMsg, _) {
                                        return ValueListenableBuilder<bool>(
                                          valueListenable: _savingNotifier,
                                          builder: (context, isSaving, __) {
                                            final label = welcomeMsg ??
                                                (isSaving ? 'Menyimpan' : null);
                                            if (label == null) {
                                              return const SizedBox.shrink();
                                            }
                                            return Padding(
                                              padding: const EdgeInsets.only(
                                                bottom: 14,
                                              ),
                                              child: Center(
                                                child: Container(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                    horizontal: 14,
                                                    vertical: 6,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: welcomeMsg != null
                                                        ? prism.emerald
                                                            .withValues(
                                                            alpha: 0.14,
                                                          )
                                                        : prism.accentTeal
                                                            .withValues(
                                                            alpha: 0.12,
                                                          ),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                      999,
                                                    ),
                                                  ),
                                                  child: Text(
                                                    label,
                                                    style: TextStyle(
                                                      fontSize: 13,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color: welcomeMsg != null
                                                          ? prism.emerald
                                                          : prism.accentTeal,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            );
                                          },
                                        );
                                      },
                                    ),

                                    // 1. Username (dengan animasi shake saat error)
                                    AnimatedBuilder(
                                      animation: _shakeController,
                                      builder: (context, child) {
                                        final t = _shakeController.value;
                                        final dx = (_usernameError != null ||
                                                _fullNameError != null ||
                                                _birthDateError != null)
                                            ? math.sin(t * math.pi * 6) *
                                                9.0 *
                                                (1.0 - t)
                                            : 0.0;
                                        return Transform.translate(
                                          offset: Offset(dx, 0),
                                          child: child,
                                        );
                                      },
                                      child: TextField(
                                        key: const ValueKey<String>(
                                          'piko-username-input',
                                        ),
                                        controller: _usernameCtrl,
                                        focusNode: _usernameFocus,
                                        enabled: !_submitting,
                                        autocorrect: false,
                                        enableSuggestions: false,
                                        textInputAction: TextInputAction.next,
                                        onChanged: _onUsernameChanged,
                                        decoration: _fieldDecoration(
                                          prism: prism,
                                          labelText: 'Username',
                                          hintText: 'raka_pendaki',
                                          prefixIcon: LucideIcons.atSign,
                                          errorText: _usernameError,
                                          helperText: _usernameError == null &&
                                                  _checkingUsername
                                              ? 'Mengecek ketersediaan username...'
                                              : (_usernameError == null &&
                                                      _usernameAvailable == true
                                                  ? 'Username @${UsernamePolicy.normalizeInput(_usernameCtrl.text)} tersedia'
                                                  : null),
                                          helperStyle: TextStyle(
                                            fontSize: 12,
                                            fontWeight:
                                                _usernameAvailable == true
                                                    ? FontWeight.w600
                                                    : FontWeight.w500,
                                            color: _usernameAvailable == true
                                                ? prism.emerald
                                                : prism.textSecondary,
                                          ),
                                          suffix: _checkingUsername
                                              ? const Padding(
                                                  padding: EdgeInsets.all(12),
                                                  child: SizedBox(
                                                    width: 16,
                                                    height: 16,
                                                    child:
                                                        CircularProgressIndicator(
                                                      strokeWidth: 2,
                                                    ),
                                                  ),
                                                )
                                              : (_usernameAvailable == true
                                                  ? Icon(
                                                      LucideIcons.circleCheck,
                                                      size: 18,
                                                      color: prism.emerald,
                                                    )
                                                  : (_usernameCheckFailed
                                                      ? IconButton(
                                                          tooltip:
                                                              'Coba cek ulang',
                                                          constraints:
                                                              const BoxConstraints(
                                                            minWidth: 44,
                                                            minHeight: 44,
                                                          ),
                                                          icon: Icon(
                                                            LucideIcons
                                                                .refreshCw,
                                                            size: 18,
                                                            color: prism
                                                                .textSecondary,
                                                          ),
                                                          onPressed:
                                                              _retryUsernameCheck,
                                                        )
                                                      : null)),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 14),

                                    // 2. Nama Lengkap
                                    TextField(
                                      key: const ValueKey<String>(
                                        'piko-fullname-input',
                                      ),
                                      controller: _fullNameCtrl,
                                      focusNode: _fullNameFocus,
                                      enabled: !_submitting,
                                      textCapitalization:
                                          TextCapitalization.words,
                                      textInputAction: TextInputAction.next,
                                      maxLength: AccountController
                                          .maxAccountNameLength,
                                      onChanged: _onFullNameChanged,
                                      decoration: _fieldDecoration(
                                        prism: prism,
                                        labelText: 'Nama Lengkap',
                                        hintText: 'Contoh: Raka Pratama',
                                        prefixIcon: LucideIcons.user,
                                        errorText: _fullNameError,
                                      ),
                                    ),
                                    const SizedBox(height: 14),

                                    // 3. Tanggal Lahir
                                    Semantics(
                                      button: true,
                                      label: 'Tanggal Lahir',
                                      child: InkWell(
                                        key: const ValueKey<String>(
                                          'piko-birthdate-field',
                                        ),
                                        focusNode: _birthFocus,
                                        borderRadius:
                                            BorderRadius.circular(18),
                                        onTap: _toggleBirthDatePicker,
                                        child: InputDecorator(
                                          isFocused: _birthFocus.hasFocus ||
                                              _birthPickerOpen,
                                          isEmpty: _selectedBirthDate == null,
                                          decoration: _fieldDecoration(
                                            prism: prism,
                                            labelText: 'Tanggal Lahir',
                                            hintText: 'Pilih tanggal lahir',
                                            prefixIcon: LucideIcons.calendar,
                                            errorText: _birthDateError,
                                            suffix: Icon(
                                              _birthPickerOpen
                                                  ? LucideIcons.chevronUp
                                                  : LucideIcons.chevronDown,
                                              size: 18,
                                              color: prism.textSecondary,
                                            ),
                                          ),
                                          child: Text(
                                            _selectedBirthDate != null
                                                ? _formatIndonesianDate(
                                                    _selectedBirthDate!,
                                                  )
                                                : 'Pilih tanggal lahir',
                                            style: TextStyle(
                                              fontSize: 15,
                                              fontWeight:
                                                  _selectedBirthDate != null
                                                      ? FontWeight.w600
                                                      : FontWeight.w400,
                                              color:
                                                  _selectedBirthDate != null
                                                      ? prism.textPrimary
                                                      : prism.textSecondary,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),

                                    AnimatedSize(
                                      duration:
                                          const Duration(milliseconds: 220),
                                      curve: Curves.easeOutCubic,
                                      child: _birthPickerOpen
                                          ? Padding(
                                              padding: const EdgeInsets.only(
                                                top: 10,
                                              ),
                                              child: Container(
                                                key: const ValueKey<String>(
                                                  'piko-birthdate-picker',
                                                ),
                                                decoration: BoxDecoration(
                                                  color: prism.canvasColor
                                                      .withValues(alpha: 0.72),
                                                  borderRadius:
                                                      BorderRadius.circular(18),
                                                  border: Border.all(
                                                    color:
                                                        prism.cardBorderSubtle,
                                                  ),
                                                ),
                                                padding:
                                                    const EdgeInsets.fromLTRB(
                                                  8,
                                                  8,
                                                  8,
                                                  10,
                                                ),
                                                child: Column(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: <Widget>[
                                                    SizedBox(
                                                      height: 156,
                                                      child: CupertinoTheme(
                                                        data:
                                                            CupertinoThemeData(
                                                          brightness:
                                                              prism.brightness,
                                                          textTheme:
                                                              CupertinoTextThemeData(
                                                            dateTimePickerTextStyle:
                                                                TextStyle(
                                                              fontSize: 18,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w600,
                                                              color: prism
                                                                  .textPrimary,
                                                            ),
                                                          ),
                                                        ),
                                                        child:
                                                            CupertinoDatePicker(
                                                          mode:
                                                              CupertinoDatePickerMode
                                                                  .date,
                                                          minimumDate: minDate,
                                                          maximumDate: maxDate,
                                                          initialDateTime:
                                                              _selectedBirthDate ??
                                                                  DateTime(
                                                                    2001,
                                                                    5,
                                                                    14,
                                                                  ),
                                                          onDateTimeChanged:
                                                              (d) {
                                                            setState(() {
                                                              _selectedBirthDate =
                                                                  DateTime(
                                                                d.year,
                                                                d.month,
                                                                d.day,
                                                              );
                                                              _birthDateError =
                                                                  null;
                                                            });
                                                          },
                                                        ),
                                                      ),
                                                    ),
                                                    Align(
                                                      alignment:
                                                          Alignment.centerRight,
                                                      child: TextButton(
                                                        key: const ValueKey<
                                                            String>(
                                                          'piko-birthdate-done',
                                                        ),
                                                        style: TextButton.styleFrom(
                                                          minimumSize:
                                                              const Size(
                                                            64,
                                                            44,
                                                          ),
                                                        ),
                                                        onPressed:
                                                            _closeBirthDatePicker,
                                                        child: Text(
                                                          'Selesai',
                                                          style: TextStyle(
                                                            fontWeight:
                                                                FontWeight.w700,
                                                            color: prism
                                                                .textPrimary,
                                                          ),
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            )
                                          : const SizedBox.shrink(),
                                    ),

                                    const SizedBox(height: 22),

                                    // Tombol CTA pil "Mulai jelajah"
                                    SizedBox(
                                      height: 54,
                                      child: FilledButton(
                                        key: const ValueKey<String>(
                                          'piko-submit-button',
                                        ),
                                        onPressed: (!_submitting &&
                                                !_checkingUsername &&
                                                _usernameAvailable == true &&
                                                _usernameError == null)
                                            ? _submit
                                            : null,
                                        style: FilledButton.styleFrom(
                                          backgroundColor: prism.ctaBackground,
                                          foregroundColor: prism.ctaForeground,
                                          disabledBackgroundColor: prism.isDark
                                              ? const Color(0xFF1E2636)
                                              : const Color(0xFFDCE3EE),
                                          disabledForegroundColor:
                                              prism.textSecondary,
                                          minimumSize:
                                              const Size.fromHeight(52),
                                          shape: const StadiumBorder(),
                                          textStyle: const TextStyle(
                                            fontSize: 15.5,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        child: Text(
                                          _submitting
                                              ? 'Menyimpan...'
                                              : 'Mulai jelajah',
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),

                            // Karakter Piko beserta kedua tangannya di tepi kartu.
                            Positioned(
                              top: 0,
                              child: PikoCompanion(
                                expression: _expression,
                                gazeOffset: _gazeOffset,
                                idleAnimation: _idleController,
                                loadAnimation: _loadController,
                                peekAnimation: _peekController,
                                shakeAnimation: _shakeController,
                                hopAnimation: _hopController,
                                prism: prism,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  InputDecoration _fieldDecoration({
    required HiqeoPrismTheme prism,
    required String labelText,
    required String hintText,
    required IconData prefixIcon,
    String? errorText,
    String? helperText,
    TextStyle? helperStyle,
    Widget? suffix,
  }) {
    final borderRadius = BorderRadius.circular(18);
    return InputDecoration(
      labelText: labelText,
      hintText: hintText,
      counterText: '',
      errorText: errorText,
      errorMaxLines: 3,
      helperText: helperText,
      helperStyle: helperStyle,
      helperMaxLines: 2,
      filled: true,
      fillColor: prism.isDark
          ? const Color(0xFF101521)
          : const Color(0xFFF6F8FC),
      prefixIcon: Icon(prefixIcon, size: 18, color: prism.textSecondary),
      suffixIcon: suffix,
      border: OutlineInputBorder(
        borderRadius: borderRadius,
        borderSide: BorderSide(color: prism.cardBorderSubtle),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: borderRadius,
        borderSide: BorderSide(color: prism.cardBorderSubtle),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: borderRadius,
        borderSide: BorderSide(color: prism.accentTeal, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: borderRadius,
        borderSide: BorderSide(color: prism.crimson, width: 1.5),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: borderRadius,
        borderSide: BorderSide(color: prism.crimson, width: 1.8),
      ),
    );
  }
}

