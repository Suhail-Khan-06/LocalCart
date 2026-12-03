import '../../../core/utils/json.dart';

class Address {
  const Address({
    required this.label,
    required this.recipientName,
    required this.phone,
    required this.line1,
    required this.city,
    required this.pincode,
    this.id,
    this.line2,
    this.landmark,
    this.latitude,
    this.longitude,
    this.isDefault = false,
  });

  final String? id;
  final String label;
  final String recipientName;
  final String phone;
  final String line1;
  final String? line2;
  final String? landmark;
  final String city;
  final String pincode;
  final double? latitude;
  final double? longitude;
  final bool isDefault;

  bool get hasLocation => latitude != null && longitude != null;

  /// One-line summary for compact headers.
  String get shortLine => [line1, if (line2 != null && line2!.isNotEmpty) line2].join(', ');
  String get fullLine => [line1, line2, landmark, '$city $pincode'].where((s) => s != null && s.isNotEmpty).join(', ');

  factory Address.fromJson(Json j) => Address(
    id: j['id'] as String?,
    label: j['label'] as String? ?? 'Home',
    recipientName: j['recipient_name'] as String,
    phone: j['phone'] as String,
    line1: j['line1'] as String,
    line2: j['line2'] as String?,
    landmark: j['landmark'] as String?,
    city: j['city'] as String,
    pincode: j['pincode'] as String,
    latitude: asDouble(j['latitude']),
    longitude: asDouble(j['longitude']),
    isDefault: j['is_default'] as bool? ?? false,
  );

  Json toJson() => {
    'label': label,
    'recipient_name': recipientName,
    'phone': phone,
    'line1': line1,
    'line2': line2,
    'landmark': landmark,
    'city': city,
    'pincode': pincode,
    'latitude': latitude,
    'longitude': longitude,
    'is_default': isDefault,
  };
}
