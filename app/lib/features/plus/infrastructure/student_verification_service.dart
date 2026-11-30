import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../infrastructure/supabase/supabase_services.dart';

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
  bool get isAcademicEmail => verificationMethod == 'academic_email';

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

class SupabaseStudentVerificationRepository
    implements StudentVerificationRepository {
  SupabaseStudentVerificationRepository({SupabaseClient? client})
      : _injectedClient = client;

  static const String _bucket = 'student-verifications';
  static const int maxFileBytes = 5 * 1024 * 1024;
  static const Set<String> _allowedExtensions = <String>{
    'jpg',
    'jpeg',
    'png',
    'webp',
  };

  final SupabaseClient? _injectedClient;

  SupabaseClient _requireClient() {
    final client = _injectedClient ?? SupabaseServices.clientOrNull;
    if (client == null || client.auth.currentUser == null) {
      throw const StudentVerificationException(
        code: 'AUTH_REQUIRED',
        message: 'Masuk ke akun Hiqeo terlebih dahulu sebelum verifikasi.',
      );
    }
    return client;
  }

  @override
  Future<StudentVerificationRecord?> fetchLatest() async {
    final client = _injectedClient ?? SupabaseServices.clientOrNull;
    final user = client?.auth.currentUser;
    if (client == null || user == null) return null;

    try {
      final row = await client
          .from('student_verifications')
          .select(
            'id, status, verification_method, institution_name, academic_email_domain, rejection_reason, created_at, reviewed_at',
          )
          .eq('user_id', user.id)
          .order('created_at', ascending: false)
          .limit(1)
          .maybeSingle();
      if (row == null) return null;
      return StudentVerificationRecord.tryParse(row);
    } on PostgrestException catch (error) {
      if (error.code == '42703' ||
          error.message.toLowerCase().contains('verification_method')) {
        // Fallback when server migration for verification_method is not applied yet.
        final row = await client
            .from('student_verifications')
            .select(
              'id, status, institution_name, rejection_reason, created_at, reviewed_at',
            )
            .eq('user_id', user.id)
            .order('created_at', ascending: false)
            .limit(1)
            .maybeSingle();
        return row == null ? null : StudentVerificationRecord.tryParse(row);
      }
      throw const StudentVerificationException(
        code: 'FETCH_FAILED',
        message: 'Status verifikasi belum dapat dimuat. Periksa koneksi internet.',
      );
    } catch (_) {
      throw const StudentVerificationException(
        code: 'FETCH_FAILED',
        message: 'Status verifikasi belum dapat dimuat. Periksa koneksi internet.',
      );
    }
  }

  @override
  Future<AcademicOtpRequestResult> requestAcademicOtp(String email) async {
    final client = _requireClient();
    final data = await _invokeVerifyEmailFunction(
      client,
      <String, dynamic>{
        'action': 'request-otp',
        'email': email.trim().toLowerCase(),
      },
    );
    return AcademicOtpRequestResult(
      domain: data['domain']?.toString() ?? '',
      category: data['category']?.toString() ?? 'university',
      expiresInSeconds: _asInt(data['expires_in_seconds']) ?? 600,
      cooldownSeconds: _asInt(data['cooldown_seconds']) ?? 60,
    );
  }

  @override
  Future<StudentVerificationRecord> confirmAcademicOtp({
    required String email,
    required String otp,
  }) async {
    final client = _requireClient();
    final data = await _invokeVerifyEmailFunction(
      client,
      <String, dynamic>{
        'action': 'confirm-otp',
        'email': email.trim().toLowerCase(),
        'otp': otp.trim(),
      },
    );
    final domain = data['academic_email_domain']?.toString().trim() ?? '';
    final reviewedRaw = data['verified_at']?.toString();
    return StudentVerificationRecord(
      id: data['verification_id']?.toString() ?? '',
      status: data['status']?.toString() ?? 'approved',
      verificationMethod: 'academic_email',
      institutionName: domain,
      academicEmailDomain: domain.isEmpty ? null : domain,
      reviewedAtUtc:
          reviewedRaw != null ? DateTime.tryParse(reviewedRaw)?.toUtc() : null,
    );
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
    final client = _requireClient();
    final user = client.auth.currentUser!;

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

    final objectPath =
        '${user.id}/${DateTime.now().millisecondsSinceEpoch}_ktm.$safeExt';

    try {
      await client.storage.from(_bucket).uploadBinary(
            objectPath,
            fileBytes,
            fileOptions: FileOptions(
              contentType: safeMime,
              upsert: false,
            ),
          );
    } catch (_) {
      throw const StudentVerificationException(
        code: 'UPLOAD_FAILED',
        message: 'Gagal mengunggah foto kartu. Periksa internet lalu coba lagi.',
      );
    }

    try {
      final inserted = await client
          .from('student_verifications')
          .insert(<String, dynamic>{
            'user_id': user.id,
            'full_name': cleanName.length > 120
                ? cleanName.substring(0, 120)
                : cleanName,
            'institution_name': cleanInstitution,
            if (cleanStudentId != null && cleanStudentId.isNotEmpty)
              'student_id_number': cleanStudentId.length > 64
                  ? cleanStudentId.substring(0, 64)
                  : cleanStudentId,
            'document_bucket': _bucket,
            'document_path': objectPath,
            'status': 'pending',
            'verification_method': 'manual_ktm',
          })
          .select(
            'id, status, verification_method, institution_name, academic_email_domain, rejection_reason, created_at, reviewed_at',
          )
          .single();

      final parsed = StudentVerificationRecord.tryParse(inserted);
      if (parsed == null) {
        throw const StudentVerificationException(
          code: 'SUBMIT_FAILED',
          message: 'Pengajuan tersimpan namun respons tidak lengkap.',
        );
      }
      return parsed;
    } on StudentVerificationException {
      rethrow;
    } on PostgrestException catch (error) {
      if (error.code == '42703' ||
          error.message.toLowerCase().contains('verification_method')) {
        // Legacy table fallback when verification_method column is not yet added.
        final inserted = await client
            .from('student_verifications')
            .insert(<String, dynamic>{
              'user_id': user.id,
              'full_name': cleanName.length > 120
                  ? cleanName.substring(0, 120)
                  : cleanName,
              'institution_name': cleanInstitution,
              if (cleanStudentId != null && cleanStudentId.isNotEmpty)
                'student_id_number': cleanStudentId.length > 64
                    ? cleanStudentId.substring(0, 64)
                    : cleanStudentId,
              'document_bucket': _bucket,
              'document_path': objectPath,
              'status': 'pending',
            })
            .select(
              'id, status, institution_name, rejection_reason, created_at, reviewed_at',
            )
            .single();
        final parsed = StudentVerificationRecord.tryParse(inserted);
        if (parsed != null) return parsed;
      }
      throw const StudentVerificationException(
        code: 'SUBMIT_FAILED',
        message: 'Pengajuan KTM gagal dikirim. Periksa internet lalu coba lagi.',
      );
    } catch (_) {
      throw const StudentVerificationException(
        code: 'SUBMIT_FAILED',
        message: 'Pengajuan KTM gagal dikirim. Periksa internet lalu coba lagi.',
      );
    }
  }

  Future<Map<String, dynamic>> _invokeVerifyEmailFunction(
    SupabaseClient client,
    Map<String, dynamic> body,
  ) async {
    try {
      final response = await client.functions.invoke(
        'verify-academic-email',
        body: body,
      );
      final parsed = _asJsonMap(response.data);
      if (parsed == null) {
        throw const StudentVerificationException(
          code: 'INVALID_RESPONSE',
          message: 'Respons server tidak valid. Coba lagi.',
        );
      }
      if (parsed['ok'] != true && parsed['error'] != null) {
        throw _mapErrorMap(parsed);
      }
      return parsed;
    } on StudentVerificationException {
      rethrow;
    } on FunctionException catch (error) {
      final map = _asJsonMap(error.details);
      if (map != null) {
        throw _mapErrorMap(map);
      }
      throw const StudentVerificationException(
        code: 'FUNCTION_ERROR',
        message:
            'Layanan verifikasi email sedang sibuk. Coba lagi atau gunakan upload KTM.',
        suggestManual: true,
      );
    } catch (_) {
      throw const StudentVerificationException(
        code: 'NETWORK_ERROR',
        message: 'Gagal terhubung ke server. Periksa internet lalu coba lagi.',
      );
    }
  }

  StudentVerificationException _mapErrorMap(Map<String, dynamic> map) {
    final code = map['error']?.toString().trim() ?? 'SERVER_ERROR';
    final msg = map['message']?.toString().trim();
    return StudentVerificationException(
      code: code,
      message: (msg != null && msg.isNotEmpty)
          ? msg
          : 'Verifikasi gagal diproses. Silakan coba lagi.',
      suggestManual: map['suggest_manual'] == true,
      retryAfterSeconds: _asInt(map['retry_after_seconds']),
      remainingAttempts: _asInt(map['remaining_attempts']),
    );
  }

  static Map<String, dynamic>? _asJsonMap(Object? raw) {
    if (raw is Map) return Map<String, dynamic>.from(raw);
    if (raw is String && raw.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      } catch (_) {}
    }
    return null;
  }

  static int? _asInt(Object? raw) {
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    return null;
  }
}
