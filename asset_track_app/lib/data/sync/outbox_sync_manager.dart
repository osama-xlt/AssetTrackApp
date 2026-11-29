import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';

import '../local/app_database.dart';
import '../remote/api_client.dart';

class OutboxSyncManager {
  final AppDatabase database;
  final ApiClient apiClient;
  final Connectivity _connectivity = Connectivity();

  StreamSubscription<List<ConnectivityResult>>? _connectivitySubscription;
  bool _isSyncing = false;

  OutboxSyncManager({required this.database, required this.apiClient}) {
    _initConnectivityListener();
  }

  void _initConnectivityListener() {
    _connectivitySubscription = _connectivity.onConnectivityChanged.listen((
      results,
    ) {
      final isConnected = results.any(
        (result) => result != ConnectivityResult.none,
      );
      if (isConnected) {
        if (kDebugMode) {
          print(
            '[OutboxSyncManager] Network connection detected. Triggering auto-flush.',
          );
        }
        flushOutbox();
      }
    });
  }

  Future<void> flushOutbox() async {
    if (_isSyncing) return;
    _isSyncing = true;

    try {
      final pendingAudits = await database.getPendingAudits();
      if (pendingAudits.isEmpty) {
        _isSyncing = false;
        return;
      }

      if (kDebugMode) {
        print(
          '[OutboxSyncManager] Flushing ${pendingAudits.length} pending audits from Outbox.',
        );
      }

      for (final audit in pendingAudits) {
        // Lifecycle state 1: PENDING -> UPLOADING
        await database.updateAuditStatus(audit.id, 'UPLOADING');

        try {
          final success = await apiClient.uploadAudit(audit);
          if (success) {
            // Lifecycle state 2: UPLOADING -> SYNCED
            await database.updateAuditStatus(audit.id, 'SYNCED');

            // Update local asset status in local SQLite database
            await (database.update(
              database.assets,
            )..where((t) => t.id.equals(audit.assetId)))
                .write(
              AssetsCompanion(
                status: Value(audit.conditionStatus),
                updatedAt: Value(DateTime.now()),
              ),
            );

            if (kDebugMode) {
              print(
                '[OutboxSyncManager] Audit ${audit.id} synced successfully.',
              );
            }
          } else {
            // Lifecycle state 3: UPLOADING -> FAILED
            await database.updateAuditStatus(
              audit.id,
              'FAILED',
              errorMessage: 'Server returned error status.',
            );
          }
        } catch (e) {
          if (kDebugMode) {
            print('[OutboxSyncManager] Failed to sync audit ${audit.id}: $e');
          }
          await database.updateAuditStatus(
            audit.id,
            'FAILED',
            errorMessage: e.toString(),
          );
        }
      }
    } finally {
      _isSyncing = false;
    }
  }

  void dispose() {
    _connectivitySubscription?.cancel();
  }
}
