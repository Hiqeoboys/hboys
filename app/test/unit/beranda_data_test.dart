import 'package:flutter_test/flutter_test.dart';
import 'package:nama_app/features/home/beranda_page.dart';

void main() {
  test('sapaan mengikuti jam lokal (malam 18:00-02:59, pagi 03:00-10:59)', () {
    expect(greetingForHour(0), 'Selamat malam');
    expect(greetingForHour(2), 'Selamat malam');
    expect(greetingForHour(3), 'Selamat pagi');
    expect(greetingForHour(10), 'Selamat pagi');
    expect(greetingForHour(11), 'Selamat siang');
    expect(greetingForHour(14), 'Selamat siang');
    expect(greetingForHour(15), 'Selamat sore');
    expect(greetingForHour(17), 'Selamat sore');
    expect(greetingForHour(18), 'Selamat malam');
    expect(greetingForHour(23), 'Selamat malam');
  });
}
