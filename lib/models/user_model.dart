class UserModel {
  final String uid;
  final String email;
  final String fullName;
  final String? phoneNumber;
  final String role;
  final String? department;
  final String? barangay;
  final String? emergencyContactName;
  final String? emergencyContactPhone;
  final bool isActive;
  final DateTime createdAt;

  const UserModel({
    required this.uid,
    required this.email,
    required this.fullName,
    this.phoneNumber,
    required this.role,
    this.department,
    this.barangay,
    this.emergencyContactName,
    this.emergencyContactPhone,
    this.isActive = true,
    required this.createdAt,
  });

  bool get isCitizen => role == 'citizen';
  bool get isDispatcher => role == 'dispatcher' || role == 'admin';
  bool get isAdmin => role == 'admin';
  bool get isAgency => role == 'agency';

  static const Object _unset = Object();

  UserModel copyWith({
    String? uid,
    String? email,
    String? fullName,
    String? phoneNumber,
    String? role,
    String? department,
    String? barangay,
    Object? emergencyContactName = _unset,
    Object? emergencyContactPhone = _unset,
    bool? isActive,
    DateTime? createdAt,
  }) {
    return UserModel(
      uid: uid ?? this.uid,
      email: email ?? this.email,
      fullName: fullName ?? this.fullName,
      phoneNumber: phoneNumber ?? this.phoneNumber,
      role: role ?? this.role,
      department: department ?? this.department,
      barangay: barangay ?? this.barangay,
      emergencyContactName: identical(emergencyContactName, _unset)
          ? this.emergencyContactName
          : emergencyContactName as String?,
      emergencyContactPhone: identical(emergencyContactPhone, _unset)
          ? this.emergencyContactPhone
          : emergencyContactPhone as String?,
      isActive: isActive ?? this.isActive,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'uid': uid,
      'email': email,
      'fullName': fullName,
      'phoneNumber': phoneNumber,
      'role': role,
      'department': department,
      'barangay': barangay,
      'emergencyContactName': emergencyContactName,
      'emergencyContactPhone': emergencyContactPhone,
      'isActive': isActive,
      'createdAt': createdAt.toIso8601String(),
    };
  }

  factory UserModel.fromMap(Map<String, dynamic> map) {
    return UserModel(
      uid: map['uid'] as String? ?? '',
      email: map['email'] as String? ?? '',
      fullName: map['fullName'] as String? ?? 'Anonymous User',
      phoneNumber: map['phoneNumber'] as String?,
      role: map['role'] as String? ?? 'citizen',
      department: map['department'] as String?,
      barangay: map['barangay'] as String?,
      emergencyContactName: map['emergencyContactName'] as String?,
      emergencyContactPhone: map['emergencyContactPhone'] as String?,
      isActive: map['isActive'] as bool? ?? true,
      createdAt: map['createdAt'] != null
          ? DateTime.tryParse(map['createdAt'].toString()) ?? DateTime.now()
          : DateTime.now(),
    );
  }
}
