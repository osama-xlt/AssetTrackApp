import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../data/local/app_database.dart';
import '../data/remote/api_client.dart';

class AuditProvider extends ChangeNotifier {
  final AppDatabase database;
  final ApiClient apiClient;
  final ImagePicker _picker = ImagePicker();
  final Uuid _uuid = const Uuid();

  File? _capturedPhoto;
  bool _isCompressingPhoto = false;
  String? _photoError;

  double? _latitude;
  double? _longitude;
  String? _locationName;
  bool _isFetchingLocation = false;
  String? _locationStatus;

  bool _isSubmitting = false;

  File? get capturedPhoto => _capturedPhoto;
  bool get isCompressingPhoto => _isCompressingPhoto;
  String? get photoError => _photoError;

  double? get latitude => _latitude;
  double? get longitude => _longitude;
  String? get locationName => _locationName;
  bool get isFetchingLocation => _isFetchingLocation;
  String? get locationStatus => _locationStatus;

  bool get isSubmitting => _isSubmitting;

  AuditProvider({required this.database, required this.apiClient});

  void clearForm() {
    _capturedPhoto = null;
    _photoError = null;
    _latitude = null;
    _longitude = null;
    _locationName = null;
    _locationStatus = null;
    notifyListeners();
  }

  Future<bool> pickPhoto(ImageSource source) async {
    _photoError = null;
    try {
      final XFile? file = await _picker.pickImage(
        source: source,
        imageQuality: 80,
      );
      if (file == null) return false;

      _isCompressingPhoto = true;
      notifyListeners();

      // Optimize photo size client side
      final bytes = await file.readAsBytes();
      final decodedImage = img.decodeImage(bytes);

      if (decodedImage != null) {
        final resizedImage = img.copyResize(
          decodedImage,
          width: 1024,
          height: 1024,
          maintainAspect: true,
        );
        final compressedJpg = img.encodeJpg(resizedImage, quality: 75);

        final tempDir = await getTemporaryDirectory();
        final compressedFile = File(
          '${tempDir.path}/compressed_${DateTime.now().millisecondsSinceEpoch}.jpg',
        );
        await compressedFile.writeAsBytes(compressedJpg);
        _capturedPhoto = compressedFile;
      } else {
        _capturedPhoto = File(file.path);
      }
      return true;
    } catch (e) {
      final errorStr = e.toString().toLowerCase();
      if (errorStr.contains('camera_access_denied') ||
          errorStr.contains('permission_denied') ||
          errorStr.contains('permission')) {
        _photoError =
            'Permission was denied. Please grant Camera & Storage access in device Settings.';
      } else {
        _photoError =
            'Could not access camera/photo gallery. Please verify device permissions.';
      }
      if (kDebugMode) {
        print('Image pick and compression error: $e');
      }
      return false;
    } finally {
      _isCompressingPhoto = false;
      notifyListeners();
    }
  }

  Future<void> fetchGpsLocation() async {
    _isFetchingLocation = true;
    _locationStatus = 'Locating GPS...';
    notifyListeners();

    try {
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        _locationStatus = 'GPS Location Service is disabled on device';
        _isFetchingLocation = false;
        notifyListeners();
        return;
      }

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) {
          _locationStatus = 'GPS Permission denied by user';
          _isFetchingLocation = false;
          notifyListeners();
          return;
        }
      }

      if (permission == LocationPermission.deniedForever) {
        _locationStatus = 'GPS Permission permanently denied in Settings';
        _isFetchingLocation = false;
        notifyListeners();
        return;
      }

      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 8),
        ),
      );

      _latitude = position.latitude;
      _longitude = position.longitude;

      String? placeName;
      try {
        final placemarks = await placemarkFromCoordinates(
          _latitude!,
          _longitude!,
        );
        if (placemarks.isNotEmpty) {
          final p = placemarks.first;
          final parts = [
            if (p.street != null && p.street!.isNotEmpty) p.street,
            if (p.subLocality != null && p.subLocality!.isNotEmpty)
              p.subLocality,
            if (p.locality != null && p.locality!.isNotEmpty) p.locality,
            if (p.administrativeArea != null &&
                p.administrativeArea!.isNotEmpty)
              p.administrativeArea,
          ];
          if (parts.isNotEmpty) {
            placeName = parts.join(', ');
          }
        }
      } catch (e) {
        if (kDebugMode) {
          print('Reverse geocoding error: $e');
        }
      }

      _locationName = placeName;
      final coordStr =
          '${_latitude!.toStringAsFixed(4)}, ${_longitude!.toStringAsFixed(4)}';

      if (_locationName != null && _locationName!.isNotEmpty) {
        _locationStatus = 'GPS: $coordStr\n📍 $_locationName';
      } else {
        _locationStatus = 'GPS Tagged: $coordStr';
      }
    } catch (e) {
      _locationStatus = 'GPS acquire timeout / unavailable';
      if (kDebugMode) {
        print('GPS location error: $e');
      }
    } finally {
      _isFetchingLocation = false;
      notifyListeners();
    }
  }

  Future<bool> submitAudit({
    required String assetId,
    required String tagCode,
    required String conditionStatus,
    String? notes,
  }) async {
    _isSubmitting = true;
    notifyListeners();

    try {
      final auditId = _uuid.v4();
      final now = DateTime.now();

      final companion = AuditOutboxCompanion(
        id: Value(auditId),
        assetId: Value(assetId),
        tagCode: Value(tagCode),
        conditionStatus: Value(conditionStatus),
        notes: Value(notes),
        latitude: Value(_latitude),
        longitude: Value(_longitude),
        photoPath: Value(_capturedPhoto?.path),
        status: const Value('PENDING'),
        createdAt: Value(now),
      );

      // Save locally to Drift SQLite Single Source of Truth Outbox
      await database.insertAudit(companion);

      // Also update local Asset condition status in SQLite DB
      if (assetId.isNotEmpty) {
        await (database.update(
          database.assets,
        )..where((t) => t.id.equals(assetId)))
            .write(
          AssetsCompanion(
            status: Value(conditionStatus),
            updatedAt: Value(now),
          ),
        );
      }

      clearForm();
      return true;
    } catch (e) {
      if (kDebugMode) {
        print('Audit submit to local outbox exception: $e');
      }
      return false;
    } finally {
      _isSubmitting = false;
      notifyListeners();
    }
  }
}
