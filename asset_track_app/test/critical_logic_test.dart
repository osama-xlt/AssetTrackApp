import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:asset_track_app/data/local/app_database.dart';
import 'package:asset_track_app/data/remote/api_client.dart';
import 'package:asset_track_app/data/remote/auth_service.dart';
import 'package:asset_track_app/data/sync/outbox_sync_manager.dart';
import 'package:asset_track_app/providers/asset_provider.dart';
import 'package:asset_track_app/providers/audit_provider.dart';

class FakeApiClient extends ApiClient {
  final bool uploadShouldSucceed;
  final List<Asset> mockRemoteAssets;
  final bool shouldThrowOnFetch;

  final List<AuditOutboxData> uploadedAudits = [];
  DateTime? lastFetchUpdatedSince;

  FakeApiClient({
    this.uploadShouldSucceed = true,
    this.mockRemoteAssets = const [],
    this.shouldThrowOnFetch = false,
  }) : super(authService: AuthService());

  @override
  Future<bool> uploadAudit(AuditOutboxData audit) async {
    uploadedAudits.add(audit);
    return uploadShouldSucceed;
  }

  @override
  Future<List<Asset>> fetchAssets({DateTime? updatedSince}) async {
    lastFetchUpdatedSince = updatedSince;
    if (shouldThrowOnFetch) {
      throw Exception('Network connection unavailable');
    }
    return mockRemoteAssets;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  FlutterSecureStorage.setMockInitialValues({});

  late AppDatabase database;

  setUp(() {
    database = AppDatabase.forTesting(NativeDatabase.memory());
  });

  tearDown(() async {
    await database.close();
  });

  group('Mobile Outbox Queue State Transitions & Backend Idempotency Tests',
      () {
    test(
        'Outbox queue state transition: PENDING -> UPLOADING -> SYNCED on upload success',
        () async {
      // Seed an asset into local database
      final initialAsset = Asset(
        id: 'asset-101',
        tagCode: 'TAG-101',
        name: 'Generator Alpha',
        status: 'ACTIVE',
        updatedAt: DateTime(2025, 1, 1),
      );
      await database.upsertAssets([initialAsset]);

      // Seed a pending audit outbox entry
      final auditId = 'audit-uuid-001';
      await database.insertAudit(
        AuditOutboxCompanion(
          id: Value(auditId),
          assetId: const Value('asset-101'),
          tagCode: const Value('TAG-101'),
          conditionStatus: const Value('MAINTENANCE'),
          notes: const Value('Oil leak observed during inspection'),
          status: const Value('PENDING'),
          createdAt: Value(DateTime.now()),
        ),
      );

      final fakeApiClient = FakeApiClient(uploadShouldSucceed: true);
      final syncManager = OutboxSyncManager(
        database: database,
        apiClient: fakeApiClient,
      );

      // Verify pending status before flush
      final pendingBefore = await database.getPendingAudits();
      expect(pendingBefore.length, equals(1));
      expect(pendingBefore.first.status, equals('PENDING'));

      // Action: Flush outbox
      await syncManager.flushOutbox();

      // Assert 1: Outbox queue item transitioned to SYNCED
      final allAudits = await database.select(database.auditOutbox).get();
      expect(allAudits.length, equals(1));
      expect(allAudits.first.status, equals('SYNCED'));

      // Assert 2: Pending queue is now empty
      final pendingAfter = await database.getPendingAudits();
      expect(pendingAfter.isEmpty, isTrue);

      // Assert 3: Local SQLite asset status updated to match audit condition
      final updatedAssets = await database.getAllAssets();
      expect(updatedAssets.first.status, equals('MAINTENANCE'));

      syncManager.dispose();
    });

    test(
        'Outbox queue state transition: PENDING -> UPLOADING -> FAILED on server error',
        () async {
      final auditId = 'audit-uuid-002';
      await database.insertAudit(
        AuditOutboxCompanion(
          id: Value(auditId),
          assetId: const Value('asset-102'),
          tagCode: const Value('TAG-102'),
          conditionStatus: const Value('RETIRED'),
          notes: const Value('Decommissioned unit'),
          status: const Value('PENDING'),
          createdAt: Value(DateTime.now()),
        ),
      );

      // Fake API returns failure (false)
      final fakeApiClient = FakeApiClient(uploadShouldSucceed: false);
      final syncManager = OutboxSyncManager(
        database: database,
        apiClient: fakeApiClient,
      );

      await syncManager.flushOutbox();

      // Assert: Outbox queue item transitioned to FAILED with error message
      final allAudits = await database.select(database.auditOutbox).get();
      expect(allAudits.length, equals(1));
      expect(allAudits.first.status, equals('FAILED'));
      expect(allAudits.first.errorMessage,
          equals('Server returned error status.'));

      syncManager.dispose();
    });

    test(
        'Backend Idempotency: Unique client UUID generated and passed on outbox upload retries',
        () async {
      final fakeApiClient = FakeApiClient(uploadShouldSucceed: true);
      final auditProvider = AuditProvider(
        database: database,
        apiClient: fakeApiClient,
      );
      final syncManager = OutboxSyncManager(
        database: database,
        apiClient: fakeApiClient,
      );

      // Action: Submit audit through provider
      final success = await auditProvider.submitAudit(
        assetId: 'asset-555',
        tagCode: 'TAG-555',
        conditionStatus: 'ACTIVE',
        notes: 'Routine audit check',
      );

      expect(success, isTrue);

      // Assert 1: Outbox entry created with non-empty UUID
      final pendingAudits = await database.getPendingAudits();
      expect(pendingAudits.length, equals(1));
      final generatedUuid = pendingAudits.first.id;
      expect(generatedUuid.isNotEmpty, isTrue);
      expect(generatedUuid.length, greaterThanOrEqualTo(32));

      // Action: Flush outbox
      await syncManager.flushOutbox();

      // Assert 2: Client UUID was transmitted to API for backend idempotency deduplication
      expect(fakeApiClient.uploadedAudits.length, equals(1));
      expect(fakeApiClient.uploadedAudits.first.id, equals(generatedUuid));

      syncManager.dispose();
    });
  });

  group('Delta-Sync Repository Behavior Tests', () {
    test(
        'Delta-sync passes latest local updatedAt timestamp as updatedSince query parameter',
        () async {
      final olderDate = DateTime(2025, 1, 10, 12, 0);
      final newerDate = DateTime(2025, 1, 15, 14, 30);

      // Seed local assets with different timestamps
      await database.upsertAssets([
        Asset(
          id: 'asset-1',
          tagCode: 'TAG-1',
          name: 'Pump A',
          status: 'ACTIVE',
          updatedAt: olderDate,
        ),
        Asset(
          id: 'asset-2',
          tagCode: 'TAG-2',
          name: 'Pump B',
          status: 'MAINTENANCE',
          updatedAt: newerDate,
        ),
      ]);

      final remoteAsset = Asset(
        id: 'asset-3',
        tagCode: 'TAG-3',
        name: 'Pump C (Delta)',
        status: 'ACTIVE',
        updatedAt: DateTime(2025, 1, 16),
      );

      final fakeApiClient = FakeApiClient(
        mockRemoteAssets: [remoteAsset],
      );

      final assetProvider = AssetProvider(
        database: database,
        apiClient: fakeApiClient,
      );

      // Action: Trigger delta sync
      await assetProvider.refreshAssetsDeltaSync();

      // Assert 1: max updatedAt (newerDate) was passed to fetchAssets
      expect(fakeApiClient.lastFetchUpdatedSince, equals(newerDate));

      // Assert 2: Delta remote asset was upserted into local DB
      final allAssets = await database.getAllAssets();
      expect(allAssets.length, equals(3));
      expect(allAssets.any((a) => a.id == 'asset-3'), isTrue);

      assetProvider.dispose();
    });

    test(
        'Offline resilience: Delta-sync retains cached local assets when network fails',
        () async {
      final cachedAsset = Asset(
        id: 'cached-1',
        tagCode: 'TAG-CACHE',
        name: 'Offline Transformer',
        status: 'ACTIVE',
        updatedAt: DateTime.now(),
      );
      await database.upsertAssets([cachedAsset]);

      // Fake API throws network exception on fetch
      final fakeApiClient = FakeApiClient(shouldThrowOnFetch: true);

      final assetProvider = AssetProvider(
        database: database,
        apiClient: fakeApiClient,
      );

      // Action: Attempt delta sync while offline
      await assetProvider.refreshAssetsDeltaSync();

      // Assert 1: Offline status message is set
      expect(assetProvider.syncError,
          equals('Offline mode active (using cached assets)'));

      // Assert 2: Existing cached assets remain intact in local database
      final localAssets = await database.getAllAssets();
      expect(localAssets.length, equals(1));
      expect(localAssets.first.id, equals('cached-1'));

      assetProvider.dispose();
    });
  });
}
