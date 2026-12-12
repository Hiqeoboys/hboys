/// Zona waktu standar Indonesia untuk estimasi sunrise/sunset & jadwal pendakian.
enum IndonesiaTimeZone {
  wib('WIB', 7),
  wita('WITA', 8),
  wit('WIT', 9);

  const IndonesiaTimeZone(this.label, this.offsetHours);

  final String label;
  final int offsetHours;
}

class _RegionBox {
  const _RegionBox({
    required this.south,
    required this.west,
    required this.north,
    required this.east,
    required this.label,
  });

  final double south;
  final double west;
  final double north;
  final double east;
  final String label;

  bool contains(double lat, double lon) =>
      lat >= south && lat <= north && lon >= west && lon <= east;
}

/// Menentukan nama Provinsi di Indonesia secara 100% offline dari koordinat GPS
/// titik awal jalur GPX, disertai normalisasi `<region>` dan `<desc>` pada metadata GPX
/// agar gunung tidak memecah filter berdasarkan nama kabupaten/kota.
class IndonesiaRegionResolver {
  const IndonesiaRegionResolver._();

  static const List<String> _canonicalProvinces = <String>[
    'Nusa Tenggara Barat',
    'Nusa Tenggara Timur',
    'Daerah Istimewa Yogyakarta',
    'DI Yogyakarta',
    'DKI Jakarta',
    'Kalimantan Selatan',
    'Kalimantan Tengah',
    'Kalimantan Timur',
    'Kalimantan Barat',
    'Kalimantan Utara',
    'Sulawesi Tenggara',
    'Sulawesi Selatan',
    'Sulawesi Tengah',
    'Sulawesi Barat',
    'Sulawesi Utara',
    'Sumatera Selatan',
    'Sumatera Barat',
    'Sumatera Utara',
    'Kepulauan Bangka Belitung',
    'Kepulauan Riau',
    'Papua Barat Daya',
    'Papua Pegunungan',
    'Papua Tengah',
    'Papua Selatan',
    'Papua Barat',
    'Maluku Utara',
    'Jawa Tengah',
    'Jawa Timur',
    'Jawa Barat',
    'Gorontalo',
    'Bengkulu',
    'Lampung',
    'Banten',
    'Jambi',
    'Maluku',
    'Papua',
    'Aceh',
    'Riau',
    'Bali',
  ];

  static const Map<String, String> _provinceAliases = <String, String>{
    'diy': 'DI Yogyakarta',
    'yogyakarta': 'DI Yogyakarta',
    'daerah istimewa yogyakarta': 'DI Yogyakarta',
    'dki': 'DKI Jakarta',
    'jakarta': 'DKI Jakarta',
    'jabar': 'Jawa Barat',
    'jateng': 'Jawa Tengah',
    'jatim': 'Jawa Timur',
    'ntb': 'Nusa Tenggara Barat',
    'ntt': 'Nusa Tenggara Timur',
    'sumut': 'Sumatera Utara',
    'sumbar': 'Sumatera Barat',
    'sumsel': 'Sumatera Selatan',
    'sulsel': 'Sulawesi Selatan',
    'sulteng': 'Sulawesi Tengah',
    'sultra': 'Sulawesi Tenggara',
    'sulbar': 'Sulawesi Barat',
    'sulut': 'Sulawesi Utara',
    'kalbar': 'Kalimantan Barat',
    'kalteng': 'Kalimantan Tengah',
    'kalsel': 'Kalimantan Selatan',
    'kaltim': 'Kalimantan Timur',
    'kalut': 'Kalimantan Utara',
    'kaltara': 'Kalimantan Utara',
    'malut': 'Maluku Utara',
    'babel': 'Kepulauan Bangka Belitung',
    'kepri': 'Kepulauan Riau',
  };

  /// Menormalkan teks wilayah (mis. `'Garut, Jawa Barat'` atau `'NTB'`) menjadi
  /// nama Provinsi standar tanpa kabupaten/kota. Mengembalikan `null` jika tidak
  /// dikenali sebagai provinsi di Indonesia.
  static String? normalizeProvince(String? raw) {
    final trimmed = raw?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;

    final lower = trimmed.toLowerCase();
    for (final province in _canonicalProvinces) {
      if (lower.contains(province.toLowerCase())) {
        return province == 'Daerah Istimewa Yogyakarta'
            ? 'DI Yogyakarta'
            : province;
      }
    }

    final parts = trimmed
        .split(RegExp(r'[,/|\-()]+'))
        .map((p) => p.trim().toLowerCase())
        .where((p) => p.isNotEmpty);
    for (final part in parts) {
      final aliasMatch = _provinceAliases[part];
      if (aliasMatch != null) return aliasMatch;
    }

    final exactAlias = _provinceAliases[lower];
    if (exactAlias != null) return exactAlias;
    return null;
  }

  static const List<_RegionBox> _provinceZones = <_RegionBox>[
    // Jawa (urutan spesifik sebelum area luas)
    _RegionBox(
      south: -8.21,
      west: 110.00,
      north: -7.54,
      east: 110.84,
      label: 'DI Yogyakarta',
    ),
    _RegionBox(
      south: -6.40,
      west: 106.68,
      north: -6.08,
      east: 106.98,
      label: 'DKI Jakarta',
    ),
    _RegionBox(
      south: -7.10,
      west: 105.05,
      north: -5.85,
      east: 106.45,
      label: 'Banten',
    ),
    _RegionBox(
      south: -7.85,
      west: 106.35,
      north: -5.90,
      east: 108.85,
      label: 'Jawa Barat',
    ),
    _RegionBox(
      south: -8.25,
      west: 108.85,
      north: -6.40,
      east: 111.25,
      label: 'Jawa Tengah',
    ),
    _RegionBox(
      south: -8.85,
      west: 111.18,
      north: -6.75,
      east: 114.65,
      label: 'Jawa Timur',
    ),
    // Sumatera
    _RegionBox(
      south: 2.30,
      west: 95.00,
      north: 5.95,
      east: 98.25,
      label: 'Aceh',
    ),
    _RegionBox(
      south: -0.65,
      west: 97.50,
      north: 4.30,
      east: 100.35,
      label: 'Sumatera Utara',
    ),
    _RegionBox(
      south: -1.65,
      west: 98.50,
      north: 0.90,
      east: 101.60,
      label: 'Sumatera Barat',
    ),
    _RegionBox(
      south: -2.65,
      west: 101.10,
      north: -1.05,
      east: 104.50,
      label: 'Jambi',
    ),
    _RegionBox(
      south: -1.10,
      west: 100.05,
      north: 2.55,
      east: 103.85,
      label: 'Riau',
    ),
    _RegionBox(
      south: -4.95,
      west: 102.85,
      north: -1.60,
      east: 106.20,
      label: 'Sumatera Selatan',
    ),
    _RegionBox(
      south: -5.50,
      west: 101.00,
      north: -2.25,
      east: 103.75,
      label: 'Bengkulu',
    ),
    _RegionBox(
      south: -6.15,
      west: 103.55,
      north: -3.70,
      east: 106.10,
      label: 'Lampung',
    ),
    // Bali & Nusa Tenggara
    _RegionBox(
      south: -8.85,
      west: 114.40,
      north: -8.00,
      east: 115.75,
      label: 'Bali',
    ),
    _RegionBox(
      south: -9.15,
      west: 115.75,
      north: -8.00,
      east: 119.25,
      label: 'Nusa Tenggara Barat',
    ),
    _RegionBox(
      south: -11.05,
      west: 119.25,
      north: -8.00,
      east: 125.20,
      label: 'Nusa Tenggara Timur',
    ),
    // Kalimantan
    _RegionBox(
      south: -3.05,
      west: 108.80,
      north: 2.10,
      east: 114.20,
      label: 'Kalimantan Barat',
    ),
    _RegionBox(
      south: -3.60,
      west: 110.70,
      north: 0.80,
      east: 115.85,
      label: 'Kalimantan Tengah',
    ),
    _RegionBox(
      south: -4.25,
      west: 114.20,
      north: -1.30,
      east: 116.65,
      label: 'Kalimantan Selatan',
    ),
    _RegionBox(
      south: -2.40,
      west: 113.80,
      north: 2.60,
      east: 119.00,
      label: 'Kalimantan Timur',
    ),
    _RegionBox(
      south: 1.15,
      west: 114.50,
      north: 4.45,
      east: 118.20,
      label: 'Kalimantan Utara',
    ),
    // Sulawesi
    _RegionBox(
      south: 0.30,
      west: 123.10,
      north: 2.10,
      east: 125.45,
      label: 'Sulawesi Utara',
    ),
    _RegionBox(
      south: 0.25,
      west: 121.10,
      north: 1.15,
      east: 123.55,
      label: 'Gorontalo',
    ),
    _RegionBox(
      south: -2.40,
      west: 119.40,
      north: 1.40,
      east: 124.20,
      label: 'Sulawesi Tengah',
    ),
    _RegionBox(
      south: -3.60,
      west: 118.70,
      north: -0.80,
      east: 119.90,
      label: 'Sulawesi Barat',
    ),
    _RegionBox(
      south: -5.75,
      west: 120.75,
      north: -2.75,
      east: 124.65,
      label: 'Sulawesi Tenggara',
    ),
    _RegionBox(
      south: -6.10,
      west: 118.95,
      north: -1.85,
      east: 121.85,
      label: 'Sulawesi Selatan',
    ),
    // Maluku
    _RegionBox(
      south: -2.50,
      west: 124.20,
      north: 2.85,
      east: 129.90,
      label: 'Maluku Utara',
    ),
    _RegionBox(
      south: -8.40,
      west: 125.45,
      north: -2.50,
      east: 135.00,
      label: 'Maluku',
    ),
    // Papua
    _RegionBox(
      south: -4.90,
      west: 135.00,
      north: -2.85,
      east: 138.65,
      label: 'Papua Tengah',
    ),
    _RegionBox(
      south: -5.30,
      west: 138.00,
      north: -3.10,
      east: 141.05,
      label: 'Papua Pegunungan',
    ),
    _RegionBox(
      south: -9.20,
      west: 137.00,
      north: -5.00,
      east: 141.05,
      label: 'Papua Selatan',
    ),
    _RegionBox(
      south: -2.55,
      west: 130.00,
      north: 0.55,
      east: 133.20,
      label: 'Papua Barat Daya',
    ),
    _RegionBox(
      south: -4.30,
      west: 132.00,
      north: -0.70,
      east: 135.20,
      label: 'Papua Barat',
    ),
    _RegionBox(
      south: -3.50,
      west: 135.00,
      north: -0.80,
      east: 141.05,
      label: 'Papua',
    ),
  ];

  static String resolve({
    required double lat,
    required double lon,
    String? regionHint,
    String? description,
  }) {
    final normalizedHint = normalizeProvince(regionHint);
    if (normalizedHint != null) {
      return normalizedHint;
    }

    if (lat.isFinite && lon.isFinite) {
      for (final zone in _provinceZones) {
        if (zone.contains(lat, lon)) return zone.label;
      }
    }

    final normalizedDesc = normalizeProvince(description);
    if (normalizedDesc != null) {
      return normalizedDesc;
    }
    return 'Indonesia';
  }

  /// Menentukan zona waktu Indonesia (`WIB` +7, `WITA` +8, `WIT` +9)
  /// berdasarkan provinsi atau koordinat geografis gunung.
  static IndonesiaTimeZone resolveTimeZone({
    required double longitude,
    double? latitude,
    String? province,
  }) {
    final normalized = normalizeProvince(province);
    switch (normalized) {
      case 'Maluku':
      case 'Maluku Utara':
      case 'Papua':
      case 'Papua Barat':
      case 'Papua Barat Daya':
      case 'Papua Tengah':
      case 'Papua Pegunungan':
      case 'Papua Selatan':
        return IndonesiaTimeZone.wit;
      case 'Bali':
      case 'Nusa Tenggara Barat':
      case 'Nusa Tenggara Timur':
      case 'Kalimantan Selatan':
      case 'Kalimantan Timur':
      case 'Kalimantan Utara':
      case 'Sulawesi Utara':
      case 'Gorontalo':
      case 'Sulawesi Tengah':
      case 'Sulawesi Barat':
      case 'Sulawesi Selatan':
      case 'Sulawesi Tenggara':
        return IndonesiaTimeZone.wita;
      default:
        if (normalized != null) {
          return IndonesiaTimeZone.wib;
        }
    }
    if (!longitude.isFinite) return IndonesiaTimeZone.wib;
    if (longitude >= 127.8) return IndonesiaTimeZone.wit;
    if (longitude >= 114.6 ||
        (latitude != null &&
            latitude.isFinite &&
            latitude < -7.9 &&
            longitude >= 114.4)) {
      return IndonesiaTimeZone.wita;
    }
    return IndonesiaTimeZone.wib;
  }
}
