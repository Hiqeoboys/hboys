/// Model cuaca rute, evaluasi peringatan keselamatan, & antarmuka sumbernya.
///
/// Prakiraan real diambil langsung dari perangkat via Open-Meteo API tanpa
/// kueri database server, lalu disimpan di cache lokal agar tetap bisa dibaca saat
/// offline di gunung.
library;

import 'plus_format.dart';

enum WeatherCondition { clear, partlyCloudy, lightRain, rain, heavyRain }

extension WeatherConditionLabel on WeatherCondition {
  String get label => switch (this) {
        WeatherCondition.clear => 'Cerah',
        WeatherCondition.partlyCloudy => 'Berawan',
        WeatherCondition.lightRain => 'Hujan ringan',
        WeatherCondition.rain => 'Hujan',
        WeatherCondition.heavyRain => 'Hujan lebat',
      };

  static WeatherCondition fromName(String? name) {
    for (final value in WeatherCondition.values) {
      if (value.name == name) return value;
    }
    return WeatherCondition.partlyCloudy;
  }

  /// Memetakan kode cuaca WMO Open-Meteo ke [WeatherCondition].
  static WeatherCondition fromWmoCode(int? code) {
    if (code == null) return WeatherCondition.partlyCloudy;
    if (code == 0 || code == 1) return WeatherCondition.clear;
    if (code == 2 || code == 3 || code == 45 || code == 48) {
      return WeatherCondition.partlyCloudy;
    }
    if (code == 51 || code == 53 || code == 56 || code == 61 || code == 80) {
      return WeatherCondition.lightRain;
    }
    if (code == 55 ||
        code == 57 ||
        code == 63 ||
        code == 66 ||
        code == 71 ||
        code == 73 ||
        code == 81) {
      return WeatherCondition.rain;
    }
    return WeatherCondition.heavyRain;
  }
}

/// Label sumber resmi BMKG (kompatibilitas lama).
const String bmkgSource = 'BMKG';

/// Label sumber prakiraan langsung perangkat via Open-Meteo.
const String openMeteoSource = 'Open-Meteo';

/// Laju penurunan suhu udara standar di gunung: -0,65 °C setiap naik 100 m.
const double kStandardLapseRatePer100m = 0.65;

/// Menghitung suhu perkiraan pada ketinggian tujuan menggunakan lapse rate
/// atmosfer standar (-0,65 °C per 100 m kenaikan elevasi).
double adjustTempByLapseRate(
  double refTempC, {
  required double refElevationM,
  required double targetElevationM,
}) =>
    refTempC -
    ((targetElevationM - refElevationM) / 100.0) * kStandardLapseRatePer100m;

/// Memformat usia cache cuaca menjadi keterangan relatif ("Diperbarui ... lalu").
String formatRelativeUpdatedAgo(DateTime fetchedAtUtc, DateTime nowUtc) {
  final diff = nowUtc.difference(fetchedAtUtc);
  if (diff.isNegative || diff.inMinutes < 1) {
    return 'Diperbarui baru saja';
  }
  if (diff.inMinutes < 60) {
    return 'Diperbarui ${diff.inMinutes} menit lalu';
  }
  if (diff.inHours < 24) {
    return 'Diperbarui ${diff.inHours} jam lalu';
  }
  return 'Diperbarui ${diff.inDays} hari lalu';
}

enum WeatherAlertSeverity { medium, high }

class RouteWeatherAlert {
  const RouteWeatherAlert({
    required this.id,
    required this.title,
    required this.message,
    required this.severity,
  });

  final String id;
  final String title;
  final String message;
  final WeatherAlertSeverity severity;
}

/// Mengevaluasi peringatan keselamatan otomatis untuk pendaki berdasarkan
/// suhu puncak (< 8 °C -> risiko hipotermia), badai/hujan lebat, angin kencang,
/// dan UV ekstrem.
List<RouteWeatherAlert> evaluateWeatherSafetyWarnings(
  RouteWeatherDay day, {
  double? currentSummitTempC,
  double? currentWindKmh,
  int? currentRainPercent,
  WeatherCondition? currentCondition,
  int? currentWeatherCode,
}) {
  final alerts = <RouteWeatherAlert>[];
  final coldestSummitC =
      currentSummitTempC ?? day.minTemperatureC ?? day.peakTemperatureC;
  if (coldestSummitC < 8.0) {
    alerts.add(
      RouteWeatherAlert(
        id: 'hypothermia',
        title: 'Peringatan suhu dingin / hipotermia',
        message:
            'Suhu puncak dapat turun ke ${coldestSummitC.round()}°C (< 8°C). '
            'Wajib bawa jaket insulasi, sarung tangan, kupluk, dan emergency blanket.',
        severity: WeatherAlertSeverity.high,
      ),
    );
  }

  final effectiveCode = currentWeatherCode ?? day.weatherCode;
  final effectiveCondition = currentCondition ?? day.condition;
  final effectiveRainPct = currentRainPercent ?? day.peakRainPercent;
  final isThunderstorm = effectiveCode != null && effectiveCode >= 95;
  if (effectiveCondition == WeatherCondition.heavyRain ||
      isThunderstorm ||
      effectiveRainPct >= 75) {
    alerts.add(
      RouteWeatherAlert(
        id: 'storm',
        title: isThunderstorm
            ? 'Peringatan badai petir & hujan lebat'
            : 'Potensi hujan tinggi di jalur',
        message:
            'Peluang hujan mencapai $effectiveRainPct%. Hindari area terbuka '
            'punggung gunung saat awan gelap dan siapkan jas hujan waterproof.',
        severity: WeatherAlertSeverity.high,
      ),
    );
  }

  final peakWind = currentWindKmh ?? day.windSpeedKmh ?? 0.0;
  if (peakWind >= 35.0) {
    alerts.add(
      RouteWeatherAlert(
        id: 'wind',
        title: 'Peringatan angin kencang puncak',
        message:
            'Kecepatan angin mencapai ${peakWind.round()} km/jam. Waspadai terpaan '
            'wind chill di punggungan terbuka dan pertimbangkan menunda summit attack.',
        severity: WeatherAlertSeverity.high,
      ),
    );
  }

  if ((day.uvIndexMax ?? 0.0) >= 8.0) {
    alerts.add(
      RouteWeatherAlert(
        id: 'uv',
        title: 'Paparan UV tinggi',
        message:
            'Indeks UV maks ${formatUvIndex(day.uvIndexMax!)}. Gunakan tabir surya, '
            'topi, dan kacamata hitam di area terbuka.',
        severity: WeatherAlertSeverity.medium,
      ),
    );
  }

  return List<RouteWeatherAlert>.unmodifiable(alerts);
}

class RouteWeatherHour {
  const RouteWeatherHour({
    required this.timeLocal,
    required this.temperatureC,
    required this.rainPercent,
    required this.condition,
    this.windSpeedKmh,
    this.humidityPercent,
    this.uvIndex,
    this.weatherCode,
  });

  final DateTime timeLocal;
  final double temperatureC;
  final int rainPercent;
  final WeatherCondition condition;
  final double? windSpeedKmh;
  final int? humidityPercent;
  final double? uvIndex;
  final int? weatherCode;

  Map<String, Object?> toJson() => <String, Object?>{
        'time': timeLocal.toIso8601String(),
        'temperatureC': temperatureC,
        'rainPercent': rainPercent,
        'condition': condition.name,
        if (windSpeedKmh != null) 'windSpeedKmh': windSpeedKmh,
        if (humidityPercent != null) 'humidityPercent': humidityPercent,
        if (uvIndex != null) 'uvIndex': uvIndex,
        if (weatherCode != null) 'weatherCode': weatherCode,
      };

  static RouteWeatherHour? tryParse(Object? json) {
    if (json is! Map) return null;
    final time = DateTime.tryParse(json['time']?.toString() ?? '');
    final temperature = _toDouble(json['temperatureC']);
    final rain = _toInt(json['rainPercent']);
    if (time == null || temperature == null || rain == null) return null;
    return RouteWeatherHour(
      timeLocal: time,
      temperatureC: temperature,
      rainPercent: rain.clamp(0, 100),
      condition: WeatherConditionLabel.fromName(json['condition']?.toString()),
      windSpeedKmh: _toDouble(json['windSpeedKmh']),
      humidityPercent: _toInt(json['humidityPercent']),
      uvIndex: _toDouble(json['uvIndex']),
      weatherCode: _toInt(json['weatherCode']),
    );
  }
}

class RouteWeatherPost {
  const RouteWeatherPost({
    required this.name,
    required this.temperatureC,
    required this.rainPercent,
    required this.condition,
    this.altitudeM,
    this.weatherCode,
  });

  final String name;
  final double? altitudeM;
  final double temperatureC;
  final int rainPercent;
  final WeatherCondition condition;
  final int? weatherCode;

  Map<String, Object?> toJson() => <String, Object?>{
        'name': name,
        'altitudeM': altitudeM,
        'temperatureC': temperatureC,
        'rainPercent': rainPercent,
        'condition': condition.name,
        if (weatherCode != null) 'weatherCode': weatherCode,
      };

  static RouteWeatherPost? tryParse(Object? json) {
    if (json is! Map) return null;
    final name = json['name']?.toString();
    final temperature = _toDouble(json['temperatureC']);
    final rain = _toInt(json['rainPercent']);
    if (name == null || name.isEmpty || temperature == null || rain == null) {
      return null;
    }
    return RouteWeatherPost(
      name: name,
      altitudeM: _toDouble(json['altitudeM']),
      temperatureC: temperature,
      rainPercent: rain.clamp(0, 100),
      condition: WeatherConditionLabel.fromName(json['condition']?.toString()),
      weatherCode: _toInt(json['weatherCode']),
    );
  }
}

class RouteWeatherDay {
  const RouteWeatherDay({
    required this.dateLocal,
    required this.peakTemperatureC,
    required this.peakRainPercent,
    required this.condition,
    required this.hours,
    required this.posts,
    this.dayHours = const <RouteWeatherHour>[],
    this.basecampTemperatureC,
    this.minTemperatureC,
    this.maxTemperatureC,
    this.windSpeedKmh,
    this.humidityPercent,
    this.uvIndexMax,
    this.sunriseLocal,
    this.sunsetLocal,
    this.weatherCode,
  });

  final DateTime dateLocal;
  final double peakTemperatureC;
  final int peakRainPercent;
  final WeatherCondition condition;
  final List<RouteWeatherHour> hours;
  final List<RouteWeatherPost> posts;
  final List<RouteWeatherHour> dayHours;
  final double? basecampTemperatureC;
  final double? minTemperatureC;
  final double? maxTemperatureC;
  final double? windSpeedKmh;
  final int? humidityPercent;
  final double? uvIndexMax;
  final DateTime? sunriseLocal;
  final DateTime? sunsetLocal;
  final int? weatherCode;

  Map<String, Object?> toJson() => <String, Object?>{
        'date': dateLocal.toIso8601String(),
        'peakTemperatureC': peakTemperatureC,
        'peakRainPercent': peakRainPercent,
        'condition': condition.name,
        'hours': <Object?>[for (final hour in hours) hour.toJson()],
        'posts': <Object?>[for (final post in posts) post.toJson()],
        if (dayHours.isNotEmpty)
          'dayHours': <Object?>[for (final hour in dayHours) hour.toJson()],
        if (basecampTemperatureC != null)
          'basecampTemperatureC': basecampTemperatureC,
        if (minTemperatureC != null) 'minTemperatureC': minTemperatureC,
        if (maxTemperatureC != null) 'maxTemperatureC': maxTemperatureC,
        if (windSpeedKmh != null) 'windSpeedKmh': windSpeedKmh,
        if (humidityPercent != null) 'humidityPercent': humidityPercent,
        if (uvIndexMax != null) 'uvIndexMax': uvIndexMax,
        if (sunriseLocal != null)
          'sunriseLocal': sunriseLocal!.toIso8601String(),
        if (sunsetLocal != null) 'sunsetLocal': sunsetLocal!.toIso8601String(),
        if (weatherCode != null) 'weatherCode': weatherCode,
      };

  static RouteWeatherDay? tryParse(Object? json) {
    if (json is! Map) return null;
    final date = DateTime.tryParse(json['date']?.toString() ?? '');
    final peak = _toDouble(json['peakTemperatureC']);
    final rain = _toInt(json['peakRainPercent']);
    if (date == null || peak == null || rain == null) return null;
    final hours = <RouteWeatherHour>[
      for (final item
          in json['hours'] is List ? json['hours'] as List : const [])
        if (RouteWeatherHour.tryParse(item) case final hour?) hour,
    ];
    final posts = <RouteWeatherPost>[
      for (final item
          in json['posts'] is List ? json['posts'] as List : const [])
        if (RouteWeatherPost.tryParse(item) case final post?) post,
    ];
    final dayHours = <RouteWeatherHour>[
      for (final item
          in json['dayHours'] is List ? json['dayHours'] as List : const [])
        if (RouteWeatherHour.tryParse(item) case final hour?) hour,
    ];
    if (hours.isEmpty || posts.isEmpty) return null;
    return RouteWeatherDay(
      dateLocal: date,
      peakTemperatureC: peak,
      peakRainPercent: rain.clamp(0, 100),
      condition: WeatherConditionLabel.fromName(json['condition']?.toString()),
      hours: List<RouteWeatherHour>.unmodifiable(hours),
      posts: List<RouteWeatherPost>.unmodifiable(posts),
      dayHours: List<RouteWeatherHour>.unmodifiable(dayHours),
      basecampTemperatureC: _toDouble(json['basecampTemperatureC']),
      minTemperatureC: _toDouble(json['minTemperatureC']),
      maxTemperatureC: _toDouble(json['maxTemperatureC']),
      windSpeedKmh: _toDouble(json['windSpeedKmh']),
      humidityPercent: _toInt(json['humidityPercent']),
      uvIndexMax: _toDouble(json['uvIndexMax']),
      sunriseLocal: DateTime.tryParse(json['sunriseLocal']?.toString() ?? ''),
      sunsetLocal: DateTime.tryParse(json['sunsetLocal']?.toString() ?? ''),
      weatherCode: _toInt(json['weatherCode']),
    );
  }
}

double _round1Weather(double v) => (v * 10.0).round() / 10.0;

int _defaultWmoCodeForCondition(WeatherCondition cond) => switch (cond) {
      WeatherCondition.clear => 0,
      WeatherCondition.partlyCloudy => 2,
      WeatherCondition.lightRain => 61,
      WeatherCondition.rain => 63,
      WeatherCondition.heavyRain => 65,
    };

/// Merangkum data prakiraan per jam pada jendela jam pendakian aktif
/// (`06:00–17:00`, dengan bobot inti pagi-siang `06:00–14:00` = `1.2` dan
/// sore `15:00–17:00` = `0.8`) agar peluang hujan, kondisi cuaca, suhu,
/// dan angin hari besok/seterusnya representatif untuk pendakian gunung
/// (bukan puncak ekstrem 1 jam dini hari/malam dari `daily.precipitation_probability_max`).
RouteWeatherCurrentSummary? summarizeHikingWindow(
  List<RouteWeatherHour> dayHours, {
  double? basecampElevationM,
  double? summitElevationM,
}) {
  if (dayHours.isEmpty) return null;

  final activeWindow = <RouteWeatherHour>[
    for (final h in dayHours)
      if (h.timeLocal.hour >= 6 && h.timeLocal.hour <= 17) h,
  ];
  final samples = activeWindow.isNotEmpty ? activeWindow : dayHours;

  double weightForHour(int hour) {
    if (activeWindow.isEmpty) return 1.0;
    return hour <= 14 ? 1.2 : 0.8;
  }

  var totalW = 0.0;
  var tempSum = 0.0;
  var rainSum = 0.0;
  var windSum = 0.0;
  var windW = 0.0;
  var humSum = 0.0;
  var humW = 0.0;
  double? maxUv;

  final condWeights = <WeatherCondition, double>{};
  final codeWeightsByCond = <WeatherCondition, Map<int, double>>{};

  for (final h in samples) {
    final w = weightForHour(h.timeLocal.hour);
    totalW += w;
    tempSum += h.temperatureC * w;
    rainSum += h.rainPercent * w;
    if (h.windSpeedKmh != null) {
      windSum += h.windSpeedKmh! * w;
      windW += w;
    }
    if (h.humidityPercent != null) {
      humSum += h.humidityPercent! * w;
      humW += w;
    }
    if (h.uvIndex != null && (maxUv == null || h.uvIndex! > maxUv)) {
      maxUv = h.uvIndex;
    }
    condWeights[h.condition] = (condWeights[h.condition] ?? 0.0) + w;
    final code = h.weatherCode;
    if (code != null) {
      final byCode = codeWeightsByCond.putIfAbsent(
        h.condition,
        () => <int, double>{},
      );
      byCode[code] = (byCode[code] ?? 0.0) + w;
    }
  }

  final safeW = totalW > 0 ? totalW : 1.0;
  final summitTemp = _round1Weather(tempSum / safeW);
  final rainPct = (rainSum / safeW).round().clamp(0, 100);

  WeatherCondition chosenCond = samples.first.condition;
  var bestCondW = -1.0;
  for (final cond in WeatherCondition.values) {
    final w = condWeights[cond] ?? 0.0;
    // Pada bobot setara, pilih kondisi sedikit lebih waspada.
    if (w > 0 && w >= bestCondW - 1e-6) {
      bestCondW = w;
      chosenCond = cond;
    }
  }

  // Jaga konsistensi meteorologis antara peluang hujan jendela aktif & ikon kondisi.
  if (rainPct < 20 &&
      (chosenCond == WeatherCondition.rain ||
          chosenCond == WeatherCondition.heavyRain)) {
    chosenCond = (condWeights[WeatherCondition.lightRain] ?? 0.0) > 0
        ? WeatherCondition.lightRain
        : WeatherCondition.partlyCloudy;
  } else if (rainPct >= 80 && chosenCond == WeatherCondition.clear) {
    chosenCond = WeatherCondition.lightRain;
  }

  int? chosenCode;
  final matchingCodes = codeWeightsByCond[chosenCond];
  if (matchingCodes != null && matchingCodes.isNotEmpty) {
    var bestCodeW = -1.0;
    for (final entry in matchingCodes.entries) {
      if (entry.value > bestCodeW ||
          (entry.value == bestCodeW && (chosenCode == null || entry.key > chosenCode))) {
        bestCodeW = entry.value;
        chosenCode = entry.key;
      }
    }
  } else {
    chosenCode = _defaultWmoCodeForCondition(chosenCond);
  }

  double? basecampTemp;
  if (basecampElevationM != null && summitElevationM != null) {
    basecampTemp = _round1Weather(
      adjustTempByLapseRate(
        summitTemp,
        refElevationM: summitElevationM,
        targetElevationM: basecampElevationM,
      ),
    );
  }

  return RouteWeatherCurrentSummary(
    summitTemperatureC: summitTemp,
    rainPercent: rainPct,
    condition: chosenCond,
    basecampTemperatureC: basecampTemp,
    windSpeedKmh: windW > 0 ? _round1Weather(windSum / windW) : null,
    humidityPercent: humW > 0 ? (humSum / humW).round().clamp(0, 100) : null,
    uvIndex: maxUv != null ? _round1Weather(maxUv) : null,
    weatherCode: chosenCode,
  );
}

class RouteWeatherCurrentSummary {
  const RouteWeatherCurrentSummary({
    required this.summitTemperatureC,
    required this.rainPercent,
    required this.condition,
    this.basecampTemperatureC,
    this.windSpeedKmh,
    this.humidityPercent,
    this.uvIndex,
    this.weatherCode,
  });

  final double summitTemperatureC;
  final int rainPercent;
  final WeatherCondition condition;
  final double? basecampTemperatureC;
  final double? windSpeedKmh;
  final int? humidityPercent;
  final double? uvIndex;
  final int? weatherCode;
}

class RouteWeatherForecast {
  const RouteWeatherForecast({
    required this.routeName,
    required this.source,
    required this.fetchedAtUtc,
    required this.days,
    this.cacheKey,
    this.basecampElevationM,
    this.summitElevationM,
    this.currentBasecampTempC,
    this.currentSummitTempC,
    this.currentRainPercent,
    this.currentWindSpeedKmh,
    this.currentHumidityPercent,
    this.currentUvIndex,
    this.currentCondition,
    this.next24Hours = const <RouteWeatherHour>[],
  });

  static const Duration cacheTtl = Duration(hours: 3);

  final String routeName;

  /// Kunci cache kanonis (berbasis `trail_id` atau koordinat+elevasi puncak)
  /// agar kartu Beranda dan halaman Cuaca Rute membaca entri yang sama.
  final String? cacheKey;

  /// [bmkgSource] untuk BMKG, [openMeteoSource] untuk Open-Meteo perangkat,
  /// atau label lain untuk data demo.
  final String source;
  final DateTime fetchedAtUtc;
  final List<RouteWeatherDay> days;
  final double? basecampElevationM;
  final double? summitElevationM;
  final double? currentBasecampTempC;
  final double? currentSummitTempC;
  final int? currentRainPercent;
  final double? currentWindSpeedKmh;
  final int? currentHumidityPercent;
  final double? currentUvIndex;
  final WeatherCondition? currentCondition;
  final List<RouteWeatherHour> next24Hours;

  bool get isOfficial => source == bmkgSource;
  bool get isOpenMeteo => source == openMeteoSource;

  String get effectiveCacheKey {
    final key = cacheKey?.trim();
    return (key != null && key.isNotEmpty) ? key : routeName;
  }

  /// Mengembalikan deret prakiraan 24 jam mulai dari jam [nowLocal].
  List<RouteWeatherHour> upcoming24HoursAt(DateTime nowLocal) {
    if (next24Hours.isEmpty) return const <RouteWeatherHour>[];
    final nowHour = DateTime(
      nowLocal.year,
      nowLocal.month,
      nowLocal.day,
      nowLocal.hour,
    );
    final filtered = next24Hours
        .where((h) => !h.timeLocal.isBefore(nowHour))
        .toList(growable: false);
    return filtered.isNotEmpty ? filtered : next24Hours;
  }

  /// Ringkasan cuaca puncak jam saat ini yang dipakai identik oleh kartu
  /// Cuaca Rute di Beranda, Hero Card Cuaca Rute, dan kotak Puncak.
  RouteWeatherCurrentSummary currentSummaryAt(DateTime nowLocal) {
    final today = days.first;
    final upcoming = upcoming24HoursAt(nowLocal);
    RouteWeatherHour? matchedHour;
    if (upcoming.isNotEmpty) {
      for (final h in upcoming) {
        if (h.timeLocal.year == nowLocal.year &&
            h.timeLocal.month == nowLocal.month &&
            h.timeLocal.day == nowLocal.day &&
            h.timeLocal.hour == nowLocal.hour) {
          matchedHour = h;
          break;
        }
      }
      matchedHour ??= upcoming.first;
    }

    final summitTemp =
        matchedHour?.temperatureC ?? currentSummitTempC ?? today.peakTemperatureC;
    final rainPct =
        (matchedHour?.rainPercent ?? currentRainPercent ?? today.peakRainPercent)
            .clamp(0, 100);
    final condition =
        matchedHour?.condition ?? currentCondition ?? today.condition;

    double? basecampTemp = currentBasecampTempC ?? today.basecampTemperatureC;
    if (matchedHour != null &&
        currentSummitTempC != null &&
        basecampElevationM != null &&
        summitElevationM != null &&
        (matchedHour.temperatureC - currentSummitTempC!).abs() > 0.25) {
      basecampTemp = (adjustTempByLapseRate(
                matchedHour.temperatureC,
                refElevationM: summitElevationM!,
                targetElevationM: basecampElevationM!,
              ) *
              10.0)
          .round() /
          10.0;
    }

    return RouteWeatherCurrentSummary(
      summitTemperatureC: summitTemp,
      rainPercent: rainPct,
      condition: condition,
      basecampTemperatureC: basecampTemp,
      windSpeedKmh:
          matchedHour?.windSpeedKmh ?? currentWindSpeedKmh ?? today.windSpeedKmh,
      humidityPercent: matchedHour?.humidityPercent ??
          currentHumidityPercent ??
          today.humidityPercent,
      uvIndex: matchedHour?.uvIndex ?? currentUvIndex ?? today.uvIndexMax,
      weatherCode: matchedHour?.weatherCode ?? today.weatherCode,
    );
  }

  /// Ringkasan representatif untuk hari ke-[dayIndex]:
  /// - `dayIndex == 0`: jam saat ini (`currentSummaryAt`), 100% sinkron dengan Beranda.
  /// - `dayIndex > 0`: diringkas dari jendela jam aktif pendakian (`06:00–17:00`)
  ///   bila `dayHours` tersedia, atau jatuh ke nilai tersimpan jika data jam kosong.
  RouteWeatherCurrentSummary daySummaryAt({
    required int dayIndex,
    required DateTime nowLocal,
  }) {
    if (dayIndex <= 0) return currentSummaryAt(nowLocal);
    final day = days[dayIndex];
    if (day.dayHours.isNotEmpty) {
      final windowSummary = summarizeHikingWindow(
        day.dayHours,
        basecampElevationM: basecampElevationM,
        summitElevationM: summitElevationM,
      );
      if (windowSummary != null) {
        return RouteWeatherCurrentSummary(
          summitTemperatureC: windowSummary.summitTemperatureC,
          rainPercent: windowSummary.rainPercent,
          condition: windowSummary.condition,
          basecampTemperatureC:
              windowSummary.basecampTemperatureC ?? day.basecampTemperatureC,
          windSpeedKmh: windowSummary.windSpeedKmh ?? day.windSpeedKmh,
          humidityPercent: windowSummary.humidityPercent ?? day.humidityPercent,
          uvIndex: day.uvIndexMax ?? windowSummary.uvIndex,
          weatherCode: windowSummary.weatherCode ?? day.weatherCode,
        );
      }
    }
    return RouteWeatherCurrentSummary(
      summitTemperatureC: day.peakTemperatureC,
      rainPercent: day.peakRainPercent,
      condition: day.condition,
      basecampTemperatureC: day.basecampTemperatureC,
      windSpeedKmh: day.windSpeedKmh,
      humidityPercent: day.humidityPercent,
      uvIndex: day.uvIndexMax,
      weatherCode: day.weatherCode,
    );
  }

  /// Menghasilkan daftar pos untuk hari terpilih agar suhu, ikon, & peluang hujan
  /// per pos selalu sinkron 100% dengan ringkasan gunung di hari tersebut
  /// (baik hari ini maupun hari besok dan seterusnya).
  List<RouteWeatherPost> postsForDay({
    required int dayIndex,
    required DateTime nowLocal,
  }) {
    if (dayIndex < 0 || dayIndex >= days.length) {
      return const <RouteWeatherPost>[];
    }
    final day = days[dayIndex];
    final bool hasHourly = dayIndex == 0
        ? (next24Hours.isNotEmpty ||
            currentSummitTempC != null ||
            currentRainPercent != null)
        : day.dayHours.isNotEmpty;
    if (!hasHourly) return day.posts;

    final summary = daySummaryAt(dayIndex: dayIndex, nowLocal: nowLocal);
    return List<RouteWeatherPost>.unmodifiable(<RouteWeatherPost>[
      for (var i = 0; i < day.posts.length; i++)
        () {
          final post = day.posts[i];
          final double tempC;
          if (post.altitudeM != null && summitElevationM != null) {
            tempC = (adjustTempByLapseRate(
                      summary.summitTemperatureC,
                      refElevationM: summitElevationM!,
                      targetElevationM: post.altitudeM!,
                    ) *
                    10.0)
                .round() /
                10.0;
          } else {
            tempC = post.temperatureC +
                (summary.summitTemperatureC - day.peakTemperatureC);
          }
          return RouteWeatherPost(
            name: post.name,
            altitudeM: post.altitudeM,
            temperatureC: tempC,
            rainPercent: summary.rainPercent,
            condition: summary.condition,
            weatherCode: summary.weatherCode ?? post.weatherCode,
          );
        }(),
    ]);
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'routeName': routeName,
        if (cacheKey != null && cacheKey!.trim().isNotEmpty)
          'cacheKey': cacheKey,
        'source': source,
        'fetchedAtUtc': fetchedAtUtc.toIso8601String(),
        'days': <Object?>[for (final day in days) day.toJson()],
        if (basecampElevationM != null)
          'basecampElevationM': basecampElevationM,
        if (summitElevationM != null) 'summitElevationM': summitElevationM,
        if (currentBasecampTempC != null)
          'currentBasecampTempC': currentBasecampTempC,
        if (currentSummitTempC != null)
          'currentSummitTempC': currentSummitTempC,
        if (currentRainPercent != null)
          'currentRainPercent': currentRainPercent,
        if (currentWindSpeedKmh != null)
          'currentWindSpeedKmh': currentWindSpeedKmh,
        if (currentHumidityPercent != null)
          'currentHumidityPercent': currentHumidityPercent,
        if (currentUvIndex != null) 'currentUvIndex': currentUvIndex,
        if (currentCondition != null)
          'currentCondition': currentCondition!.name,
        if (next24Hours.isNotEmpty)
          'next24Hours': <Object?>[for (final h in next24Hours) h.toJson()],
      };

  static RouteWeatherForecast? tryParse(Object? json) {
    if (json is! Map) return null;
    final routeName = json['routeName']?.toString();
    final source = json['source']?.toString();
    final fetchedAt = DateTime.tryParse(json['fetchedAtUtc']?.toString() ?? '');
    if (routeName == null ||
        routeName.isEmpty ||
        source == null ||
        fetchedAt == null) {
      return null;
    }
    final days = <RouteWeatherDay>[
      for (final item in json['days'] is List ? json['days'] as List : const [])
        if (RouteWeatherDay.tryParse(item) case final day?) day,
    ];
    if (days.isEmpty) return null;
    final next24 = <RouteWeatherHour>[
      for (final item in json['next24Hours'] is List
          ? json['next24Hours'] as List
          : const [])
        if (RouteWeatherHour.tryParse(item) case final hour?) hour,
    ];
    final currentCondName = json['currentCondition']?.toString();
    final rawCacheKey = json['cacheKey']?.toString().trim();
    return RouteWeatherForecast(
      routeName: routeName,
      cacheKey: (rawCacheKey != null && rawCacheKey.isNotEmpty)
          ? rawCacheKey
          : null,
      source: source,
      fetchedAtUtc: fetchedAt,
      days: List<RouteWeatherDay>.unmodifiable(days),
      basecampElevationM: _toDouble(json['basecampElevationM']),
      summitElevationM: _toDouble(json['summitElevationM']),
      currentBasecampTempC: _toDouble(json['currentBasecampTempC']),
      currentSummitTempC: _toDouble(json['currentSummitTempC']),
      currentRainPercent: _toInt(json['currentRainPercent']),
      currentWindSpeedKmh: _toDouble(json['currentWindSpeedKmh']),
      currentHumidityPercent: _toInt(json['currentHumidityPercent']),
      currentUvIndex: _toDouble(json['currentUvIndex']),
      currentCondition: currentCondName != null
          ? WeatherConditionLabel.fromName(currentCondName)
          : null,
      next24Hours: List<RouteWeatherHour>.unmodifiable(next24),
    );
  }
}

class RouteWeatherUnavailable implements Exception {
  const RouteWeatherUnavailable([this.message = 'Cuaca rute belum tersedia.']);

  final String message;

  @override
  String toString() => message;
}

abstract interface class RouteWeatherRepository {
  Future<RouteWeatherForecast> fetch({
    required String routeName,
    required DateTime nowLocal,
  });
}

abstract interface class RouteWeatherCache {
  Future<RouteWeatherForecast?> read(String routeName);
  Future<void> write(RouteWeatherForecast forecast);
}

double? _toDouble(Object? value) {
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value);
  return null;
}

int? _toInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.round();
  if (value is String) return int.tryParse(value);
  return null;
}
