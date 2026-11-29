import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'package:asset_track_app/data/local/app_database.dart';
import 'package:asset_track_app/data/remote/api_client.dart';
import 'package:asset_track_app/data/remote/auth_service.dart';
import 'package:asset_track_app/data/sync/outbox_sync_manager.dart';
import 'package:asset_track_app/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  FlutterSecureStorage.setMockInitialValues({});

  testWidgets('AssetTrack smoke test loads login screen',
      (WidgetTester tester) async {
    final database = AppDatabase();
    final authService = AuthService();
    final apiClient = ApiClient(authService: authService);
    final outboxSyncManager = OutboxSyncManager(
      database: database,
      apiClient: apiClient,
    );

    await tester.pumpWidget(
      AssetTrackApp(
        database: database,
        authService: authService,
        apiClient: apiClient,
        outboxSyncManager: outboxSyncManager,
      ),
    );

    expect(find.text('AssetTrack MVP'), findsOneWidget);
    expect(find.text('Sign In to AssetTrack'), findsOneWidget);
  });
}
