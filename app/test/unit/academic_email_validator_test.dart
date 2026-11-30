import 'package:flutter_test/flutter_test.dart';
import 'package:nama_app/features/plus/domain/academic_email_validator.dart';

void main() {
  group('AcademicEmailValidator - positive cases', () {
    const universityCases = <String>[
      'nama@students.itb.ac.id',
      'nama@binus.edu',
      'nama@kampus.edu.id',
      'nama@mhs.ui.ac.id',
      'nama@student.ugm.ac.id',
      'nama@mail.unair.ac.id',
      'nama@ui.ac.id',
      '  NAMA@Students.ITB.AC.ID  ',
    ];

    for (final email in universityCases) {
      test('accepts university email: $email', () {
        final result = AcademicEmailValidator.validate(email);
        expect(result.isValid, isTrue);
        expect(result.category, AcademicEmailCategory.university);
        expect(result.normalizedEmail, email.trim().toLowerCase());
      });
    }

    const schoolCases = <String>[
      'nama@sma.belajar.id',
      'nama@sman1bandung.sch.id',
      'nama@smk.belajar.id',
      'nama@kota.smk.belajar.id',
      'nama@siswa.belajar.id',
      'nama@jabar.sma.belajar.id',
      'nama@madrasah.kemenag.go.id',
    ];

    for (final email in schoolCases) {
      test('accepts school email: $email', () {
        final result = AcademicEmailValidator.validate(email);
        expect(result.isValid, isTrue);
        expect(result.category, AcademicEmailCategory.school);
      });
    }
  });

  group('AcademicEmailValidator - negative cases', () {
    const blockedSubdomainCases = <String>[
      'nama@guru.sma.belajar.id',
      'nama@alumni.ui.ac.id',
      'nama@admin.smk.belajar.id',
      'nama@dinas.sma.belajar.id',
      'nama@tendik.siswa.belajar.id',
      'nama@pegawai.ui.ac.id',
      'nama@staff.itb.ac.id',
      'nama@dosen.ugm.ac.id',
      'nama@sd.belajar.id',
      'nama@smp.belajar.id',
      'nama@sd.alazhar.sch.id',
      'nama@smp.alazhar.sch.id',
    ];

    for (final email in blockedSubdomainCases) {
      test('blocks non-student subdomain and suggests manual KTM: $email', () {
        final result = AcademicEmailValidator.validate(email);
        expect(result.isValid, isFalse);
        expect(
          result.rejectionReason,
          AcademicEmailRejectionReason.blockedNonStudentSubdomain,
        );
        expect(result.suggestManualUpload, isTrue);
      });
    }

    const freeAndDisposableCases = <String>[
      'nama@gmail.com',
      'nama@yahoo.com',
      'nama@outlook.com',
      'nama@mailinator.com',
      'nama@yopmail.com',
    ];

    for (final email in freeAndDisposableCases) {
      test('blocks free/disposable email: $email', () {
        final result = AcademicEmailValidator.validate(email);
        expect(result.isValid, isFalse);
        expect(
          result.rejectionReason,
          AcademicEmailRejectionReason.freeOrDisposable,
        );
        expect(result.suggestManualUpload, isTrue);
      });
    }

    const disallowedDomainCases = <String>[
      'nama@fakeac.id',
      'nama@ac.id',
      'nama@sch.id',
      'nama@edu.id',
      'nama@belajar.id',
      'nama@kemenag.go.id',
      'nama@company.co.id',
    ];

    for (final email in disallowedDomainCases) {
      test('blocks unsupported domain: $email', () {
        final result = AcademicEmailValidator.validate(email);
        expect(result.isValid, isFalse);
        expect(
          result.rejectionReason,
          AcademicEmailRejectionReason.domainNotAllowed,
        );
      });
    }

    const invalidFormatCases = <String>[
      '',
      'tidak-ada-at',
      'a@b@c.ac.id',
      '@students.itb.ac.id',
      '.nama@students.itb.ac.id',
      'nama..dua@students.itb.ac.id',
      'nama @students.itb.ac.id',
      'nama@edu',
    ];

    for (final email in invalidFormatCases) {
      test('rejects malformed email: "$email"', () {
        final result = AcademicEmailValidator.validate(email);
        expect(result.isValid, isFalse);
        expect(
          result.rejectionReason,
          AcademicEmailRejectionReason.invalidFormat,
        );
      });
    }
  });
}
