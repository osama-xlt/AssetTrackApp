import 'package:flutter/foundation.dart';

import '../data/local/app_database.dart';
import '../data/remote/api_client.dart';
import '../data/remote/auth_service.dart';

class AuthProvider extends ChangeNotifier {
  final AuthService authService;
  final ApiClient apiClient;
  final AppDatabase database;

  bool _isLoading = false;
  bool _isAuthenticated = false;
  String? _userEmail;
  String? _errorMessage;

  bool get isLoading => _isLoading;
  bool get isAuthenticated => _isAuthenticated;
  String? get userEmail => _userEmail;
  String? get errorMessage => _errorMessage;

  AuthProvider({
    required this.authService,
    required this.apiClient,
    required this.database,
  }) {
    _checkInitialAuth();
  }

  Future<void> _checkInitialAuth() async {
    _isAuthenticated = await authService.isAuthenticated();
    _userEmail = await authService.getUserEmail();
    notifyListeners();
  }

  Future<bool> login(String email, String password) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final res = await apiClient.login(email, password);
      if (res['success'] == true) {
        _isAuthenticated = true;
        _userEmail = email;
        _isLoading = false;
        notifyListeners();
        return true;
      }
      _errorMessage = 'Login failed. Please verify credentials.';
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
    }

    _isLoading = false;
    notifyListeners();
    return false;
  }

  Future<void> logout() async {
    await database.clearAllData();
    await authService.clearSession();
    _isAuthenticated = false;
    _userEmail = null;
    notifyListeners();
  }
}
