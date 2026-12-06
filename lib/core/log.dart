import 'dart:io';

import 'package:path/path.dart' as p;

import 'paths.dart';

/// Writes one log file per day under storage\logs. Never throws.
class Log {
  static String _two(int v) => v.toString().padLeft(2, '0');

  static String get _file {
    final n = DateTime.now();
    return p.join(AppPaths.logs, 'app_${n.year}-${_two(n.month)}-${_two(n.day)}.log');
  }

  static void _write(String level, String message, [Object? error, StackTrace? stack]) {
    try {
      final n = DateTime.now();
      final ts = '${n.year}-${_two(n.month)}-${_two(n.day)} '
          '${_two(n.hour)}:${_two(n.minute)}:${_two(n.second)}';
      final b = StringBuffer('[$ts] $level $message');
      if (error != null) b.write(' | $error');
      if (stack != null) b.write('\n$stack');
      b.write('\n');
      File(_file).writeAsStringSync(b.toString(), mode: FileMode.append, flush: true);
    } catch (_) {
      // Logging must never break the app.
    }
  }

  static void info(String m) => _write('INFO ', m);
  static void warn(String m, [Object? e]) => _write('WARN ', m, e);
  static void error(String m, [Object? e, StackTrace? s]) => _write('ERROR', m, e, s);
}
