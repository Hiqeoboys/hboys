import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:geo_utils/geo_utils.dart';
import 'package:gpx/gpx.dart';

import '../../../infrastructure/location/pedometer_step_counter.dart';
import '../../tracking/domain/calorie_estimator.dart';
import '../../tracking/domain/motion_estimators.dart';
import '../../tracking/domain/track_point.dart';
import '../../tracking/domain/tracking_session.dart';

enum StravaSourceFormat { gpx, tcx, fit, oauth }

class StravaParseException implements Exception {
  const StravaParseException(this.message);

  final String message;

  @override
  String toString() => message;
}

class StravaParsedActivity {
  const StravaParsedActivity({
    required this.session,
    required this.points,
    required this.externalKey,
    required this.sourceFormat,
    required this.title,
  });

  final TrackingSession session;
  final List<TrackPoint> points;
  final String externalKey;
  final StravaSourceFormat sourceFormat;
  final String title;
}

/// Mem-parsing file ekspor Strava (`.gpx`, `.tcx`, `.fit`) menjadi
/// [TrackingSession] dengan `source = 'strava'` beserta daftar [TrackPoint].
class StravaFileParser {
  const StravaFileParser._();

  static const int maxFileBytes = 20 * 1024 * 1024;
  static const int maxTrackPoints = 100000;
  static const int _fitEpochOffsetSeconds = 631065600;
  static final RegExp _sportAttrRe = RegExp(
    r'''\bsport\s*=\s*["']([^"']+)["']''',
    caseSensitive: false,
  );

  static StravaParsedActivity parseBytes({
    required String fileName,
    required Uint8List bytes,
    String? ownerUserId,
    DateTime? nowUtc,
  }) {
    if (bytes.isEmpty) {
      throw const StravaParseException('Berkas aktivitas Strava kosong.');
    }
    if (bytes.length > maxFileBytes) {
      throw const StravaParseException(
        'Ukuran berkas aktivitas melebihi batas maksimal 20 MB.',
      );
    }

    final lowerName = fileName.trim().toLowerCase();
    if (lowerName.endsWith('.fit') || _looksLikeFitHeader(bytes)) {
      return _parseFit(
        fileName: fileName,
        bytes: bytes,
        ownerUserId: ownerUserId,
        nowUtc: nowUtc,
      );
    }

    final decodedText = utf8.decode(bytes, allowMalformed: true).trim();
    if (lowerName.endsWith('.tcx') ||
        decodedText.contains('<TrainingCenterDatabase')) {
      return _parseTcx(
        fileName: fileName,
        xmlText: decodedText,
        ownerUserId: ownerUserId,
        nowUtc: nowUtc,
      );
    }

    if (lowerName.endsWith('.gpx') || decodedText.contains('<gpx')) {
      return _parseGpx(
        fileName: fileName,
        xmlText: decodedText,
        ownerUserId: ownerUserId,
        nowUtc: nowUtc,
      );
    }

    throw const StravaParseException(
      'Format tidak didukung. Pilih berkas .gpx, .tcx, atau .fit dari Strava.',
    );
  }

  static bool _looksLikeFitHeader(Uint8List bytes) {
    if (bytes.length < 14) return false;
    return bytes[8] == 0x2E &&
        bytes[9] == 0x46 &&
        bytes[10] == 0x49 &&
        bytes[11] == 0x54;
  }

  static bool _isValidWgs84Coord(double? lat, double? lon) {
    if (lat == null || lon == null || !lat.isFinite || !lon.isFinite) {
      return false;
    }
    if (lat < -90.0 || lat > 90.0 || lon < -180.0 || lon > 180.0) {
      return false;
    }
    if (lat.abs() < 0.0001 && lon.abs() < 0.0001) return false;
    return true;
  }

  static void _rejectUnsafeXmlDoctype(String xmlText) {
    final lower = xmlText.toLowerCase();
    if (lower.contains('<!doctype') || lower.contains('<!entity')) {
      throw const StravaParseException(
        'Berkas XML mengandung deklarasi DOCTYPE/ENTITY yang tidak diizinkan.',
      );
    }
  }

  static StravaParsedActivity _parseGpx({
    required String fileName,
    required String xmlText,
    String? ownerUserId,
    DateTime? nowUtc,
  }) {
    _rejectUnsafeXmlDoctype(xmlText);
    final Gpx doc;
    try {
      doc = GpxReader().fromString(xmlText);
    } catch (_) {
      throw const StravaParseException('Berkas GPX Strava tidak dapat dibaca.');
    }

    final points = <TrackPoint>[];
    String? title;
    String? sportTag;
    final fallbackNow = (nowUtc ?? DateTime.now().toUtc()).toUtc();

    for (final trk in doc.trks) {
      title ??= _cleanTitle(trk.name);
      sportTag ??= _cleanTitle(trk.type);
      for (final seg in trk.trksegs) {
        for (final pt in seg.trkpts) {
          if (points.length >= maxTrackPoints) {
            throw const StravaParseException(
              'Jumlah titik koordinat GPX melebihi batas maksimal yang aman.',
            );
          }
          final lat = pt.lat;
          final lon = pt.lon;
          if (!_isValidWgs84Coord(lat, lon)) {
            continue;
          }
          final t = pt.time?.toUtc() ??
              (points.isEmpty
                  ? fallbackNow
                  : points.last.timestampUtc.add(const Duration(seconds: 1)));
          points.add(
            TrackPoint(
              lat: lat!,
              lon: lon!,
              timestampUtc: t,
              accuracyM: 5.0,
              altitudeM: pt.ele != null && pt.ele!.isFinite ? pt.ele : null,
            ),
          );
        }
      }
    }

    if (points.length < 2) {
      for (final rte in doc.rtes) {
        title ??= _cleanTitle(rte.name);
        for (final pt in rte.rtepts) {
          if (points.length >= maxTrackPoints) {
            throw const StravaParseException(
              'Jumlah titik koordinat GPX melebihi batas maksimal yang aman.',
            );
          }
          final lat = pt.lat;
          final lon = pt.lon;
          if (!_isValidWgs84Coord(lat, lon)) {
            continue;
          }
          final t = pt.time?.toUtc() ??
              (points.isEmpty
                  ? fallbackNow
                  : points.last.timestampUtc.add(const Duration(seconds: 1)));
          points.add(
            TrackPoint(
              lat: lat!,
              lon: lon!,
              timestampUtc: t,
              accuracyM: 5.0,
              altitudeM: pt.ele != null && pt.ele!.isFinite ? pt.ele : null,
            ),
          );
        }
      }
    }

    if (points.length < 2) {
      throw const StravaParseException(
        'Berkas GPX tidak memiliki cukup titik koordinat rute.',
      );
    }

    title = _cleanTitle(title ?? doc.metadata?.name) ?? _titleFromFileName(fileName);
    return _buildActivity(
      title: title,
      sportHint: sportTag,
      points: points,
      format: StravaSourceFormat.gpx,
      ownerUserId: ownerUserId,
      nowUtc: nowUtc,
    );
  }

  static String _localTagName(String rawTagToken) {
    final lower = rawTagToken.toLowerCase();
    final colon = lower.indexOf(':');
    return colon >= 0 ? lower.substring(colon + 1) : lower;
  }

  static StravaParsedActivity _parseTcx({
    required String fileName,
    required String xmlText,
    String? ownerUserId,
    DateTime? nowUtc,
  }) {
    _rejectUnsafeXmlDoctype(xmlText);

    // Single-pass O(N) TCX scanner (immune to RegEx backtracking / ReDoS).
    String? sportTag;
    String? notesTitle;
    final points = <TrackPoint>[];
    var inTrackpoint = false;
    double? tpLat;
    double? tpLon;
    double? tpAlt;
    String? tpTimeStr;

    var cursor = 0;
    final len = xmlText.length;
    while (cursor < len) {
      final lt = xmlText.indexOf('<', cursor);
      if (lt < 0) break;
      final gt = xmlText.indexOf('>', lt + 1);
      if (gt < 0) break;

      final rawInner = xmlText.substring(lt + 1, gt).trim();
      cursor = gt + 1;
      if (rawInner.isEmpty ||
          rawInner.startsWith('!') ||
          rawInner.startsWith('?')) {
        continue;
      }

      if (rawInner.startsWith('/')) {
        final closeToken = rawInner.substring(1).trim();
        final closeLocal = _localTagName(closeToken);
        if (closeLocal == 'trackpoint' && inTrackpoint) {
          inTrackpoint = false;
          if (_isValidWgs84Coord(tpLat, tpLon)) {
            if (points.length >= maxTrackPoints) {
              throw const StravaParseException(
                'Jumlah titik koordinat TCX melebihi batas maksimal yang aman.',
              );
            }
            final ts = (tpTimeStr != null ? DateTime.tryParse(tpTimeStr) : null)
                    ?.toUtc() ??
                (points.isEmpty
                    ? (nowUtc ?? DateTime.now().toUtc())
                    : points.last.timestampUtc.add(const Duration(seconds: 1)));
            points.add(
              TrackPoint(
                lat: tpLat!,
                lon: tpLon!,
                timestampUtc: ts,
                accuracyM: 5.0,
                altitudeM: (tpAlt != null && tpAlt.isFinite) ? tpAlt : null,
              ),
            );
          }
        }
        continue;
      }

      final isSelfClosing = rawInner.endsWith('/');
      final tagBody =
          isSelfClosing ? rawInner.substring(0, rawInner.length - 1) : rawInner;
      var sepIdx = -1;
      for (var i = 0; i < tagBody.length; i++) {
        final c = tagBody.codeUnitAt(i);
        if (c == 32 || c == 9 || c == 10 || c == 13) {
          sepIdx = i;
          break;
        }
      }
      final tagToken = sepIdx < 0 ? tagBody : tagBody.substring(0, sepIdx);
      final attrs = sepIdx < 0 ? '' : tagBody.substring(sepIdx + 1);
      final local = _localTagName(tagToken);

      if (local == 'activity' && sportTag == null && attrs.isNotEmpty) {
        sportTag = _sportAttrRe.firstMatch(attrs)?.group(1);
        continue;
      }

      if (isSelfClosing) continue;

      if (local == 'trackpoint') {
        inTrackpoint = true;
        tpLat = null;
        tpLon = null;
        tpAlt = null;
        tpTimeStr = null;
        continue;
      }

      if (local == 'notes' && notesTitle == null) {
        final nextLt = xmlText.indexOf('<', cursor);
        if (nextLt > cursor) {
          notesTitle = _cleanTitle(xmlText.substring(cursor, nextLt));
          cursor = nextLt;
        }
        continue;
      }

      if (inTrackpoint) {
        if (local == 'latitudedegrees' ||
            local == 'longitudedegrees' ||
            local == 'altitudemeters' ||
            local == 'time') {
          final nextLt = xmlText.indexOf('<', cursor);
          if (nextLt > cursor) {
            final text = xmlText.substring(cursor, nextLt).trim();
            cursor = nextLt;
            if (local == 'latitudedegrees') {
              tpLat = double.tryParse(text);
            } else if (local == 'longitudedegrees') {
              tpLon = double.tryParse(text);
            } else if (local == 'altitudemeters') {
              tpAlt = double.tryParse(text);
            } else if (local == 'time') {
              tpTimeStr = text;
            }
          }
        }
      }
    }

    if (points.length < 2) {
      throw const StravaParseException(
        'Berkas TCX tidak memiliki cukup titik koordinat posisi.',
      );
    }

    final title = notesTitle ?? _titleFromFileName(fileName);
    return _buildActivity(
      title: title,
      sportHint: sportTag,
      points: points,
      format: StravaSourceFormat.tcx,
      ownerUserId: ownerUserId,
      nowUtc: nowUtc,
    );
  }

  static StravaParsedActivity _parseFit({
    required String fileName,
    required Uint8List bytes,
    String? ownerUserId,
    DateTime? nowUtc,
  }) {
    if (bytes.length < 14 || !_looksLikeFitHeader(bytes)) {
      throw const StravaParseException('Header berkas .fit Strava tidak valid.');
    }

    final headerSize = bytes[0];
    if (headerSize < 12 || headerSize > bytes.length) {
      throw const StravaParseException('Header berkas .fit Strava tidak valid.');
    }
    final bd = ByteData.sublistView(bytes);
    final dataSize = bd.getUint32(4, Endian.little);
    if (dataSize <= 0 || headerSize + dataSize > bytes.length) {
      throw const StravaParseException('Ukuran data berkas .fit Strava tidak valid atau terpotong.');
    }
    final endOffset = headerSize + dataSize;
    var pos = headerSize;

    final definitions = <int, _FitMsgDef>{};
    final points = <TrackPoint>[];
    int? lastFullTimestamp;
    String? sportHint;
    double? sessionDistanceM;
    int? sessionMovingSec;
    double? sessionAscentM;
    double? sessionDescentM;
    double? sessionCalories;

    while (pos < endOffset) {
      final header = bytes[pos++];
      final isCompressedTs = (header & 0x80) != 0;

      if (isCompressedTs) {
        final localType = (header >> 5) & 0x03;
        final timeOffset = header & 0x1F;
        if (lastFullTimestamp != null) {
          var nextTs = (lastFullTimestamp & ~0x1F) + timeOffset;
          if (timeOffset < (lastFullTimestamp & 0x1F)) {
            nextTs += 32;
          }
          lastFullTimestamp = nextTs;
        }
        final def = definitions[localType];
        if (def == null || pos + def.totalDataBytes > endOffset) break;
        final decoded = _readFitRecord(
          bytes: bytes,
          bd: bd,
          pos: pos,
          def: def,
          fallbackTs: lastFullTimestamp,
        );
        pos += def.totalDataBytes;
        if (decoded.point != null) {
          if (points.length >= maxTrackPoints) {
            throw const StravaParseException(
              'Jumlah titik koordinat .fit melebihi batas maksimal yang aman.',
            );
          }
          points.add(decoded.point!);
        }
        continue;
      }

      final isDefinition = (header & 0x40) != 0;
      final hasDeveloperData = (header & 0x20) != 0;
      final localType = header & 0x0F;

      if (isDefinition) {
        if (pos + 5 > endOffset) break;
        pos++; // reserved byte
        final arch = bytes[pos++];
        final endian = arch == 1 ? Endian.big : Endian.little;
        final globalMsgNum = bd.getUint16(pos, endian);
        pos += 2;
        final fieldCount = bytes[pos++];
        if (pos + fieldCount * 3 > endOffset) break;

        final fields = <_FitFieldDef>[];
        var payloadBytes = 0;
        for (var i = 0; i < fieldCount; i++) {
          final num = bytes[pos++];
          final size = bytes[pos++];
          final baseType = bytes[pos++];
          fields.add(_FitFieldDef(num, size, baseType));
          payloadBytes += size;
        }
        var devBytes = 0;
        if (hasDeveloperData) {
          if (pos >= endOffset) break;
          final devCount = bytes[pos++];
          if (pos + devCount * 3 > endOffset) break;
          for (var i = 0; i < devCount; i++) {
            pos++; // fieldNum
            devBytes += bytes[pos++];
            pos++; // devDataIdx
          }
        }
        definitions[localType] = _FitMsgDef(
          globalMsgNum: globalMsgNum,
          endian: endian,
          fields: fields,
          devBytes: devBytes,
          totalDataBytes: payloadBytes + devBytes,
        );
      } else {
        final def = definitions[localType];
        if (def == null || pos + def.totalDataBytes > endOffset) break;
        final decoded = _readFitRecord(
          bytes: bytes,
          bd: bd,
          pos: pos,
          def: def,
          fallbackTs: lastFullTimestamp,
        );
        pos += def.totalDataBytes;
        if (decoded.timestamp != null) lastFullTimestamp = decoded.timestamp;
        if (decoded.point != null) {
          if (points.length >= maxTrackPoints) {
            throw const StravaParseException(
              'Jumlah titik koordinat .fit melebihi batas maksimal yang aman.',
            );
          }
          points.add(decoded.point!);
        }
        if (decoded.sportHint != null) sportHint = decoded.sportHint;
        if (decoded.sessionDistanceM != null) {
          sessionDistanceM = decoded.sessionDistanceM;
        }
        if (decoded.sessionMovingSec != null) {
          sessionMovingSec = decoded.sessionMovingSec;
        }
        if (decoded.sessionAscentM != null) {
          sessionAscentM = decoded.sessionAscentM;
        }
        if (decoded.sessionDescentM != null) {
          sessionDescentM = decoded.sessionDescentM;
        }
        if (decoded.sessionCalories != null) {
          sessionCalories = decoded.sessionCalories;
        }
      }
    }

    if (points.length < 2) {
      throw const StravaParseException(
        'Berkas .fit tidak mengandung titik GPS yang cukup.',
      );
    }

    return _buildActivity(
      title: _titleFromFileName(fileName),
      sportHint: sportHint,
      points: points,
      format: StravaSourceFormat.fit,
      ownerUserId: ownerUserId,
      nowUtc: nowUtc,
      distanceOverrideM: sessionDistanceM,
      movingSecondsOverride: sessionMovingSec,
      gainOverrideM: sessionAscentM,
      lossOverrideM: sessionDescentM,
      caloriesOverride: sessionCalories,
    );
  }

  static _FitDecodedData _readFitRecord({
    required Uint8List bytes,
    required ByteData bd,
    required int pos,
    required _FitMsgDef def,
    int? fallbackTs,
  }) {
    var cursor = pos;
    int? ts = fallbackTs;
    double? lat;
    double? lon;
    double? alt;
    double? speed;
    String? sportHint;
    double? sessionDistM;
    int? sessionMovingSec;
    double? sessionAscentM;
    double? sessionDescentM;
    double? sessionCalories;

    for (final f in def.fields) {
      final offset = cursor;
      cursor += f.size;

      if (def.globalMsgNum == 20) {
        if (f.num == 253 && f.size == 4) {
          final raw = bd.getUint32(offset, def.endian);
          if (raw != 0xFFFFFFFF) ts = raw;
        } else if (f.num == 0 && f.size == 4) {
          final raw = bd.getInt32(offset, def.endian);
          if (raw != 0x7FFFFFFF) lat = raw * (180.0 / 2147483648.0);
        } else if (f.num == 1 && f.size == 4) {
          final raw = bd.getInt32(offset, def.endian);
          if (raw != 0x7FFFFFFF) lon = raw * (180.0 / 2147483648.0);
        } else if (f.num == 78 && f.size == 4) {
          final raw = bd.getUint32(offset, def.endian);
          if (raw != 0xFFFFFFFF) alt = raw / 5.0 - 500.0;
        } else if (f.num == 2 && f.size == 2 && alt == null) {
          final raw = bd.getUint16(offset, def.endian);
          if (raw != 0xFFFF) alt = raw / 5.0 - 500.0;
        } else if (f.num == 73 && f.size == 4) {
          final raw = bd.getUint32(offset, def.endian);
          if (raw != 0xFFFFFFFF) speed = raw / 1000.0;
        } else if (f.num == 6 && f.size == 2 && speed == null) {
          final raw = bd.getUint16(offset, def.endian);
          if (raw != 0xFFFF) speed = raw / 1000.0;
        }
      } else if (def.globalMsgNum == 18 || def.globalMsgNum == 12) {
        if (f.num == 5 && f.size == 1) {
          final sport = bytes[offset];
          if (sport == 1 || sport == 11) {
            sportHint = 'running';
          } else if (sport == 17) {
            sportHint = 'hiking';
          }
        } else if (def.globalMsgNum == 18 && f.num == 8 && f.size == 4) {
          final raw = bd.getUint32(offset, def.endian);
          if (raw != 0xFFFFFFFF && raw > 0) {
            sessionMovingSec = (raw / 1000.0).round();
          }
        } else if (def.globalMsgNum == 18 && f.num == 9 && f.size == 4) {
          final raw = bd.getUint32(offset, def.endian);
          if (raw != 0xFFFFFFFF && raw > 0) {
            sessionDistM = raw / 100.0;
          }
        } else if (def.globalMsgNum == 18 && f.num == 11 && f.size == 2) {
          final raw = bd.getUint16(offset, def.endian);
          if (raw != 0xFFFF && raw > 0) {
            sessionCalories = raw.toDouble();
          }
        } else if (def.globalMsgNum == 18 && f.num == 22 && f.size == 2) {
          final raw = bd.getUint16(offset, def.endian);
          if (raw != 0xFFFF && raw >= 0) {
            sessionAscentM = raw.toDouble();
          }
        } else if (def.globalMsgNum == 18 && f.num == 23 && f.size == 2) {
          final raw = bd.getUint16(offset, def.endian);
          if (raw != 0xFFFF && raw >= 0) {
            sessionDescentM = raw.toDouble();
          }
        }
      }
    }

    TrackPoint? point;
    if (_isValidWgs84Coord(lat, lon)) {
      final unixSec = (ts ?? 0) + _fitEpochOffsetSeconds;
      final dt = ts != null
          ? DateTime.fromMillisecondsSinceEpoch(unixSec * 1000, isUtc: true)
          : DateTime.now().toUtc();
      point = TrackPoint(
        lat: lat!,
        lon: lon!,
        timestampUtc: dt,
        accuracyM: 5.0,
        altitudeM: (alt != null && alt.isFinite) ? alt : null,
        speedMps: (speed != null && speed.isFinite) ? speed : null,
      );
    }

    return _FitDecodedData(
      timestamp: ts,
      point: point,
      sportHint: sportHint,
      sessionDistanceM: sessionDistM,
      sessionMovingSec: sessionMovingSec,
      sessionAscentM: sessionAscentM,
      sessionDescentM: sessionDescentM,
      sessionCalories: sessionCalories,
    );
  }

  static StravaParsedActivity _buildActivity({
    required String title,
    required String? sportHint,
    required List<TrackPoint> points,
    required StravaSourceFormat format,
    String? ownerUserId,
    DateTime? nowUtc,
    double? distanceOverrideM,
    int? movingSecondsOverride,
    double? gainOverrideM,
    double? lossOverrideM,
    double? caloriesOverride,
  }) {
    final sorted = List<TrackPoint>.of(points)
      ..sort((a, b) => a.timestampUtc.compareTo(b.timestampUtc));

    var computedDistanceM = 0.0;
    var computedMovingMs = 0;
    var gainM = 0.0;
    var lossM = 0.0;
    double? maxEle;
    double? refEle;

    for (var i = 0; i < sorted.length; i++) {
      final p = sorted[i];
      final alt = p.altitudeM;
      if (alt != null && alt.isFinite) {
        if (maxEle == null || alt > maxEle) maxEle = alt;
        if (refEle == null) {
          refEle = alt;
        } else {
          final diff = alt - refEle;
          if (diff >= 3.0) {
            gainM += diff;
            refEle = alt;
          } else if (diff <= -3.0) {
            lossM += -diff;
            refEle = alt;
          }
        }
      }
      if (i > 0) {
        final prev = sorted[i - 1];
        final segM = distanceMeters(prev.position, p.position);
        computedDistanceM += segM;
        final dtMs = p.timestampUtc.difference(prev.timestampUtc).inMilliseconds;
        if (dtMs > 0 && dtMs <= 60000) {
          final speedMps = segM / (dtMs / 1000.0);
          if (speedMps >= 0.35 && speedMps <= 12.0) {
            computedMovingMs += dtMs;
          }
        }
      }
    }

    final startedAt = sorted.first.timestampUtc.toUtc();
    final endedAt = sorted.last.timestampUtc.toUtc();
    final elapsedSec = math.max(1, endedAt.difference(startedAt).inSeconds);
    final finalDistanceM =
        (distanceOverrideM != null && distanceOverrideM > 0)
            ? distanceOverrideM
            : computedDistanceM;
    var finalMovingSec = (movingSecondsOverride != null && movingSecondsOverride > 0)
        ? movingSecondsOverride
        : (computedMovingMs / 1000.0).round();
    if (finalMovingSec <= 0) {
      finalMovingSec = elapsedSec > 1 ? elapsedSec : math.max(60, (finalDistanceM / 1.4).round());
    }

    final finalGainM = (gainOverrideM != null && gainOverrideM >= 0) ? gainOverrideM : gainM;
    final finalLossM = (lossOverrideM != null && lossOverrideM >= 0) ? lossOverrideM : lossM;

    final activityType = _inferActivityType(
      sportHint: sportHint,
      title: title,
      distanceM: finalDistanceM,
      movingSeconds: finalMovingSec,
      elevationGainM: finalGainM,
    );
    final isJogging = activityType == TrackingSession.activityJogging;
    final avgGrade = finalDistanceM > 0 ? (finalGainM / finalDistanceM * 100.0) : 0.0;
    final kcal = (caloriesOverride != null && caloriesOverride > 0)
        ? caloriesOverride
        : estimateKcal(
            weightKg: kDefaultWeightKg,
            movingTime: Duration(seconds: finalMovingSec),
            avgGradePercent: avgGrade,
          );

    final fingerprint = _fnv1aHex(
      '${format.name}|${startedAt.toIso8601String()}|${finalDistanceM.round()}|${sorted.length}|$title',
    );
    final externalKey = 'strava_file_$fingerprint';
    final sessionId = 'strava_${fingerprint}_${(nowUtc ?? DateTime.now().toUtc()).millisecondsSinceEpoch}';

    final session = TrackingSession(
      id: sessionId,
      startedAtUtc: startedAt,
      endedAtUtc: endedAt.isAfter(startedAt) ? endedAt : startedAt.add(Duration(seconds: finalMovingSec)),
      distanceM: finalDistanceM,
      movingSeconds: finalMovingSec,
      elevationGainM: finalGainM,
      elevationLossM: finalLossM,
      status: TrackingSessionStatus.completed,
      reachedSummit: false,
      mountainName: isJogging ? null : null,
      trailName: title,
      activityType: activityType,
      source: TrackingSession.sourceStrava,
      ownerUserId: ownerUserId,
      localUuid: externalKey,
      syncStatus: TrackingSession.syncStatusPending,
      maxElevationM: isJogging ? null : maxEle,
      caloriesKcal: double.parse(kcal.toStringAsFixed(1)),
      steps: estimateStepsFromDistance(distanceM: finalDistanceM),
      leaderboardEligible: false,
    );

    return StravaParsedActivity(
      session: session,
      points: List<TrackPoint>.unmodifiable(sorted),
      externalKey: externalKey,
      sourceFormat: format,
      title: title,
    );
  }

  static String _inferActivityType({
    required String? sportHint,
    required String title,
    required double distanceM,
    required int movingSeconds,
    required double elevationGainM,
  }) {
    final hint = '${sportHint ?? ''} $title'.toLowerCase();
    if (hint.contains('run') ||
        hint.contains('jog') ||
        hint.contains('lari')) {
      return TrackingSession.activityJogging;
    }
    if (hint.contains('hik') ||
        hint.contains('mount') ||
        hint.contains('trail') ||
        hint.contains('gunung') ||
        hint.contains('daki') ||
        elevationGainM >= 350) {
      return TrackingSession.activityHiking;
    }
    final avgPace = PaceEstimator.computeAveragePaceSecPerKm(
      distanceM: distanceM,
      movingSeconds: movingSeconds,
    );
    if (avgPace != null && avgPace <= 540) {
      return TrackingSession.activityJogging;
    }
    return TrackingSession.activityHiking;
  }

  static String? _cleanTitle(String? raw) {
    final t = raw?.trim();
    if (t == null || t.isEmpty) return null;
    return t.length > 120 ? t.substring(0, 120) : t;
  }

  static String _titleFromFileName(String fileName) {
    final slash = math.max(fileName.lastIndexOf('/'), fileName.lastIndexOf('\\'));
    final base = slash >= 0 ? fileName.substring(slash + 1) : fileName;
    final stem = base
        .replaceFirst(RegExp(r'\.(gpx|tcx|fit)$', caseSensitive: false), '')
        .replaceAll('_', ' ')
        .trim();
    return stem.isEmpty ? 'Aktivitas Strava' : stem;
  }

  static String _fnv1aHex(String input) {
    var hash = 0x811c9dc5;
    for (final unit in utf8.encode(input)) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    final hash2 = input.length * 2654435761 & 0xFFFFFFFF;
    return '${hash.toRadixString(16).padLeft(8, '0')}${hash2.toRadixString(16).padLeft(8, '0')}';
  }
}

class _FitFieldDef {
  const _FitFieldDef(this.num, this.size, this.baseType);
  final int num;
  final int size;
  final int baseType;
}

class _FitMsgDef {
  const _FitMsgDef({
    required this.globalMsgNum,
    required this.endian,
    required this.fields,
    required this.devBytes,
    required this.totalDataBytes,
  });

  final int globalMsgNum;
  final Endian endian;
  final List<_FitFieldDef> fields;
  final int devBytes;
  final int totalDataBytes;
}

class _FitDecodedData {
  const _FitDecodedData({
    this.timestamp,
    this.point,
    this.sportHint,
    this.sessionDistanceM,
    this.sessionMovingSec,
    this.sessionAscentM,
    this.sessionDescentM,
    this.sessionCalories,
  });

  final int? timestamp;
  final TrackPoint? point;
  final String? sportHint;
  final double? sessionDistanceM;
  final int? sessionMovingSec;
  final double? sessionAscentM;
  final double? sessionDescentM;
  final double? sessionCalories;
}
