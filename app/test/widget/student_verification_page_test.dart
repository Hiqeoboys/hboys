import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nama_app/features/plus/infrastructure/student_verification_service.dart';
import 'package:nama_app/features/plus/presentation/student_verification_page.dart';

import '../support/plus_widget_harness.dart';

class _FakeStudentVerificationRepository
    implements StudentVerificationRepository {
  StudentVerificationRecord? latest;
  String? lastRequestedEmail;
  String? lastConfirmedEmail;
  String? lastConfirmedOtp;
  int manualSubmissions = 0;

  @override
  Future<StudentVerificationRecord?> fetchLatest() async => latest;

  @override
  Future<AcademicOtpRequestResult> requestAcademicOtp(String email) async {
    lastRequestedEmail = email;
    final domain = email.split('@').last;
    return AcademicOtpRequestResult(
      domain: domain,
      category: domain.endsWith('.sch.id') || domain.contains('belajar.id')
          ? 'school'
          : 'university',
      expiresInSeconds: 600,
      cooldownSeconds: 60,
    );
  }

  @override
  Future<StudentVerificationRecord> confirmAcademicOtp({
    required String email,
    required String otp,
  }) async {
    lastConfirmedEmail = email;
    lastConfirmedOtp = otp;
    final domain = email.split('@').last;
    final record = StudentVerificationRecord(
      id: 'verif-email-1',
      status: 'approved',
      verificationMethod: 'academic_email',
      institutionName: domain,
      academicEmailDomain: domain,
    );
    latest = record;
    return record;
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
    manualSubmissions++;
    final record = StudentVerificationRecord(
      id: 'verif-manual-1',
      status: 'pending',
      verificationMethod: 'manual_ktm',
      institutionName: institutionName,
    );
    latest = record;
    return record;
  }
}

void main() {
  testWidgets('menampilkan dua pilihan verifikasi dan pesan privasi KTM',
      (tester) async {
    final repo = _FakeStudentVerificationRepository();
    await pumpPlusPage(
      tester,
      StudentVerificationPage(repository: repo),
    );

    expect(
      find.text('Verifikasi Instan (Email Kampus / Sekolah)'),
      findsOneWidget,
    );
    expect(
      find.text('Upload KTM / Kartu Pelajar (Manual)'),
      findsOneWidget,
    );
    expect(find.text('.ac.id'), findsOneWidget);
    expect(find.text('@sma.belajar.id'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('verif-option-manual')));
    await tester.pumpAndSettle();

    expect(
      find.text('Foto kartu dihapus otomatis setelah diverifikasi demi privasimu.'),
      findsOneWidget,
    );
  });

  testWidgets(
      'menolak domain non-pelajar dan menyediakan tombol pindah ke upload KTM',
      (tester) async {
    final repo = _FakeStudentVerificationRepository();
    await pumpPlusPage(
      tester,
      StudentVerificationPage(repository: repo),
    );

    await tester.enterText(
      find.byKey(const ValueKey<String>('academic-email-input')),
      'nama@guru.sma.belajar.id',
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('academic-request-otp-btn')),
    );
    await tester.pumpAndSettle();

    expect(repo.lastRequestedEmail, isNull);
    expect(
      find.textContaining('staf, guru, dinas, alumni'),
      findsOneWidget,
    );

    await tester.tap(
      find.byKey(const ValueKey<String>('switch-to-manual-from-error')),
    );
    await tester.pumpAndSettle();

    expect(find.text('Upload KTM / Kartu Pelajar'), findsOneWidget);
  });

  testWidgets(
      'alur verifikasi instan email akademik dengan OTP 6 digit berhasil approved',
      (tester) async {
    final repo = _FakeStudentVerificationRepository();
    await pumpPlusPage(
      tester,
      StudentVerificationPage(repository: repo),
    );

    await tester.enterText(
      find.byKey(const ValueKey<String>('academic-email-input')),
      'nama@students.itb.ac.id',
    );
    await tapAndSettleSnackBar(
      tester,
      find.byKey(const ValueKey<String>('academic-request-otp-btn')),
    );

    expect(repo.lastRequestedEmail, 'nama@students.itb.ac.id');
    expect(
      find.byKey(const ValueKey<String>('academic-otp-input')),
      findsOneWidget,
    );

    await tester.enterText(
      find.byKey(const ValueKey<String>('academic-otp-input')),
      '123456',
    );
    await tapAndSettleSnackBar(
      tester,
      find.byKey(const ValueKey<String>('academic-confirm-otp-btn')),
    );

    expect(repo.lastConfirmedEmail, 'nama@students.itb.ac.id');
    expect(repo.lastConfirmedOtp, '123456');
    expect(find.text('Status Pelajar Terverifikasi'), findsOneWidget);
    expect(find.text('Email Akademik · otomatis'), findsOneWidget);
    expect(find.text('students.itb.ac.id'), findsOneWidget);
  });

  testWidgets('alur fallback upload KTM manual berhasil mengirim pengajuan',
      (tester) async {
    final repo = _FakeStudentVerificationRepository();
    await pumpPlusPage(
      tester,
      StudentVerificationPage(
        repository: repo,
        onPickKtmFile: () async => PickedKtmFile(
          bytes: Uint8List.fromList(<int>[1, 2, 3, 4]),
          fileName: 'ktm_siswa.jpg',
          extension: 'jpg',
          contentType: 'image/jpeg',
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey<String>('verif-option-manual')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey<String>('manual-ktm-fullname')),
      'Budi Santoso',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('manual-ktm-institution')),
      'SMAN 1 Bandung',
    );
    await tester.tap(find.byKey(const ValueKey<String>('manual-ktm-pick-btn')));
    await tester.pumpAndSettle();

    expect(find.text('ktm_siswa.jpg'), findsOneWidget);

    await tapAndSettleSnackBar(
      tester,
      find.byKey(const ValueKey<String>('manual-ktm-submit-btn')),
    );

    expect(repo.manualSubmissions, 1);
    expect(find.text('Pengajuan KTM Sedang Ditinjau'), findsOneWidget);
    expect(find.text('Institusi: SMAN 1 Bandung'), findsOneWidget);
  });
}
