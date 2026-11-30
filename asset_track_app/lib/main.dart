import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'data/local/app_database.dart';
import 'data/remote/api_client.dart';
import 'data/remote/auth_service.dart';
import 'data/sync/outbox_sync_manager.dart';
import 'providers/asset_provider.dart';
import 'providers/audit_provider.dart';
import 'providers/auth_provider.dart';
import 'screens/asset_dashboard_screen.dart';
import 'screens/audit_capture_screen.dart';
import 'screens/login_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final database = AppDatabase();
  final authService = AuthService();
  final apiClient = ApiClient(authService: authService);
  final outboxSyncManager = OutboxSyncManager(
    database: database,
    apiClient: apiClient,
  );

  await _clearKeychainOnFreshInstall(authService);

  runApp(
    AssetTrackApp(
      database: database,
      authService: authService,
      apiClient: apiClient,
      outboxSyncManager: outboxSyncManager,
    ),
  );
}

Future<void> _clearKeychainOnFreshInstall(AuthService authService) async {
  const firstRunKey = 'has_run_before';
  final prefs = await SharedPreferences.getInstance();

  if (prefs.getBool(firstRunKey) != true) {
    await authService.clearSession();
    await prefs.setBool(firstRunKey, true);
  }
}

class AssetTrackApp extends StatelessWidget {
  final AppDatabase database;
  final AuthService authService;
  final ApiClient apiClient;
  final OutboxSyncManager outboxSyncManager;

  const AssetTrackApp({
    super.key,
    required this.database,
    required this.authService,
    required this.apiClient,
    required this.outboxSyncManager,
  });

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        Provider<AppDatabase>.value(value: database),
        Provider<AuthService>.value(value: authService),
        Provider<ApiClient>.value(value: apiClient),
        Provider<OutboxSyncManager>.value(value: outboxSyncManager),
        ChangeNotifierProvider(
          create: (_) => AuthProvider(
            authService: authService,
            apiClient: apiClient,
            database: database,
          ),
        ),
        ChangeNotifierProvider(
          create: (_) =>
              AssetProvider(database: database, apiClient: apiClient),
        ),
        ChangeNotifierProvider(
          create: (_) =>
              AuditProvider(database: database, apiClient: apiClient),
        ),
      ],
      child: MaterialApp(
        title: 'AssetTrack Field Audit',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF1E3A8A),
            primary: const Color(0xFF1E3A8A),
            secondary: const Color(0xFF0284C7),
          ),
          appBarTheme: const AppBarTheme(
            backgroundColor: Color(0xFF1E3A8A),
            foregroundColor: Colors.white,
            centerTitle: true,
          ),
        ),
        home: Consumer<AuthProvider>(
          builder: (context, auth, _) {
            if (auth.isAuthenticated) {
              return const AssetDashboardScreen();
            }
            return const LoginScreen();
          },
        ),
        routes: {
          '/login': (context) => const LoginScreen(),
          '/asset-dashboard': (context) => const AssetDashboardScreen(),
          '/audit-capture': (context) => const AuditCaptureScreen(),
        },
      ),
    );
  }
}
