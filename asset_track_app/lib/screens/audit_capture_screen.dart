import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../data/local/app_database.dart';
import '../providers/asset_provider.dart';
import '../providers/audit_provider.dart';
import '../widgets/fitted_text.dart';

class AuditCaptureScreen extends StatefulWidget {
  const AuditCaptureScreen({super.key});

  @override
  State<AuditCaptureScreen> createState() => _AuditCaptureScreenState();
}

class _AuditCaptureScreenState extends State<AuditCaptureScreen> {
  final _formKey = GlobalKey<FormState>();
  final _tagCodeController = TextEditingController();
  final _notesController = TextEditingController();

  Asset? _selectedAsset;
  String _conditionStatus = 'ACTIVE';
  bool _initializedFromArgs = false;

  void _fillFormWithSelectedAsset(Asset? asset) {
    if (asset == null) return;
    _selectedAsset = asset;
    _tagCodeController.text = asset.tagCode;
    _conditionStatus = asset.status;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initializedFromArgs) {
      final args = ModalRoute.of(context)?.settings.arguments;
      if (args is Asset) {
        _fillFormWithSelectedAsset(args);
      }
      _initializedFromArgs = true;

      // Auto-trigger GPS location capture
      WidgetsBinding.instance.addPostFrameCallback((_) {
        Provider.of<AuditProvider>(context, listen: false).fetchGpsLocation();
      });
    }
  }

  @override
  void dispose() {
    _tagCodeController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _submitAudit() async {
    if (!_formKey.currentState!.validate()) return;

    final nav = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final assetProvider = Provider.of<AssetProvider>(context, listen: false);
    final auditProvider = Provider.of<AuditProvider>(context, listen: false);

    String assetId = _selectedAsset?.id ?? '';
    String tagCode = _tagCodeController.text.trim();

    // If selected asset not set, look up matching asset in local DB by tag code
    if (_selectedAsset == null) {
      final matching = assetProvider.assets.where(
        (a) => a.tagCode.toLowerCase() == tagCode.toLowerCase(),
      );
      if (matching.isNotEmpty) {
        assetId = matching.first.id;
      } else {
        assetId = 'manual-${DateTime.now().millisecondsSinceEpoch}';
      }
    }

    final success = await auditProvider.submitAudit(
      assetId: assetId,
      tagCode: tagCode,
      conditionStatus: _conditionStatus,
      notes: _notesController.text.trim(),
    );

    if (success) {
      messenger.showSnackBar(
        const SnackBar(
          content: FittedText(
            'Audit recorded to Offline Outbox (PENDING sync)',
            alignment: Alignment.centerLeft,
          ),
          backgroundColor: Colors.green,
        ),
      );
      nav.pop();
    } else {
      messenger.showSnackBar(
        const SnackBar(
          content: FittedText(
            'Failed to save audit to local Outbox',
            alignment: Alignment.centerLeft,
          ),
          backgroundColor: Colors.redAccent,
        ),
      );
    }
  }

  Widget _buildAssetDetailsCard(Asset asset) {
    Color statusColor;
    switch (asset.status.toUpperCase()) {
      case 'ACTIVE':
        statusColor = Colors.green[700]!;
        break;
      case 'MAINTENANCE':
        statusColor = Colors.orange[700]!;
        break;
      case 'RETIRED':
        statusColor = Colors.deepOrange[700]!;
        break;
      default:
        statusColor = Colors.blueGrey;
    }

    return Card(
      elevation: 2,
      margin: const EdgeInsets.only(top: 12, bottom: 4),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: Theme.of(context).primaryColor.withAlpha(60)),
      ),
      color: Colors.blue[50]?.withAlpha(100),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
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
            FittedText(
              'Last Audited: ${asset.formattedUpdatedAt}',
              alignment: Alignment.centerLeft,
              style: TextStyle(
                fontSize: 12,
                color: Colors.grey[700],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final assetProvider = Provider.of<AssetProvider>(context);
    final auditProvider = Provider.of<AuditProvider>(context);

    return Scaffold(
      appBar: AppBar(
        title: const FittedText(
          'Record Asset Audit',
          alignment: Alignment.center,
        ),
        elevation: 2,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20.0),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Asset Selection Header
              const FittedText(
                '1. Select Physical Asset',
                alignment: Alignment.centerLeft,
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<Asset>(
                isExpanded: true,
                initialValue: _selectedAsset,
                decoration: const InputDecoration(
                  labelText: 'Assigned Asset',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.inventory),
                ),
                items: assetProvider.assets.map((asset) {
                  return DropdownMenuItem<Asset>(
                    value: asset,
                    child: FittedText(
                      '${asset.name} (${asset.tagCode})',
                      alignment: Alignment.centerLeft,
                    ),
                  );
                }).toList(),
                onChanged: (val) {
                  setState(() {
                    _fillFormWithSelectedAsset(val);
                  });
                },
              ),
              if (_selectedAsset != null) ...[
                _buildAssetDetailsCard(_selectedAsset!),
              ] else ...[
                const SizedBox(height: 12),
                TextFormField(
                  controller: _tagCodeController,
                  decoration: const InputDecoration(
                    labelText: 'Or Enter / Scan Tag Code',
                    prefixIcon: Icon(Icons.qr_code_scanner),
                    border: OutlineInputBorder(),
                  ),
                  validator: (val) {
                    if (val == null || val.trim().isEmpty) {
                      return 'Please enter or scan a Tag Code';
                    }
                    return null;
                  },
                ),
              ],
              const SizedBox(height: 24),

              // Condition Status Selection
              const FittedText(
                '2. Condition Status',
                alignment: Alignment.centerLeft,
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: ['ACTIVE', 'MAINTENANCE', 'RETIRED'].map((rating) {
                  final isSelected = _conditionStatus == rating;
                  Color color;
                  switch (rating) {
                    case 'ACTIVE':
                      color = Colors.green;
                      break;
                    case 'MAINTENANCE':
                      color = Colors.orange;
                      break;
                    case 'RETIRED':
                      color = Colors.deepOrange;
                      break;
                    default:
                      color = Colors.red;
                  }
                  return ChoiceChip(
                    label: FittedText(
                      rating,
                      alignment: Alignment.center,
                      style: TextStyle(
                        color: isSelected ? Colors.white : color,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    selected: isSelected,
                    selectedColor: color,
                    backgroundColor: color.withAlpha(25),
                    onSelected: (selected) {
                      if (selected) {
                        setState(() {
                          _conditionStatus = rating;
                        });
                      }
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 24),

              // Photo Evidence Capture
              const FittedText(
                '3. Photo Evidence & Optimization',
                alignment: Alignment.centerLeft,
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 10),
              if (auditProvider.isCompressingPhoto)
                const Padding(
                  padding: EdgeInsets.all(16.0),
                  child: Row(
                    children: [
                      CircularProgressIndicator(),
                      SizedBox(width: 16),
                      Expanded(
                        child: FittedText(
                          'Compressing camera photo for fast upload...',
                          alignment: Alignment.centerLeft,
                        ),
                      ),
                    ],
                  ),
                )
              else if (auditProvider.capturedPhoto != null)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Stack(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Image.file(
                            auditProvider.capturedPhoto!,
                            height: 180,
                            width: double.infinity,
                            fit: BoxFit.cover,
                          ),
                        ),
                        Positioned(
                          top: 8,
                          right: 8,
                          child: CircleAvatar(
                            backgroundColor: Colors.black54,
                            child: IconButton(
                              icon: const Icon(
                                Icons.close,
                                color: Colors.white,
                              ),
                              onPressed: () => auditProvider.clearForm(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    FittedText(
                      'Optimized Image Size: ${(auditProvider.capturedPhoto!.lengthSync() / 1024).toStringAsFixed(1)} KB',
                      alignment: Alignment.centerLeft,
                      style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                    ),
                  ],
                )
              else
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                        icon: const Icon(Icons.camera_alt),
                        label: const FittedText(
                          'Take Photo',
                          alignment: Alignment.center,
                        ),
                        onPressed: () async {
                          final ok =
                              await auditProvider.pickPhoto(ImageSource.camera);
                          if (!ok &&
                              auditProvider.photoError != null &&
                              context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: FittedText(
                                  auditProvider.photoError!,
                                  alignment: Alignment.centerLeft,
                                ),
                                backgroundColor: Colors.redAccent,
                              ),
                            );
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                        icon: const Icon(Icons.photo_library),
                        label: const FittedText(
                          'Gallery',
                          alignment: Alignment.center,
                        ),
                        onPressed: () async {
                          final ok = await auditProvider
                              .pickPhoto(ImageSource.gallery);
                          if (!ok &&
                              auditProvider.photoError != null &&
                              context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: FittedText(
                                  auditProvider.photoError!,
                                  alignment: Alignment.centerLeft,
                                ),
                                backgroundColor: Colors.redAccent,
                              ),
                            );
                          }
                        },
                      ),
                    ),
                  ],
                ),
              const SizedBox(height: 24),

              // GPS Location Section
              const FittedText(
                '4. GPS Location Tagging',
                alignment: Alignment.centerLeft,
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.grey[200],
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.grey[300]!),
                ),
                child: Row(
                  children: [
                    Icon(
                      auditProvider.latitude != null
                          ? Icons.my_location
                          : Icons.location_searching,
                      color: auditProvider.latitude != null
                          ? Colors.green[700]
                          : Colors.grey[700],
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FittedText(
                        auditProvider.locationStatus ??
                            'Tap button to acquire GPS coordinates',
                        alignment: Alignment.centerLeft,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: auditProvider.isFetchingLocation
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.refresh),
                      onPressed: auditProvider.isFetchingLocation
                          ? null
                          : () => auditProvider.fetchGpsLocation(),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),

              // Inspection Notes
              const FittedText(
                '5. Inspection Notes',
                alignment: Alignment.centerLeft,
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _notesController,
                maxLines: 3,
                decoration: const InputDecoration(
                  hintText:
                      'Enter field observations, damage details, or maintenance notes...',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 32),

              // Submit Button
              SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Theme.of(context).primaryColor,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  icon: const Icon(Icons.send_outlined),
                  label: auditProvider.isSubmitting
                      ? const SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 2,
                          ),
                        )
                      : const FittedText(
                          'Submit Audit to Offline Outbox',
                          alignment: Alignment.center,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                  onPressed: auditProvider.isSubmitting ? null : _submitAudit,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
