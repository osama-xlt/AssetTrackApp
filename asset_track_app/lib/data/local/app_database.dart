import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;

part 'app_database.g.dart';

class Assets extends Table {
  TextColumn get id => text()();
  TextColumn get tagCode => text()();
  TextColumn get name => text()();
  TextColumn get status => text()(); // 'ACTIVE', 'MAINTENANCE', 'RETIRED'
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

extension AssetFormatting on Asset {
  String get formattedUpdatedAt =>
      DateFormat.yMMMd().add_jm().format(updatedAt);
}

class AuditOutbox extends Table {
  TextColumn get id => text()(); // UUID
  TextColumn get assetId => text()();
  TextColumn get tagCode => text()();
  TextColumn get conditionStatus =>
      text()(); // 'ACTIVE', 'MAINTENANCE', 'RETIRED'
  TextColumn get notes => text().nullable()();
  RealColumn get latitude => real().nullable()();
  RealColumn get longitude => real().nullable()();
  TextColumn get photoPath => text().nullable()();
  TextColumn get status =>
      text()(); // 'PENDING', 'UPLOADING', 'SYNCED', 'FAILED'
  TextColumn get errorMessage => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

@DriftDatabase(tables: [Assets, AuditOutbox])
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(_openConnection());
  AppDatabase.forTesting(super.e);

  @override
  int get schemaVersion => 1;

  // Clear all local SQLite data on user logout
  Future<void> clearAllData() async {
    await delete(assets).go();
    await delete(auditOutbox).go();
  }

  // Assets Queries
  Stream<List<Asset>> watchAllAssets() {
    return (select(
      assets,
    )..orderBy([(t) => OrderingTerm(expression: t.name)]))
        .watch();
  }

  Future<List<Asset>> getAllAssets() {
    return (select(
      assets,
    )..orderBy([(t) => OrderingTerm(expression: t.name)]))
        .get();
  }

  Stream<List<Asset>> searchAssetsStream(String query, String filterStatus) {
    var q = select(assets);
    if (query.isNotEmpty) {
      final pattern = '%$query%';
      q.where(
        (t) => t.name.like(pattern) | t.tagCode.like(pattern),
      );
    }
    if (filterStatus.isNotEmpty && filterStatus != 'ALL') {
      q.where((t) => t.status.equals(filterStatus));
    }
    q.orderBy([(t) => OrderingTerm(expression: t.name)]);
    return q.watch();
  }

  Future<void> upsertAssets(List<Asset> newAssets) async {
    await batch((b) {
      b.insertAllOnConflictUpdate(assets, newAssets);
    });
  }

  // Audit Outbox Queries
  Stream<List<AuditOutboxData>> watchPendingAudits() {
    return (select(auditOutbox)
          ..where(
            (t) =>
                t.status.equals('PENDING') |
                t.status.equals('UPLOADING') |
                t.status.equals('FAILED'),
          )
          ..orderBy([(t) => OrderingTerm(expression: t.createdAt)]))
        .watch();
  }

  Stream<List<AuditOutboxData>> watchAllAudits() {
    return (select(auditOutbox)
          ..orderBy([
            (t) =>
                OrderingTerm(expression: t.createdAt, mode: OrderingMode.desc),
          ]))
        .watch();
  }

  Future<List<AuditOutboxData>> getPendingAudits() {
    return (select(auditOutbox)
          ..where((t) => t.status.equals('PENDING') | t.status.equals('FAILED'))
          ..orderBy([(t) => OrderingTerm(expression: t.createdAt)]))
        .get();
  }

  Future<int> insertAudit(AuditOutboxCompanion entry) {
    return into(auditOutbox).insertOnConflictUpdate(entry);
  }

  Future<void> updateAuditStatus(
    String id,
    String status, {
    String? errorMessage,
  }) async {
    await (update(auditOutbox)..where((t) => t.id.equals(id))).write(
      AuditOutboxCompanion(
        status: Value(status),
        errorMessage: Value(errorMessage),
      ),
    );
  }

  Future<void> deleteAudit(String id) async {
    await (delete(auditOutbox)..where((t) => t.id.equals(id))).go();
  }
}

LazyDatabase _openConnection() {
  return LazyDatabase(() async {
    final dbFolder = await getApplicationDocumentsDirectory();
    final file = File(p.join(dbFolder.path, 'asset_track.sqlite'));
    return NativeDatabase.createInBackground(file);
  });
}
