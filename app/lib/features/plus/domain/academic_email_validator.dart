import 'package:flutter/foundation.dart';

enum AcademicEmailCategory { university, school }

enum AcademicEmailRejectionReason {
  invalidFormat,
  freeOrDisposable,
  blockedNonStudentSubdomain,
  domainNotAllowed,
}

@immutable
class AcademicEmailValidationResult {
  const AcademicEmailValidationResult._({
    required this.isValid,
    required this.normalizedEmail,
    this.domain,
    this.category,
    this.rejectionReason,
    this.errorMessage,
    this.suggestManualUpload = false,
  });

  const AcademicEmailValidationResult.valid({
    required String normalizedEmail,
    required String domain,
    required AcademicEmailCategory category,
  }) : this._(
          isValid: true,
          normalizedEmail: normalizedEmail,
          domain: domain,
          category: category,
        );

  const AcademicEmailValidationResult.invalid({
    required String normalizedEmail,
    required AcademicEmailRejectionReason reason,
    required String errorMessage,
    bool suggestManualUpload = false,
  }) : this._(
          isValid: false,
          normalizedEmail: normalizedEmail,
          rejectionReason: reason,
          errorMessage: errorMessage,
          suggestManualUpload: suggestManualUpload,
        );

  final bool isValid;
  final String normalizedEmail;
  final String? domain;
  final AcademicEmailCategory? category;
  final AcademicEmailRejectionReason? rejectionReason;
  final String? errorMessage;
  final bool suggestManualUpload;
}

/// Validator domain email akademik Indonesia (mahasiswa & pelajar SMA/SMK/MA)
/// yang harus selaras dengan allowlist & blocklist server-side.
abstract final class AcademicEmailValidator {
  static final RegExp _localPartRe =
      RegExp(r"^[a-z0-9.!#$%&'*+/=?^_`{|}~-]{1,64}$");
  static final RegExp _domainLabelRe =
      RegExp(r'^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$');
  static final RegExp _whitespaceRe = RegExp(r'\s');

  static const Set<String> _blockedSubdomainLabels = <String>{
    'guru',
    'admin',
    'dinas',
    'tendik',
    'pegawai',
    'staff',
    'dosen',
    'alumni',
    'sd',
    'smp',
  };

  static const Set<String> _freeAndDisposableDomains = <String>{
    'gmail.com',
    'googlemail.com',
    'yahoo.com',
    'yahoo.co.id',
    'ymail.com',
    'outlook.com',
    'hotmail.com',
    'live.com',
    'msn.com',
    'icloud.com',
    'me.com',
    'mac.com',
    'proton.me',
    'protonmail.com',
    'aol.com',
    'zoho.com',
    'gmx.com',
    'mail.com',
    'yandex.com',
    'mailinator.com',
    'guerrillamail.com',
    '10minutemail.com',
    'tempmail.com',
    'temp-mail.org',
    'yopmail.com',
    'sharklasers.com',
    'throwawaymail.com',
    'trashmail.com',
    'getnada.com',
    'dispostable.com',
    'maildrop.cc',
    'fakeinbox.com',
  };

  static bool _matchesDomainOrSubdomain(String domain, String root) =>
      domain == root || domain.endsWith('.$root');

  static AcademicEmailValidationResult validate(String rawEmail) {
    final normalized = rawEmail.trim().toLowerCase();
    if (normalized.isEmpty ||
        normalized.length > 254 ||
        _whitespaceRe.hasMatch(normalized)) {
      return AcademicEmailValidationResult.invalid(
        normalizedEmail: normalized,
        reason: AcademicEmailRejectionReason.invalidFormat,
        errorMessage: 'Masukkan alamat email akademik yang valid.',
      );
    }

    final parts = normalized.split('@');
    if (parts.length != 2) {
      return AcademicEmailValidationResult.invalid(
        normalizedEmail: normalized,
        reason: AcademicEmailRejectionReason.invalidFormat,
        errorMessage: 'Format alamat email tidak valid.',
      );
    }

    final local = parts[0];
    final domain = parts[1];
    if (local.isEmpty ||
        domain.isEmpty ||
        local.startsWith('.') ||
        local.endsWith('.') ||
        local.contains('..') ||
        !_localPartRe.hasMatch(local) ||
        domain.length > 253 ||
        domain.contains('..')) {
      return AcademicEmailValidationResult.invalid(
        normalizedEmail: normalized,
        reason: AcademicEmailRejectionReason.invalidFormat,
        errorMessage: 'Format alamat email tidak valid.',
      );
    }

    final labels = domain.split('.');
    if (labels.length < 2 ||
        labels.any((label) => !_domainLabelRe.hasMatch(label))) {
      return AcademicEmailValidationResult.invalid(
        normalizedEmail: normalized,
        reason: AcademicEmailRejectionReason.invalidFormat,
        errorMessage: 'Domain email tidak valid.',
      );
    }

    for (final blocked in _freeAndDisposableDomains) {
      if (_matchesDomainOrSubdomain(domain, blocked)) {
        return AcademicEmailValidationResult.invalid(
          normalizedEmail: normalized,
          reason: AcademicEmailRejectionReason.freeOrDisposable,
          errorMessage:
              'Gunakan email resmi kampus atau sekolah, bukan email pribadi atau sekali pakai. Jika belum punya, gunakan upload KTM.',
          suggestManualUpload: true,
        );
      }
    }

    final isIdAcademicSuffix = domain.endsWith('.ac.id') ||
        domain.endsWith('.edu.id') ||
        domain.endsWith('.sch.id') ||
        domain.endsWith('.belajar.id') ||
        domain.endsWith('.go.id');
    final suffixLen = isIdAcademicSuffix ? 2 : 1;
    final hostLabels = labels.length > suffixLen
        ? labels.sublist(0, labels.length - suffixLen)
        : const <String>[];

    if (hostLabels.any(_blockedSubdomainLabels.contains)) {
      return AcademicEmailValidationResult.invalid(
        normalizedEmail: normalized,
        reason: AcademicEmailRejectionReason.blockedNonStudentSubdomain,
        errorMessage:
            'Domain staf, guru, dinas, alumni, atau jenjang non-SMA/SMK tidak dapat memakai verifikasi otomatis. Gunakan upload KTM atau Kartu Pelajar manual.',
        suggestManualUpload: true,
      );
    }

    AcademicEmailCategory? category;
    if ((domain.endsWith('.ac.id') && labels.length >= 3) ||
        (domain.endsWith('.edu.id') && labels.length >= 3) ||
        (domain.endsWith('.edu') && labels.length >= 2)) {
      category = AcademicEmailCategory.university;
    } else if ((domain.endsWith('.sch.id') && labels.length >= 3) ||
        _matchesDomainOrSubdomain(domain, 'sma.belajar.id') ||
        _matchesDomainOrSubdomain(domain, 'smk.belajar.id') ||
        _matchesDomainOrSubdomain(domain, 'siswa.belajar.id') ||
        domain == 'madrasah.kemenag.go.id') {
      category = AcademicEmailCategory.school;
    }

    if (category == null) {
      return AcademicEmailValidationResult.invalid(
        normalizedEmail: normalized,
        reason: AcademicEmailRejectionReason.domainNotAllowed,
        errorMessage:
            'Domain email belum termasuk daftar kampus/sekolah yang didukung (.ac.id, .sch.id, @sma.belajar.id, .edu.id, .edu). Gunakan upload KTM.',
        suggestManualUpload: true,
      );
    }

    return AcademicEmailValidationResult.valid(
      normalizedEmail: normalized,
      domain: domain,
      category: category,
    );
  }
}
