/// Single-source IST (Asia/Kolkata, UTC+5:30) date utilities.
/// Ensures due dates, "Late", "Today", and daily capacity are always
/// judged in Indian time, including around midnight.
abstract final class IstDate {
  static const Duration _istOffset = Duration(hours: 5, minutes: 30);

  /// Returns current date/time shifted into IST wall-clock components.
  static DateTime nowIst([DateTime? instant]) {
    final utc = (instant ?? DateTime.now()).toUtc();
    return utc.add(_istOffset);
  }

  /// Returns today's IST date string formatted as `YYYY-MM-DD`.
  static String todayIso([DateTime? instant]) => formatIso(nowIst(instant));

  /// Formats a DateTime as `YYYY-MM-DD`.
  static String formatIso(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// Returns true when a garment due date (`YYYY-MM-DD`) has strictly passed
  /// in IST and its status is active (not delivered or cancelled).
  static bool isLate(String dueDateIso, String status, [DateTime? instant]) {
    final s = status.toLowerCase();
    if (s == 'delivered' || s == 'cancelled') return false;
    final clean = dueDateIso.length >= 10 ? dueDateIso.substring(0, 10) : dueDateIso;
    if (clean.length < 10) return false;
    return clean.compareTo(todayIso(instant)) < 0;
  }

  /// Returns true when a garment due date equals today in IST.
  static bool isToday(String dueDateIso, [DateTime? instant]) {
    final clean = dueDateIso.length >= 10 ? dueDateIso.substring(0, 10) : dueDateIso;
    return clean == todayIso(instant);
  }

  /// Formats an ISO date (`YYYY-MM-DD`) in Indian display format (`DD/MM/YYYY`).
  static String formatIndianDisplay(String iso) {
    final parts = (iso.length >= 10 ? iso.substring(0, 10) : iso).split('-');
    if (parts.length != 3) return iso;
    return '${parts[2]}/${parts[1]}/${parts[0]}';
  }
}
