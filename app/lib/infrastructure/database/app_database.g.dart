// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'app_database.dart';

// ignore_for_file: type=lint
class $SessionsTable extends Sessions
    with TableInfo<$SessionsTable, SessionRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SessionsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
      'id', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _startedAtUtcMeta =
      const VerificationMeta('startedAtUtc');
  @override
  late final GeneratedColumn<DateTime> startedAtUtc = GeneratedColumn<DateTime>(
      'started_at_utc', aliasedName, false,
      type: DriftSqlType.dateTime, requiredDuringInsert: true);
  static const VerificationMeta _endedAtUtcMeta =
      const VerificationMeta('endedAtUtc');
  @override
  late final GeneratedColumn<DateTime> endedAtUtc = GeneratedColumn<DateTime>(
      'ended_at_utc', aliasedName, true,
      type: DriftSqlType.dateTime, requiredDuringInsert: false);
  static const VerificationMeta _groupIdMeta =
      const VerificationMeta('groupId');
  @override
  late final GeneratedColumn<String> groupId = GeneratedColumn<String>(
      'group_id', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _trailIdMeta =
      const VerificationMeta('trailId');
  @override
  late final GeneratedColumn<String> trailId = GeneratedColumn<String>(
      'trail_id', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _distanceMMeta =
      const VerificationMeta('distanceM');
  @override
  late final GeneratedColumn<double> distanceM = GeneratedColumn<double>(
      'distance_m', aliasedName, false,
      type: DriftSqlType.double,
      requiredDuringInsert: false,
      defaultValue: const Constant(0.0));
  static const VerificationMeta _movingSecondsMeta =
      const VerificationMeta('movingSeconds');
  @override
  late final GeneratedColumn<int> movingSeconds = GeneratedColumn<int>(
      'moving_seconds', aliasedName, false,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultValue: const Constant(0));
  static const VerificationMeta _elevationGainMMeta =
      const VerificationMeta('elevationGainM');
  @override
  late final GeneratedColumn<double> elevationGainM = GeneratedColumn<double>(
      'elevation_gain_m', aliasedName, false,
      type: DriftSqlType.double,
      requiredDuringInsert: false,
      defaultValue: const Constant(0.0));
  static const VerificationMeta _elevationLossMMeta =
      const VerificationMeta('elevationLossM');
  @override
  late final GeneratedColumn<double> elevationLossM = GeneratedColumn<double>(
      'elevation_loss_m', aliasedName, false,
      type: DriftSqlType.double,
      requiredDuringInsert: false,
      defaultValue: const Constant(0.0));
  static const VerificationMeta _statusMeta = const VerificationMeta('status');
  @override
  late final GeneratedColumn<String> status = GeneratedColumn<String>(
      'status', aliasedName, false,
      type: DriftSqlType.string,
      requiredDuringInsert: false,
      defaultValue: const Constant('active'));
  @override
  List<GeneratedColumn> get $columns => [
        id,
        startedAtUtc,
        endedAtUtc,
        groupId,
        trailId,
        distanceM,
        movingSeconds,
        elevationGainM,
        elevationLossM,
        status
      ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'sessions';
  @override
  VerificationContext validateIntegrity(Insertable<SessionRow> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('started_at_utc')) {
      context.handle(
          _startedAtUtcMeta,
          startedAtUtc.isAcceptableOrUnknown(
              data['started_at_utc']!, _startedAtUtcMeta));
    } else if (isInserting) {
      context.missing(_startedAtUtcMeta);
    }
    if (data.containsKey('ended_at_utc')) {
      context.handle(
          _endedAtUtcMeta,
          endedAtUtc.isAcceptableOrUnknown(
              data['ended_at_utc']!, _endedAtUtcMeta));
    }
    if (data.containsKey('group_id')) {
      context.handle(_groupIdMeta,
          groupId.isAcceptableOrUnknown(data['group_id']!, _groupIdMeta));
    }
    if (data.containsKey('trail_id')) {
      context.handle(_trailIdMeta,
          trailId.isAcceptableOrUnknown(data['trail_id']!, _trailIdMeta));
    }
    if (data.containsKey('distance_m')) {
      context.handle(_distanceMMeta,
          distanceM.isAcceptableOrUnknown(data['distance_m']!, _distanceMMeta));
    }
    if (data.containsKey('moving_seconds')) {
      context.handle(
          _movingSecondsMeta,
          movingSeconds.isAcceptableOrUnknown(
              data['moving_seconds']!, _movingSecondsMeta));
    }
    if (data.containsKey('elevation_gain_m')) {
      context.handle(
          _elevationGainMMeta,
          elevationGainM.isAcceptableOrUnknown(
              data['elevation_gain_m']!, _elevationGainMMeta));
    }
    if (data.containsKey('elevation_loss_m')) {
      context.handle(
          _elevationLossMMeta,
          elevationLossM.isAcceptableOrUnknown(
              data['elevation_loss_m']!, _elevationLossMMeta));
    }
    if (data.containsKey('status')) {
      context.handle(_statusMeta,
          status.isAcceptableOrUnknown(data['status']!, _statusMeta));
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  SessionRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SessionRow(
      id: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}id'])!,
      startedAtUtc: attachedDatabase.typeMapping.read(
          DriftSqlType.dateTime, data['${effectivePrefix}started_at_utc'])!,
      endedAtUtc: attachedDatabase.typeMapping
          .read(DriftSqlType.dateTime, data['${effectivePrefix}ended_at_utc']),
      groupId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}group_id']),
      trailId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}trail_id']),
      distanceM: attachedDatabase.typeMapping
          .read(DriftSqlType.double, data['${effectivePrefix}distance_m'])!,
      movingSeconds: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}moving_seconds'])!,
      elevationGainM: attachedDatabase.typeMapping.read(
          DriftSqlType.double, data['${effectivePrefix}elevation_gain_m'])!,
      elevationLossM: attachedDatabase.typeMapping.read(
          DriftSqlType.double, data['${effectivePrefix}elevation_loss_m'])!,
      status: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}status'])!,
    );
  }

  @override
  $SessionsTable createAlias(String alias) {
    return $SessionsTable(attachedDatabase, alias);
  }
}

class SessionRow extends DataClass implements Insertable<SessionRow> {
  final String id;
  final DateTime startedAtUtc;
  final DateTime? endedAtUtc;
  final String? groupId;
  final String? trailId;
  final double distanceM;
  final int movingSeconds;
  final double elevationGainM;
  final double elevationLossM;
  final String status;
  const SessionRow(
      {required this.id,
      required this.startedAtUtc,
      this.endedAtUtc,
      this.groupId,
      this.trailId,
      required this.distanceM,
      required this.movingSeconds,
      required this.elevationGainM,
      required this.elevationLossM,
      required this.status});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['started_at_utc'] = Variable<DateTime>(startedAtUtc);
    if (!nullToAbsent || endedAtUtc != null) {
      map['ended_at_utc'] = Variable<DateTime>(endedAtUtc);
    }
    if (!nullToAbsent || groupId != null) {
      map['group_id'] = Variable<String>(groupId);
    }
    if (!nullToAbsent || trailId != null) {
      map['trail_id'] = Variable<String>(trailId);
    }
    map['distance_m'] = Variable<double>(distanceM);
    map['moving_seconds'] = Variable<int>(movingSeconds);
    map['elevation_gain_m'] = Variable<double>(elevationGainM);
    map['elevation_loss_m'] = Variable<double>(elevationLossM);
    map['status'] = Variable<String>(status);
    return map;
  }

  SessionsCompanion toCompanion(bool nullToAbsent) {
    return SessionsCompanion(
      id: Value(id),
      startedAtUtc: Value(startedAtUtc),
      endedAtUtc: endedAtUtc == null && nullToAbsent
          ? const Value.absent()
          : Value(endedAtUtc),
      groupId: groupId == null && nullToAbsent
          ? const Value.absent()
          : Value(groupId),
      trailId: trailId == null && nullToAbsent
          ? const Value.absent()
          : Value(trailId),
      distanceM: Value(distanceM),
      movingSeconds: Value(movingSeconds),
      elevationGainM: Value(elevationGainM),
      elevationLossM: Value(elevationLossM),
      status: Value(status),
    );
  }

  factory SessionRow.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SessionRow(
      id: serializer.fromJson<String>(json['id']),
      startedAtUtc: serializer.fromJson<DateTime>(json['startedAtUtc']),
      endedAtUtc: serializer.fromJson<DateTime?>(json['endedAtUtc']),
      groupId: serializer.fromJson<String?>(json['groupId']),
      trailId: serializer.fromJson<String?>(json['trailId']),
      distanceM: serializer.fromJson<double>(json['distanceM']),
      movingSeconds: serializer.fromJson<int>(json['movingSeconds']),
      elevationGainM: serializer.fromJson<double>(json['elevationGainM']),
      elevationLossM: serializer.fromJson<double>(json['elevationLossM']),
      status: serializer.fromJson<String>(json['status']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'startedAtUtc': serializer.toJson<DateTime>(startedAtUtc),
      'endedAtUtc': serializer.toJson<DateTime?>(endedAtUtc),
      'groupId': serializer.toJson<String?>(groupId),
      'trailId': serializer.toJson<String?>(trailId),
      'distanceM': serializer.toJson<double>(distanceM),
      'movingSeconds': serializer.toJson<int>(movingSeconds),
      'elevationGainM': serializer.toJson<double>(elevationGainM),
      'elevationLossM': serializer.toJson<double>(elevationLossM),
      'status': serializer.toJson<String>(status),
    };
  }

  SessionRow copyWith(
          {String? id,
          DateTime? startedAtUtc,
          Value<DateTime?> endedAtUtc = const Value.absent(),
          Value<String?> groupId = const Value.absent(),
          Value<String?> trailId = const Value.absent(),
          double? distanceM,
          int? movingSeconds,
          double? elevationGainM,
          double? elevationLossM,
          String? status}) =>
      SessionRow(
        id: id ?? this.id,
        startedAtUtc: startedAtUtc ?? this.startedAtUtc,
        endedAtUtc: endedAtUtc.present ? endedAtUtc.value : this.endedAtUtc,
        groupId: groupId.present ? groupId.value : this.groupId,
        trailId: trailId.present ? trailId.value : this.trailId,
        distanceM: distanceM ?? this.distanceM,
        movingSeconds: movingSeconds ?? this.movingSeconds,
        elevationGainM: elevationGainM ?? this.elevationGainM,
        elevationLossM: elevationLossM ?? this.elevationLossM,
        status: status ?? this.status,
      );
  SessionRow copyWithCompanion(SessionsCompanion data) {
    return SessionRow(
      id: data.id.present ? data.id.value : this.id,
      startedAtUtc: data.startedAtUtc.present
          ? data.startedAtUtc.value
          : this.startedAtUtc,
      endedAtUtc:
          data.endedAtUtc.present ? data.endedAtUtc.value : this.endedAtUtc,
      groupId: data.groupId.present ? data.groupId.value : this.groupId,
      trailId: data.trailId.present ? data.trailId.value : this.trailId,
      distanceM: data.distanceM.present ? data.distanceM.value : this.distanceM,
      movingSeconds: data.movingSeconds.present
          ? data.movingSeconds.value
          : this.movingSeconds,
      elevationGainM: data.elevationGainM.present
          ? data.elevationGainM.value
          : this.elevationGainM,
      elevationLossM: data.elevationLossM.present
          ? data.elevationLossM.value
          : this.elevationLossM,
      status: data.status.present ? data.status.value : this.status,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SessionRow(')
          ..write('id: $id, ')
          ..write('startedAtUtc: $startedAtUtc, ')
          ..write('endedAtUtc: $endedAtUtc, ')
          ..write('groupId: $groupId, ')
          ..write('trailId: $trailId, ')
          ..write('distanceM: $distanceM, ')
          ..write('movingSeconds: $movingSeconds, ')
          ..write('elevationGainM: $elevationGainM, ')
          ..write('elevationLossM: $elevationLossM, ')
          ..write('status: $status')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
      id,
      startedAtUtc,
      endedAtUtc,
      groupId,
      trailId,
      distanceM,
      movingSeconds,
      elevationGainM,
      elevationLossM,
      status);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SessionRow &&
          other.id == this.id &&
          other.startedAtUtc == this.startedAtUtc &&
          other.endedAtUtc == this.endedAtUtc &&
          other.groupId == this.groupId &&
          other.trailId == this.trailId &&
          other.distanceM == this.distanceM &&
          other.movingSeconds == this.movingSeconds &&
          other.elevationGainM == this.elevationGainM &&
          other.elevationLossM == this.elevationLossM &&
          other.status == this.status);
}

class SessionsCompanion extends UpdateCompanion<SessionRow> {
  final Value<String> id;
  final Value<DateTime> startedAtUtc;
  final Value<DateTime?> endedAtUtc;
  final Value<String?> groupId;
  final Value<String?> trailId;
  final Value<double> distanceM;
  final Value<int> movingSeconds;
  final Value<double> elevationGainM;
  final Value<double> elevationLossM;
  final Value<String> status;
  final Value<int> rowid;
  const SessionsCompanion({
    this.id = const Value.absent(),
    this.startedAtUtc = const Value.absent(),
    this.endedAtUtc = const Value.absent(),
    this.groupId = const Value.absent(),
    this.trailId = const Value.absent(),
    this.distanceM = const Value.absent(),
    this.movingSeconds = const Value.absent(),
    this.elevationGainM = const Value.absent(),
    this.elevationLossM = const Value.absent(),
    this.status = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SessionsCompanion.insert({
    required String id,
    required DateTime startedAtUtc,
    this.endedAtUtc = const Value.absent(),
    this.groupId = const Value.absent(),
    this.trailId = const Value.absent(),
    this.distanceM = const Value.absent(),
    this.movingSeconds = const Value.absent(),
    this.elevationGainM = const Value.absent(),
    this.elevationLossM = const Value.absent(),
    this.status = const Value.absent(),
    this.rowid = const Value.absent(),
  })  : id = Value(id),
        startedAtUtc = Value(startedAtUtc);
  static Insertable<SessionRow> custom({
    Expression<String>? id,
    Expression<DateTime>? startedAtUtc,
    Expression<DateTime>? endedAtUtc,
    Expression<String>? groupId,
    Expression<String>? trailId,
    Expression<double>? distanceM,
    Expression<int>? movingSeconds,
    Expression<double>? elevationGainM,
    Expression<double>? elevationLossM,
    Expression<String>? status,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (startedAtUtc != null) 'started_at_utc': startedAtUtc,
      if (endedAtUtc != null) 'ended_at_utc': endedAtUtc,
      if (groupId != null) 'group_id': groupId,
      if (trailId != null) 'trail_id': trailId,
      if (distanceM != null) 'distance_m': distanceM,
      if (movingSeconds != null) 'moving_seconds': movingSeconds,
      if (elevationGainM != null) 'elevation_gain_m': elevationGainM,
      if (elevationLossM != null) 'elevation_loss_m': elevationLossM,
      if (status != null) 'status': status,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SessionsCompanion copyWith(
      {Value<String>? id,
      Value<DateTime>? startedAtUtc,
      Value<DateTime?>? endedAtUtc,
      Value<String?>? groupId,
      Value<String?>? trailId,
      Value<double>? distanceM,
      Value<int>? movingSeconds,
      Value<double>? elevationGainM,
      Value<double>? elevationLossM,
      Value<String>? status,
      Value<int>? rowid}) {
    return SessionsCompanion(
      id: id ?? this.id,
      startedAtUtc: startedAtUtc ?? this.startedAtUtc,
      endedAtUtc: endedAtUtc ?? this.endedAtUtc,
      groupId: groupId ?? this.groupId,
      trailId: trailId ?? this.trailId,
      distanceM: distanceM ?? this.distanceM,
      movingSeconds: movingSeconds ?? this.movingSeconds,
      elevationGainM: elevationGainM ?? this.elevationGainM,
      elevationLossM: elevationLossM ?? this.elevationLossM,
      status: status ?? this.status,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (startedAtUtc.present) {
      map['started_at_utc'] = Variable<DateTime>(startedAtUtc.value);
    }
    if (endedAtUtc.present) {
      map['ended_at_utc'] = Variable<DateTime>(endedAtUtc.value);
    }
    if (groupId.present) {
      map['group_id'] = Variable<String>(groupId.value);
    }
    if (trailId.present) {
      map['trail_id'] = Variable<String>(trailId.value);
    }
    if (distanceM.present) {
      map['distance_m'] = Variable<double>(distanceM.value);
    }
    if (movingSeconds.present) {
      map['moving_seconds'] = Variable<int>(movingSeconds.value);
    }
    if (elevationGainM.present) {
      map['elevation_gain_m'] = Variable<double>(elevationGainM.value);
    }
    if (elevationLossM.present) {
      map['elevation_loss_m'] = Variable<double>(elevationLossM.value);
    }
    if (status.present) {
      map['status'] = Variable<String>(status.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SessionsCompanion(')
          ..write('id: $id, ')
          ..write('startedAtUtc: $startedAtUtc, ')
          ..write('endedAtUtc: $endedAtUtc, ')
          ..write('groupId: $groupId, ')
          ..write('trailId: $trailId, ')
          ..write('distanceM: $distanceM, ')
          ..write('movingSeconds: $movingSeconds, ')
          ..write('elevationGainM: $elevationGainM, ')
          ..write('elevationLossM: $elevationLossM, ')
          ..write('status: $status, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $TrackPointsTable extends TrackPoints
    with TableInfo<$TrackPointsTable, TrackPointRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $TrackPointsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
      'id', aliasedName, false,
      hasAutoIncrement: true,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultConstraints:
          GeneratedColumn.constraintIsAlways('PRIMARY KEY AUTOINCREMENT'));
  static const VerificationMeta _sessionIdMeta =
      const VerificationMeta('sessionId');
  @override
  late final GeneratedColumn<String> sessionId = GeneratedColumn<String>(
      'session_id', aliasedName, false,
      type: DriftSqlType.string,
      requiredDuringInsert: true,
      defaultConstraints: GeneratedColumn.constraintIsAlways(
          'REFERENCES sessions (id) ON DELETE CASCADE'));
  static const VerificationMeta _latMeta = const VerificationMeta('lat');
  @override
  late final GeneratedColumn<double> lat = GeneratedColumn<double>(
      'lat', aliasedName, false,
      type: DriftSqlType.double, requiredDuringInsert: true);
  static const VerificationMeta _lonMeta = const VerificationMeta('lon');
  @override
  late final GeneratedColumn<double> lon = GeneratedColumn<double>(
      'lon', aliasedName, false,
      type: DriftSqlType.double, requiredDuringInsert: true);
  static const VerificationMeta _altitudeMMeta =
      const VerificationMeta('altitudeM');
  @override
  late final GeneratedColumn<double> altitudeM = GeneratedColumn<double>(
      'altitude_m', aliasedName, true,
      type: DriftSqlType.double, requiredDuringInsert: false);
  static const VerificationMeta _accuracyMMeta =
      const VerificationMeta('accuracyM');
  @override
  late final GeneratedColumn<double> accuracyM = GeneratedColumn<double>(
      'accuracy_m', aliasedName, false,
      type: DriftSqlType.double, requiredDuringInsert: true);
  static const VerificationMeta _speedMpsMeta =
      const VerificationMeta('speedMps');
  @override
  late final GeneratedColumn<double> speedMps = GeneratedColumn<double>(
      'speed_mps', aliasedName, true,
      type: DriftSqlType.double, requiredDuringInsert: false);
  static const VerificationMeta _recordedAtUtcMeta =
      const VerificationMeta('recordedAtUtc');
  @override
  late final GeneratedColumn<DateTime> recordedAtUtc =
      GeneratedColumn<DateTime>('recorded_at_utc', aliasedName, false,
          type: DriftSqlType.dateTime, requiredDuringInsert: true);
  @override
  List<GeneratedColumn> get $columns =>
      [id, sessionId, lat, lon, altitudeM, accuracyM, speedMps, recordedAtUtc];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'track_points';
  @override
  VerificationContext validateIntegrity(Insertable<TrackPointRow> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('session_id')) {
      context.handle(_sessionIdMeta,
          sessionId.isAcceptableOrUnknown(data['session_id']!, _sessionIdMeta));
    } else if (isInserting) {
      context.missing(_sessionIdMeta);
    }
    if (data.containsKey('lat')) {
      context.handle(
          _latMeta, lat.isAcceptableOrUnknown(data['lat']!, _latMeta));
    } else if (isInserting) {
      context.missing(_latMeta);
    }
    if (data.containsKey('lon')) {
      context.handle(
          _lonMeta, lon.isAcceptableOrUnknown(data['lon']!, _lonMeta));
    } else if (isInserting) {
      context.missing(_lonMeta);
    }
    if (data.containsKey('altitude_m')) {
      context.handle(_altitudeMMeta,
          altitudeM.isAcceptableOrUnknown(data['altitude_m']!, _altitudeMMeta));
    }
    if (data.containsKey('accuracy_m')) {
      context.handle(_accuracyMMeta,
          accuracyM.isAcceptableOrUnknown(data['accuracy_m']!, _accuracyMMeta));
    } else if (isInserting) {
      context.missing(_accuracyMMeta);
    }
    if (data.containsKey('speed_mps')) {
      context.handle(_speedMpsMeta,
          speedMps.isAcceptableOrUnknown(data['speed_mps']!, _speedMpsMeta));
    }
    if (data.containsKey('recorded_at_utc')) {
      context.handle(
          _recordedAtUtcMeta,
          recordedAtUtc.isAcceptableOrUnknown(
              data['recorded_at_utc']!, _recordedAtUtcMeta));
    } else if (isInserting) {
      context.missing(_recordedAtUtcMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  TrackPointRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return TrackPointRow(
      id: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}id'])!,
      sessionId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}session_id'])!,
      lat: attachedDatabase.typeMapping
          .read(DriftSqlType.double, data['${effectivePrefix}lat'])!,
      lon: attachedDatabase.typeMapping
          .read(DriftSqlType.double, data['${effectivePrefix}lon'])!,
      altitudeM: attachedDatabase.typeMapping
          .read(DriftSqlType.double, data['${effectivePrefix}altitude_m']),
      accuracyM: attachedDatabase.typeMapping
          .read(DriftSqlType.double, data['${effectivePrefix}accuracy_m'])!,
      speedMps: attachedDatabase.typeMapping
          .read(DriftSqlType.double, data['${effectivePrefix}speed_mps']),
      recordedAtUtc: attachedDatabase.typeMapping.read(
          DriftSqlType.dateTime, data['${effectivePrefix}recorded_at_utc'])!,
    );
  }

  @override
  $TrackPointsTable createAlias(String alias) {
    return $TrackPointsTable(attachedDatabase, alias);
  }
}

class TrackPointRow extends DataClass implements Insertable<TrackPointRow> {
  final int id;
  final String sessionId;
  final double lat;
  final double lon;
  final double? altitudeM;
  final double accuracyM;
  final double? speedMps;
  final DateTime recordedAtUtc;
  const TrackPointRow(
      {required this.id,
      required this.sessionId,
      required this.lat,
      required this.lon,
      this.altitudeM,
      required this.accuracyM,
      this.speedMps,
      required this.recordedAtUtc});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['session_id'] = Variable<String>(sessionId);
    map['lat'] = Variable<double>(lat);
    map['lon'] = Variable<double>(lon);
    if (!nullToAbsent || altitudeM != null) {
      map['altitude_m'] = Variable<double>(altitudeM);
    }
    map['accuracy_m'] = Variable<double>(accuracyM);
    if (!nullToAbsent || speedMps != null) {
      map['speed_mps'] = Variable<double>(speedMps);
    }
    map['recorded_at_utc'] = Variable<DateTime>(recordedAtUtc);
    return map;
  }

  TrackPointsCompanion toCompanion(bool nullToAbsent) {
    return TrackPointsCompanion(
      id: Value(id),
      sessionId: Value(sessionId),
      lat: Value(lat),
      lon: Value(lon),
      altitudeM: altitudeM == null && nullToAbsent
          ? const Value.absent()
          : Value(altitudeM),
      accuracyM: Value(accuracyM),
      speedMps: speedMps == null && nullToAbsent
          ? const Value.absent()
          : Value(speedMps),
      recordedAtUtc: Value(recordedAtUtc),
    );
  }

  factory TrackPointRow.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return TrackPointRow(
      id: serializer.fromJson<int>(json['id']),
      sessionId: serializer.fromJson<String>(json['sessionId']),
      lat: serializer.fromJson<double>(json['lat']),
      lon: serializer.fromJson<double>(json['lon']),
      altitudeM: serializer.fromJson<double?>(json['altitudeM']),
      accuracyM: serializer.fromJson<double>(json['accuracyM']),
      speedMps: serializer.fromJson<double?>(json['speedMps']),
      recordedAtUtc: serializer.fromJson<DateTime>(json['recordedAtUtc']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'sessionId': serializer.toJson<String>(sessionId),
      'lat': serializer.toJson<double>(lat),
      'lon': serializer.toJson<double>(lon),
      'altitudeM': serializer.toJson<double?>(altitudeM),
      'accuracyM': serializer.toJson<double>(accuracyM),
      'speedMps': serializer.toJson<double?>(speedMps),
      'recordedAtUtc': serializer.toJson<DateTime>(recordedAtUtc),
    };
  }

  TrackPointRow copyWith(
          {int? id,
          String? sessionId,
          double? lat,
          double? lon,
          Value<double?> altitudeM = const Value.absent(),
          double? accuracyM,
          Value<double?> speedMps = const Value.absent(),
          DateTime? recordedAtUtc}) =>
      TrackPointRow(
        id: id ?? this.id,
        sessionId: sessionId ?? this.sessionId,
        lat: lat ?? this.lat,
        lon: lon ?? this.lon,
        altitudeM: altitudeM.present ? altitudeM.value : this.altitudeM,
        accuracyM: accuracyM ?? this.accuracyM,
        speedMps: speedMps.present ? speedMps.value : this.speedMps,
        recordedAtUtc: recordedAtUtc ?? this.recordedAtUtc,
      );
  TrackPointRow copyWithCompanion(TrackPointsCompanion data) {
    return TrackPointRow(
      id: data.id.present ? data.id.value : this.id,
      sessionId: data.sessionId.present ? data.sessionId.value : this.sessionId,
      lat: data.lat.present ? data.lat.value : this.lat,
      lon: data.lon.present ? data.lon.value : this.lon,
      altitudeM: data.altitudeM.present ? data.altitudeM.value : this.altitudeM,
      accuracyM: data.accuracyM.present ? data.accuracyM.value : this.accuracyM,
      speedMps: data.speedMps.present ? data.speedMps.value : this.speedMps,
      recordedAtUtc: data.recordedAtUtc.present
          ? data.recordedAtUtc.value
          : this.recordedAtUtc,
    );
  }

  @override
  String toString() {
    return (StringBuffer('TrackPointRow(')
          ..write('id: $id, ')
          ..write('sessionId: $sessionId, ')
          ..write('lat: $lat, ')
          ..write('lon: $lon, ')
          ..write('altitudeM: $altitudeM, ')
          ..write('accuracyM: $accuracyM, ')
          ..write('speedMps: $speedMps, ')
          ..write('recordedAtUtc: $recordedAtUtc')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
      id, sessionId, lat, lon, altitudeM, accuracyM, speedMps, recordedAtUtc);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is TrackPointRow &&
          other.id == this.id &&
          other.sessionId == this.sessionId &&
          other.lat == this.lat &&
          other.lon == this.lon &&
          other.altitudeM == this.altitudeM &&
          other.accuracyM == this.accuracyM &&
          other.speedMps == this.speedMps &&
          other.recordedAtUtc == this.recordedAtUtc);
}

class TrackPointsCompanion extends UpdateCompanion<TrackPointRow> {
  final Value<int> id;
  final Value<String> sessionId;
  final Value<double> lat;
  final Value<double> lon;
  final Value<double?> altitudeM;
  final Value<double> accuracyM;
  final Value<double?> speedMps;
  final Value<DateTime> recordedAtUtc;
  const TrackPointsCompanion({
    this.id = const Value.absent(),
    this.sessionId = const Value.absent(),
    this.lat = const Value.absent(),
    this.lon = const Value.absent(),
    this.altitudeM = const Value.absent(),
    this.accuracyM = const Value.absent(),
    this.speedMps = const Value.absent(),
    this.recordedAtUtc = const Value.absent(),
  });
  TrackPointsCompanion.insert({
    this.id = const Value.absent(),
    required String sessionId,
    required double lat,
    required double lon,
    this.altitudeM = const Value.absent(),
    required double accuracyM,
    this.speedMps = const Value.absent(),
    required DateTime recordedAtUtc,
  })  : sessionId = Value(sessionId),
        lat = Value(lat),
        lon = Value(lon),
        accuracyM = Value(accuracyM),
        recordedAtUtc = Value(recordedAtUtc);
  static Insertable<TrackPointRow> custom({
    Expression<int>? id,
    Expression<String>? sessionId,
    Expression<double>? lat,
    Expression<double>? lon,
    Expression<double>? altitudeM,
    Expression<double>? accuracyM,
    Expression<double>? speedMps,
    Expression<DateTime>? recordedAtUtc,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (sessionId != null) 'session_id': sessionId,
      if (lat != null) 'lat': lat,
      if (lon != null) 'lon': lon,
      if (altitudeM != null) 'altitude_m': altitudeM,
      if (accuracyM != null) 'accuracy_m': accuracyM,
      if (speedMps != null) 'speed_mps': speedMps,
      if (recordedAtUtc != null) 'recorded_at_utc': recordedAtUtc,
    });
  }

  TrackPointsCompanion copyWith(
      {Value<int>? id,
      Value<String>? sessionId,
      Value<double>? lat,
      Value<double>? lon,
      Value<double?>? altitudeM,
      Value<double>? accuracyM,
      Value<double?>? speedMps,
      Value<DateTime>? recordedAtUtc}) {
    return TrackPointsCompanion(
      id: id ?? this.id,
      sessionId: sessionId ?? this.sessionId,
      lat: lat ?? this.lat,
      lon: lon ?? this.lon,
      altitudeM: altitudeM ?? this.altitudeM,
      accuracyM: accuracyM ?? this.accuracyM,
      speedMps: speedMps ?? this.speedMps,
      recordedAtUtc: recordedAtUtc ?? this.recordedAtUtc,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (sessionId.present) {
      map['session_id'] = Variable<String>(sessionId.value);
    }
    if (lat.present) {
      map['lat'] = Variable<double>(lat.value);
    }
    if (lon.present) {
      map['lon'] = Variable<double>(lon.value);
    }
    if (altitudeM.present) {
      map['altitude_m'] = Variable<double>(altitudeM.value);
    }
    if (accuracyM.present) {
      map['accuracy_m'] = Variable<double>(accuracyM.value);
    }
    if (speedMps.present) {
      map['speed_mps'] = Variable<double>(speedMps.value);
    }
    if (recordedAtUtc.present) {
      map['recorded_at_utc'] = Variable<DateTime>(recordedAtUtc.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('TrackPointsCompanion(')
          ..write('id: $id, ')
          ..write('sessionId: $sessionId, ')
          ..write('lat: $lat, ')
          ..write('lon: $lon, ')
          ..write('altitudeM: $altitudeM, ')
          ..write('accuracyM: $accuracyM, ')
          ..write('speedMps: $speedMps, ')
          ..write('recordedAtUtc: $recordedAtUtc')
          ..write(')'))
        .toString();
  }
}

class $SosEventsTable extends SosEvents
    with TableInfo<$SosEventsTable, SosEventRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SosEventsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
      'id', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _authorIdMeta =
      const VerificationMeta('authorId');
  @override
  late final GeneratedColumn<String> authorId = GeneratedColumn<String>(
      'author_id', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _groupIdMeta =
      const VerificationMeta('groupId');
  @override
  late final GeneratedColumn<String> groupId = GeneratedColumn<String>(
      'group_id', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _categoryCodeMeta =
      const VerificationMeta('categoryCode');
  @override
  late final GeneratedColumn<int> categoryCode = GeneratedColumn<int>(
      'category_code', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  static const VerificationMeta _latMeta = const VerificationMeta('lat');
  @override
  late final GeneratedColumn<double> lat = GeneratedColumn<double>(
      'lat', aliasedName, false,
      type: DriftSqlType.double, requiredDuringInsert: true);
  static const VerificationMeta _lonMeta = const VerificationMeta('lon');
  @override
  late final GeneratedColumn<double> lon = GeneratedColumn<double>(
      'lon', aliasedName, false,
      type: DriftSqlType.double, requiredDuringInsert: true);
  static const VerificationMeta _accuracyMMeta =
      const VerificationMeta('accuracyM');
  @override
  late final GeneratedColumn<int> accuracyM = GeneratedColumn<int>(
      'accuracy_m', aliasedName, true,
      type: DriftSqlType.int, requiredDuringInsert: false);
  static const VerificationMeta _batteryPercentMeta =
      const VerificationMeta('batteryPercent');
  @override
  late final GeneratedColumn<int> batteryPercent = GeneratedColumn<int>(
      'battery_percent', aliasedName, true,
      type: DriftSqlType.int, requiredDuringInsert: false);
  static const VerificationMeta _createdAtUtcMeta =
      const VerificationMeta('createdAtUtc');
  @override
  late final GeneratedColumn<DateTime> createdAtUtc = GeneratedColumn<DateTime>(
      'created_at_utc', aliasedName, false,
      type: DriftSqlType.dateTime, requiredDuringInsert: true);
  static const VerificationMeta _receivedAtUtcMeta =
      const VerificationMeta('receivedAtUtc');
  @override
  late final GeneratedColumn<DateTime> receivedAtUtc =
      GeneratedColumn<DateTime>('received_at_utc', aliasedName, false,
          type: DriftSqlType.dateTime, requiredDuringInsert: true);
  static const VerificationMeta _statusMeta = const VerificationMeta('status');
  @override
  late final GeneratedColumn<String> status = GeneratedColumn<String>(
      'status', aliasedName, false,
      type: DriftSqlType.string,
      requiredDuringInsert: false,
      defaultValue: const Constant('active'));
  static const VerificationMeta _cancelledAtUtcMeta =
      const VerificationMeta('cancelledAtUtc');
  @override
  late final GeneratedColumn<DateTime> cancelledAtUtc =
      GeneratedColumn<DateTime>('cancelled_at_utc', aliasedName, true,
          type: DriftSqlType.dateTime, requiredDuringInsert: false);
  @override
  List<GeneratedColumn> get $columns => [
        id,
        authorId,
        groupId,
        categoryCode,
        lat,
        lon,
        accuracyM,
        batteryPercent,
        createdAtUtc,
        receivedAtUtc,
        status,
        cancelledAtUtc
      ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'sos_events';
  @override
  VerificationContext validateIntegrity(Insertable<SosEventRow> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('author_id')) {
      context.handle(_authorIdMeta,
          authorId.isAcceptableOrUnknown(data['author_id']!, _authorIdMeta));
    } else if (isInserting) {
      context.missing(_authorIdMeta);
    }
    if (data.containsKey('group_id')) {
      context.handle(_groupIdMeta,
          groupId.isAcceptableOrUnknown(data['group_id']!, _groupIdMeta));
    }
    if (data.containsKey('category_code')) {
      context.handle(
          _categoryCodeMeta,
          categoryCode.isAcceptableOrUnknown(
              data['category_code']!, _categoryCodeMeta));
    } else if (isInserting) {
      context.missing(_categoryCodeMeta);
    }
    if (data.containsKey('lat')) {
      context.handle(
          _latMeta, lat.isAcceptableOrUnknown(data['lat']!, _latMeta));
    } else if (isInserting) {
      context.missing(_latMeta);
    }
    if (data.containsKey('lon')) {
      context.handle(
          _lonMeta, lon.isAcceptableOrUnknown(data['lon']!, _lonMeta));
    } else if (isInserting) {
      context.missing(_lonMeta);
    }
    if (data.containsKey('accuracy_m')) {
      context.handle(_accuracyMMeta,
          accuracyM.isAcceptableOrUnknown(data['accuracy_m']!, _accuracyMMeta));
    }
    if (data.containsKey('battery_percent')) {
      context.handle(
          _batteryPercentMeta,
          batteryPercent.isAcceptableOrUnknown(
              data['battery_percent']!, _batteryPercentMeta));
    }
    if (data.containsKey('created_at_utc')) {
      context.handle(
          _createdAtUtcMeta,
          createdAtUtc.isAcceptableOrUnknown(
              data['created_at_utc']!, _createdAtUtcMeta));
    } else if (isInserting) {
      context.missing(_createdAtUtcMeta);
    }
    if (data.containsKey('received_at_utc')) {
      context.handle(
          _receivedAtUtcMeta,
          receivedAtUtc.isAcceptableOrUnknown(
              data['received_at_utc']!, _receivedAtUtcMeta));
    } else if (isInserting) {
      context.missing(_receivedAtUtcMeta);
    }
    if (data.containsKey('status')) {
      context.handle(_statusMeta,
          status.isAcceptableOrUnknown(data['status']!, _statusMeta));
    }
    if (data.containsKey('cancelled_at_utc')) {
      context.handle(
          _cancelledAtUtcMeta,
          cancelledAtUtc.isAcceptableOrUnknown(
              data['cancelled_at_utc']!, _cancelledAtUtcMeta));
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  SosEventRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SosEventRow(
      id: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}id'])!,
      authorId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}author_id'])!,
      groupId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}group_id']),
      categoryCode: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}category_code'])!,
      lat: attachedDatabase.typeMapping
          .read(DriftSqlType.double, data['${effectivePrefix}lat'])!,
      lon: attachedDatabase.typeMapping
          .read(DriftSqlType.double, data['${effectivePrefix}lon'])!,
      accuracyM: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}accuracy_m']),
      batteryPercent: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}battery_percent']),
      createdAtUtc: attachedDatabase.typeMapping.read(
          DriftSqlType.dateTime, data['${effectivePrefix}created_at_utc'])!,
      receivedAtUtc: attachedDatabase.typeMapping.read(
          DriftSqlType.dateTime, data['${effectivePrefix}received_at_utc'])!,
      status: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}status'])!,
      cancelledAtUtc: attachedDatabase.typeMapping.read(
          DriftSqlType.dateTime, data['${effectivePrefix}cancelled_at_utc']),
    );
  }

  @override
  $SosEventsTable createAlias(String alias) {
    return $SosEventsTable(attachedDatabase, alias);
  }
}

class SosEventRow extends DataClass implements Insertable<SosEventRow> {
  final String id;
  final String authorId;
  final String? groupId;
  final int categoryCode;
  final double lat;
  final double lon;
  final int? accuracyM;
  final int? batteryPercent;
  final DateTime createdAtUtc;
  final DateTime receivedAtUtc;
  final String status;
  final DateTime? cancelledAtUtc;
  const SosEventRow(
      {required this.id,
      required this.authorId,
      this.groupId,
      required this.categoryCode,
      required this.lat,
      required this.lon,
      this.accuracyM,
      this.batteryPercent,
      required this.createdAtUtc,
      required this.receivedAtUtc,
      required this.status,
      this.cancelledAtUtc});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['author_id'] = Variable<String>(authorId);
    if (!nullToAbsent || groupId != null) {
      map['group_id'] = Variable<String>(groupId);
    }
    map['category_code'] = Variable<int>(categoryCode);
    map['lat'] = Variable<double>(lat);
    map['lon'] = Variable<double>(lon);
    if (!nullToAbsent || accuracyM != null) {
      map['accuracy_m'] = Variable<int>(accuracyM);
    }
    if (!nullToAbsent || batteryPercent != null) {
      map['battery_percent'] = Variable<int>(batteryPercent);
    }
    map['created_at_utc'] = Variable<DateTime>(createdAtUtc);
    map['received_at_utc'] = Variable<DateTime>(receivedAtUtc);
    map['status'] = Variable<String>(status);
    if (!nullToAbsent || cancelledAtUtc != null) {
      map['cancelled_at_utc'] = Variable<DateTime>(cancelledAtUtc);
    }
    return map;
  }

  SosEventsCompanion toCompanion(bool nullToAbsent) {
    return SosEventsCompanion(
      id: Value(id),
      authorId: Value(authorId),
      groupId: groupId == null && nullToAbsent
          ? const Value.absent()
          : Value(groupId),
      categoryCode: Value(categoryCode),
      lat: Value(lat),
      lon: Value(lon),
      accuracyM: accuracyM == null && nullToAbsent
          ? const Value.absent()
          : Value(accuracyM),
      batteryPercent: batteryPercent == null && nullToAbsent
          ? const Value.absent()
          : Value(batteryPercent),
      createdAtUtc: Value(createdAtUtc),
      receivedAtUtc: Value(receivedAtUtc),
      status: Value(status),
      cancelledAtUtc: cancelledAtUtc == null && nullToAbsent
          ? const Value.absent()
          : Value(cancelledAtUtc),
    );
  }

  factory SosEventRow.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SosEventRow(
      id: serializer.fromJson<String>(json['id']),
      authorId: serializer.fromJson<String>(json['authorId']),
      groupId: serializer.fromJson<String?>(json['groupId']),
      categoryCode: serializer.fromJson<int>(json['categoryCode']),
      lat: serializer.fromJson<double>(json['lat']),
      lon: serializer.fromJson<double>(json['lon']),
      accuracyM: serializer.fromJson<int?>(json['accuracyM']),
      batteryPercent: serializer.fromJson<int?>(json['batteryPercent']),
      createdAtUtc: serializer.fromJson<DateTime>(json['createdAtUtc']),
      receivedAtUtc: serializer.fromJson<DateTime>(json['receivedAtUtc']),
      status: serializer.fromJson<String>(json['status']),
      cancelledAtUtc: serializer.fromJson<DateTime?>(json['cancelledAtUtc']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'authorId': serializer.toJson<String>(authorId),
      'groupId': serializer.toJson<String?>(groupId),
      'categoryCode': serializer.toJson<int>(categoryCode),
      'lat': serializer.toJson<double>(lat),
      'lon': serializer.toJson<double>(lon),
      'accuracyM': serializer.toJson<int?>(accuracyM),
      'batteryPercent': serializer.toJson<int?>(batteryPercent),
      'createdAtUtc': serializer.toJson<DateTime>(createdAtUtc),
      'receivedAtUtc': serializer.toJson<DateTime>(receivedAtUtc),
      'status': serializer.toJson<String>(status),
      'cancelledAtUtc': serializer.toJson<DateTime?>(cancelledAtUtc),
    };
  }

  SosEventRow copyWith(
          {String? id,
          String? authorId,
          Value<String?> groupId = const Value.absent(),
          int? categoryCode,
          double? lat,
          double? lon,
          Value<int?> accuracyM = const Value.absent(),
          Value<int?> batteryPercent = const Value.absent(),
          DateTime? createdAtUtc,
          DateTime? receivedAtUtc,
          String? status,
          Value<DateTime?> cancelledAtUtc = const Value.absent()}) =>
      SosEventRow(
        id: id ?? this.id,
        authorId: authorId ?? this.authorId,
        groupId: groupId.present ? groupId.value : this.groupId,
        categoryCode: categoryCode ?? this.categoryCode,
        lat: lat ?? this.lat,
        lon: lon ?? this.lon,
        accuracyM: accuracyM.present ? accuracyM.value : this.accuracyM,
        batteryPercent:
            batteryPercent.present ? batteryPercent.value : this.batteryPercent,
        createdAtUtc: createdAtUtc ?? this.createdAtUtc,
        receivedAtUtc: receivedAtUtc ?? this.receivedAtUtc,
        status: status ?? this.status,
        cancelledAtUtc:
            cancelledAtUtc.present ? cancelledAtUtc.value : this.cancelledAtUtc,
      );
  SosEventRow copyWithCompanion(SosEventsCompanion data) {
    return SosEventRow(
      id: data.id.present ? data.id.value : this.id,
      authorId: data.authorId.present ? data.authorId.value : this.authorId,
      groupId: data.groupId.present ? data.groupId.value : this.groupId,
      categoryCode: data.categoryCode.present
          ? data.categoryCode.value
          : this.categoryCode,
      lat: data.lat.present ? data.lat.value : this.lat,
      lon: data.lon.present ? data.lon.value : this.lon,
      accuracyM: data.accuracyM.present ? data.accuracyM.value : this.accuracyM,
      batteryPercent: data.batteryPercent.present
          ? data.batteryPercent.value
          : this.batteryPercent,
      createdAtUtc: data.createdAtUtc.present
          ? data.createdAtUtc.value
          : this.createdAtUtc,
      receivedAtUtc: data.receivedAtUtc.present
          ? data.receivedAtUtc.value
          : this.receivedAtUtc,
      status: data.status.present ? data.status.value : this.status,
      cancelledAtUtc: data.cancelledAtUtc.present
          ? data.cancelledAtUtc.value
          : this.cancelledAtUtc,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SosEventRow(')
          ..write('id: $id, ')
          ..write('authorId: $authorId, ')
          ..write('groupId: $groupId, ')
          ..write('categoryCode: $categoryCode, ')
          ..write('lat: $lat, ')
          ..write('lon: $lon, ')
          ..write('accuracyM: $accuracyM, ')
          ..write('batteryPercent: $batteryPercent, ')
          ..write('createdAtUtc: $createdAtUtc, ')
          ..write('receivedAtUtc: $receivedAtUtc, ')
          ..write('status: $status, ')
          ..write('cancelledAtUtc: $cancelledAtUtc')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
      id,
      authorId,
      groupId,
      categoryCode,
      lat,
      lon,
      accuracyM,
      batteryPercent,
      createdAtUtc,
      receivedAtUtc,
      status,
      cancelledAtUtc);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SosEventRow &&
          other.id == this.id &&
          other.authorId == this.authorId &&
          other.groupId == this.groupId &&
          other.categoryCode == this.categoryCode &&
          other.lat == this.lat &&
          other.lon == this.lon &&
          other.accuracyM == this.accuracyM &&
          other.batteryPercent == this.batteryPercent &&
          other.createdAtUtc == this.createdAtUtc &&
          other.receivedAtUtc == this.receivedAtUtc &&
          other.status == this.status &&
          other.cancelledAtUtc == this.cancelledAtUtc);
}

class SosEventsCompanion extends UpdateCompanion<SosEventRow> {
  final Value<String> id;
  final Value<String> authorId;
  final Value<String?> groupId;
  final Value<int> categoryCode;
  final Value<double> lat;
  final Value<double> lon;
  final Value<int?> accuracyM;
  final Value<int?> batteryPercent;
  final Value<DateTime> createdAtUtc;
  final Value<DateTime> receivedAtUtc;
  final Value<String> status;
  final Value<DateTime?> cancelledAtUtc;
  final Value<int> rowid;
  const SosEventsCompanion({
    this.id = const Value.absent(),
    this.authorId = const Value.absent(),
    this.groupId = const Value.absent(),
    this.categoryCode = const Value.absent(),
    this.lat = const Value.absent(),
    this.lon = const Value.absent(),
    this.accuracyM = const Value.absent(),
    this.batteryPercent = const Value.absent(),
    this.createdAtUtc = const Value.absent(),
    this.receivedAtUtc = const Value.absent(),
    this.status = const Value.absent(),
    this.cancelledAtUtc = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SosEventsCompanion.insert({
    required String id,
    required String authorId,
    this.groupId = const Value.absent(),
    required int categoryCode,
    required double lat,
    required double lon,
    this.accuracyM = const Value.absent(),
    this.batteryPercent = const Value.absent(),
    required DateTime createdAtUtc,
    required DateTime receivedAtUtc,
    this.status = const Value.absent(),
    this.cancelledAtUtc = const Value.absent(),
    this.rowid = const Value.absent(),
  })  : id = Value(id),
        authorId = Value(authorId),
        categoryCode = Value(categoryCode),
        lat = Value(lat),
        lon = Value(lon),
        createdAtUtc = Value(createdAtUtc),
        receivedAtUtc = Value(receivedAtUtc);
  static Insertable<SosEventRow> custom({
    Expression<String>? id,
    Expression<String>? authorId,
    Expression<String>? groupId,
    Expression<int>? categoryCode,
    Expression<double>? lat,
    Expression<double>? lon,
    Expression<int>? accuracyM,
    Expression<int>? batteryPercent,
    Expression<DateTime>? createdAtUtc,
    Expression<DateTime>? receivedAtUtc,
    Expression<String>? status,
    Expression<DateTime>? cancelledAtUtc,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (authorId != null) 'author_id': authorId,
      if (groupId != null) 'group_id': groupId,
      if (categoryCode != null) 'category_code': categoryCode,
      if (lat != null) 'lat': lat,
      if (lon != null) 'lon': lon,
      if (accuracyM != null) 'accuracy_m': accuracyM,
      if (batteryPercent != null) 'battery_percent': batteryPercent,
      if (createdAtUtc != null) 'created_at_utc': createdAtUtc,
      if (receivedAtUtc != null) 'received_at_utc': receivedAtUtc,
      if (status != null) 'status': status,
      if (cancelledAtUtc != null) 'cancelled_at_utc': cancelledAtUtc,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SosEventsCompanion copyWith(
      {Value<String>? id,
      Value<String>? authorId,
      Value<String?>? groupId,
      Value<int>? categoryCode,
      Value<double>? lat,
      Value<double>? lon,
      Value<int?>? accuracyM,
      Value<int?>? batteryPercent,
      Value<DateTime>? createdAtUtc,
      Value<DateTime>? receivedAtUtc,
      Value<String>? status,
      Value<DateTime?>? cancelledAtUtc,
      Value<int>? rowid}) {
    return SosEventsCompanion(
      id: id ?? this.id,
      authorId: authorId ?? this.authorId,
      groupId: groupId ?? this.groupId,
      categoryCode: categoryCode ?? this.categoryCode,
      lat: lat ?? this.lat,
      lon: lon ?? this.lon,
      accuracyM: accuracyM ?? this.accuracyM,
      batteryPercent: batteryPercent ?? this.batteryPercent,
      createdAtUtc: createdAtUtc ?? this.createdAtUtc,
      receivedAtUtc: receivedAtUtc ?? this.receivedAtUtc,
      status: status ?? this.status,
      cancelledAtUtc: cancelledAtUtc ?? this.cancelledAtUtc,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (authorId.present) {
      map['author_id'] = Variable<String>(authorId.value);
    }
    if (groupId.present) {
      map['group_id'] = Variable<String>(groupId.value);
    }
    if (categoryCode.present) {
      map['category_code'] = Variable<int>(categoryCode.value);
    }
    if (lat.present) {
      map['lat'] = Variable<double>(lat.value);
    }
    if (lon.present) {
      map['lon'] = Variable<double>(lon.value);
    }
    if (accuracyM.present) {
      map['accuracy_m'] = Variable<int>(accuracyM.value);
    }
    if (batteryPercent.present) {
      map['battery_percent'] = Variable<int>(batteryPercent.value);
    }
    if (createdAtUtc.present) {
      map['created_at_utc'] = Variable<DateTime>(createdAtUtc.value);
    }
    if (receivedAtUtc.present) {
      map['received_at_utc'] = Variable<DateTime>(receivedAtUtc.value);
    }
    if (status.present) {
      map['status'] = Variable<String>(status.value);
    }
    if (cancelledAtUtc.present) {
      map['cancelled_at_utc'] = Variable<DateTime>(cancelledAtUtc.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SosEventsCompanion(')
          ..write('id: $id, ')
          ..write('authorId: $authorId, ')
          ..write('groupId: $groupId, ')
          ..write('categoryCode: $categoryCode, ')
          ..write('lat: $lat, ')
          ..write('lon: $lon, ')
          ..write('accuracyM: $accuracyM, ')
          ..write('batteryPercent: $batteryPercent, ')
          ..write('createdAtUtc: $createdAtUtc, ')
          ..write('receivedAtUtc: $receivedAtUtc, ')
          ..write('status: $status, ')
          ..write('cancelledAtUtc: $cancelledAtUtc, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $EmergencyContactsTable extends EmergencyContacts
    with TableInfo<$EmergencyContactsTable, ContactRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $EmergencyContactsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
      'id', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _userIdMeta = const VerificationMeta('userId');
  @override
  late final GeneratedColumn<String> userId = GeneratedColumn<String>(
      'user_id', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name =
      GeneratedColumn<String>('name', aliasedName, false,
          additionalChecks: GeneratedColumn.checkTextLength(
            minTextLength: 1,
          ),
          type: DriftSqlType.string,
          requiredDuringInsert: true);
  static const VerificationMeta _phoneE164Meta =
      const VerificationMeta('phoneE164');
  @override
  late final GeneratedColumn<String> phoneE164 = GeneratedColumn<String>(
      'phone_e164', aliasedName, false,
      additionalChecks:
          GeneratedColumn.checkTextLength(minTextLength: 9, maxTextLength: 16),
      type: DriftSqlType.string,
      requiredDuringInsert: true);
  static const VerificationMeta _channelMeta =
      const VerificationMeta('channel');
  @override
  late final GeneratedColumn<String> channel = GeneratedColumn<String>(
      'channel', aliasedName, false,
      type: DriftSqlType.string,
      requiredDuringInsert: false,
      defaultValue: const Constant('sms'));
  static const VerificationMeta _consentStatusMeta =
      const VerificationMeta('consentStatus');
  @override
  late final GeneratedColumn<String> consentStatus = GeneratedColumn<String>(
      'consent_status', aliasedName, false,
      type: DriftSqlType.string,
      requiredDuringInsert: false,
      defaultValue: const Constant('pending'));
  static const VerificationMeta _consentAtUtcMeta =
      const VerificationMeta('consentAtUtc');
  @override
  late final GeneratedColumn<DateTime> consentAtUtc = GeneratedColumn<DateTime>(
      'consent_at_utc', aliasedName, true,
      type: DriftSqlType.dateTime, requiredDuringInsert: false);
  static const VerificationMeta _createdAtUtcMeta =
      const VerificationMeta('createdAtUtc');
  @override
  late final GeneratedColumn<DateTime> createdAtUtc = GeneratedColumn<DateTime>(
      'created_at_utc', aliasedName, false,
      type: DriftSqlType.dateTime, requiredDuringInsert: true);
  @override
  List<GeneratedColumn> get $columns => [
        id,
        userId,
        name,
        phoneE164,
        channel,
        consentStatus,
        consentAtUtc,
        createdAtUtc
      ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'emergency_contacts';
  @override
  VerificationContext validateIntegrity(Insertable<ContactRow> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('user_id')) {
      context.handle(_userIdMeta,
          userId.isAcceptableOrUnknown(data['user_id']!, _userIdMeta));
    } else if (isInserting) {
      context.missing(_userIdMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
          _nameMeta, name.isAcceptableOrUnknown(data['name']!, _nameMeta));
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('phone_e164')) {
      context.handle(_phoneE164Meta,
          phoneE164.isAcceptableOrUnknown(data['phone_e164']!, _phoneE164Meta));
    } else if (isInserting) {
      context.missing(_phoneE164Meta);
    }
    if (data.containsKey('channel')) {
      context.handle(_channelMeta,
          channel.isAcceptableOrUnknown(data['channel']!, _channelMeta));
    }
    if (data.containsKey('consent_status')) {
      context.handle(
          _consentStatusMeta,
          consentStatus.isAcceptableOrUnknown(
              data['consent_status']!, _consentStatusMeta));
    }
    if (data.containsKey('consent_at_utc')) {
      context.handle(
          _consentAtUtcMeta,
          consentAtUtc.isAcceptableOrUnknown(
              data['consent_at_utc']!, _consentAtUtcMeta));
    }
    if (data.containsKey('created_at_utc')) {
      context.handle(
          _createdAtUtcMeta,
          createdAtUtc.isAcceptableOrUnknown(
              data['created_at_utc']!, _createdAtUtcMeta));
    } else if (isInserting) {
      context.missing(_createdAtUtcMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  ContactRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ContactRow(
      id: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}id'])!,
      userId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}user_id'])!,
      name: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}name'])!,
      phoneE164: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}phone_e164'])!,
      channel: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}channel'])!,
      consentStatus: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}consent_status'])!,
      consentAtUtc: attachedDatabase.typeMapping.read(
          DriftSqlType.dateTime, data['${effectivePrefix}consent_at_utc']),
      createdAtUtc: attachedDatabase.typeMapping.read(
          DriftSqlType.dateTime, data['${effectivePrefix}created_at_utc'])!,
    );
  }

  @override
  $EmergencyContactsTable createAlias(String alias) {
    return $EmergencyContactsTable(attachedDatabase, alias);
  }
}

class ContactRow extends DataClass implements Insertable<ContactRow> {
  final String id;
  final String userId;
  final String name;
  final String phoneE164;
  final String channel;
  final String consentStatus;
  final DateTime? consentAtUtc;
  final DateTime createdAtUtc;
  const ContactRow(
      {required this.id,
      required this.userId,
      required this.name,
      required this.phoneE164,
      required this.channel,
      required this.consentStatus,
      this.consentAtUtc,
      required this.createdAtUtc});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['user_id'] = Variable<String>(userId);
    map['name'] = Variable<String>(name);
    map['phone_e164'] = Variable<String>(phoneE164);
    map['channel'] = Variable<String>(channel);
    map['consent_status'] = Variable<String>(consentStatus);
    if (!nullToAbsent || consentAtUtc != null) {
      map['consent_at_utc'] = Variable<DateTime>(consentAtUtc);
    }
    map['created_at_utc'] = Variable<DateTime>(createdAtUtc);
    return map;
  }

  EmergencyContactsCompanion toCompanion(bool nullToAbsent) {
    return EmergencyContactsCompanion(
      id: Value(id),
      userId: Value(userId),
      name: Value(name),
      phoneE164: Value(phoneE164),
      channel: Value(channel),
      consentStatus: Value(consentStatus),
      consentAtUtc: consentAtUtc == null && nullToAbsent
          ? const Value.absent()
          : Value(consentAtUtc),
      createdAtUtc: Value(createdAtUtc),
    );
  }

  factory ContactRow.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ContactRow(
      id: serializer.fromJson<String>(json['id']),
      userId: serializer.fromJson<String>(json['userId']),
      name: serializer.fromJson<String>(json['name']),
      phoneE164: serializer.fromJson<String>(json['phoneE164']),
      channel: serializer.fromJson<String>(json['channel']),
      consentStatus: serializer.fromJson<String>(json['consentStatus']),
      consentAtUtc: serializer.fromJson<DateTime?>(json['consentAtUtc']),
      createdAtUtc: serializer.fromJson<DateTime>(json['createdAtUtc']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'userId': serializer.toJson<String>(userId),
      'name': serializer.toJson<String>(name),
      'phoneE164': serializer.toJson<String>(phoneE164),
      'channel': serializer.toJson<String>(channel),
      'consentStatus': serializer.toJson<String>(consentStatus),
      'consentAtUtc': serializer.toJson<DateTime?>(consentAtUtc),
      'createdAtUtc': serializer.toJson<DateTime>(createdAtUtc),
    };
  }

  ContactRow copyWith(
          {String? id,
          String? userId,
          String? name,
          String? phoneE164,
          String? channel,
          String? consentStatus,
          Value<DateTime?> consentAtUtc = const Value.absent(),
          DateTime? createdAtUtc}) =>
      ContactRow(
        id: id ?? this.id,
        userId: userId ?? this.userId,
        name: name ?? this.name,
        phoneE164: phoneE164 ?? this.phoneE164,
        channel: channel ?? this.channel,
        consentStatus: consentStatus ?? this.consentStatus,
        consentAtUtc:
            consentAtUtc.present ? consentAtUtc.value : this.consentAtUtc,
        createdAtUtc: createdAtUtc ?? this.createdAtUtc,
      );
  ContactRow copyWithCompanion(EmergencyContactsCompanion data) {
    return ContactRow(
      id: data.id.present ? data.id.value : this.id,
      userId: data.userId.present ? data.userId.value : this.userId,
      name: data.name.present ? data.name.value : this.name,
      phoneE164: data.phoneE164.present ? data.phoneE164.value : this.phoneE164,
      channel: data.channel.present ? data.channel.value : this.channel,
      consentStatus: data.consentStatus.present
          ? data.consentStatus.value
          : this.consentStatus,
      consentAtUtc: data.consentAtUtc.present
          ? data.consentAtUtc.value
          : this.consentAtUtc,
      createdAtUtc: data.createdAtUtc.present
          ? data.createdAtUtc.value
          : this.createdAtUtc,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ContactRow(')
          ..write('id: $id, ')
          ..write('userId: $userId, ')
          ..write('name: $name, ')
          ..write('phoneE164: $phoneE164, ')
          ..write('channel: $channel, ')
          ..write('consentStatus: $consentStatus, ')
          ..write('consentAtUtc: $consentAtUtc, ')
          ..write('createdAtUtc: $createdAtUtc')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, userId, name, phoneE164, channel,
      consentStatus, consentAtUtc, createdAtUtc);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ContactRow &&
          other.id == this.id &&
          other.userId == this.userId &&
          other.name == this.name &&
          other.phoneE164 == this.phoneE164 &&
          other.channel == this.channel &&
          other.consentStatus == this.consentStatus &&
          other.consentAtUtc == this.consentAtUtc &&
          other.createdAtUtc == this.createdAtUtc);
}

class EmergencyContactsCompanion extends UpdateCompanion<ContactRow> {
  final Value<String> id;
  final Value<String> userId;
  final Value<String> name;
  final Value<String> phoneE164;
  final Value<String> channel;
  final Value<String> consentStatus;
  final Value<DateTime?> consentAtUtc;
  final Value<DateTime> createdAtUtc;
  final Value<int> rowid;
  const EmergencyContactsCompanion({
    this.id = const Value.absent(),
    this.userId = const Value.absent(),
    this.name = const Value.absent(),
    this.phoneE164 = const Value.absent(),
    this.channel = const Value.absent(),
    this.consentStatus = const Value.absent(),
    this.consentAtUtc = const Value.absent(),
    this.createdAtUtc = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  EmergencyContactsCompanion.insert({
    required String id,
    required String userId,
    required String name,
    required String phoneE164,
    this.channel = const Value.absent(),
    this.consentStatus = const Value.absent(),
    this.consentAtUtc = const Value.absent(),
    required DateTime createdAtUtc,
    this.rowid = const Value.absent(),
  })  : id = Value(id),
        userId = Value(userId),
        name = Value(name),
        phoneE164 = Value(phoneE164),
        createdAtUtc = Value(createdAtUtc);
  static Insertable<ContactRow> custom({
    Expression<String>? id,
    Expression<String>? userId,
    Expression<String>? name,
    Expression<String>? phoneE164,
    Expression<String>? channel,
    Expression<String>? consentStatus,
    Expression<DateTime>? consentAtUtc,
    Expression<DateTime>? createdAtUtc,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (userId != null) 'user_id': userId,
      if (name != null) 'name': name,
      if (phoneE164 != null) 'phone_e164': phoneE164,
      if (channel != null) 'channel': channel,
      if (consentStatus != null) 'consent_status': consentStatus,
      if (consentAtUtc != null) 'consent_at_utc': consentAtUtc,
      if (createdAtUtc != null) 'created_at_utc': createdAtUtc,
      if (rowid != null) 'rowid': rowid,
    });
  }

  EmergencyContactsCompanion copyWith(
      {Value<String>? id,
      Value<String>? userId,
      Value<String>? name,
      Value<String>? phoneE164,
      Value<String>? channel,
      Value<String>? consentStatus,
      Value<DateTime?>? consentAtUtc,
      Value<DateTime>? createdAtUtc,
      Value<int>? rowid}) {
    return EmergencyContactsCompanion(
      id: id ?? this.id,
      userId: userId ?? this.userId,
      name: name ?? this.name,
      phoneE164: phoneE164 ?? this.phoneE164,
      channel: channel ?? this.channel,
      consentStatus: consentStatus ?? this.consentStatus,
      consentAtUtc: consentAtUtc ?? this.consentAtUtc,
      createdAtUtc: createdAtUtc ?? this.createdAtUtc,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (userId.present) {
      map['user_id'] = Variable<String>(userId.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (phoneE164.present) {
      map['phone_e164'] = Variable<String>(phoneE164.value);
    }
    if (channel.present) {
      map['channel'] = Variable<String>(channel.value);
    }
    if (consentStatus.present) {
      map['consent_status'] = Variable<String>(consentStatus.value);
    }
    if (consentAtUtc.present) {
      map['consent_at_utc'] = Variable<DateTime>(consentAtUtc.value);
    }
    if (createdAtUtc.present) {
      map['created_at_utc'] = Variable<DateTime>(createdAtUtc.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('EmergencyContactsCompanion(')
          ..write('id: $id, ')
          ..write('userId: $userId, ')
          ..write('name: $name, ')
          ..write('phoneE164: $phoneE164, ')
          ..write('channel: $channel, ')
          ..write('consentStatus: $consentStatus, ')
          ..write('consentAtUtc: $consentAtUtc, ')
          ..write('createdAtUtc: $createdAtUtc, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$AppDatabase extends GeneratedDatabase {
  _$AppDatabase(QueryExecutor e) : super(e);
  $AppDatabaseManager get managers => $AppDatabaseManager(this);
  late final $SessionsTable sessions = $SessionsTable(this);
  late final $TrackPointsTable trackPoints = $TrackPointsTable(this);
  late final $SosEventsTable sosEvents = $SosEventsTable(this);
  late final $EmergencyContactsTable emergencyContacts =
      $EmergencyContactsTable(this);
  late final Index trackPointsSessionTime = Index('track_points_session_time',
      'CREATE INDEX track_points_session_time ON track_points (session_id, recorded_at_utc)');
  late final Index sessionsStarted = Index('sessions_started',
      'CREATE INDEX sessions_started ON sessions (started_at_utc)');
  late final Index sosStatusCreated = Index('sos_status_created',
      'CREATE INDEX sos_status_created ON sos_events (status, created_at_utc)');
  late final Index contactsUser = Index('contacts_user',
      'CREATE INDEX contacts_user ON emergency_contacts (user_id)');
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
        sessions,
        trackPoints,
        sosEvents,
        emergencyContacts,
        trackPointsSessionTime,
        sessionsStarted,
        sosStatusCreated,
        contactsUser
      ];
  @override
  StreamQueryUpdateRules get streamUpdateRules => const StreamQueryUpdateRules(
        [
          WritePropagation(
            on: TableUpdateQuery.onTableName('sessions',
                limitUpdateKind: UpdateKind.delete),
            result: [
              TableUpdate('track_points', kind: UpdateKind.delete),
            ],
          ),
        ],
      );
  @override
  DriftDatabaseOptions get options =>
      const DriftDatabaseOptions(storeDateTimeAsText: true);
}

typedef $$SessionsTableCreateCompanionBuilder = SessionsCompanion Function({
  required String id,
  required DateTime startedAtUtc,
  Value<DateTime?> endedAtUtc,
  Value<String?> groupId,
  Value<String?> trailId,
  Value<double> distanceM,
  Value<int> movingSeconds,
  Value<double> elevationGainM,
  Value<double> elevationLossM,
  Value<String> status,
  Value<int> rowid,
});
typedef $$SessionsTableUpdateCompanionBuilder = SessionsCompanion Function({
  Value<String> id,
  Value<DateTime> startedAtUtc,
  Value<DateTime?> endedAtUtc,
  Value<String?> groupId,
  Value<String?> trailId,
  Value<double> distanceM,
  Value<int> movingSeconds,
  Value<double> elevationGainM,
  Value<double> elevationLossM,
  Value<String> status,
  Value<int> rowid,
});

final class $$SessionsTableReferences
    extends BaseReferences<_$AppDatabase, $SessionsTable, SessionRow> {
  $$SessionsTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static MultiTypedResultKey<$TrackPointsTable, List<TrackPointRow>>
      _trackPointsRefsTable(_$AppDatabase db) =>
          MultiTypedResultKey.fromTable(db.trackPoints,
              aliasName: 'sessions__id__track_points__session_id');

  $$TrackPointsTableProcessedTableManager get trackPointsRefs {
    final manager = $$TrackPointsTableTableManager($_db, $_db.trackPoints)
        .filter((f) => f.sessionId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(_trackPointsRefsTable($_db));
    return ProcessedTableManager(
        manager.$state.copyWith(prefetchedData: cache));
  }
}

class $$SessionsTableFilterComposer
    extends Composer<_$AppDatabase, $SessionsTable> {
  $$SessionsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
      column: $table.id, builder: (column) => ColumnFilters(column));

  ColumnFilters<DateTime> get startedAtUtc => $composableBuilder(
      column: $table.startedAtUtc, builder: (column) => ColumnFilters(column));

  ColumnFilters<DateTime> get endedAtUtc => $composableBuilder(
      column: $table.endedAtUtc, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get groupId => $composableBuilder(
      column: $table.groupId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get trailId => $composableBuilder(
      column: $table.trailId, builder: (column) => ColumnFilters(column));

  ColumnFilters<double> get distanceM => $composableBuilder(
      column: $table.distanceM, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get movingSeconds => $composableBuilder(
      column: $table.movingSeconds, builder: (column) => ColumnFilters(column));

  ColumnFilters<double> get elevationGainM => $composableBuilder(
      column: $table.elevationGainM,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<double> get elevationLossM => $composableBuilder(
      column: $table.elevationLossM,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get status => $composableBuilder(
      column: $table.status, builder: (column) => ColumnFilters(column));

  Expression<bool> trackPointsRefs(
      Expression<bool> Function($$TrackPointsTableFilterComposer f) f) {
    final $$TrackPointsTableFilterComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.id,
        referencedTable: $db.trackPoints,
        getReferencedColumn: (t) => t.sessionId,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$TrackPointsTableFilterComposer(
              $db: $db,
              $table: $db.trackPoints,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return f(composer);
  }
}

class $$SessionsTableOrderingComposer
    extends Composer<_$AppDatabase, $SessionsTable> {
  $$SessionsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
      column: $table.id, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<DateTime> get startedAtUtc => $composableBuilder(
      column: $table.startedAtUtc,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<DateTime> get endedAtUtc => $composableBuilder(
      column: $table.endedAtUtc, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get groupId => $composableBuilder(
      column: $table.groupId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get trailId => $composableBuilder(
      column: $table.trailId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<double> get distanceM => $composableBuilder(
      column: $table.distanceM, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get movingSeconds => $composableBuilder(
      column: $table.movingSeconds,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<double> get elevationGainM => $composableBuilder(
      column: $table.elevationGainM,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<double> get elevationLossM => $composableBuilder(
      column: $table.elevationLossM,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get status => $composableBuilder(
      column: $table.status, builder: (column) => ColumnOrderings(column));
}

class $$SessionsTableAnnotationComposer
    extends Composer<_$AppDatabase, $SessionsTable> {
  $$SessionsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<DateTime> get startedAtUtc => $composableBuilder(
      column: $table.startedAtUtc, builder: (column) => column);

  GeneratedColumn<DateTime> get endedAtUtc => $composableBuilder(
      column: $table.endedAtUtc, builder: (column) => column);

  GeneratedColumn<String> get groupId =>
      $composableBuilder(column: $table.groupId, builder: (column) => column);

  GeneratedColumn<String> get trailId =>
      $composableBuilder(column: $table.trailId, builder: (column) => column);

  GeneratedColumn<double> get distanceM =>
      $composableBuilder(column: $table.distanceM, builder: (column) => column);

  GeneratedColumn<int> get movingSeconds => $composableBuilder(
      column: $table.movingSeconds, builder: (column) => column);

  GeneratedColumn<double> get elevationGainM => $composableBuilder(
      column: $table.elevationGainM, builder: (column) => column);

  GeneratedColumn<double> get elevationLossM => $composableBuilder(
      column: $table.elevationLossM, builder: (column) => column);

  GeneratedColumn<String> get status =>
      $composableBuilder(column: $table.status, builder: (column) => column);

  Expression<T> trackPointsRefs<T extends Object>(
      Expression<T> Function($$TrackPointsTableAnnotationComposer a) f) {
    final $$TrackPointsTableAnnotationComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.id,
        referencedTable: $db.trackPoints,
        getReferencedColumn: (t) => t.sessionId,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$TrackPointsTableAnnotationComposer(
              $db: $db,
              $table: $db.trackPoints,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return f(composer);
  }
}

class $$SessionsTableTableManager extends RootTableManager<
    _$AppDatabase,
    $SessionsTable,
    SessionRow,
    $$SessionsTableFilterComposer,
    $$SessionsTableOrderingComposer,
    $$SessionsTableAnnotationComposer,
    $$SessionsTableCreateCompanionBuilder,
    $$SessionsTableUpdateCompanionBuilder,
    (SessionRow, $$SessionsTableReferences),
    SessionRow,
    PrefetchHooks Function({bool trackPointsRefs})> {
  $$SessionsTableTableManager(_$AppDatabase db, $SessionsTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SessionsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SessionsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SessionsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> id = const Value.absent(),
            Value<DateTime> startedAtUtc = const Value.absent(),
            Value<DateTime?> endedAtUtc = const Value.absent(),
            Value<String?> groupId = const Value.absent(),
            Value<String?> trailId = const Value.absent(),
            Value<double> distanceM = const Value.absent(),
            Value<int> movingSeconds = const Value.absent(),
            Value<double> elevationGainM = const Value.absent(),
            Value<double> elevationLossM = const Value.absent(),
            Value<String> status = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              SessionsCompanion(
            id: id,
            startedAtUtc: startedAtUtc,
            endedAtUtc: endedAtUtc,
            groupId: groupId,
            trailId: trailId,
            distanceM: distanceM,
            movingSeconds: movingSeconds,
            elevationGainM: elevationGainM,
            elevationLossM: elevationLossM,
            status: status,
            rowid: rowid,
          ),
          createCompanionCallback: ({
            required String id,
            required DateTime startedAtUtc,
            Value<DateTime?> endedAtUtc = const Value.absent(),
            Value<String?> groupId = const Value.absent(),
            Value<String?> trailId = const Value.absent(),
            Value<double> distanceM = const Value.absent(),
            Value<int> movingSeconds = const Value.absent(),
            Value<double> elevationGainM = const Value.absent(),
            Value<double> elevationLossM = const Value.absent(),
            Value<String> status = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              SessionsCompanion.insert(
            id: id,
            startedAtUtc: startedAtUtc,
            endedAtUtc: endedAtUtc,
            groupId: groupId,
            trailId: trailId,
            distanceM: distanceM,
            movingSeconds: movingSeconds,
            elevationGainM: elevationGainM,
            elevationLossM: elevationLossM,
            status: status,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (
                    e.readTable<$SessionsTable, SessionRow>(table),
                    $$SessionsTableReferences(db, table, e)
                  ))
              .toList(),
          prefetchHooksCallback: ({trackPointsRefs = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [if (trackPointsRefs) db.trackPoints],
              addJoins: null,
              getPrefetchedDataCallback: (items) async {
                return [
                  if (trackPointsRefs)
                    await $_getPrefetchedDataByColumns<SessionRow,
                            $SessionsTable, TrackPointRow, $TrackPointsTable>(
                        currentTable: table,
                        referencedTable:
                            $$SessionsTableReferences._trackPointsRefsTable(db),
                        managerFromTypedResult: (p0) =>
                            $$SessionsTableReferences(db, table, p0)
                                .trackPointsRefs,
                        currentColumn: 'id',
                        referencedColumn: 'session_id',
                        typedResults: items)
                ];
              },
            );
          },
        ));
}

typedef $$SessionsTableProcessedTableManager = ProcessedTableManager<
    _$AppDatabase,
    $SessionsTable,
    SessionRow,
    $$SessionsTableFilterComposer,
    $$SessionsTableOrderingComposer,
    $$SessionsTableAnnotationComposer,
    $$SessionsTableCreateCompanionBuilder,
    $$SessionsTableUpdateCompanionBuilder,
    (SessionRow, $$SessionsTableReferences),
    SessionRow,
    PrefetchHooks Function({bool trackPointsRefs})>;
typedef $$TrackPointsTableCreateCompanionBuilder = TrackPointsCompanion
    Function({
  Value<int> id,
  required String sessionId,
  required double lat,
  required double lon,
  Value<double?> altitudeM,
  required double accuracyM,
  Value<double?> speedMps,
  required DateTime recordedAtUtc,
});
typedef $$TrackPointsTableUpdateCompanionBuilder = TrackPointsCompanion
    Function({
  Value<int> id,
  Value<String> sessionId,
  Value<double> lat,
  Value<double> lon,
  Value<double?> altitudeM,
  Value<double> accuracyM,
  Value<double?> speedMps,
  Value<DateTime> recordedAtUtc,
});

final class $$TrackPointsTableReferences
    extends BaseReferences<_$AppDatabase, $TrackPointsTable, TrackPointRow> {
  $$TrackPointsTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $SessionsTable _sessionIdTable(_$AppDatabase db) =>
      db.sessions.createAlias('track_points__session_id__sessions__id');

  $$SessionsTableProcessedTableManager get sessionId {
    final $_column = $_itemColumn<String>('session_id')!;

    final manager = $$SessionsTableTableManager($_db, $_db.sessions)
        .filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_sessionIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
        manager.$state.copyWith(prefetchedData: [item]));
  }
}

class $$TrackPointsTableFilterComposer
    extends Composer<_$AppDatabase, $TrackPointsTable> {
  $$TrackPointsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
      column: $table.id, builder: (column) => ColumnFilters(column));

  ColumnFilters<double> get lat => $composableBuilder(
      column: $table.lat, builder: (column) => ColumnFilters(column));

  ColumnFilters<double> get lon => $composableBuilder(
      column: $table.lon, builder: (column) => ColumnFilters(column));

  ColumnFilters<double> get altitudeM => $composableBuilder(
      column: $table.altitudeM, builder: (column) => ColumnFilters(column));

  ColumnFilters<double> get accuracyM => $composableBuilder(
      column: $table.accuracyM, builder: (column) => ColumnFilters(column));

  ColumnFilters<double> get speedMps => $composableBuilder(
      column: $table.speedMps, builder: (column) => ColumnFilters(column));

  ColumnFilters<DateTime> get recordedAtUtc => $composableBuilder(
      column: $table.recordedAtUtc, builder: (column) => ColumnFilters(column));

  $$SessionsTableFilterComposer get sessionId {
    final $$SessionsTableFilterComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.sessionId,
        referencedTable: $db.sessions,
        getReferencedColumn: (t) => t.id,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$SessionsTableFilterComposer(
              $db: $db,
              $table: $db.sessions,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return composer;
  }
}

class $$TrackPointsTableOrderingComposer
    extends Composer<_$AppDatabase, $TrackPointsTable> {
  $$TrackPointsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
      column: $table.id, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<double> get lat => $composableBuilder(
      column: $table.lat, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<double> get lon => $composableBuilder(
      column: $table.lon, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<double> get altitudeM => $composableBuilder(
      column: $table.altitudeM, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<double> get accuracyM => $composableBuilder(
      column: $table.accuracyM, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<double> get speedMps => $composableBuilder(
      column: $table.speedMps, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<DateTime> get recordedAtUtc => $composableBuilder(
      column: $table.recordedAtUtc,
      builder: (column) => ColumnOrderings(column));

  $$SessionsTableOrderingComposer get sessionId {
    final $$SessionsTableOrderingComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.sessionId,
        referencedTable: $db.sessions,
        getReferencedColumn: (t) => t.id,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$SessionsTableOrderingComposer(
              $db: $db,
              $table: $db.sessions,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return composer;
  }
}

class $$TrackPointsTableAnnotationComposer
    extends Composer<_$AppDatabase, $TrackPointsTable> {
  $$TrackPointsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<double> get lat =>
      $composableBuilder(column: $table.lat, builder: (column) => column);

  GeneratedColumn<double> get lon =>
      $composableBuilder(column: $table.lon, builder: (column) => column);

  GeneratedColumn<double> get altitudeM =>
      $composableBuilder(column: $table.altitudeM, builder: (column) => column);

  GeneratedColumn<double> get accuracyM =>
      $composableBuilder(column: $table.accuracyM, builder: (column) => column);

  GeneratedColumn<double> get speedMps =>
      $composableBuilder(column: $table.speedMps, builder: (column) => column);

  GeneratedColumn<DateTime> get recordedAtUtc => $composableBuilder(
      column: $table.recordedAtUtc, builder: (column) => column);

  $$SessionsTableAnnotationComposer get sessionId {
    final $$SessionsTableAnnotationComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.sessionId,
        referencedTable: $db.sessions,
        getReferencedColumn: (t) => t.id,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$SessionsTableAnnotationComposer(
              $db: $db,
              $table: $db.sessions,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return composer;
  }
}

class $$TrackPointsTableTableManager extends RootTableManager<
    _$AppDatabase,
    $TrackPointsTable,
    TrackPointRow,
    $$TrackPointsTableFilterComposer,
    $$TrackPointsTableOrderingComposer,
    $$TrackPointsTableAnnotationComposer,
    $$TrackPointsTableCreateCompanionBuilder,
    $$TrackPointsTableUpdateCompanionBuilder,
    (TrackPointRow, $$TrackPointsTableReferences),
    TrackPointRow,
    PrefetchHooks Function({bool sessionId})> {
  $$TrackPointsTableTableManager(_$AppDatabase db, $TrackPointsTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$TrackPointsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$TrackPointsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$TrackPointsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<int> id = const Value.absent(),
            Value<String> sessionId = const Value.absent(),
            Value<double> lat = const Value.absent(),
            Value<double> lon = const Value.absent(),
            Value<double?> altitudeM = const Value.absent(),
            Value<double> accuracyM = const Value.absent(),
            Value<double?> speedMps = const Value.absent(),
            Value<DateTime> recordedAtUtc = const Value.absent(),
          }) =>
              TrackPointsCompanion(
            id: id,
            sessionId: sessionId,
            lat: lat,
            lon: lon,
            altitudeM: altitudeM,
            accuracyM: accuracyM,
            speedMps: speedMps,
            recordedAtUtc: recordedAtUtc,
          ),
          createCompanionCallback: ({
            Value<int> id = const Value.absent(),
            required String sessionId,
            required double lat,
            required double lon,
            Value<double?> altitudeM = const Value.absent(),
            required double accuracyM,
            Value<double?> speedMps = const Value.absent(),
            required DateTime recordedAtUtc,
          }) =>
              TrackPointsCompanion.insert(
            id: id,
            sessionId: sessionId,
            lat: lat,
            lon: lon,
            altitudeM: altitudeM,
            accuracyM: accuracyM,
            speedMps: speedMps,
            recordedAtUtc: recordedAtUtc,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (
                    e.readTable<$TrackPointsTable, TrackPointRow>(table),
                    $$TrackPointsTableReferences(db, table, e)
                  ))
              .toList(),
          prefetchHooksCallback: ({sessionId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins: <
                  T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic>>(state) {
                if (sessionId) {
                  state = state.withJoin(
                    currentTable: table,
                    currentColumn: table.sessionId,
                    referencedTable:
                        $$TrackPointsTableReferences._sessionIdTable(db),
                    referencedColumn:
                        $$TrackPointsTableReferences._sessionIdTable(db).id,
                  ) as T;
                }

                return state;
              },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ));
}

typedef $$TrackPointsTableProcessedTableManager = ProcessedTableManager<
    _$AppDatabase,
    $TrackPointsTable,
    TrackPointRow,
    $$TrackPointsTableFilterComposer,
    $$TrackPointsTableOrderingComposer,
    $$TrackPointsTableAnnotationComposer,
    $$TrackPointsTableCreateCompanionBuilder,
    $$TrackPointsTableUpdateCompanionBuilder,
    (TrackPointRow, $$TrackPointsTableReferences),
    TrackPointRow,
    PrefetchHooks Function({bool sessionId})>;
typedef $$SosEventsTableCreateCompanionBuilder = SosEventsCompanion Function({
  required String id,
  required String authorId,
  Value<String?> groupId,
  required int categoryCode,
  required double lat,
  required double lon,
  Value<int?> accuracyM,
  Value<int?> batteryPercent,
  required DateTime createdAtUtc,
  required DateTime receivedAtUtc,
  Value<String> status,
  Value<DateTime?> cancelledAtUtc,
  Value<int> rowid,
});
typedef $$SosEventsTableUpdateCompanionBuilder = SosEventsCompanion Function({
  Value<String> id,
  Value<String> authorId,
  Value<String?> groupId,
  Value<int> categoryCode,
  Value<double> lat,
  Value<double> lon,
  Value<int?> accuracyM,
  Value<int?> batteryPercent,
  Value<DateTime> createdAtUtc,
  Value<DateTime> receivedAtUtc,
  Value<String> status,
  Value<DateTime?> cancelledAtUtc,
  Value<int> rowid,
});

class $$SosEventsTableFilterComposer
    extends Composer<_$AppDatabase, $SosEventsTable> {
  $$SosEventsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
      column: $table.id, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get authorId => $composableBuilder(
      column: $table.authorId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get groupId => $composableBuilder(
      column: $table.groupId, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get categoryCode => $composableBuilder(
      column: $table.categoryCode, builder: (column) => ColumnFilters(column));

  ColumnFilters<double> get lat => $composableBuilder(
      column: $table.lat, builder: (column) => ColumnFilters(column));

  ColumnFilters<double> get lon => $composableBuilder(
      column: $table.lon, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get accuracyM => $composableBuilder(
      column: $table.accuracyM, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get batteryPercent => $composableBuilder(
      column: $table.batteryPercent,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<DateTime> get createdAtUtc => $composableBuilder(
      column: $table.createdAtUtc, builder: (column) => ColumnFilters(column));

  ColumnFilters<DateTime> get receivedAtUtc => $composableBuilder(
      column: $table.receivedAtUtc, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get status => $composableBuilder(
      column: $table.status, builder: (column) => ColumnFilters(column));

  ColumnFilters<DateTime> get cancelledAtUtc => $composableBuilder(
      column: $table.cancelledAtUtc,
      builder: (column) => ColumnFilters(column));
}

class $$SosEventsTableOrderingComposer
    extends Composer<_$AppDatabase, $SosEventsTable> {
  $$SosEventsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
      column: $table.id, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get authorId => $composableBuilder(
      column: $table.authorId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get groupId => $composableBuilder(
      column: $table.groupId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get categoryCode => $composableBuilder(
      column: $table.categoryCode,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<double> get lat => $composableBuilder(
      column: $table.lat, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<double> get lon => $composableBuilder(
      column: $table.lon, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get accuracyM => $composableBuilder(
      column: $table.accuracyM, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get batteryPercent => $composableBuilder(
      column: $table.batteryPercent,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<DateTime> get createdAtUtc => $composableBuilder(
      column: $table.createdAtUtc,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<DateTime> get receivedAtUtc => $composableBuilder(
      column: $table.receivedAtUtc,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get status => $composableBuilder(
      column: $table.status, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<DateTime> get cancelledAtUtc => $composableBuilder(
      column: $table.cancelledAtUtc,
      builder: (column) => ColumnOrderings(column));
}

class $$SosEventsTableAnnotationComposer
    extends Composer<_$AppDatabase, $SosEventsTable> {
  $$SosEventsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get authorId =>
      $composableBuilder(column: $table.authorId, builder: (column) => column);

  GeneratedColumn<String> get groupId =>
      $composableBuilder(column: $table.groupId, builder: (column) => column);

  GeneratedColumn<int> get categoryCode => $composableBuilder(
      column: $table.categoryCode, builder: (column) => column);

  GeneratedColumn<double> get lat =>
      $composableBuilder(column: $table.lat, builder: (column) => column);

  GeneratedColumn<double> get lon =>
      $composableBuilder(column: $table.lon, builder: (column) => column);

  GeneratedColumn<int> get accuracyM =>
      $composableBuilder(column: $table.accuracyM, builder: (column) => column);

  GeneratedColumn<int> get batteryPercent => $composableBuilder(
      column: $table.batteryPercent, builder: (column) => column);

  GeneratedColumn<DateTime> get createdAtUtc => $composableBuilder(
      column: $table.createdAtUtc, builder: (column) => column);

  GeneratedColumn<DateTime> get receivedAtUtc => $composableBuilder(
      column: $table.receivedAtUtc, builder: (column) => column);

  GeneratedColumn<String> get status =>
      $composableBuilder(column: $table.status, builder: (column) => column);

  GeneratedColumn<DateTime> get cancelledAtUtc => $composableBuilder(
      column: $table.cancelledAtUtc, builder: (column) => column);
}

class $$SosEventsTableTableManager extends RootTableManager<
    _$AppDatabase,
    $SosEventsTable,
    SosEventRow,
    $$SosEventsTableFilterComposer,
    $$SosEventsTableOrderingComposer,
    $$SosEventsTableAnnotationComposer,
    $$SosEventsTableCreateCompanionBuilder,
    $$SosEventsTableUpdateCompanionBuilder,
    (SosEventRow, BaseReferences<_$AppDatabase, $SosEventsTable, SosEventRow>),
    SosEventRow,
    PrefetchHooks Function()> {
  $$SosEventsTableTableManager(_$AppDatabase db, $SosEventsTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SosEventsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SosEventsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SosEventsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> id = const Value.absent(),
            Value<String> authorId = const Value.absent(),
            Value<String?> groupId = const Value.absent(),
            Value<int> categoryCode = const Value.absent(),
            Value<double> lat = const Value.absent(),
            Value<double> lon = const Value.absent(),
            Value<int?> accuracyM = const Value.absent(),
            Value<int?> batteryPercent = const Value.absent(),
            Value<DateTime> createdAtUtc = const Value.absent(),
            Value<DateTime> receivedAtUtc = const Value.absent(),
            Value<String> status = const Value.absent(),
            Value<DateTime?> cancelledAtUtc = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              SosEventsCompanion(
            id: id,
            authorId: authorId,
            groupId: groupId,
            categoryCode: categoryCode,
            lat: lat,
            lon: lon,
            accuracyM: accuracyM,
            batteryPercent: batteryPercent,
            createdAtUtc: createdAtUtc,
            receivedAtUtc: receivedAtUtc,
            status: status,
            cancelledAtUtc: cancelledAtUtc,
            rowid: rowid,
          ),
          createCompanionCallback: ({
            required String id,
            required String authorId,
            Value<String?> groupId = const Value.absent(),
            required int categoryCode,
            required double lat,
            required double lon,
            Value<int?> accuracyM = const Value.absent(),
            Value<int?> batteryPercent = const Value.absent(),
            required DateTime createdAtUtc,
            required DateTime receivedAtUtc,
            Value<String> status = const Value.absent(),
            Value<DateTime?> cancelledAtUtc = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              SosEventsCompanion.insert(
            id: id,
            authorId: authorId,
            groupId: groupId,
            categoryCode: categoryCode,
            lat: lat,
            lon: lon,
            accuracyM: accuracyM,
            batteryPercent: batteryPercent,
            createdAtUtc: createdAtUtc,
            receivedAtUtc: receivedAtUtc,
            status: status,
            cancelledAtUtc: cancelledAtUtc,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (
                    e.readTable<$SosEventsTable, SosEventRow>(table),
                    BaseReferences<_$AppDatabase, $SosEventsTable, SosEventRow>(
                        db, table, e)
                  ))
              .toList(),
          prefetchHooksCallback: null,
        ));
}

typedef $$SosEventsTableProcessedTableManager = ProcessedTableManager<
    _$AppDatabase,
    $SosEventsTable,
    SosEventRow,
    $$SosEventsTableFilterComposer,
    $$SosEventsTableOrderingComposer,
    $$SosEventsTableAnnotationComposer,
    $$SosEventsTableCreateCompanionBuilder,
    $$SosEventsTableUpdateCompanionBuilder,
    (SosEventRow, BaseReferences<_$AppDatabase, $SosEventsTable, SosEventRow>),
    SosEventRow,
    PrefetchHooks Function()>;
typedef $$EmergencyContactsTableCreateCompanionBuilder
    = EmergencyContactsCompanion Function({
  required String id,
  required String userId,
  required String name,
  required String phoneE164,
  Value<String> channel,
  Value<String> consentStatus,
  Value<DateTime?> consentAtUtc,
  required DateTime createdAtUtc,
  Value<int> rowid,
});
typedef $$EmergencyContactsTableUpdateCompanionBuilder
    = EmergencyContactsCompanion Function({
  Value<String> id,
  Value<String> userId,
  Value<String> name,
  Value<String> phoneE164,
  Value<String> channel,
  Value<String> consentStatus,
  Value<DateTime?> consentAtUtc,
  Value<DateTime> createdAtUtc,
  Value<int> rowid,
});

class $$EmergencyContactsTableFilterComposer
    extends Composer<_$AppDatabase, $EmergencyContactsTable> {
  $$EmergencyContactsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
      column: $table.id, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get userId => $composableBuilder(
      column: $table.userId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get name => $composableBuilder(
      column: $table.name, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get phoneE164 => $composableBuilder(
      column: $table.phoneE164, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get channel => $composableBuilder(
      column: $table.channel, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get consentStatus => $composableBuilder(
      column: $table.consentStatus, builder: (column) => ColumnFilters(column));

  ColumnFilters<DateTime> get consentAtUtc => $composableBuilder(
      column: $table.consentAtUtc, builder: (column) => ColumnFilters(column));

  ColumnFilters<DateTime> get createdAtUtc => $composableBuilder(
      column: $table.createdAtUtc, builder: (column) => ColumnFilters(column));
}

class $$EmergencyContactsTableOrderingComposer
    extends Composer<_$AppDatabase, $EmergencyContactsTable> {
  $$EmergencyContactsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
      column: $table.id, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get userId => $composableBuilder(
      column: $table.userId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get name => $composableBuilder(
      column: $table.name, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get phoneE164 => $composableBuilder(
      column: $table.phoneE164, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get channel => $composableBuilder(
      column: $table.channel, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get consentStatus => $composableBuilder(
      column: $table.consentStatus,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<DateTime> get consentAtUtc => $composableBuilder(
      column: $table.consentAtUtc,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<DateTime> get createdAtUtc => $composableBuilder(
      column: $table.createdAtUtc,
      builder: (column) => ColumnOrderings(column));
}

class $$EmergencyContactsTableAnnotationComposer
    extends Composer<_$AppDatabase, $EmergencyContactsTable> {
  $$EmergencyContactsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get userId =>
      $composableBuilder(column: $table.userId, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get phoneE164 =>
      $composableBuilder(column: $table.phoneE164, builder: (column) => column);

  GeneratedColumn<String> get channel =>
      $composableBuilder(column: $table.channel, builder: (column) => column);

  GeneratedColumn<String> get consentStatus => $composableBuilder(
      column: $table.consentStatus, builder: (column) => column);

  GeneratedColumn<DateTime> get consentAtUtc => $composableBuilder(
      column: $table.consentAtUtc, builder: (column) => column);

  GeneratedColumn<DateTime> get createdAtUtc => $composableBuilder(
      column: $table.createdAtUtc, builder: (column) => column);
}

class $$EmergencyContactsTableTableManager extends RootTableManager<
    _$AppDatabase,
    $EmergencyContactsTable,
    ContactRow,
    $$EmergencyContactsTableFilterComposer,
    $$EmergencyContactsTableOrderingComposer,
    $$EmergencyContactsTableAnnotationComposer,
    $$EmergencyContactsTableCreateCompanionBuilder,
    $$EmergencyContactsTableUpdateCompanionBuilder,
    (
      ContactRow,
      BaseReferences<_$AppDatabase, $EmergencyContactsTable, ContactRow>
    ),
    ContactRow,
    PrefetchHooks Function()> {
  $$EmergencyContactsTableTableManager(
      _$AppDatabase db, $EmergencyContactsTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$EmergencyContactsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$EmergencyContactsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$EmergencyContactsTableAnnotationComposer(
                  $db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> id = const Value.absent(),
            Value<String> userId = const Value.absent(),
            Value<String> name = const Value.absent(),
            Value<String> phoneE164 = const Value.absent(),
            Value<String> channel = const Value.absent(),
            Value<String> consentStatus = const Value.absent(),
            Value<DateTime?> consentAtUtc = const Value.absent(),
            Value<DateTime> createdAtUtc = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              EmergencyContactsCompanion(
            id: id,
            userId: userId,
            name: name,
            phoneE164: phoneE164,
            channel: channel,
            consentStatus: consentStatus,
            consentAtUtc: consentAtUtc,
            createdAtUtc: createdAtUtc,
            rowid: rowid,
          ),
          createCompanionCallback: ({
            required String id,
            required String userId,
            required String name,
            required String phoneE164,
            Value<String> channel = const Value.absent(),
            Value<String> consentStatus = const Value.absent(),
            Value<DateTime?> consentAtUtc = const Value.absent(),
            required DateTime createdAtUtc,
            Value<int> rowid = const Value.absent(),
          }) =>
              EmergencyContactsCompanion.insert(
            id: id,
            userId: userId,
            name: name,
            phoneE164: phoneE164,
            channel: channel,
            consentStatus: consentStatus,
            consentAtUtc: consentAtUtc,
            createdAtUtc: createdAtUtc,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (
                    e.readTable<$EmergencyContactsTable, ContactRow>(table),
                    BaseReferences<_$AppDatabase, $EmergencyContactsTable,
                        ContactRow>(db, table, e)
                  ))
              .toList(),
          prefetchHooksCallback: null,
        ));
}

typedef $$EmergencyContactsTableProcessedTableManager = ProcessedTableManager<
    _$AppDatabase,
    $EmergencyContactsTable,
    ContactRow,
    $$EmergencyContactsTableFilterComposer,
    $$EmergencyContactsTableOrderingComposer,
    $$EmergencyContactsTableAnnotationComposer,
    $$EmergencyContactsTableCreateCompanionBuilder,
    $$EmergencyContactsTableUpdateCompanionBuilder,
    (
      ContactRow,
      BaseReferences<_$AppDatabase, $EmergencyContactsTable, ContactRow>
    ),
    ContactRow,
    PrefetchHooks Function()>;

class $AppDatabaseManager {
  final _$AppDatabase _db;
  $AppDatabaseManager(this._db);
  $$SessionsTableTableManager get sessions =>
      $$SessionsTableTableManager(_db, _db.sessions);
  $$TrackPointsTableTableManager get trackPoints =>
      $$TrackPointsTableTableManager(_db, _db.trackPoints);
  $$SosEventsTableTableManager get sosEvents =>
      $$SosEventsTableTableManager(_db, _db.sosEvents);
  $$EmergencyContactsTableTableManager get emergencyContacts =>
      $$EmergencyContactsTableTableManager(_db, _db.emergencyContacts);
}
