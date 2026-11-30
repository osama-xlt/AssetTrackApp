import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/local/app_database.dart';
import '../data/sync/outbox_sync_manager.dart';
import '../providers/asset_provider.dart';
import '../providers/auth_provider.dart';
import '../widgets/fitted_text.dart';

class AssetDashboardScreen extends StatefulWidget {
  const AssetDashboardScreen({super.key});

  @override
  State<AssetDashboardScreen> createState() => _AssetDashboardScreenState();
}

class _AssetDashboardScreenState extends State<AssetDashboardScreen> {
  final _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Color _getStatusColor(String status) {
    switch (status.toUpperCase()) {
      case 'ACTIVE':
        return Colors.green[700]!;
      case 'MAINTENANCE':
        return Colors.orange[700]!;
      case 'RETIRED':
        return Colors.deepOrange[700]!;
      default:
        return Colors.blueGrey;
    }
  }

  @override
  Widget build(BuildContext context) {
    final assetProvider = Provider.of<AssetProvider>(context);
    final authProvider = Provider.of<AuthProvider>(context);
    final database = Provider.of<AppDatabase>(context);
    final outboxSyncManager = Provider.of<OutboxSyncManager>(context);

    return Scaffold(
      appBar: AppBar(
        title: const FittedText(
          'AssetTrack Dashboard',
          alignment: Alignment.center,
        ),
        elevation: 2,
        actions: [
          IconButton(
            icon: const Icon(Icons.sync),
            tooltip: 'Sync Delta Assets & Outbox',
            onPressed: assetProvider.isSyncing
                ? null
                : () async {
                    await assetProvider.refreshAssetsDeltaSync();
                    await outboxSyncManager.flushOutbox();
                  },
          ),
          PopupMenuButton<String>(
            onSelected: (value) async {
              if (value == 'logout') {
                final nav = Navigator.of(context);
                await authProvider.logout();
                nav.pushReplacementNamed('/login');
              }
            },
            itemBuilder: (context) => [
              PopupMenuItem(
                enabled: false,
                child: FittedText(
                  'User: ${authProvider.userEmail ?? "Inspector"}',
                  alignment: Alignment.centerLeft,
                ),
              ),
              const PopupMenuDivider(),
              const PopupMenuItem(
                value: 'logout',
                child: Row(
                  children: [
                    Icon(Icons.logout, color: Colors.redAccent),
                    SizedBox(width: 8),
                    Expanded(
                      child: FittedText(
                        'Logout Session',
                        alignment: Alignment.centerLeft,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          // Stream of Outbox items banner
          StreamBuilder<List<AuditOutboxData>>(
            stream: database.watchPendingAudits(),
            builder: (context, snapshot) {
              final pendingList = snapshot.data ?? [];
              if (pendingList.isEmpty) return const SizedBox.shrink();

              final pendingCount = pendingList
                  .where(
                    (a) => a.status == 'PENDING' || a.status == 'UPLOADING',
                  )
                  .length;
              final failedCount =
                  pendingList.where((a) => a.status == 'FAILED').length;

              return Container(
                color: Colors.amber[800],
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    const Icon(Icons.cloud_off, color: Colors.white),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FittedText(
                        '$pendingCount Outbox Audits Pending Sync${failedCount > 0 ? " ($failedCount failed retry)" : ""}',
                        alignment: Alignment.centerLeft,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: Colors.amber[900],
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                      ),
                      onPressed: () {
                        outboxSyncManager.flushOutbox();
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: FittedText(
                              'Flushing Outbox queue to server...',
                              alignment: Alignment.centerLeft,
                            ),
                          ),
                        );
                      },
                      child: const FittedText(
                        'Sync Outbox',
                        alignment: Alignment.center,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),

          // Search & Filter controls
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
            child: TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: 'Search by asset name or tag code...',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _searchController.clear();
                          assetProvider.setSearchQuery('');
                        },
                      )
                    : null,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
              ),
              onChanged: (value) => assetProvider.setSearchQuery(value),
            ),
          ),

          // Filter Chips
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Row(
              children: ['ALL', 'ACTIVE', 'MAINTENANCE', 'RETIRED'].map((
                status,
              ) {
                final isSelected = assetProvider.filterStatus == status;
                return Padding(
                  padding: const EdgeInsets.only(right: 8.0),
                  child: FilterChip(
                    label: FittedText(status, alignment: Alignment.center),
                    selected: isSelected,
                    onSelected: (selected) {
                      if (selected) {
                        assetProvider.setFilterStatus(status);
                      }
                    },
                    selectedColor: Theme.of(context).primaryColor.withAlpha(50),
                    checkmarkColor: Theme.of(context).primaryColor,
                  ),
                );
              }).toList(),
            ),
          ),

          if (assetProvider.syncError != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.blue[50],
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.blue[200]!),
                ),
                child: Row(
                  children: [
                    Icon(Icons.info_outline, color: Colors.blue[700], size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FittedText(
                        assetProvider.syncError!,
                        alignment: Alignment.centerLeft,
                        style: TextStyle(color: Colors.blue[900], fontSize: 13),
                      ),
                    ),
                  ],
                ),
              ),
            ),

          // Asset List from Local Database (Single Source of Truth)
          Expanded(
            child: RefreshIndicator(
              onRefresh: () async {
                await assetProvider.refreshAssetsDeltaSync();
                await outboxSyncManager.flushOutbox();
              },
              child: assetProvider.assets.isEmpty
                  ? ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: const [
                        SizedBox(height: 100),
                        Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.inventory_2_outlined,
                                size: 64,
                                color: Colors.grey,
                              ),
                              SizedBox(height: 16),
                              FittedText(
                                'No assigned assets found in local DB',
                                alignment: Alignment.center,
                                style: TextStyle(
                                  fontSize: 16,
                                  color: Colors.grey,
                                ),
                              ),
                              SizedBox(height: 8),
                              FittedText(
                                'Pull down to refresh or check search filter',
                                alignment: Alignment.center,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: Colors.grey,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.all(16),
                      itemCount: assetProvider.assets.length,
                      itemBuilder: (context, index) {
                        final asset = assetProvider.assets[index];
                        final statusColor = _getStatusColor(asset.status);

                        return Card(
                          margin: const EdgeInsets.only(bottom: 14),
                          elevation: 2,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(16.0),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Colors.blueGrey[800],
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: FittedText(
                                        asset.tagCode,
                                        alignment: Alignment.center,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 12,
                                          letterSpacing: 0.5,
                                        ),
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: statusColor.withAlpha(40),
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(color: statusColor),
                                      ),
                                      child: FittedText(
                                        asset.status,
                                        alignment: Alignment.center,
                                        style: TextStyle(
                                          color: statusColor,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                FittedText(
                                  asset.name,
                                  alignment: Alignment.centerLeft,
                                  style: const TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const Divider(height: 20),
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Expanded(
                                      child: FittedText(
                                        'Audited: ${asset.formattedUpdatedAt}',
                                        alignment: Alignment.centerLeft,
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: Colors.grey[600],
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    ElevatedButton.icon(
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor:
                                            Theme.of(context).primaryColor,
                                        foregroundColor: Colors.white,
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                        ),
                                      ),
                                      icon: const Icon(
                                        Icons.assignment_add,
                                        size: 18,
                                      ),
                                      label: const FittedText(
                                        'Record Audit',
                                        alignment: Alignment.center,
                                      ),
                                      onPressed: () {
                                        Navigator.of(context).pushNamed(
                                          '/audit-capture',
                                          arguments: asset,
                                        );
                                      },
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: Theme.of(context).primaryColor,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add_a_photo),
        label: const FittedText(
          'New Audit',
          alignment: Alignment.center,
        ),
        onPressed: () {
          Navigator.of(context).pushNamed('/audit-capture');
        },
      ),
    );
  }
}
