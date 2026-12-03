enum UserRole {
  customer,
  merchant,
  admin;

  static UserRole parse(String? v) => UserRole.values.firstWhere((r) => r.name == v, orElse: () => UserRole.customer);
}

class MerchantSummary {
  const MerchantSummary({required this.id, required this.name, required this.isOpen});
  final String id;
  final String name;
  final bool isOpen;

  factory MerchantSummary.fromJson(Map<String, dynamic> j) =>
      MerchantSummary(id: j['id'] as String, name: j['name'] as String, isOpen: j['is_open'] as bool? ?? true);
}

/// The signed-in user as known to the LocalCart backend (role comes from the server).
class AppUser {
  const AppUser({required this.id, required this.role, this.email, this.displayName, this.phone, this.merchant});

  final String id;
  final String? email;
  final String? displayName;
  final String? phone;
  final UserRole role;
  final MerchantSummary? merchant;

  bool get isMerchant => role == UserRole.merchant && merchant != null;

  String get firstName {
    final name = displayName?.trim();
    if (name == null || name.isEmpty) return 'there';
    return name.split(RegExp(r'\s+')).first;
  }

  factory AppUser.fromJson(Map<String, dynamic> j) => AppUser(
    id: j['id'] as String,
    email: j['email'] as String?,
    displayName: j['display_name'] as String?,
    phone: j['phone'] as String?,
    role: UserRole.parse(j['role'] as String?),
    merchant: j['merchant'] is Map ? MerchantSummary.fromJson((j['merchant'] as Map).cast<String, dynamic>()) : null,
  );
}
