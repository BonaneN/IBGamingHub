/// 12345 -> "12,345" (negative numbers use a real minus sign).
String fmt(num n) {
  final v = n.round();
  final s = v.abs().toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
  return v < 0 ? '−$s' : s;
}

String signed(num n) => (n > 0 ? '+' : '') + fmt(n);

/// 12500 -> "12.5k", 0 -> "–"
String short(num n) {
  final a = n.abs();
  final sg = n < 0 ? '−' : '';
  if (a < 0.5) return '–';
  if (a >= 1e6) return '$sg${_trim((a / 1e6 * 100).round() / 100)}M';
  if (a >= 1000) return '$sg${_trim((a / 100).round() / 10)}k';
  return '$sg${a.round()}';
}

String _trim(double v) => v == v.roundToDouble() ? v.round().toString() : v.toString();

/// "5k", "5,000", "5000" -> 5000. Anything else -> 0.
int parseAmount(String s) {
  final t = s.toLowerCase().replaceAll(RegExp(r'[,\s]'), '');
  if (!RegExp(r'^\d+(\.\d+)?k?$').hasMatch(t)) return 0;
  final k = t.endsWith('k');
  final v = double.parse(k ? t.substring(0, t.length - 1) : t);
  return (v * (k ? 1000 : 1)).round();
}

/// Formats what the user is typing: "5000" -> "5,000", keeps a trailing "k".
String formatAmountInput(String raw) {
  final digits = raw.replaceAll(RegExp(r'[^\d.kK,]'), '').replaceAll(',', '');
  if (digits.toLowerCase().endsWith('k')) return digits;
  return digits.replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
}

String daysLabel(int? d) => d == null ? '' : d == 0 ? 'Since today' : '$d ${d == 1 ? 'day' : 'days'}';

String agoLabel(DateTime t, DateTime now) {
  final m = now.difference(t).inMinutes;
  if (m < 1) return 'just now';
  if (m < 60) return '$m min ago';
  if (m < 1440) return '${(m / 60).round()} h ago';
  return '${(m / 1440).round()} days ago';
}
