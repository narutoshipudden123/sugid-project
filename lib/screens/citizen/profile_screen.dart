import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../config/constants.dart';
import '../../models/user_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/incident_provider.dart';
import '../../services/firebase_citizen_auth_service.dart';
import '../../widgets/app_nav_bar.dart';
import '../../widgets/incident_sync_banner.dart';
import '../../widgets/skeleton_loader.dart';
import '../../widgets/status_badge.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _nameController;
  late TextEditingController _phoneController;
  late TextEditingController _contactNameController;
  late TextEditingController _contactPhoneController;

  String? _selectedBarangay;
  String? _syncedUid;
  String _lastSyncedFullName = '';
  String? _lastSyncedBarangay;
  String _lastSyncedEmergencyName = '';
  String _lastSyncedEmergencyPhone = '';
  bool _hasUnsavedEdits = false;
  bool _isSaving = false;
  String? _saveError;

  @override
  void initState() {
    super.initState();
    final user = context.read<AuthProvider>().currentUser;
    _nameController = TextEditingController();
    _phoneController = TextEditingController();
    _contactNameController = TextEditingController();
    _contactPhoneController = TextEditingController();
    _applyUserToFields(user, resetFormState: false);
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _contactNameController.dispose();
    _contactPhoneController.dispose();
    super.dispose();
  }

  String _phoneDisplayFor(UserModel? user) {
    final phone = user?.phoneNumber?.trim();
    return (phone != null && phone.isNotEmpty) ? phone : 'No Phone Attached';
  }

  String? _normalizedBarangay(String? raw) {
    final trimmed = raw?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    return trimmed;
  }

  List<String> _barangayOptionsFor(UserModel? user) {
    final options = List<String>.from(AppConstants.barangays);
    final userBarangay = _normalizedBarangay(user?.barangay);
    if (userBarangay != null && !options.contains(userBarangay)) {
      options.insert(0, userBarangay);
    }
    final selected = _normalizedBarangay(_selectedBarangay);
    if (selected != null && !options.contains(selected)) {
      options.insert(0, selected);
    }
    return options;
  }

  void _applyUserToFields(UserModel? user, {required bool resetFormState}) {
    _syncedUid = user?.uid;
    _lastSyncedFullName = user?.fullName ?? '';
    _lastSyncedBarangay = _normalizedBarangay(user?.barangay);
    _lastSyncedEmergencyName = user?.emergencyContactName ?? '';
    _lastSyncedEmergencyPhone = user?.emergencyContactPhone ?? '';

    _nameController.text = _lastSyncedFullName;
    _phoneController.text = _phoneDisplayFor(user);
    _contactNameController.text = _lastSyncedEmergencyName;
    _contactPhoneController.text = _lastSyncedEmergencyPhone;
    _selectedBarangay = _lastSyncedBarangay;
    _hasUnsavedEdits = false;

    if (resetFormState) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _formKey.currentState?.reset();
        }
      });
    }
  }

  void _syncControllersIfNeeded(UserModel? user) {
    final phoneDisplay = _phoneDisplayFor(user);
    if (_phoneController.text != phoneDisplay) {
      _phoneController.text = phoneDisplay;
    }

    if (user?.uid != _syncedUid) {
      _saveError = null;
      _applyUserToFields(user, resetFormState: true);
      return;
    }

    if (_hasUnsavedEdits) {
      return;
    }

    final nextFullName = user?.fullName ?? '';
    final nextBarangay = _normalizedBarangay(user?.barangay);
    final nextEmergencyName = user?.emergencyContactName ?? '';
    final nextEmergencyPhone = user?.emergencyContactPhone ?? '';

    final userChanged =
        nextFullName != _lastSyncedFullName ||
        nextBarangay != _lastSyncedBarangay ||
        nextEmergencyName != _lastSyncedEmergencyName ||
        nextEmergencyPhone != _lastSyncedEmergencyPhone;
    if (userChanged) {
      _applyUserToFields(user, resetFormState: true);
    }
  }

  void _markEdited() {
    if (!_hasUnsavedEdits || _saveError != null) {
      setState(() {
        _hasUnsavedEdits = true;
        _saveError = null;
      });
    }
  }

  String? _validateFullName(String? value) {
    try {
      FirebaseCitizenAuthService.validateProfileFullName(value ?? '');
      return null;
    } on FormatException catch (e) {
      return e.message;
    }
  }

  String? _validateBarangay(String? value) {
    try {
      FirebaseCitizenAuthService.validateProfileBarangay(value ?? '');
      return null;
    } on FormatException catch (e) {
      return e.message;
    }
  }

  String? _validateEmergencyName(String? value) {
    try {
      FirebaseCitizenAuthService.validateOptionalEmergencyContactName(value);
      return null;
    } on FormatException catch (e) {
      return e.message;
    }
  }

  String? _validateEmergencyPhone(String? value) {
    try {
      FirebaseCitizenAuthService.validateAndNormalizeEmergencyContactPhone(
        value,
      );
      return null;
    } on FormatException catch (e) {
      return e.message;
    }
  }

  Future<void> _handleSaveProfile() async {
    final auth = context.read<AuthProvider>();
    if (_isSaving || auth.isSavingProfile || auth.currentUser == null) {
      return;
    }

    setState(() => _saveError = null);
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    setState(() => _isSaving = true);
    final saved = await auth.updateCitizenProfile(
      fullName: _nameController.text,
      barangay: _selectedBarangay ?? '',
      emergencyContactName: _contactNameController.text,
      emergencyContactPhone: _contactPhoneController.text,
    );

    if (!mounted) return;
    if (saved) {
      setState(() {
        _isSaving = false;
        _saveError = null;
        _applyUserToFields(auth.currentUser, resetFormState: false);
      });
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Profile updated successfully.'),
            backgroundColor: Color(0xFF047857),
          ),
        );
    } else {
      setState(() {
        _isSaving = false;
        _saveError =
            auth.errorMessage ??
            'Could not save profile changes. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final incidentProvider = context.watch<IncidentProvider>();
    final user = auth.currentUser;
    _syncControllersIfNeeded(user);

    final isSaving = _isSaving || auth.isSavingProfile;
    final barangayOptions = _barangayOptionsFor(user);
    final selectedBarangayValue =
        (_selectedBarangay != null &&
            barangayOptions.contains(_selectedBarangay))
        ? _selectedBarangay
        : null;
    final userReports = user != null ? incidentProvider.userReports(user.uid) : [];
    final isLoadingReports =
        incidentProvider.usesFirebase && !incidentProvider.hasLoadedIncidents;
    final trimmedName = user?.fullName.trim() ?? '';
    final avatarInitial = trimmedName.isNotEmpty
        ? trimmedName[0].toUpperCase()
        : 'U';
    final email = user?.email.trim() ?? '';
    final phoneDisplay = _phoneDisplayFor(user);
    final contactLine =
        email.isNotEmpty ? '$email • $phoneDisplay' : phoneDisplay;
    final canPop = Navigator.of(context).canPop();

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: const AppNavBar(activeRoute: '/profile'),
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 800),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (canPop) ...[
                  TextButton.icon(
                    key: const Key('profile-back-button'),
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.arrow_back_rounded, size: 18),
                    label: const Text('Back'),
                  ),
                  const SizedBox(height: 8),
                ],
                const IncidentSyncBanner(),
                Container(
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFFFFF),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 36,
                        backgroundColor: const Color(0xFF0066FF),
                        child: Text(
                          avatarInitial,
                          style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: Color(0xFFFFFFFF)),
                        ),
                      ),
                      const SizedBox(width: 20),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              user?.fullName ?? 'Citizen Profile',
                              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              contactLine,
                              style: const TextStyle(color: Color(0xFF475569), fontSize: 13),
                            ),
                            const SizedBox(height: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: const Color(0xFF0066FF).withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                'REGISTERED RESIDENT: ${user?.barangay ?? "Iloilo City"}',
                                style: const TextStyle(color: Color(0xFF0066FF), fontWeight: FontWeight.w700, fontSize: 11),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),

                Container(
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFFFFF),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Row(
                          children: [
                            Icon(
                              Icons.manage_accounts_outlined,
                              color: Color(0xFF0066FF),
                              size: 20,
                            ),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Profile & Emergency Contact',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 16,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          key: const Key('profile-full-name-field'),
                          controller: _nameController,
                          enabled: !isSaving && user != null,
                          maxLength:
                              FirebaseCitizenAuthService.maxProfileNameLength,
                          textCapitalization: TextCapitalization.words,
                          decoration: const InputDecoration(
                            labelText: 'Full Name',
                            prefixIcon: Icon(Icons.person_outline_rounded),
                          ),
                          validator: _validateFullName,
                          onChanged: (_) => _markEdited(),
                        ),
                        const SizedBox(height: 12),
                        DropdownButtonFormField<String>(
                          key: const Key('profile-barangay-field'),
                          initialValue: selectedBarangayValue,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Barangay',
                            prefixIcon: Icon(Icons.location_on_outlined),
                          ),
                          items: barangayOptions
                              .map(
                                (barangay) => DropdownMenuItem<String>(
                                  value: barangay,
                                  child: Text(
                                    barangay,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              )
                              .toList(),
                          validator: _validateBarangay,
                          onChanged: (isSaving || user == null)
                              ? null
                              : (value) {
                                  if (value == null) return;
                                  setState(() {
                                    _selectedBarangay = value;
                                    _hasUnsavedEdits = true;
                                    _saveError = null;
                                  });
                                },
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          key: const Key('profile-verified-phone-field'),
                          controller: _phoneController,
                          readOnly: true,
                          enabled: false,
                          decoration: const InputDecoration(
                            labelText: 'Verified Phone Number',
                            helperText:
                                'Verified mobile number — cannot be edited here.',
                            prefixIcon: Icon(Icons.verified_user_outlined),
                            suffixIcon: Icon(
                              Icons.lock_outline_rounded,
                              size: 18,
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          key: const Key('profile-emergency-name-field'),
                          controller: _contactNameController,
                          enabled: !isSaving && user != null,
                          maxLength:
                              FirebaseCitizenAuthService.maxProfileNameLength,
                          textCapitalization: TextCapitalization.words,
                          decoration: const InputDecoration(
                            labelText: 'Emergency Contact Name (Optional)',
                            prefixIcon: Icon(Icons.contact_emergency_outlined),
                          ),
                          validator: _validateEmergencyName,
                          onChanged: (_) => _markEdited(),
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          key: const Key('profile-emergency-phone-field'),
                          controller: _contactPhoneController,
                          enabled: !isSaving && user != null,
                          maxLength: FirebaseCitizenAuthService
                              .maxEmergencyContactPhoneLength,
                          keyboardType: TextInputType.phone,
                          decoration: const InputDecoration(
                            labelText: 'Emergency Contact Phone (Optional)',
                            helperText:
                                'PH mobile (e.g. 0917 123 4567) or landline (e.g. (033) 337-3011)',
                            prefixIcon: Icon(Icons.phone_outlined),
                          ),
                          validator: _validateEmergencyPhone,
                          onChanged: (_) => _markEdited(),
                        ),
                        if (_saveError != null) ...[
                          const SizedBox(height: 12),
                          Container(
                            key: const Key('profile-save-error'),
                            width: double.infinity,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFEF2F2),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: const Color(0xFFDC2626).withValues(alpha: 0.35),
                              ),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Icon(
                                  Icons.error_outline_rounded,
                                  color: Color(0xFFB91C1C),
                                  size: 18,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    _saveError!,
                                    style: const TextStyle(
                                      color: Color(0xFFB91C1C),
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 16),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            key: const Key('profile-save-button'),
                            onPressed: (isSaving || user == null)
                                ? null
                                : _handleSaveProfile,
                            icon: isSaving
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Color(0xFFFFFFFF),
                                    ),
                                  )
                                : const Icon(Icons.save_outlined, size: 18),
                            label: Text(
                              isSaving ? 'Saving...' : 'Save Changes',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 24),

                Material(
                  color: const Color(0xFFFFFFFF),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: const BorderSide(color: Color(0xFFE2E8F0)),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.history_rounded, color: Color(0xFF0066FF), size: 20),
                            const SizedBox(width: 8),
                            const Expanded(
                              child: Text(
                                'My Incident Submissions',
                                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              isLoadingReports
                                  ? 'Loading...'
                                  : '${userReports.length} reports logged',
                              style: const TextStyle(color: Color(0xFF475569), fontSize: 12),
                            ),
                          ],
                        ),
                      const SizedBox(height: 16),
                      if (isLoadingReports)
                        const KeyedSubtree(
                          key: Key('profile-reports-loading'),
                          child: IncidentCardSkeletonList(
                            itemCount: 2,
                            compact: true,
                          ),
                        )
                      else if (userReports.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 24),
                          child: Center(
                            child: Text(
                              'You have not submitted any emergency reports yet.',
                              style: TextStyle(color: Color(0xFF475569)),
                            ),
                          ),
                        )
                      else
                        ListView.separated(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: userReports.length,
                          separatorBuilder: (context, index) => const Divider(color: Color(0xFFE2E8F0)),
                          itemBuilder: (context, index) {
                            final inc = userReports[index];
                            return ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: inc.categoryColor.withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Icon(inc.categoryIcon, color: inc.categoryColor, size: 20),
                              ),
                              title: Text('${inc.category} — ${inc.barangay}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                              subtitle: Text(inc.description, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFF475569), fontSize: 12)),
                              trailing: StatusBadge(status: inc.status, compact: true),
                              onTap: () {
                                incidentProvider.selectIncident(inc);
                                Navigator.of(context).pushNamed('/incident-detail');
                              },
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
