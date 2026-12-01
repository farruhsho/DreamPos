// HTTP `Date` header parsing without dart:io (the web build has no
// `HttpDate`). Accepts the three formats of RFC 9110 §5.6.7, as
// `HttpDate.parse` does:
//   IMF-fixdate  Sun, 06 Nov 1994 08:49:37 GMT
//   RFC 850      Sunday, 06-Nov-94 08:49:37 GMT
//   asctime      Sun Nov  6 08:49:37 1994

const _months = ['jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec'];

final _imf = RegExp(r'^[A-Za-z]{3}, (\d{2}) ([A-Za-z]{3}) (\d{4}) (\d{2}):(\d{2}):(\d{2}) GMT$');
final _rfc850 = RegExp(r'^[A-Za-z]+, (\d{2})-([A-Za-z]{3})-(\d{2}) (\d{2}):(\d{2}):(\d{2}) GMT$');
final _asctime = RegExp(r'^[A-Za-z]{3} ([A-Za-z]{3}) +(\d{1,2}) (\d{2}):(\d{2}):(\d{2}) (\d{4})$');

/// UTC time of an HTTP date; throws [FormatException] when [text] is none
/// of the three formats.
DateTime parseHttpDate(String text) {
  final s = text.trim();
  int month(String m) {
    final i = _months.indexOf(m.toLowerCase());
    if (i < 0) throw FormatException('Invalid HTTP date month', text);
    return i + 1;
  }

  DateTime make(int y, int mo, int d, int h, int mi, int se) {
    if (d < 1 || d > 31 || h > 23 || mi > 59 || se > 59) throw FormatException('Invalid HTTP date', text);
    return DateTime.utc(y, mo, d, h, mi, se);
  }

  var m = _imf.firstMatch(s);
  if (m != null) {
    return make(int.parse(m[3]!), month(m[2]!), int.parse(m[1]!), int.parse(m[4]!), int.parse(m[5]!),
        int.parse(m[6]!));
  }
  m = _rfc850.firstMatch(s);
  if (m != null) {
    // Two-digit year (RFC 9110: a year more than 50 years ahead is in the past).
    final yy = int.parse(m[3]!);
    final now = DateTime.now().toUtc().year;
    var y = (now ~/ 100) * 100 + yy;
    if (y > now + 50) y -= 100;
    return make(y, month(m[2]!), int.parse(m[1]!), int.parse(m[4]!), int.parse(m[5]!), int.parse(m[6]!));
  }
  m = _asctime.firstMatch(s);
  if (m != null) {
    return make(int.parse(m[6]!), month(m[1]!), int.parse(m[2]!), int.parse(m[3]!), int.parse(m[4]!),
        int.parse(m[5]!));
  }
  throw FormatException('Invalid HTTP date', text);
}
