import 'package:intl/intl.dart';

final _rupeesWhole = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);
final _rupeesPaise = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2);

/// Formats integer paise as rupees: 4900 → "₹49", 4950 → "₹49.50", 1234500 → "₹12,345".
/// All arithmetic stays in integer paise; this is display only.
String formatPaise(int paise) => paise % 100 == 0 ? _rupeesWhole.format(paise ~/ 100) : _rupeesPaise.format(paise / 100);

/// Parses a rupee amount typed by a merchant ("49", "49.5") into paise without
/// floating-point rounding errors. Returns null when invalid.
int? parseRupeesToPaise(String input) {
  final s = input.trim().replaceAll(',', '').replaceAll('₹', '');
  final match = RegExp(r'^(\d{1,7})(?:\.(\d{1,2}))?$').firstMatch(s);
  if (match == null) return null;
  final rupees = int.parse(match.group(1)!);
  final fraction = (match.group(2) ?? '').padRight(2, '0');
  return rupees * 100 + int.parse(fraction);
}

/// Inverse of [parseRupeesToPaise] for pre-filling form fields.
String paiseToInput(int paise) => paise % 100 == 0 ? '${paise ~/ 100}' : (paise / 100).toStringAsFixed(2);

final _time = DateFormat('h:mm a');
final _dayMonth = DateFormat('d MMM');
final _full = DateFormat('d MMM yyyy, h:mm a');

String formatTime(DateTime t) => _time.format(t.toLocal());

/// "Today, 4:05 PM" / "Yesterday, 9:12 AM" / "3 Dec, 11:00 AM".
String formatRelativeDateTime(DateTime t, {DateTime? now}) {
  final local = t.toLocal();
  final n = (now ?? DateTime.now()).toLocal();
  final today = DateTime(n.year, n.month, n.day);
  final day = DateTime(local.year, local.month, local.day);
  final diff = today.difference(day).inDays;
  if (diff == 0) return 'Today, ${_time.format(local)}';
  if (diff == 1) return 'Yesterday, ${_time.format(local)}';
  if (local.year == n.year) return '${_dayMonth.format(local)}, ${_time.format(local)}';
  return _full.format(local);
}

String formatShortDate(DateTime t) => _dayMonth.format(t.toLocal());
