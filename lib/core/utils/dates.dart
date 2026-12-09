/// Days are plain "yyyy-MM-dd" strings everywhere (database, Google Sheet, reports),
/// so time zones and daylight saving can never shift an entry to another day.
library;

const weekdays3 = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
const weekdays2 = ['Su', 'Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa'];
const weekdaysLong = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];
const months3 = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const monthsLong = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December'
];

/// The clock can be replaced in tests.
DateTime Function() nowFn = DateTime.now;

String ymd(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

DateTime parseYmd(String s) {
  final p = s.split('-').map(int.parse).toList();
  return DateTime(p[0], p[1], p[2]);
}

bool isYmd(String s) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(s);
  if (m == null) return false;
  final d = DateTime(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
  return ymd(d) == s;
}

String todayYmd() => ymd(nowFn());

String addDays(String y, int n) {
  final d = parseYmd(y);
  return ymd(DateTime(d.year, d.month, d.day + n));
}

/// Monday of the week containing [y].
String mondayOf(String y) {
  final d = parseYmd(y);
  return addDays(y, -((d.weekday + 6) % 7)); // Dart: Mon=1..Sun=7
}

/// Whole days from a to b, immune to daylight saving.
int daysBetween(String a, String b) {
  final x = parseYmd(a), y = parseYmd(b);
  return DateTime.utc(y.year, y.month, y.day).difference(DateTime.utc(x.year, x.month, x.day)).inDays;
}

/// Sunday = 0 ... Saturday = 6, matching the Apps Script code.
int weekdayIndex(String y) => parseYmd(y).weekday % 7;

String dayLabel(String y, {bool year = false}) {
  final d = parseYmd(y);
  return '${weekdays3[weekdayIndex(y)]} ${d.day} ${months3[d.month - 1]}${year ? ' ${d.year}' : ''}';
}

String shortDay(String y) => '${weekdays2[weekdayIndex(y)]} ${parseYmd(y).day}';
String dayMonth(String y) {
  final d = parseYmd(y);
  return '${d.day}/${d.month}';
}
