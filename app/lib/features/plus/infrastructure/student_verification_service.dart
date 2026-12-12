import 'package:flutter/foundation.dart';

import '../../../infrastructure/api/hiqeo_api_client.dart';
import '../../../infrastructure/api/hiqeo_backend_services.dart';

@immutable
class StudentVerificationRecord {
  const StudentVerificationRecord({
    required this.id,
    required this.status,
    required this.verificationMethod,
    required this.institutionName,
    this.academicEmailDomain,
    this.rejectionReason,
    this.createdAtUtc,
    this.reviewedAtUtc,
  });

  final String id;
  final String status;
  final String verificationMethod;
  final String institutionName;
  final String? academicEmailDomain;
  final String? rejectionReason;
  final DateTime? createdAtUtc;
  final DateTime? reviewedAtUtc;

  bool get isApproved => status == 'approved';
  bool get isPending => status == 'pending';
  bool get isRejected => status == 'rejected';
  bool get isAcademicEmail => verificationMethod == 'academic_email' ||
      verificationMethod == 'academic_email_otp';

  static StudentVerificationRecord? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final id = map['id']?.toString().trim() ?? '';
    final status = map['status']?.toString().trim() ?? '';
    if (id.isEmpty || status.isEmpty) return null;
    final method = map['verification_method']?.toString().trim();
    final inst = map['institution_name']?.toString().trim();
    final domain = map['academic_email_domain']?.toString().trim();
    final reason = map['rejection_reason']?.toString().trim();
    final created = map['created_at']?.toString();
    final reviewed = map['reviewed_at']?.toString();
    return StudentVerificationRecord(
      id: id,
      status: status,
      verificationMethod:
          (method != null && method.isNotEmpty) ? method : 'manual_ktm',
      institutionName:
          (inst != null && inst.isNotEmpty) ? inst : (domain ?? ''),
      academicEmailDomain:
          (domain != null && domain.isNotEmpty) ? domain : null,
      rejectionReason: (reason != null && reason.isNotEmpty) ? reason : null,
      createdAtUtc: created != null ? DateTime.tryParse(created)?.toUtc() : null,
      reviewedAtUtc:
          reviewed != null ? DateTime.tryParse(reviewed)?.toUtc() : null,
    );
  }
}

@immutable
class AcademicOtpRequestResult {
  const AcademicOtpRequestResult({
    required this.domain,
    required this.category,
    required this.expiresInSeconds,
    required this.cooldownSeconds,
  });

  final String domain;
  final String category;
  final int expiresInSeconds;
  final int cooldownSeconds;
}

class StudentVerificationException implements Exception {
  const StudentVerificationException({
    required this.code,
    required this.message,
    this.suggestManual = false,
    this.retryAfterSeconds,
    this.remainingAttempts,
  });

  final String code;
  final String message;
  final bool suggestManual;
  final int? retryAfterSeconds;
  final int? remainingAttempts;

  @override
  String toString() => message;
}

abstract interface class StudentVerificationRepository {
  Future<StudentVerificationRecord?> fetchLatest();

  Future<AcademicOtpRequestResult> requestAcademicOtp(String email);

  Future<StudentVerificationRecord> confirmAcademicOtp({
    required String email,
    required String otp,
  });

  Future<StudentVerificationRecord> submitManualKtm({
    required String fullName,
    required String institutionName,
    String? studentIdNumber,
    required Uint8List fileBytes,
    required String fileExtension,
    required String contentType,
  });
}

class HiqeoStudentVerificationRepository
    implements StudentVerificationRepository {
  HiqeoStudentVerificationRepository({HiqeoApiClient? apiClient})
      : _injectedApi = apiClient;

  static const int maxFileBytes = 5 * 1024 * 1024;
  static const Set<String> _allowedExtensions = <String>{
    'jpg',
    'jpeg',
    'png',
    'webp',
  };

  final HiqeoApiClient? _injectedApi;

  HiqeoApiClient get _api => _injectedApi ?? HiqeoBackendServices.apiClient;

  void _requireSignedIn() {
    if (!_api.isConfigured || !_api.hasSession) {
      throw const StudentVerificationException(
        code: 'AUTH_REQUIRED',
        message: 'Masuk ke akun Hiqeo terlebih dahulu sebelum verifikasi.',
      );
    }
  }

  @override
  Future<StudentVerificationRecord?> fetchLatest() async {
    if (!_api.isConfigured || !_api.hasSession) return null;
    try {
      final res = await _api.getJson(
        '/v1/plus/student-verification',
        cacheKey: 'student_verification_latest',
      );
      return StudentVerificationRecord.tryParse(res['latest']);
    } on HiqeoApiException catch (e) {
      throw StudentVerificationException(code: e.code, message: e.message);
    }
  }

  @override
  Future<AcademicOtpRequestResult> requestAcademicOtp(String email) async {
    _requireSignedIn();
    try {
      final res = await _api.postJson(
        '/v1/plus/student-verification/otp/request',
        body: <String, Object?>{'email': email.trim().toLowerCase()},
      );
      return AcademicOtpRequestResult(
        domain: res['domain']?.toString() ?? '',
        category: res['category']?.toString() ?? 'university',
        expiresInSeconds: (res['expiresInSec'] as num?)?.toInt() ?? 600,
        cooldownSeconds: (res['cooldownSeconds'] as num?)?.toInt() ?? 60,
      );
    } on HiqeoApiException catch (e) {
      throw StudentVerificationException(
        code: e.code,
        message: e.message,
        suggestManual: e.statusCode == 400,
      );
    }
  }

  @override
  Future<StudentVerificationRecord> confirmAcademicOtp({
    required String email,
    required String otp,
  }) async {
    _requireSignedIn();
    try {
      final res = await _api.postJson(
        '/v1/plus/student-verification/otp/confirm',
        body: <String, Object?>{
          'email': email.trim().toLowerCase(),
          'otp': otp.trim(),
        },
      );
      final domain = res['domain']?.toString() ?? '';
      return StudentVerificationRecord(
        id: 'otp-${DateTime.now().millisecondsSinceEpoch}',
        status: 'approved',
        verificationMethod: 'academic_email_otp',
        institutionName: domain,
        academicEmailDomain: domain,
        reviewedAtUtc: DateTime.now().toUtc(),
      );
    } on HiqeoApiException catch (e) {
      throw StudentVerificationException(code: e.code, message: e.message);
    }
  }

  @override
  Future<StudentVerificationRecord> submitManualKtm({
    required String fullName,
    required String institutionName,
    String? studentIdNumber,
    required Uint8List fileBytes,
    required String fileExtension,
    required String contentType,
  }) async {
    _requireSignedIn();
    final cleanName = fullName.trim();
    final cleanInstitution = institutionName.trim();
    final cleanStudentId = studentIdNumber?.trim();

    if (cleanName.length < 2) {
      throw const StudentVerificationException(
        code: 'INVALID_FULL_NAME',
        message: 'Isi nama lengkap sesuai KTM atau Kartu Pelajar.',
      );
    }
    if (cleanInstitution.length < 2 || cleanInstitution.length > 160) {
      throw const StudentVerificationException(
        code: 'INVALID_INSTITUTION',
        message: 'Nama kampus atau sekolah minimal 2 karakter.',
      );
    }
    if (fileBytes.isEmpty) {
      throw const StudentVerificationException(
        code: 'FILE_EMPTY',
        message: 'Pilih foto KTM atau Kartu Pelajar terlebih dahulu.',
      );
    }
    if (fileBytes.length > maxFileBytes) {
      throw const StudentVerificationException(
        code: 'FILE_TOO_LARGE',
        message: 'Ukuran foto maksimal 5 MB. Pilih foto lain yang lebih ringan.',
      );
    }

    final ext = fileExtension.trim().toLowerCase().replaceFirst('.', '');
    final safeExt = _allowedExtensions.contains(ext) ? ext : 'jpg';
    final safeMime = switch (safeExt) {
      'png' => 'image/png',
      'webp' => 'image/webp',
      _ => contentType.trim().toLowerCase().startsWith('image/')
          ? contentType.trim().toLowerCase()
          : 'image/jpeg',
    };

    try {
      final presign = await _api.postJson(
        '/v1/plus/student-verification/ktm-upload-url',
        body: <String, Object?>{
          'contentType': safeMime,
          'bytes': fileBytes.length,
        },
      );
      final uploadUrl = presign['uploadUrl']?.toString() ?? '';
      final objectKey = presign['objectKey']?.toString() ?? '';
      final rawHeaders = presign['headers'] as Map? ?? const <String, dynamic>{};
      final headers = rawHeaders.map((k, v) => MapEntry(k.toString(), v.toString()));

      await _api.uploadBytesPut(
        uploadUrl: uploadUrl,
        bytes: fileBytes,
        headers: headers,
      );

      final submitRes = await _api.postJson(
        '/v1/plus/student-verification/manual',
        body: <String, Object?>{
          'fullName': cleanName.length > 120 ? cleanName.substring(0, 120) : cleanName,
          'institutionName': cleanInstitution,
          if (cleanStudentId != null && cleanStudentId.isNotEmpty)
            'studentIdNumber': cleanStudentId.length > 64
                ? cleanStudentId.substring(0, 64)
                : cleanStudentId,
          'documentPath': objectKey,
        },
      );
      final parsed = StudentVerificationRecord.tryParse(submitRes['verification']);
      if (parsed != null) return parsed;
      return StudentVerificationRecord(
        id: 'ktm-${DateTime.now().millisecondsSinceEpoch}',
        status: 'pending',
        verificationMethod: 'manual_ktm',
        institutionName: cleanInstitution,
        createdAtUtc: DateTime.now().toUtc(),
      );
    } on StudentVerificationException {
      rethrow;
    } on HiqeoApiException catch (e) {
      throw StudentVerificationException(code: e.code, message: e.message);
    }
  }
}
