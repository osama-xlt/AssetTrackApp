import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/local/app_database.dart';
import '../data/remote/api_client.dart';

class AssetProvider extends ChangeNotifier {
  final AppDatabase database;
  final ApiClient apiClient;

  StreamSubscription<List<Asset>>? _assetsSubscription;
  List<Asset> _assets = [];
  String _searchQuery = '';
  String _filterStatus = 'ALL';

  bool _isSyncing = false;
  String? _syncError;

  List<Asset> get assets => _assets;
  String get searchQuery => _searchQuery;
  String get filterStatus => _filterStatus;
  bool get isSyncing => _isSyncing;
  String? get syncError => _syncError;

  AssetProvider({required this.database, required this.apiClient}) {
    _initAssetsStream();
    refreshAssetsDeltaSync();
  }

  void _initAssetsStream() {
    _assetsSubscription?.cancel();
    _assetsSubscription =
        database.searchAssetsStream(_searchQuery, _filterStatus).listen((data) {
      _assets = data;
      notifyListeners();
    });
  }

  void setSearchQuery(String query) {
    _searchQuery = query;
    _initAssetsStream();
  }

  void setFilterStatus(String status) {
    _filterStatus = status;
    _initAssetsStream();
  }

  Future<void> refreshAssetsDeltaSync() async {
    _isSyncing = true;
    _syncError = null;
    notifyListeners();

    try {
      final localAssets = await database.getAllAssets();
      DateTime? maxUpdatedAt;
      if (localAssets.isNotEmpty) {
        maxUpdatedAt = localAssets
            .map((a) => a.updatedAt)
            .reduce((a, b) => a.isAfter(b) ? a : b);
      }

      final remoteAssets = await apiClient.fetchAssets(
        updatedSince: maxUpdatedAt,
      );
      if (remoteAssets.isNotEmpty) {
        await database.upsertAssets(remoteAssets);
      }
    } catch (e) {
      _syncError = 'Offline mode active (using cached assets)';
      if (kDebugMode) {
        print('Asset delta sync exception: $e');
      }
    } finally {
      _isSyncing = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _assetsSubscription?.cancel();
    super.dispose();
  }
}
