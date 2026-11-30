import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/ui/prism/prism.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/hiqeo_button.dart';
import '../../../design/widgets/line_icons.dart';
import '../../../infrastructure/supabase/supabase_services.dart';
import '../../auth/application/account_controller.dart';
import '../application/plus_navigation.dart';
import '../domain/academic_email_validator.dart';
import '../infrastructure/student_verification_service.dart';
import 'widgets/plus_widgets.dart';

enum _VerificationMode { academicEmail, manualKtm }

@immutable
class PickedKtmFile {
  const PickedKtmFile({
    required this.bytes,
    required this.fileName,
    required this.extension,
    required this.contentType,
  });

  final Uint8List bytes;
  final String fileName;
  final String extension;
  final String contentType;
}

class StudentVerificationPage extends StatefulWidget {
  const StudentVerificationPage({
    super.key,
    this.repository,
    this.accountController,
    this.onPickKtmFile,
  });

  final StudentVerificationRepository? repository;
  final AccountController? accountController;
  final Future<PickedKtmFile?> Function()? onPickKtmFile;

  @override
  State<StudentVerificationPage> createState() =>
      _StudentVerificationPageState();
}

class _StudentVerificationPageState extends State<StudentVerificationPage> {
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _otpController = TextEditingController();
  final TextEditingController _fullNameController = TextEditingController();
  final TextEditingController _institutionController = TextEditingController();
  final TextEditingController _studentIdController = TextEditingController();

  late final StudentVerificationRepository _repo =
      widget.repository ?? SupabaseStudentVerificationRepository();

  AccountController? get _account =>
      widget.accountController ?? SupabaseServices.sharedAccountController;

  _VerificationMode _mode = _VerificationMode.academicEmail;
  StudentVerificationRecord? _record;
  bool _loadingStatus = true;
  String? _loadError;

  bool _otpStep = false;
  bool _busy = false;
  bool _pickingImage = false;
  bool _showManualOptionWhenPending = false;
  bool _suggestManualFromError = false;
  String? _activeOtpEmail;
  String? _emailError;
  String? _otpError;
  String? _manualError;
  int _cooldownSeconds = 0;
  Timer? _cooldownTimer;
  PickedKtmFile? _pickedFile;

  @override
  void initState() {
    super.initState();
    final fullName = _account?.profile?.fullName?.trim();
    if (fullName != null && fullName.isNotEmpty) {
      _fullNameController.text = fullName;
    }
    unawaited(_loadLatest());
  }

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    _emailController.dispose();
    _otpController.dispose();
    _fullNameController.dispose();
    _institutionController.dispose();
    _studentIdController.dispose();
    super.dispose();
  }

  Future<void> _loadLatest() async {
    setState(() {
      _loadingStatus = true;
      _loadError = null;
    });
    try {
      final latest = await _repo.fetchLatest();
      if (!mounted) return;
      setState(() {
        _record = latest;
        _loadingStatus = false;
      });
    } on StudentVerificationException catch (error) {
      if (!mounted) return;
      setState(() {
        _loadingStatus = false;
        _loadError = error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingStatus = false;
        _loadError = 'Status verifikasi belum dapat dimuat.';
      });
    }
  }

  void _startCooldown(int seconds) {
    _cooldownTimer?.cancel();
    final safeSeconds = seconds.clamp(1, 3600);
    setState(() => _cooldownSeconds = safeSeconds);
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_cooldownSeconds <= 1) {
        timer.cancel();
        setState(() => _cooldownSeconds = 0);
      } else {
        setState(() => _cooldownSeconds -= 1);
      }
    });
  }

  Future<void> _requestOtp() async {
    if (_busy) return;
    final validation = AcademicEmailValidator.validate(_emailController.text);
    if (!validation.isValid) {
      setState(() {
        _emailError = validation.errorMessage;
        _suggestManualFromError = validation.suggestManualUpload;
      });
      return;
    }

    setState(() {
      _busy = true;
      _emailError = null;
      _otpError = null;
      _suggestManualFromError = false;
    });

    try {
      final res = await _repo.requestAcademicOtp(validation.normalizedEmail);
      if (!mounted) return;
      _otpController.clear();
      setState(() {
        _busy = false;
        _otpStep = true;
        _activeOtpEmail = validation.normalizedEmail;
        _showManualOptionWhenPending = true;
      });
      _startCooldown(res.cooldownSeconds);
      _showSnackBar('Kode OTP 6 digit dikirim ke ${validation.normalizedEmail}.');
    } on StudentVerificationException catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _emailError = error.message;
        _suggestManualFromError = error.suggestManual;
      });
      if (error.retryAfterSeconds != null &&
          error.retryAfterSeconds! > 0 &&
          error.retryAfterSeconds! <= 120) {
        _startCooldown(error.retryAfterSeconds!);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _emailError = 'Gagal mengirim OTP. Periksa koneksi lalu coba lagi.';
      });
    }
  }

  Future<void> _confirmOtp() async {
    if (_busy) return;
    final targetEmail =
        (_activeOtpEmail ?? _emailController.text).trim().toLowerCase();
    final otp = _otpController.text.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(otp)) {
      setState(() => _otpError = 'Masukkan 6 digit kode OTP angka.');
      return;
    }

    setState(() {
      _busy = true;
      _otpError = null;
    });

    try {
      final approved = await _repo.confirmAcademicOtp(
        email: targetEmail,
        otp: otp,
      );
      if (!mounted) return;
      _cooldownTimer?.cancel();
      unawaited(_account?.refresh());
      setState(() {
        _busy = false;
        _record = approved;
        _otpStep = false;
        _cooldownSeconds = 0;
      });
      _showSnackBar('Verifikasi pelajar berhasil. Tarif pelajar aktif.');
    } on StudentVerificationException catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _otpError = error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _otpError = 'Gagal memverifikasi OTP. Periksa koneksi lalu coba lagi.';
      });
    }
  }

  Future<void> _pickKtmImage(ImageSource source) async {
    if (_pickingImage || _busy) return;
    setState(() {
      _pickingImage = true;
      _manualError = null;
    });
    try {
      PickedKtmFile? picked;
      if (widget.onPickKtmFile != null) {
        picked = await widget.onPickKtmFile!();
      } else {
        final picker = ImagePicker();
        final xFile = await picker.pickImage(
          source: source,
          maxWidth: 1800,
          maxHeight: 1800,
          imageQuality: 85,
        );
        if (xFile != null) {
          var bytes = await xFile.readAsBytes();
          var ext = _extractExtension(xFile.name);
          if (bytes.length > 4 * 1024 * 1024) {
            try {
              final compressed = await FlutterImageCompress.compressWithList(
                bytes,
                minWidth: 1400,
                minHeight: 1400,
                quality: 75,
                format: CompressFormat.jpeg,
              );
              if (compressed.isNotEmpty) {
                bytes = Uint8List.fromList(compressed);
                ext = 'jpg';
              }
            } on MissingPluginException {
              // Keep original bytes if image compression plugin is unavailable.
            }
          }
          final contentType = switch (ext) {
            'png' => 'image/png',
            'webp' => 'image/webp',
            _ => 'image/jpeg',
          };
          picked = PickedKtmFile(
            bytes: bytes,
            fileName: xFile.name,
            extension: ext,
            contentType: contentType,
          );
        }
      }
      if (!mounted) return;
      if (picked != null &&
          picked.bytes.length >
              SupabaseStudentVerificationRepository.maxFileBytes) {
        setState(() {
          _pickingImage = false;
          _manualError =
              'Ukuran foto melebihi 5 MB. Pilih foto lain yang lebih kecil.';
        });
        return;
      }
      setState(() {
        _pickingImage = false;
        if (picked != null) {
          _pickedFile = picked;
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _pickingImage = false;
        _manualError = 'Foto belum dapat dipilih. Coba lagi.';
      });
    }
  }

  Future<void> _showPickSourceSheet() async {
    if (widget.onPickKtmFile != null) {
      await _pickKtmImage(ImageSource.gallery);
      return;
    }
    final colors = HiqeoColors.of(context);
    final theme = Theme.of(context);
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      useSafeArea: true,
      backgroundColor: colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        return Padding(
          padding: EdgeInsets.fromLTRB(
            HiqeoSpacing.lg,
            HiqeoSpacing.md,
            HiqeoSpacing.lg,
            HiqeoSpacing.lg + MediaQuery.paddingOf(sheetCtx).bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                'Pilih sumber foto kartu',
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: HiqeoSpacing.md),
              HiqeoButton(
                label: 'Ambil dari Galeri',
                variant: HiqeoButtonVariant.secondary,
                onPressed: () => Navigator.of(sheetCtx).pop(ImageSource.gallery),
              ),
              const SizedBox(height: HiqeoSpacing.sm),
              HiqeoButton(
                label: 'Foto Langsung dengan Kamera',
                variant: HiqeoButtonVariant.secondary,
                onPressed: () => Navigator.of(sheetCtx).pop(ImageSource.camera),
              ),
            ],
          ),
        );
      },
    );
    if (!mounted || source == null) return;
    await _pickKtmImage(source);
  }

  Future<void> _submitManualKtm() async {
    if (_busy) return;
    final fullName = _fullNameController.text.trim();
    final institution = _institutionController.text.trim();
    final studentId = _studentIdController.text.trim();
    final file = _pickedFile;

    if (fullName.length < 2) {
      setState(() {
        _manualError = 'Isi nama lengkap sesuai KTM atau Kartu Pelajar.';
      });
      return;
    }
    if (institution.length < 2) {
      setState(() {
        _manualError = 'Isi nama kampus atau sekolah (minimal 2 karakter).';
      });
      return;
    }
    if (file == null) {
      setState(() {
        _manualError = 'Unggah foto KTM atau Kartu Pelajar terlebih dahulu.';
      });
      return;
    }

    setState(() {
      _busy = true;
      _manualError = null;
    });

    try {
      final created = await _repo.submitManualKtm(
        fullName: fullName,
        institutionName: institution,
        studentIdNumber: studentId.isEmpty ? null : studentId,
        fileBytes: file.bytes,
        fileExtension: file.extension,
        contentType: file.contentType,
      );
      if (!mounted) return;
      setState(() {
        _busy = false;
        _record = created;
        _pickedFile = null;
      });
      _showSnackBar('Pengajuan KTM dikirim. Tim kami akan segera meninjau.');
    } on StudentVerificationException catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _manualError = error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _manualError = 'Pengajuan gagal dikirim. Periksa koneksi lalu coba lagi.';
      });
    }
  }

  void _switchMode(_VerificationMode next) {
    setState(() {
      _mode = next;
      _emailError = null;
      _otpError = null;
      _manualError = null;
      _suggestManualFromError = false;
    });
  }

  void _showSnackBar(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  static String _extractExtension(String name) {
    final idx = name.lastIndexOf('.');
    if (idx < 0 || idx >= name.length - 1) return 'jpg';
    final ext = name.substring(idx + 1).toLowerCase();
    if (ext == 'png' || ext == 'webp' || ext == 'jpeg' || ext == 'jpg') {
      return ext;
    }
    return 'jpg';
  }

  @override
  Widget build(BuildContext context) {
    final profile = _account?.profile;
    final approvedFromProfile = profile?.isStudentVerified ?? false;
    final effectiveApproved =
        (_record?.isApproved ?? false) || approvedFromProfile;
    final effectivePending = !effectiveApproved && (_record?.isPending ?? false);

    return PlusScrollPage(
      topBar: PlusTopBar(
        title: 'Verifikasi Pelajar',
        subtitle: 'Tarif khusus Paket Mahasiswa & Pelajar',
        onBack: () => popPlusRoute(context),
      ),
      bottomBar: effectiveApproved
          ? HiqeoButton(
              key: const ValueKey<String>('student-verif-continue'),
              label: 'Lanjut ke Paket Mahasiswa',
              onPressed: () {
                if (Navigator.of(context).canPop()) {
                  Navigator.of(context).pop(true);
                } else {
                  popPlusRoute(context);
                }
              },
            )
          : null,
      children: <Widget>[
        if (_loadingStatus)
          const _VerificationLoadingCard()
        else if (_loadError != null)
          _VerificationErrorCard(
            message: _loadError!,
            onRetry: _loadLatest,
          )
        else if (effectiveApproved)
          _ApprovedBannerCard(
            method: _record?.verificationMethod ??
                profile?.studentVerificationMethod ??
                'academic_email',
            domainOrInstitution: _record?.academicEmailDomain ??
                _record?.institutionName ??
                profile?.studentInstitutionDomain ??
                'Institusi Terverifikasi',
          )
        else ...<Widget>[
          if (effectivePending && _record != null) ...<Widget>[
            _PendingManualBannerCard(
              institutionName: _record!.institutionName,
              onSwitchToInstantEmail: () {
                setState(() {
                  _showManualOptionWhenPending = true;
                  _mode = _VerificationMode.academicEmail;
                });
              },
            ),
            const SizedBox(height: HiqeoSpacing.lg),
          ],
          if (!effectivePending && (_record?.isRejected ?? false)) ...<Widget>[
            _RejectedNoticeCard(
              reason: _record?.rejectionReason ??
                  'Foto atau data belum sesuai ketentuan.',
            ),
            const SizedBox(height: HiqeoSpacing.lg),
          ],
          if (!effectivePending || _showManualOptionWhenPending) ...<Widget>[
            _MethodChooser(
              selected: _mode,
              onChanged: _switchMode,
            ),
            const SizedBox(height: HiqeoSpacing.lg),
            if (_mode == _VerificationMode.academicEmail)
              _AcademicEmailOtpCard(
                emailController: _emailController,
                otpController: _otpController,
                otpStep: _otpStep,
                activeEmail: _activeOtpEmail ?? _emailController.text.trim(),
                emailError: _emailError,
                otpError: _otpError,
                suggestManualFallback: _suggestManualFromError,
                cooldownSeconds: _cooldownSeconds,
                busy: _busy,
                onRequestOtp: _requestOtp,
                onConfirmOtp: _confirmOtp,
                onEditEmail: () {
                  setState(() {
                    _otpStep = false;
                    _otpError = null;
                    _otpController.clear();
                  });
                },
                onSwitchToManual: () => _switchMode(_VerificationMode.manualKtm),
              )
            else
              _ManualKtmCard(
                fullNameController: _fullNameController,
                institutionController: _institutionController,
                studentIdController: _studentIdController,
                pickedFile: _pickedFile,
                errorText: _manualError,
                pickingImage: _pickingImage,
                busy: _busy,
                onPickImage: _showPickSourceSheet,
                onSubmit: _submitManualKtm,
              ),
          ],
        ],
      ],
    );
  }
}

class _VerificationLoadingCard extends StatelessWidget {
  const _VerificationLoadingCard();

  @override
  Widget build(BuildContext context) {
    return const PlusCard(
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          SizedBox(width: HiqeoSpacing.md),
          Expanded(child: Text('Memeriksa status verifikasi pelajar...')),
        ],
      ),
    );
  }
}

class _VerificationErrorCard extends StatelessWidget {
  const _VerificationErrorCard({
    required this.message,
    required this.onRetry,
  });

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return PlusEmptyState(
      icon: HiqeoIcons.warning,
      title: 'Status verifikasi belum tersedia',
      message: message,
      action: HiqeoButton(
        label: 'Coba lagi',
        variant: HiqeoButtonVariant.secondary,
        onPressed: onRetry,
      ),
    );
  }
}

class _ApprovedBannerCard extends StatelessWidget {
  const _ApprovedBannerCard({
    required this.method,
    required this.domainOrInstitution,
  });

  final String method;
  final String domainOrInstitution;

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    final theme = Theme.of(context);
    final isEmail = method == 'academic_email';

    return PlusCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: prism.emerald.withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  LucideIcons.badgeCheck,
                  size: 20,
                  color: prism.emerald,
                ),
              ),
              const SizedBox(width: HiqeoSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Status Pelajar Terverifikasi',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: prism.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      isEmail
                          ? 'Email Akademik · otomatis'
                          : 'Upload KTM · terverifikasi',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: prism.emerald,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: HiqeoSpacing.md),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(HiqeoSpacing.md),
            decoration: BoxDecoration(
              color: prism.accentTeal.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(HiqeoRadius.floating),
              border: Border.all(color: prism.cardBorderSubtle),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  isEmail ? 'Domain Terdaftar' : 'Institusi Terdaftar',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: prism.textSecondary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  domainOrInstitution,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: prism.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: HiqeoSpacing.md),
          Text(
            'Akunmu memenuhi syarat tarif khusus Paket Mahasiswa / Pelajar Hiqeo Plus.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: prism.textSecondary,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}

class _PendingManualBannerCard extends StatelessWidget {
  const _PendingManualBannerCard({
    required this.institutionName,
    required this.onSwitchToInstantEmail,
  });

  final String institutionName;
  final VoidCallback onSwitchToInstantEmail;

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    final theme = Theme.of(context);
    return PlusCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                LucideIcons.clock,
                size: 20,
                color: prism.accentTeal,
              ),
              const SizedBox(width: HiqeoSpacing.sm),
              Expanded(
                child: Text(
                  'Pengajuan KTM Sedang Ditinjau',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: HiqeoSpacing.sm),
          Text(
            'Institusi: $institutionName',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: prism.textPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: HiqeoSpacing.xs),
          Text(
            'Foto kartu dihapus otomatis setelah diverifikasi demi privasimu.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: prism.textSecondary,
            ),
          ),
          const SizedBox(height: HiqeoSpacing.md),
          HiqeoButton(
            label: 'Punya email kampus? Verifikasi instan',
            variant: HiqeoButtonVariant.secondary,
            onPressed: onSwitchToInstantEmail,
          ),
        ],
      ),
    );
  }
}

class _RejectedNoticeCard extends StatelessWidget {
  const _RejectedNoticeCard({required this.reason});

  final String reason;

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(HiqeoSpacing.md),
      decoration: BoxDecoration(
        color: prism.crimson.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(HiqeoRadius.card),
        border: Border.all(color: prism.crimson.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(
              LucideIcons.circleAlert,
              size: 18,
              color: prism.crimson,
            ),
          ),
          const SizedBox(width: HiqeoSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'Pengajuan sebelumnya belum disetujui',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: prism.crimson,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  reason,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: prism.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MethodChooser extends StatelessWidget {
  const _MethodChooser({
    required this.selected,
    required this.onChanged,
  });

  final _VerificationMode selected;
  final ValueChanged<_VerificationMode> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const PlusOverline('Pilih Metode Verifikasi'),
        const SizedBox(height: HiqeoSpacing.sm),
        _MethodOptionCard(
          key: const ValueKey<String>('verif-option-email'),
          title: 'Verifikasi Instan (Email Kampus / Sekolah)',
          subtitle: 'Langsung terverifikasi dalam 1 menit lewat kode OTP.',
          badgeText: '1 Menit · Otomatis',
          icon: LucideIcons.mailCheck,
          selected: selected == _VerificationMode.academicEmail,
          onTap: () => onChanged(_VerificationMode.academicEmail),
        ),
        const SizedBox(height: HiqeoSpacing.sm),
        _MethodOptionCard(
          key: const ValueKey<String>('verif-option-manual'),
          title: 'Upload KTM / Kartu Pelajar (Manual)',
          subtitle: 'Alternatif jika belum memiliki email institusi.',
          icon: LucideIcons.idCard,
          selected: selected == _VerificationMode.manualKtm,
          onTap: () => onChanged(_VerificationMode.manualKtm),
        ),
      ],
    );
  }
}

class _MethodOptionCard extends StatelessWidget {
  const _MethodOptionCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.selected,
    required this.onTap,
    this.badgeText,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  final String? badgeText;

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    final theme = Theme.of(context);
    final borderColor = selected ? prism.accentTeal : prism.cardBorderSubtle;
    final fillColor = selected
        ? prism.accentTeal.withValues(alpha: prism.isDark ? 0.14 : 0.08)
        : prism.cardSurface;

    return Semantics(
      button: true,
      selected: selected,
      label: '$title. $subtitle',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(HiqeoRadius.card),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 68),
            child: Container(
              padding: const EdgeInsets.all(HiqeoSpacing.md + 2),
              decoration: BoxDecoration(
                color: fillColor,
                borderRadius: BorderRadius.circular(HiqeoRadius.card),
                border: Border.all(
                  color: borderColor,
                  width: selected ? 1.5 : 1,
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: (selected ? prism.accentTeal : prism.textSecondary)
                          .withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      icon,
                      size: 20,
                      color: selected ? prism.accentTeal : prism.textPrimary,
                    ),
                  ),
                  const SizedBox(width: HiqeoSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          title,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: prism.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: prism.textSecondary,
                          ),
                        ),
                        if (badgeText != null) ...<Widget>[
                          const SizedBox(height: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: prism.accentTeal.withValues(alpha: 0.14),
                              borderRadius:
                                  BorderRadius.circular(HiqeoRadius.pill),
                            ),
                            child: Text(
                              badgeText!,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: prism.accentTeal,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AcademicEmailOtpCard extends StatelessWidget {
  const _AcademicEmailOtpCard({
    required this.emailController,
    required this.otpController,
    required this.otpStep,
    required this.activeEmail,
    required this.emailError,
    required this.otpError,
    required this.suggestManualFallback,
    required this.cooldownSeconds,
    required this.busy,
    required this.onRequestOtp,
    required this.onConfirmOtp,
    required this.onEditEmail,
    required this.onSwitchToManual,
  });

  final TextEditingController emailController;
  final TextEditingController otpController;
  final bool otpStep;
  final String activeEmail;
  final String? emailError;
  final String? otpError;
  final bool suggestManualFallback;
  final int cooldownSeconds;
  final bool busy;
  final VoidCallback onRequestOtp;
  final VoidCallback onConfirmOtp;
  final VoidCallback onEditEmail;
  final VoidCallback onSwitchToManual;

  static const List<String> _supportedExamples = <String>[
    '.ac.id',
    '.sch.id',
    '@sma.belajar.id',
    '@smk.belajar.id',
    '.edu.id',
    '.edu',
  ];

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    final colors = HiqeoColors.of(context);
    final theme = Theme.of(context);

    return PlusCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            otpStep ? 'Masukkan Kode OTP' : 'Verifikasi Email Akademik',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: HiqeoSpacing.xs),
          Text(
            otpStep
                ? 'Kami mengirim kode 6 digit ke $activeEmail (berlaku 10 menit).'
                : 'Gunakan email resmi mahasiswa atau pelajar SMA/SMK/MA untuk verifikasi otomatis dalam 1 menit.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: prism.textSecondary,
              height: 1.4,
            ),
          ),
          if (!otpStep) ...<Widget>[
            const SizedBox(height: HiqeoSpacing.md),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: <Widget>[
                for (final sample in _supportedExamples)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: colors.secondary.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      sample,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: prism.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: HiqeoSpacing.md),
            TextField(
              key: const ValueKey<String>('academic-email-input'),
              controller: emailController,
              enabled: !busy,
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => onRequestOtp(),
              decoration: const InputDecoration(
                labelText: 'Email Kampus atau Sekolah',
                hintText: 'contoh: nama@students.itb.ac.id',
                border: OutlineInputBorder(),
              ),
            ),
            if (emailError != null) ...<Widget>[
              const SizedBox(height: HiqeoSpacing.sm),
              _ErrorNoticeBox(
                message: emailError!,
                actionLabel:
                    suggestManualFallback ? 'Gunakan Upload KTM' : null,
                onAction: suggestManualFallback ? onSwitchToManual : null,
              ),
            ],
            const SizedBox(height: HiqeoSpacing.lg),
            HiqeoButton(
              key: const ValueKey<String>('academic-request-otp-btn'),
              label: cooldownSeconds > 0
                  ? 'Tunggu ${cooldownSeconds}d'
                  : 'Kirim Kode OTP',
              isLoading: busy,
              onPressed: (busy || cooldownSeconds > 0) ? null : onRequestOtp,
            ),
          ] else ...<Widget>[
            const SizedBox(height: HiqeoSpacing.md),
            TextField(
              key: const ValueKey<String>('academic-otp-input'),
              controller: otpController,
              enabled: !busy,
              keyboardType: TextInputType.number,
              maxLength: 6,
              inputFormatters: <TextInputFormatter>[
                FilteringTextInputFormatter.digitsOnly,
              ],
              textAlign: TextAlign.center,
              style: theme.textTheme.headlineSmall?.copyWith(
                letterSpacing: 8,
                fontWeight: FontWeight.w800,
              ),
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => onConfirmOtp(),
              decoration: const InputDecoration(
                labelText: 'Kode OTP (6 Digit)',
                hintText: '000000',
                counterText: '',
                border: OutlineInputBorder(),
              ),
            ),
            if (otpError != null) ...<Widget>[
              const SizedBox(height: HiqeoSpacing.sm),
              _ErrorNoticeBox(message: otpError!),
            ],
            const SizedBox(height: HiqeoSpacing.lg),
            HiqeoButton(
              key: const ValueKey<String>('academic-confirm-otp-btn'),
              label: 'Verifikasi Kode OTP',
              isLoading: busy,
              onPressed: busy ? null : onConfirmOtp,
            ),
            const SizedBox(height: HiqeoSpacing.sm),
            Row(
              children: <Widget>[
                Expanded(
                  child: TextButton(
                    onPressed: busy ? null : onEditEmail,
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                    child: const Text('Ganti Email'),
                  ),
                ),
                const SizedBox(width: HiqeoSpacing.sm),
                Expanded(
                  child: TextButton(
                    onPressed: (busy || cooldownSeconds > 0)
                        ? null
                        : onRequestOtp,
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                    child: Text(
                      cooldownSeconds > 0
                          ? 'Kirim Ulang (${cooldownSeconds}d)'
                          : 'Kirim Ulang Kode',
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _ManualKtmCard extends StatelessWidget {
  const _ManualKtmCard({
    required this.fullNameController,
    required this.institutionController,
    required this.studentIdController,
    required this.pickedFile,
    required this.errorText,
    required this.pickingImage,
    required this.busy,
    required this.onPickImage,
    required this.onSubmit,
  });

  final TextEditingController fullNameController;
  final TextEditingController institutionController;
  final TextEditingController studentIdController;
  final PickedKtmFile? pickedFile;
  final String? errorText;
  final bool pickingImage;
  final bool busy;
  final VoidCallback onPickImage;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    final theme = Theme.of(context);

    return PlusCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            'Upload KTM / Kartu Pelajar',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: HiqeoSpacing.xs),
          Text(
            'Foto kartu dihapus otomatis setelah diverifikasi demi privasimu.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: prism.accentTeal,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: HiqeoSpacing.md),
          TextField(
            key: const ValueKey<String>('manual-ktm-fullname'),
            controller: fullNameController,
            enabled: !busy,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Nama Lengkap Sesuai Kartu',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: HiqeoSpacing.md),
          TextField(
            key: const ValueKey<String>('manual-ktm-institution'),
            controller: institutionController,
            enabled: !busy,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Nama Kampus atau Sekolah',
              hintText: 'contoh: SMAN 1 Bandung / ITB',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: HiqeoSpacing.md),
          TextField(
            key: const ValueKey<String>('manual-ktm-id-number'),
            controller: studentIdController,
            enabled: !busy,
            decoration: const InputDecoration(
              labelText: 'NIM / NISN (opsional)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: HiqeoSpacing.md),
          Material(
            color: Colors.transparent,
            child: InkWell(
              key: const ValueKey<String>('manual-ktm-pick-btn'),
              onTap: (busy || pickingImage) ? null : onPickImage,
              borderRadius: BorderRadius.circular(HiqeoRadius.floating),
              child: Container(
                constraints: const BoxConstraints(minHeight: 72),
                padding: const EdgeInsets.all(HiqeoSpacing.md),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(HiqeoRadius.floating),
                  border: Border.all(color: prism.cardBorderSubtle),
                ),
                child: Row(
                  children: <Widget>[
                    Icon(
                      pickedFile != null
                          ? LucideIcons.badgeCheck
                          : LucideIcons.upload,
                      size: 22,
                      color: prism.accentTeal,
                    ),
                    const SizedBox(width: HiqeoSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            pickingImage
                                ? 'Memproses foto...'
                                : (pickedFile != null
                                    ? pickedFile!.fileName
                                    : 'Pilih Foto KTM / Kartu Pelajar'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            pickedFile != null
                                ? 'Ketuk untuk mengganti foto (maks. 5 MB)'
                                : 'Format JPG, PNG, atau WebP (maks. 5 MB)',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: prism.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (errorText != null) ...<Widget>[
            const SizedBox(height: HiqeoSpacing.sm),
            _ErrorNoticeBox(message: errorText!),
          ],
          const SizedBox(height: HiqeoSpacing.lg),
          HiqeoButton(
            key: const ValueKey<String>('manual-ktm-submit-btn'),
            label: 'Kirim Pengajuan KTM',
            isLoading: busy,
            onPressed: busy ? null : onSubmit,
          ),
        ],
      ),
    );
  }
}

class _ErrorNoticeBox extends StatelessWidget {
  const _ErrorNoticeBox({
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(HiqeoSpacing.md),
      decoration: BoxDecoration(
        color: prism.crimson.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: prism.crimson.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            message,
            style: theme.textTheme.bodySmall?.copyWith(
              color: prism.crimson,
              fontWeight: FontWeight.w600,
              height: 1.4,
            ),
          ),
          if (actionLabel != null && onAction != null) ...<Widget>[
            const SizedBox(height: HiqeoSpacing.xs),
            TextButton(
              key: const ValueKey<String>('switch-to-manual-from-error'),
              onPressed: onAction,
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 44),
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              child: Text(actionLabel!),
            ),
          ],
        ],
      ),
    );
  }
}
