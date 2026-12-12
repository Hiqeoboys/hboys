import '../../../infrastructure/api/hiqeo_backend_services.dart';

enum ModerationTargetType {
  communityMessage('community_message'),
  community('community'),
  userAccount('user_account'),
  jejakPost('jejak_post');

  const ModerationTargetType(this.dbValue);
  final String dbValue;
}

/// Mengirim laporan moderasi (pesan komunitas, komunitas, jejak, atau akun)
/// ke API Fastify agar tersimpan di `moderation_reports` + `user_reports`.
class ModerationService {
  ModerationService._();

  static final ModerationService instance = ModerationService._();

  static const List<String> defaultReasons = <String>[
    'Spam atau promosi tidak relevan',
    'Ujaran kebencian atau pelecehan',
    'Konten tidak pantas atau berbahaya',
    'Penipuan atau informasi palsu',
    'Lainnya',
  ];

  Future<void> submitReport({
    required ModerationTargetType targetType,
    required String targetId,
    required String reason,
    String? details,
    String? communityId,
    String? reportedUserId,
    String? messageExcerpt,
  }) async {
    if (!HiqeoBackendServices.isSignedIn) {
      throw StateError('Masuk akun terlebih dahulu untuk mengirim laporan.');
    }

    final trimmedReason = reason.trim();
    if (trimmedReason.isEmpty) {
      throw ArgumentError('Alasan laporan tidak boleh kosong.');
    }
    if (trimmedReason.length > 500) {
      throw ArgumentError('Alasan laporan maksimal 500 karakter.');
    }
    final trimmedDetails = details?.trim();
    final safeDetails = trimmedDetails != null && trimmedDetails.length > 500
        ? trimmedDetails.substring(0, 500)
        : trimmedDetails;
    final trimmedExcerpt = messageExcerpt?.trim();
    final safeExcerpt = trimmedExcerpt != null && trimmedExcerpt.length > 500
        ? trimmedExcerpt.substring(0, 500)
        : trimmedExcerpt;

    await HiqeoBackendServices.apiClient.postJson(
      '/v1/reports',
      body: <String, Object?>{
        'report_type': targetType.dbValue,
        'target_id': targetId,
        'reason': trimmedReason,
        if (safeExcerpt != null && safeExcerpt.isNotEmpty)
          'content_snippet': safeExcerpt,
        'metadata': <String, Object?>{
          if (communityId != null && communityId.isNotEmpty)
            'community_id': communityId,
          if (reportedUserId != null && reportedUserId.isNotEmpty)
            'reported_user_id': reportedUserId,
          if (safeDetails != null && safeDetails.isNotEmpty)
            'details': safeDetails,
        },
      },
    );
  }
}
