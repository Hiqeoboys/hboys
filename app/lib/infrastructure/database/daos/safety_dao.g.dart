// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'safety_dao.dart';

// ignore_for_file: type=lint
mixin _$SafetyDaoMixin on DatabaseAccessor<AppDatabase> {
  $SosEventsTable get sosEvents => attachedDatabase.sosEvents;
  $EmergencyContactsTable get emergencyContacts =>
      attachedDatabase.emergencyContacts;
  SafetyDaoManager get managers => SafetyDaoManager(this);
}

class SafetyDaoManager {
  final _$SafetyDaoMixin _db;
  SafetyDaoManager(this._db);
  $$SosEventsTableTableManager get sosEvents =>
      $$SosEventsTableTableManager(_db.attachedDatabase, _db.sosEvents);
  $$EmergencyContactsTableTableManager get emergencyContacts =>
      $$EmergencyContactsTableTableManager(
          _db.attachedDatabase, _db.emergencyContacts);
}
