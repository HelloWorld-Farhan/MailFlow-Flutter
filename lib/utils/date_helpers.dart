/// Shared date/time formatting and schedule validation helpers.
class DateHelpers {
  static const List<String> _weekdays = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];

  static String formatDmy(DateTime dt) =>
      '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year}';

  static String formatTime(DateTime dt, {bool withSeconds = false}) {
    final h = (dt.hour % 12 == 0 ? 12 : dt.hour % 12).toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    final s = withSeconds ? ':${dt.second.toString().padLeft(2, '0')}' : '';
    final ap = dt.hour >= 12 ? 'PM' : 'AM';
    return '$h:$m$s $ap';
  }

  static String formatShortDateTime(
    DateTime dt, {
    DateTime? referenceDate,
    bool withSeconds = false,
  }) {
    final time = formatTime(dt, withSeconds: withSeconds);
    if (referenceDate == null ||
        (dt.year == referenceDate.year &&
            dt.month == referenceDate.month &&
            dt.day == referenceDate.day)) {
      return time;
    }
    return '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')} $time';
  }

  static String todayDmy() => formatDmy(DateTime.now());

  static DateTime? parseDmy(String dateStr) {
    final parts = dateStr.trim().replaceAll('-', '/').split('/');
    if (parts.length != 3) return null;
    final day = int.tryParse(parts[0]);
    final month = int.tryParse(parts[1]);
    final year = int.tryParse(parts[2]);
    if (day == null || month == null || year == null) return null;
    if (month < 1 || month > 12 || day < 1 || day > 31) return null;
    final dt = DateTime(year, month, day);
    if (dt.year != year || dt.month != month || dt.day != day) return null;
    return dt;
  }

  static String weekdayName(String dateStr) {
    final dt = parseDmy(dateStr);
    if (dt == null) return '';
    return _weekdays[dt.weekday - 1];
  }

  /// Parses `dd/MM/yyyy` (or `dd-MM-yyyy`) + `hh:mm AM/PM` into a local [DateTime].
  static DateTime parseScheduleDateTime(String dateStr, String timeStr) {
    final dParts = dateStr.trim().replaceAll('-', '/').split('/');
    final tParts = timeStr.split(' ');
    final hm = tParts[0].split(':');
    int hour = int.parse(hm[0]);
    final minute = int.parse(hm[1]);
    final isPm = tParts.length > 1 && tParts[1].toUpperCase() == 'PM';
    if (isPm && hour != 12) hour += 12;
    if (!isPm && hour == 12) hour = 0;
    return DateTime(
      int.parse(dParts[2]),
      int.parse(dParts[1]),
      int.parse(dParts[0]),
      hour,
      minute,
    );
  }

  static bool isFutureDateTime(String dateStr, String timeStr) {
    try {
      final scheduled = parseScheduleDateTime(dateStr, timeStr);
      final now = DateTime.now();
      return !scheduled.isBefore(DateTime(now.year, now.month, now.day, now.hour, now.minute));
    } catch (_) {
      return false;
    }
  }

  static bool isFutureDmyTime(String d, String t, bool am) {
    final trimmedTime = t.trim();
    if (parseDmy(d) == null || !RegExp(r'^\d{1,2}:\d{2}$').hasMatch(trimmedTime)) return false;
    return isFutureDateTime(d, '$trimmedTime ${am ? "AM" : "PM"}');
  }

  /// Returns true when the DD/MM/YYYY date falls on Saturday or Sunday.
  static bool isWeekendDmy(String d) {
    final dt = parseDmy(d);
    if (dt == null) return false;
    return dt.weekday == DateTime.saturday || dt.weekday == DateTime.sunday;
  }
}
