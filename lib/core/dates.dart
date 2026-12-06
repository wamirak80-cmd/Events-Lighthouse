import 'package:hijri/hijri_calendar.dart';

/// Baghdad time and the date lines shown in the header.
/// Iraq uses UTC+3 all year (no daylight saving).
class Dates {
  static DateTime baghdadNow() => DateTime.now().toUtc().add(const Duration(hours: 3));

  static DateTime toBaghdad(DateTime utc) => utc.toUtc().add(const Duration(hours: 3));

  static const _daysAr = ['الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد'];
  static const _daysEn = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

  // Iraqi (Syriac) month names, and the standard Arabic names.
  static const monthsIraqi = ['كانون الثاني', 'شباط', 'آذار', 'نيسان', 'أيار', 'حزيران', 'تموز', 'آب',
    'أيلول', 'تشرين الأول', 'تشرين الثاني', 'كانون الأول'];
  static const monthsArStd = ['يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو', 'يوليو', 'أغسطس',
    'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر'];
  static const monthsEn = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August',
    'September', 'October', 'November', 'December'];

  static const _hijriAr = ['محرم', 'صفر', 'ربيع الأول', 'ربيع الآخر', 'جمادى الأولى', 'جمادى الآخرة',
    'رجب', 'شعبان', 'رمضان', 'شوال', 'ذو القعدة', 'ذو الحجة'];
  static const _hijriEn = ['Muharram', 'Safar', 'Rabi al-Awwal', 'Rabi al-Thani', 'Jumada al-Ula',
    'Jumada al-Akhirah', 'Rajab', 'Shaban', 'Ramadan', 'Shawwal', 'Dhu al-Qadah', 'Dhu al-Hijjah'];

  static String two(int v) => v.toString().padLeft(2, '0');

  static String time(DateTime t) => '${two(t.hour)}:${two(t.minute)}:${two(t.second)}';

  /// الخميس 3 كانون الأول / ديسمبر 2026  —  Thursday, 3 December 2026
  static String gregorianLine(DateTime t, bool arabic) {
    final d = t.weekday - 1, m = t.month - 1;
    return arabic
        ? '${_daysAr[d]} ${t.day} ${monthsIraqi[m]} / ${monthsArStd[m]} ${t.year}'
        : '${_daysEn[d]}, ${t.day} ${monthsEn[m]} ${t.year}';
  }

  /// Umm al-Qura calendar, shifted by the offset chosen in Settings.
  static String hijriLine(DateTime t, bool arabic, int offsetDays) {
    final h = HijriCalendar.fromDate(DateTime(t.year, t.month, t.day).add(Duration(days: offsetDays)));
    return arabic
        ? '${h.hDay} ${_hijriAr[h.hMonth - 1]} ${h.hYear} هـ'
        : '${h.hDay} ${_hijriEn[h.hMonth - 1]} ${h.hYear} AH';
  }

  /// Short stamp for lists and the "last updated" line, in Baghdad time.
  static String stamp(DateTime utc, bool arabic) {
    final b = toBaghdad(utc);
    final m = arabic ? monthsIraqi[b.month - 1] : monthsEn[b.month - 1].substring(0, 3);
    return '${b.day} $m ${two(b.hour)}:${two(b.minute)}';
  }
}
