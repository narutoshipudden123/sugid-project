import 'dart:async';

import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:provider/provider.dart';
import 'package:image_picker/image_picker.dart';

import '../../config/constants.dart';
import '../../providers/auth_provider.dart';
import '../../providers/incident_provider.dart';
import '../../widgets/incident_map_picker.dart';
import '../../widgets/skeleton_loader.dart';
import '../../services/draft_photo_lifecycle.dart';
import '../../services/js_bridge_service.dart';
import '../../services/firebase_storage_service.dart';
import '../../services/photo_optimization_service.dart';
import '../../utils/security_validators.dart';

class ReportPhotoUploadResult {
  const ReportPhotoUploadResult({
    required this.incidentId,
    required this.downloadUrl,
    required this.storagePath,
    required this.fileName,
    required this.sizeMb,
  });

  final String incidentId;
  final String downloadUrl;
  final String storagePath;
  final String fileName;
  final double sizeMb;
}

typedef ReportMapPickerBuilder =
    Widget Function({
      required double initialLat,
      required double initialLng,
      required String? initialBarangay,
      required void Function(double lat, double lng, String suggestedBarangay)
      onLocationChanged,
      required ValueChanged<String> onAddressSelected,
    });

typedef ReportPhotoUploader =
    Future<ReportPhotoUploadResult?> Function({
      required String? existingDraftIncidentId,
      required String reporterUid,
    });

class ReportScreen extends StatefulWidget {
  const ReportScreen({
    super.key,
    this.mapPickerBuilder,
    this.photoUploader,
    this.draftPhotoLifecycle,
    this.initialIncidentDateTime,
  });

  @visibleForTesting
  final ReportMapPickerBuilder? mapPickerBuilder;

  @visibleForTesting
  final ReportPhotoUploader? photoUploader;

  @visibleForTesting
  final DraftPhotoLifecycle? draftPhotoLifecycle;

  @visibleForTesting
  final DateTime? initialIncidentDateTime;

  @override
  State<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends State<ReportScreen> {
  final _formKey = GlobalKey<FormState>();
  final _scrollController = ScrollController();

  final _addressController = TextEditingController();
  final _descriptionController = TextEditingController();

  DateTime _incidentDateTime = DateTime.now();
  String? _selectedBarangay;
  String? _selectedCategory;
  bool _showAdditionalDetails = false;
  bool _isReviewing = false;
  bool _isSubmittingLocal = false;

  double _latitude = AppConstants.defaultLat;
  double _longitude = AppConstants.defaultLng;
  bool _locationIsKnown = false;

  String? _attachedPhotoUrl;
  String? _attachedPhotoStoragePath;
  String? _draftIncidentId;
  String? _attachedPhotoFileName;
  double? _attachedPhotoSizeMb;
  String? _photoSecurityError;
  bool _isCompressingPhoto = false;
  late final DraftPhotoLifecycle _draftPhotoLifecycle;

  @override
  void initState() {
    super.initState();
    _incidentDateTime = widget.initialIncidentDateTime ?? DateTime.now();
    _draftPhotoLifecycle = widget.draftPhotoLifecycle ?? DraftPhotoLifecycle();
  }

  String _formatIncidentDate(DateTime dt) {
    final now = DateTime.now();
    final isToday =
        dt.year == now.year && dt.month == now.month && dt.day == now.day;
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final dateStr = '${months[dt.month - 1]} ${dt.day}, ${dt.year}';
    return isToday ? 'Today ($dateStr)' : dateStr;
  }

  String _formatIncidentTime(DateTime dt) {
    final hour = dt.hour > 12 ? dt.hour - 12 : (dt.hour == 0 ? 12 : dt.hour);
    final minute = dt.minute.toString().padLeft(2, '0');
    final ampm = dt.hour >= 12 ? 'PM' : 'AM';
    return '$hour:$minute $ampm';
  }

  Future<void> _pickIncidentDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _incidentDateTime,
      firstDate: DateTime.now().subtract(const Duration(days: 30)),
      lastDate: DateTime.now(),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: const ColorScheme.light(
              primary: Color(0xFF0066FF),
              onPrimary: Color(0xFFFFFFFF),
              onSurface: Color(0xFF0F172A),
            ),
          ),
          child: child!,
        );
      },
    );
    if (picked != null) {
      setState(() {
        _incidentDateTime = DateTime(
          picked.year,
          picked.month,
          picked.day,
          _incidentDateTime.hour,
          _incidentDateTime.minute,
        );
      });
    }
  }

  Future<void> _pickIncidentTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_incidentDateTime),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: const ColorScheme.light(
              primary: Color(0xFF0066FF),
              onPrimary: Color(0xFFFFFFFF),
              onSurface: Color(0xFF0F172A),
            ),
          ),
          child: child!,
        );
      },
    );
    if (picked != null) {
      setState(() {
        _incidentDateTime = DateTime(
          _incidentDateTime.year,
          _incidentDateTime.month,
          _incidentDateTime.day,
          picked.hour,
          picked.minute,
        );
      });
    }
  }

  @override
  void dispose() {
    unawaited(_draftPhotoLifecycle.onDispose());
    _scrollController.dispose();
    _addressController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  void _showPhotoPickerOptions() {
    setState(() => _photoSecurityError = null);
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFFFFFFFF),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Attach Photo Evidence',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEFF6FF),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: const Color(0xFFBFDBFE)),
                      ),
                      child: const Row(
                        children: [
                          Icon(
                            Icons.security,
                            size: 12,
                            color: Color(0xFF2563EB),
                          ),
                          SizedBox(width: 4),
                          Text(
                            'Max 5MB Limit',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF1D4ED8),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const Text(
                  'Strict security policy enforced: Photos must not exceed 5MB. Supported formats: JPG, PNG, WEBP.',
                  style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                ),
                const SizedBox(height: 20),
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEFF6FF),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.file_upload_outlined,
                      color: Color(0xFF0066FF),
                    ),
                  ),
                  title: const Text(
                    'Choose File from Device',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: const Text(
                    'Enforces 5MB security check & file inspection',
                    style: TextStyle(fontSize: 12),
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    _pickPhotoFromDevice();
                  },
                ),
                if (_attachedPhotoUrl != null) ...[
                  const SizedBox(height: 8),
                  ListTile(
                    leading: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF2F2),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.delete_outline_rounded,
                        color: Color(0xFFDC2626),
                      ),
                    ),
                    title: const Text(
                      'Remove Attached Photo',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: Color(0xFFDC2626),
                      ),
                    ),
                    subtitle: const Text(
                      'Clear current evidence photo',
                      style: TextStyle(fontSize: 12),
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    onTap: () {
                      Navigator.pop(ctx);
                      _removePhoto();
                    },
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _pickPhotoFromDevice() async {
    final auth = context.read<AuthProvider>();
    final user = auth.currentUser;

    setState(() {
      _isCompressingPhoto = true;
      _photoSecurityError = null;
    });

    try {
      if (widget.photoUploader != null) {
        if (user == null || user.uid.isEmpty) {
          setState(() {
            _isCompressingPhoto = false;
            _photoSecurityError = 'Please sign in before attaching a photo.';
          });
          if (mounted) {
            _showSecurityAlert('Please sign in before attaching a photo.');
          }
          return;
        }
        final uploaded = await widget.photoUploader!(
          existingDraftIncidentId: _draftIncidentId,
          reporterUid: user.uid,
        );
        if (!mounted) return;
        if (uploaded == null) {
          setState(() => _isCompressingPhoto = false);
          return;
        }
        _draftIncidentId ??= uploaded.incidentId;
        final uploadOutcome = await _draftPhotoLifecycle.onUploadCompleted(
          storagePath: uploaded.storagePath,
          incidentId: _draftIncidentId!,
          ownerUid: user.uid,
        );
        if (!mounted) return;
        if (!uploadOutcome.attached) {
          setState(() => _isCompressingPhoto = false);
          return;
        }
        setState(() {
          _attachedPhotoUrl = uploaded.downloadUrl;
          _attachedPhotoStoragePath = uploaded.storagePath;
          _attachedPhotoFileName = uploaded.fileName;
          _attachedPhotoSizeMb = uploaded.sizeMb;
          _isCompressingPhoto = false;
          _photoSecurityError = uploadOutcome.previousDeleted
              ? null
              : 'The new photo is attached, but the previous upload could not be removed.';
        });
        return;
      }

      final ImagePicker picker = ImagePicker();

      final ImageSource? source = await showDialog<ImageSource>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Select Photo Source'),
          content: const Text('Choose how to add the photo evidence'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, ImageSource.camera),
              child: const Text('Camera'),
            ),
            TextButton(
              onPressed: () =>
                  Navigator.pop(dialogContext, ImageSource.gallery),
              child: const Text('Gallery'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
          ],
        ),
      );

      if (source == null) {
        setState(() => _isCompressingPhoto = false);
        return;
      }

      final XFile? image = await picker.pickImage(
        source: source,
        maxWidth: 1920,
        maxHeight: 1080,
        imageQuality: 85,
      );

      if (!mounted) return;
      if (image == null) {
        setState(() => _isCompressingPhoto = false);
        return;
      }

      if (user == null || user.uid.isEmpty) {
        setState(() {
          _isCompressingPhoto = false;
          _photoSecurityError = 'Please sign in before attaching a photo.';
        });
        if (mounted) {
          _showSecurityAlert('Please sign in before attaching a photo.');
        }
        return;
      }

      setState(() {
        _photoSecurityError = null;
      });

      try {
        final incidentId = _draftIncidentId ??= FirebaseFirestore.instance
            .collection('incidents')
            .doc()
            .id;
        final sourceBytes = await image.readAsBytes();
        final optimizedBytes = await PhotoOptimizationService.optimizeBytes(
          sourceBytes,
        );
        final optimizedSizeMb = optimizedBytes.length / (1024 * 1024);
        final storageResult = await FirebaseStorageService.instance
            .uploadPhotoBytes(
              bytes: optimizedBytes,
              incidentId: incidentId,
              reporterUid: user.uid,
              contentType: 'image/jpeg',
            );

        final uploadOutcome = await _draftPhotoLifecycle.onUploadCompleted(
          storagePath: storageResult.storagePath,
          incidentId: incidentId,
          ownerUid: user.uid,
        );
        if (!mounted) return;
        if (!uploadOutcome.attached) {
          setState(() => _isCompressingPhoto = false);
          return;
        }
        setState(() {
          _attachedPhotoUrl = storageResult.downloadUrl;
          _attachedPhotoStoragePath = storageResult.storagePath;
          _attachedPhotoFileName = image.name;
          _attachedPhotoSizeMb = optimizedSizeMb;
          _isCompressingPhoto = false;
          _photoSecurityError = uploadOutcome.previousDeleted
              ? null
              : 'The new photo is attached, but the previous upload could not be removed.';
        });

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: const Color(0xFF15803D),
              content: Row(
                children: [
                  const Icon(
                    Icons.check_circle_outline,
                    color: Color(0xFFFFFFFF),
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Photo uploaded & attached (${optimizedSizeMb.toStringAsFixed(2)} MB / 5MB max)',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
              duration: const Duration(seconds: 3),
            ),
          );
        }
      } catch (e) {
        if (!mounted) return;
        final message = e is PhotoOptimizationException
            ? e.message
            : 'Failed to upload photo: $e';
        setState(() {
          _isCompressingPhoto = false;
          _photoSecurityError = message;
        });
        if (mounted) _showSecurityAlert(message);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isCompressingPhoto = false;
        _photoSecurityError = 'Error reading photo evidence: $e';
      });
    }
  }

  Future<void> _removePhoto() async {
    if (_draftPhotoLifecycle.currentStoragePath != null) {
      try {
        await _draftPhotoLifecycle.removeCurrentDraft();
      } catch (error) {
        if (mounted) {
          _showSecurityAlert('Could not remove the attached photo: $error');
        }
        return;
      }
    }
    if (!mounted) return;
    setState(() {
      _attachedPhotoUrl = null;
      _attachedPhotoStoragePath = null;
      _attachedPhotoFileName = null;
      _attachedPhotoSizeMb = null;
      _photoSecurityError = null;
    });
  }

  void _showSecurityAlert(String message) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFFFFFFFF),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.shield_outlined, color: Color(0xFFDC2626), size: 24),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Security Restriction',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 16,
                  color: Color(0xFF0F172A),
                ),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              message,
              style: const TextStyle(
                color: Color(0xFF334155),
                fontSize: 13,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF2F2),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFFCA5A5)),
              ),
              child: const Row(
                children: [
                  Icon(Icons.lock_outline, color: Color(0xFFDC2626), size: 16),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Evidence file size is strictly capped at 5.00 MB to protect dispatch bandwidth and prevent denial-of-service abuse.',
                      style: TextStyle(
                        color: Color(0xFF991B1B),
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: const Color(0xFFFFFFFF),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            child: const Text('Understood'),
          ),
        ],
      ),
    );
  }

  ({String description, String address})? _validateReportInputs({
    required bool validateFormWidget,
  }) {
    if (validateFormWidget && _formKey.currentState?.validate() != true) {
      return null;
    }

    if (!_locationIsKnown) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Choose the incident location using search, the map, or My location before submitting.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return null;
    }

    if (_selectedCategory == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Choose the type of emergency before submitting.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return null;
    }

    if (_incidentDateTime.isAfter(DateTime.now())) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Incident date and time cannot be in the future.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return null;
    }

    final descValidation = SecurityValidators.validateDescription(
      _descriptionController.text.trim(),
    );
    if (!descValidation.isValid) {
      _showSecurityAlert(descValidation.firstError);
      return null;
    }

    if (_attachedPhotoSizeMb != null &&
        _attachedPhotoSizeMb! > AppConstants.maxPhotoEvidenceSizeMB) {
      _showSecurityAlert(
        'Cannot transmit emergency report: Photo evidence exceeds the 5MB security limit.',
      );
      return null;
    }

    if (_attachedPhotoUrl == null || _attachedPhotoUrl!.isEmpty) {
      _showSecurityAlert(
        'Photo evidence is required before submitting an incident.',
      );
      return null;
    }

    final addressValidation = SecurityValidators.validateAddress(
      _addressController.text.trim().isNotEmpty
          ? _addressController.text.trim()
          : _selectedBarangay ?? 'Iloilo City',
    );
    if (!addressValidation.isValid) {
      _showSecurityAlert(addressValidation.firstError);
      return null;
    }

    return (
      description: descValidation.sanitized,
      address: addressValidation.sanitized,
    );
  }

  void _enterReviewStage() {
    if (_isCompressingPhoto || _isSubmittingLocal) return;
    final validated = _validateReportInputs(validateFormWidget: true);
    if (validated == null) return;
    setState(() => _isReviewing = true);
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
  }

  void _returnToEditStage() {
    if (_isSubmittingLocal || context.read<IncidentProvider>().isSubmitting) {
      return;
    }
    setState(() => _isReviewing = false);
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
  }

  Future<void> _submit() async {
    if (!_isReviewing || _isSubmittingLocal) return;
    final incidentProvider = context.read<IncidentProvider>();
    if (incidentProvider.isSubmitting) return;

    final validated = _validateReportInputs(validateFormWidget: false);
    if (validated == null) return;

    final auth = context.read<AuthProvider>();
    final user = auth.currentUser;
    final reporterName = user?.fullName ?? 'Anonymous Citizen';
    final reporterPhone = user?.phoneNumber ?? '+63 900 000 0000';
    final reporterId =
        user?.uid ?? 'guest_${DateTime.now().millisecondsSinceEpoch}';

    setState(() => _isSubmittingLocal = true);
    try {
      _draftPhotoLifecycle.beginSubmission();
      final result = await incidentProvider.submitIncident(
        reporterId: reporterId,
        reporterName: reporterName,
        reporterPhone: reporterPhone,
        category: _selectedCategory!,
        description: validated.description,
        barangay: _selectedBarangay ?? 'Iloilo City',
        latitude: _latitude,
        longitude: _longitude,
        locationIsKnown: _locationIsKnown,
        address: validated.address,
        photoUrl: _attachedPhotoUrl ?? '',
        incidentId: _draftIncidentId,
        photoStoragePath: _attachedPhotoStoragePath,
        isSevere: false,
        incidentTime: _incidentDateTime,
      );

      if (result != null) {
        _draftPhotoLifecycle.markSubmitted();
      } else {
        unawaited(
          _draftPhotoLifecycle.markSubmissionFailed(
            confirmedNotPersisted:
                incidentProvider.lastSubmissionFailureConfirmed,
            alreadyCleaned: incidentProvider.lastSubmissionPhotoCleaned,
          ),
        );
      }

      if (result != null && mounted) {
        final isServerSubmitted = incidentProvider.usesFirebase;
        if (isServerSubmitted) {
          JsBridgeService.playEmergencyTone('success');
          JsBridgeService.showEmergencyNotification(
            'SUGID Emergency Report Transmitted',
            'Incident reference #${result.id} is queued for CDRRMO verification.',
          );
        }
        _showSuccessDialog(result.id, isServerSubmitted: isServerSubmitted);
      } else if (mounted) {
        if (incidentProvider.lastSubmissionPhotoCleaned) {
          setState(() {
            _attachedPhotoUrl = null;
            _attachedPhotoStoragePath = null;
            _attachedPhotoFileName = null;
            _attachedPhotoSizeMb = null;
            _isReviewing = false;
          });
        }
        final error = incidentProvider.errorMessage;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error ??
                  'The incident could not be submitted. Please try again.',
            ),
            backgroundColor: const Color(0xFFDC2626),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSubmittingLocal = false);
      }
    }
  }

  void _showSuccessDialog(
    String incidentId, {
    required bool isServerSubmitted,
  }) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return AlertDialog(
          backgroundColor: const Color(0xFFFFFFFF),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: const BoxDecoration(
                  color: Color(0xFFEFF6FF),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.check_circle_rounded,
                  color: Color(0xFF0066FF),
                  size: 48,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                isServerSubmitted ? 'Report submitted' : 'Demo report created',
                style: TextStyle(
                  color: Color(0xFF0F172A),
                  fontWeight: FontWeight.w900,
                  fontSize: 18,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                'Incident Reference: #$incidentId',
                style: const TextStyle(
                  color: Color(0xFF0066FF),
                  fontWeight: FontWeight.w800,
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                isServerSubmitted
                    ? 'Your emergency report and pinned GPS location have been submitted to the CDRRMO Iloilo Operations Center.'
                    : 'This report is only part of the local demo session. It has not been sent to emergency responders.',
                style: TextStyle(color: Color(0xFF64748B), fontSize: 12),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    final navigator = Navigator.of(context);
                    if (navigator.canPop()) {
                      navigator.pop();
                    } else {
                      navigator.pushReplacementNamed('/citizen');
                    }
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0066FF),
                    foregroundColor: const Color(0xFFFFFFFF),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text(
                    'Back to Dashboard',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isSubmitting =
        _isSubmittingLocal || context.watch<IncidentProvider>().isSubmitting;

    return PopScope(
      canPop: !_isReviewing && !isSubmitting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _isReviewing && !isSubmitting) {
          _returnToEditStage();
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFFF8FAFC),
        appBar: AppBar(
          backgroundColor: const Color(0xFFFFFFFF),
          elevation: 0,
          leading: IconButton(
            icon: const Icon(
              Icons.arrow_back_rounded,
              color: Color(0xFF0F172A),
            ),
            onPressed: isSubmitting
                ? null
                : () {
                    if (_isReviewing) {
                      _returnToEditStage();
                    } else {
                      Navigator.pop(context);
                    }
                  },
          ),
          title: Text(
            _isReviewing ? 'Review Report' : 'Report an emergency',
            style: const TextStyle(
              color: Color(0xFF0F172A),
              fontWeight: FontWeight.w800,
              fontSize: 17,
            ),
          ),
          centerTitle: false,
          bottom: const PreferredSize(
            preferredSize: Size.fromHeight(1),
            child: Divider(height: 1, color: Color(0xFFE2E8F0)),
          ),
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: SingleChildScrollView(
              controller: _scrollController,
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Offstage(
                    offstage: _isReviewing,
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                  _fieldLabel('What happened?'),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      _categoryTile(
                        'Accident',
                        Icons.directions_car_rounded,
                        'Road accident',
                      ),
                      const SizedBox(width: 8),
                      _categoryTile(
                        'Fire',
                        Icons.local_fire_department_rounded,
                        'Fire',
                      ),
                      const SizedBox(width: 8),
                      _categoryTile('Flood', Icons.tsunami_rounded, 'Flood'),
                      const SizedBox(width: 8),
                      _categoryTile(
                        'Hazard',
                        Icons.shield_rounded,
                        'Hazard / Crime',
                      ),
                    ],
                  ),
                  if (_selectedCategory == null)
                    const Padding(
                      padding: EdgeInsets.only(top: 6),
                      child: Text(
                        'Choose one to continue.',
                        style: TextStyle(
                          color: Color(0xFF475569),
                          fontSize: 13,
                        ),
                      ),
                    ),
                  const SizedBox(height: 20),

                  _fieldLabel('Where is it happening?'),
                  const SizedBox(height: 4),
                  const Text(
                    'Search a subdivision, landmark, or address, use My location, or tap the map.',
                    style: TextStyle(color: Color(0xFF475569), fontSize: 13),
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child:
                        widget.mapPickerBuilder?.call(
                          initialLat: _latitude,
                          initialLng: _longitude,
                          initialBarangay: _selectedBarangay,
                          onLocationChanged: (lat, lng, suggestedBarangay) {
                            setState(() {
                              final locationMoved =
                                  (_latitude - lat).abs() > 0.00001 ||
                                  (_longitude - lng).abs() > 0.00001;
                              if (locationMoved) _addressController.clear();
                              _latitude = lat;
                              _longitude = lng;
                              _locationIsKnown = true;
                              if (AppConstants.barangays.contains(
                                suggestedBarangay,
                              )) {
                                _selectedBarangay = suggestedBarangay;
                              }
                            });
                          },
                          onAddressSelected: (address) {
                            _addressController.text = address;
                          },
                        ) ??
                        IncidentMapPicker(
                          initialLat: _latitude,
                          initialLng: _longitude,
                          initialBarangay: _selectedBarangay,
                          onLocationChanged: (lat, lng, suggestedBarangay) {
                            setState(() {
                              final locationMoved =
                                  (_latitude - lat).abs() > 0.00001 ||
                                  (_longitude - lng).abs() > 0.00001;
                              if (locationMoved) _addressController.clear();
                              _latitude = lat;
                              _longitude = lng;
                              _locationIsKnown = true;
                              if (AppConstants.barangays.contains(
                                suggestedBarangay,
                              )) {
                                _selectedBarangay = suggestedBarangay;
                              }
                            });
                          },
                          onAddressSelected: (address) {
                            _addressController.text = address;
                          },
                        ),
                  ),
                  if (!_locationIsKnown)
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Text(
                        'Location is required. The starting pin is only a preview and will not be submitted.',
                        style: TextStyle(
                          color: Color(0xFFB45309),
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  const SizedBox(height: 12),
                  _fieldLabel('Nearby landmark (optional)'),
                  const SizedBox(height: 6),
                  TextFormField(
                    controller: _addressController,
                    maxLength: 240,
                    style: const TextStyle(
                      color: Color(0xFF0F172A),
                      fontSize: 14,
                    ),
                    decoration: _inputDecoration(
                      'Building, entrance, or subdivision name',
                    ).copyWith(counterText: ''),
                  ),
                  const SizedBox(height: 20),

                  _fieldLabel('What should responders know?'),
                  const SizedBox(height: 6),
                  TextFormField(
                    controller: _descriptionController,
                    maxLines: 3,
                    maxLength: 1000,
                    style: const TextStyle(
                      color: Color(0xFF0F172A),
                      fontSize: 14,
                    ),
                    validator: (v) {
                      final description = v?.trim() ?? '';
                      if (description.length < 10) {
                        return 'Add a short description (at least 10 characters).';
                      }
                      if (description.length > 1000) {
                        return 'Keep the description under 1,000 characters.';
                      }
                      return null;
                    },
                    decoration: InputDecoration(
                      hintText: 'Example: Smoke is coming from a house; two people may be inside.',
                      hintStyle: const TextStyle(
                        color: Color(0xFF94A3B8),
                        fontSize: 13,
                      ),
                      filled: true,
                      fillColor: const Color(0xFFFFFFFF),
                      contentPadding: const EdgeInsets.all(16),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(
                          color: Color(0xFF0066FF),
                          width: 2,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    childrenPadding: const EdgeInsets.only(bottom: 16),
                    initiallyExpanded: _showAdditionalDetails,
                    onExpansionChanged: (expanded) =>
                        setState(() => _showAdditionalDetails = expanded),
                    title: const Text(
                      'Add details (optional)',
                      style: TextStyle(
                        color: Color(0xFF334155),
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    subtitle: Text(
                      'Incident time and barangay',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _fieldLabel('Date'),
                                const SizedBox(height: 6),
                                _pickerField(
                                  Icons.calendar_today_outlined,
                                  _formatIncidentDate(_incidentDateTime),
                                  _pickIncidentDate,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _fieldLabel('Time'),
                                const SizedBox(height: 6),
                                _pickerField(
                                  Icons.access_time_rounded,
                                  _formatIncidentTime(_incidentDateTime),
                                  _pickIncidentTime,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        initialValue: _selectedBarangay,
                        dropdownColor: const Color(0xFFFFFFFF),
                        style: const TextStyle(
                          color: Color(0xFF0F172A),
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                        decoration: _inputDecoration('Barangay (optional)')
                            .copyWith(
                              labelText: 'Barangay (optional)',
                              prefixIcon: const Icon(
                                Icons.location_city_outlined,
                              ),
                            ),
                        items: AppConstants.barangays
                            .map(
                              (barangay) => DropdownMenuItem(
                                value: barangay,
                                child: Text(barangay),
                              ),
                            )
                            .toList(),
                        onChanged: (value) {
                          if (value != null) {
                            setState(() => _selectedBarangay = value);
                          }
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),

                  Row(
                    children: [
                      Expanded(
                        child: _fieldLabel('Photo of the scene (required)'),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEFF6FF),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: const Color(0xFFBFDBFE)),
                        ),
                        child: const Row(
                          children: [
                            Icon(
                              Icons.shield_outlined,
                              size: 12,
                              color: Color(0xFF2563EB),
                            ),
                            SizedBox(width: 4),
                            Text(
                              'Up to 5 MB',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF1D4ED8),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  InkWell(
                    onTap: _showPhotoPickerOptions,
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      width: double.infinity,
                      constraints: const BoxConstraints(minHeight: 120),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFFFFF),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: _photoSecurityError != null
                              ? const Color(0xFFFCA5A5)
                              : (_attachedPhotoUrl != null
                                    ? const Color(0xFF86EFAC)
                                    : const Color(0xFFCBD5E1)),
                          width: _attachedPhotoUrl != null ? 1.5 : 1,
                        ),
                      ),
                      child: _isCompressingPhoto
                          ? const Padding(
                              padding: EdgeInsets.all(12),
                              child: PhotoSkeleton(
                                height: 120,
                                label: 'Checking the photo…',
                                borderRadius: BorderRadius.all(
                                  Radius.circular(10),
                                ),
                              ),
                            )
                          : _attachedPhotoUrl != null
                          ? SizedBox(
                              height: 120,
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(14),
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    Image.network(
                                      _attachedPhotoUrl!,
                                      fit: BoxFit.cover,
                                      errorBuilder: (ctx, err, stack) =>
                                          const Center(
                                            child: Icon(
                                              Icons.broken_image,
                                              color: Color(0xFF9E9E9E),
                                            ),
                                          ),
                                    ),
                                    Positioned(
                                      left: 8,
                                      right: 8,
                                      bottom: 8,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFF000000).withValues(
                                            alpha: 0.75,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                        ),
                                        child: Row(
                                          children: [
                                            const Icon(
                                              Icons.verified,
                                              color: Color(0xFF4ADE80),
                                              size: 14,
                                            ),
                                            const SizedBox(width: 6),
                                            Expanded(
                                              child: Text(
                                                '${_attachedPhotoFileName ?? "Scene Photo"} • ${_attachedPhotoSizeMb != null ? "${_attachedPhotoSizeMb!.toStringAsFixed(2)} MB" : "< 1 MB"} (Under 5MB limit)',
                                                style: const TextStyle(
                                                  color: Color(0xFFFFFFFF),
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    Positioned(
                                      right: 8,
                                      top: 8,
                                      child: Row(
                                        children: [
                                          CircleAvatar(
                                            radius: 14,
                                            backgroundColor: const Color(0x8A000000),
                                            child: IconButton(
                                              padding: EdgeInsets.zero,
                                              icon: const Icon(
                                                Icons.edit_outlined,
                                                color: Color(0xFFFFFFFF),
                                                size: 14,
                                              ),
                                              onPressed:
                                                  _showPhotoPickerOptions,
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          CircleAvatar(
                                            radius: 14,
                                            backgroundColor: const Color(
                                              0xFFDC2626,
                                            ),
                                            child: IconButton(
                                              padding: EdgeInsets.zero,
                                              icon: const Icon(
                                                Icons.close,
                                                color: Color(0xFFFFFFFF),
                                                size: 14,
                                              ),
                                              onPressed: _removePhoto,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            )
                          : const Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 14,
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    Icons.camera_alt_outlined,
                                    color: Color(0xFF0066FF),
                                    size: 28,
                                  ),
                                  SizedBox(height: 6),
                                  Text(
                                    'Add a photo of the scene',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: Color(0xFF1E293B),
                                      fontWeight: FontWeight.w700,
                                      fontSize: 15,
                                    ),
                                  ),
                                  SizedBox(height: 2),
                                  Text(
                                    'Needed to send a report. JPG, PNG or WEBP, up to 5 MB.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: Color(0xFF475569),
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                    ),
                  ),
                  if (_photoSecurityError != null) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF2F2),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFFCA5A5)),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.shield_outlined,
                            color: Color(0xFFDC2626),
                            size: 18,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _photoSecurityError!,
                              style: const TextStyle(
                                color: Color(0xFFB91C1C),
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 28),

                  SizedBox(
                    width: double.infinity,
                    height: 54,
                    child: ElevatedButton(
                      key: const Key('report-continue-review-button'),
                      onPressed: (_isCompressingPhoto || isSubmitting)
                          ? null
                          : _enterReviewStage,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0066FF),
                        foregroundColor: const Color(0xFFFFFFFF),
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(27),
                        ),
                        shadowColor: const Color(0x400066FF),
                      ),
                      child: const Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Flexible(
                            child: Text(
                              'Continue to Review',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.3,
                              ),
                            ),
                          ),
                          SizedBox(width: 8),
                          Icon(Icons.arrow_forward_rounded, size: 20),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 30),
                        ],
                      ),
                    ),
                  ),
                  if (_isReviewing) _buildReviewStage(context, isSubmitting),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildReviewStage(BuildContext context, bool isSubmitting) {
    final trimmedDescription = _descriptionController.text.trim();
    final trimmedAddress = _addressController.text.trim();
    final selectedBarangay = _selectedBarangay?.trim();

    return Column(
      key: const Key('report-review-stage'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Review Report',
          style: TextStyle(
            color: Color(0xFF0F172A),
            fontSize: 20,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 4),
        const Text(
          'Confirm the emergency details below before sending your report to the Iloilo City CDRRMO Command Center.',
          style: TextStyle(color: Color(0xFF475569), fontSize: 13, height: 1.4),
        ),
        const SizedBox(height: 16),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: const Color(0xFFFFFFFF),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _reviewSection(
                label: 'Incident Type',
                value: _selectedCategory ?? '',
                valueKey: const Key('review-incident-type'),
                icon: _iconForCategory(_selectedCategory),
              ),
              const Divider(height: 24, color: Color(0xFFE2E8F0)),
              _reviewSection(
                label: 'Description',
                value: trimmedDescription,
                valueKey: const Key('review-incident-description'),
                icon: Icons.description_outlined,
              ),
              const Divider(height: 24, color: Color(0xFFE2E8F0)),
              const Text(
                'Photo Evidence',
                style: TextStyle(
                  color: Color(0xFF64748B),
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              if (_attachedPhotoUrl != null && _attachedPhotoUrl!.isNotEmpty)
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Image.network(
                        _attachedPhotoUrl!,
                        key: const Key('review-photo-preview'),
                        width: double.infinity,
                        height: 180,
                        fit: BoxFit.cover,
                        errorBuilder: (ctx, err, stack) => Container(
                          width: double.infinity,
                          height: 140,
                          color: const Color(0xFFF1F5F9),
                          alignment: Alignment.center,
                          padding: const EdgeInsets.all(12),
                          child: const Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.photo_outlined,
                                color: Color(0xFF64748B),
                                size: 28,
                              ),
                              SizedBox(height: 6),
                              Text(
                                'Photo attached and ready for submission.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: Color(0xFF475569),
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (_attachedPhotoFileName != null ||
                          _attachedPhotoSizeMb != null)
                        Container(
                          width: double.infinity,
                          color: const Color(0xFFF8FAFC),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          child: Text(
                            '${_attachedPhotoFileName ?? "Attached photo"}'
                            '${_attachedPhotoSizeMb != null ? " · ${_attachedPhotoSizeMb!.toStringAsFixed(2)} MB" : ""}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Color(0xFF475569),
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              const Divider(height: 24, color: Color(0xFFE2E8F0)),
              const Text(
                'Location',
                style: TextStyle(
                  color: Color(0xFF64748B),
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 2),
                    child: Icon(
                      Icons.location_on_outlined,
                      size: 18,
                      color: Color(0xFF0066FF),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (trimmedAddress.isNotEmpty)
                          Text(
                            trimmedAddress,
                            key: const Key('review-location-address'),
                            style: const TextStyle(
                              color: Color(0xFF0F172A),
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        if (selectedBarangay != null &&
                            selectedBarangay.isNotEmpty) ...[
                          if (trimmedAddress.isNotEmpty)
                            const SizedBox(height: 2),
                          Text(
                            selectedBarangay,
                            key: const Key('review-location-barangay'),
                            style: TextStyle(
                              color: trimmedAddress.isNotEmpty
                                  ? const Color(0xFF475569)
                                  : const Color(0xFF0F172A),
                              fontSize: trimmedAddress.isNotEmpty ? 13 : 14,
                              fontWeight: trimmedAddress.isNotEmpty
                                  ? FontWeight.w600
                                  : FontWeight.w700,
                            ),
                          ),
                        ],
                        const SizedBox(height: 2),
                        Text(
                          '${_latitude.toStringAsFixed(5)}° N, ${_longitude.toStringAsFixed(5)}° E',
                          key: const Key('review-location-coordinates'),
                          style: const TextStyle(
                            color: Color(0xFF64748B),
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const Divider(height: 24, color: Color(0xFFE2E8F0)),
              _reviewSection(
                label: 'Incident Occurred',
                value:
                    '${_formatIncidentDate(_incidentDateTime)} · ${_formatIncidentTime(_incidentDateTime)}',
                valueKey: const Key('review-incident-datetime'),
                icon: Icons.event_outlined,
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        SizedBox(
          width: double.infinity,
          height: 50,
          child: OutlinedButton.icon(
            key: const Key('report-back-to-edit-button'),
            onPressed: isSubmitting ? null : _returnToEditStage,
            icon: const Icon(Icons.edit_outlined, size: 18),
            label: const Text(
              'Back to Edit',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFF0F172A),
              side: const BorderSide(color: Color(0xFFCBD5E1)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(25),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          height: 54,
          child: ElevatedButton(
            key: const Key('report-final-submit-button'),
            onPressed: isSubmitting ? null : _submit,
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF0066FF),
              foregroundColor: const Color(0xFFFFFFFF),
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(27),
              ),
              shadowColor: const Color(0x400066FF),
            ),
            child: isSubmitting
                ? const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Color(0xFFFFFFFF),
                        ),
                      ),
                      SizedBox(width: 10),
                      Flexible(
                        child: Text(
                          'Waiting for confirmation',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  )
                : const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Flexible(
                        child: Text(
                          'Report Emergency',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.3,
                          ),
                        ),
                      ),
                      SizedBox(width: 8),
                      Icon(Icons.notifications_active_rounded, size: 20),
                    ],
                  ),
          ),
        ),
        if (isSubmitting)
          const Padding(
            padding: EdgeInsets.only(top: 10),
            child: Text(
              'Keep this page open while SUGID waits for the server. Do not submit again. If the situation is urgent, use the Emergency directory to contact responders directly.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Color(0xFF7C2D12),
                fontSize: 12,
                height: 1.4,
              ),
            ),
          ),
        const SizedBox(height: 30),
      ],
    );
  }

  Widget _reviewSection({
    required String label,
    required String value,
    required Key valueKey,
    required IconData icon,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            color: Color(0xFF64748B),
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(icon, size: 18, color: const Color(0xFF0066FF)),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                value,
                key: valueKey,
                style: const TextStyle(
                  color: Color(0xFF0F172A),
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  height: 1.4,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  IconData _iconForCategory(String? category) {
    switch (category) {
      case 'Fire':
        return Icons.local_fire_department_rounded;
      case 'Flood':
        return Icons.tsunami_rounded;
      case 'Accident':
        return Icons.directions_car_rounded;
      case 'Hazard':
      default:
        return Icons.shield_rounded;
    }
  }

  Widget _fieldLabel(String label) {
    return Text(
      label,
      style: const TextStyle(
        color: Color(0xFF0F172A),
        fontWeight: FontWeight.w700,
        fontSize: 15,
      ),
    );
  }

  InputDecoration _inputDecoration(String hint) {
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(color: Color(0xFF94A3B8), fontSize: 13),
      filled: true,
      fillColor: const Color(0xFFFFFFFF),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFF0066FF), width: 2),
      ),
    );
  }

  Widget _pickerField(IconData icon, String text, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        decoration: BoxDecoration(
          color: const Color(0xFFFFFFFF),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Row(
          children: [
            Icon(icon, color: const Color(0xFF64748B), size: 16),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Color(0xFF0F172A),
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _categoryTile(String category, IconData icon, String label) {
    final isSelected = _selectedCategory == category;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _selectedCategory = category),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: isSelected ? const Color(0xFF0066FF) : const Color(0xFFFFFFFF),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isSelected
                  ? const Color(0xFF0066FF)
                  : const Color(0xFFE2E8F0),
              width: isSelected ? 2 : 1,
            ),
            boxShadow: isSelected
                ? [
                    BoxShadow(
                      color: const Color(0xFF0066FF).withValues(alpha: 0.3),
                      blurRadius: 8,
                      offset: const Offset(0, 3),
                    ),
                  ]
                : null,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                color: isSelected ? const Color(0xFFFFFFFF) : const Color(0xFF64748B),
                size: 22,
              ),
              const SizedBox(height: 6),
              Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: isSelected ? const Color(0xFFFFFFFF) : const Color(0xFF475569),
                  fontSize: 10,
                  fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
