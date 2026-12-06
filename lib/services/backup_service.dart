import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import '../core/dates.dart';
import '../core/log.dart';
import '../core/paths.dart';
import '../data/database.dart';

class BackupFile {
  BackupFile(this.path, this.size, this.modified);
  final String path;
  final int size;
  final DateTime modified;
  String get name => p.basename(path);
}

/// Copies of the database in storage\backups. Nothing is ever removed automatically.
/// A restore is applied at the next start, after the current data is itself backed up.
class BackupService {
  static String get _marker => p.join(AppPaths.storage, 'restore_pending.txt');

  static String _stamp() {
    final b = Dates.baghdadNow();
    return '${b.year}${Dates.two(b.month)}${Dates.two(b.day)}_${Dates.two(b.hour)}${Dates.two(b.minute)}${Dates.two(b.second)}';
  }

  /// A consistent copy of the live database (SQLite VACUUM INTO). Returns the file path.
  static String? backup(String kind) {
    try {
      Directory(AppPaths.backups).createSync(recursive: true);
      final path = p.join(AppPaths.backups, 'events_lighthouse_${_stamp()}_$kind.db');
      AppDatabase.instance.db.execute("VACUUM INTO '${path.replaceAll("'", "''")}'");
      AppDatabase.instance.db.execute('INSERT INTO backups_log (path, kind) VALUES (?, ?)', [path, kind]);
      Log.info('backup: $path');
      return path;
    } catch (e, s) {
      Log.error('backup failed', e, s);
      return null;
    }
  }

  /// Once per Baghdad day.
  static void autoDaily() {
    final b = Dates.baghdadNow();
    final prefix = 'events_lighthouse_${b.year}${Dates.two(b.month)}${Dates.two(b.day)}_';
    final done = list().any((f) => f.name.startsWith(prefix) && f.name.endsWith('_auto.db'));
    if (!done) backup('auto');
  }

  static List<BackupFile> list() {
    final d = Directory(AppPaths.backups);
    if (!d.existsSync()) return const [];
    final out = <BackupFile>[];
    for (final f in d.listSync().whereType<File>()) {
      if (!f.path.toLowerCase().endsWith('.db')) continue;
      final st = f.statSync();
      out.add(BackupFile(f.path, st.size, st.modified));
    }
    out.sort((a, b) => b.modified.compareTo(a.modified));
    return out;
  }

  static bool get restorePending => File(_marker).existsSync();

  /// Asked for by staff, after an explicit confirmation. Applied at the next start.
  static void scheduleRestore(String backupPath) => File(_marker).writeAsStringSync(backupPath);

  static void cancelRestore() {
    final f = File(_marker);
    if (f.existsSync()) f.deleteSync();
  }

  /// Called at startup, before the database is opened.
  static void applyPendingRestore() {
    final m = File(_marker);
    if (!m.existsSync()) return;
    try {
      final src = File(m.readAsStringSync().trim());
      if (!src.existsSync()) {
        Log.warn('restore: backup file not found, nothing changed', src.path);
        m.deleteSync();
        return;
      }
      Directory(AppPaths.backups).createSync(recursive: true);
      // Keep the current data first, as one self-contained file (recent changes in the
      // -wal file included), so it can itself be restored later.
      final keep = p.join(AppPaths.backups, 'events_lighthouse_${_stamp()}_before_restore');
      if (File(AppPaths.database).existsSync()) {
        final cur = sqlite3.open(AppPaths.database);
        try {
          cur.execute("VACUUM INTO '${'$keep.db'.replaceAll("'", "''")}'");
        } finally {
          cur.close();
        }
        if (!File('$keep.db').existsSync()) throw StateError('could not keep the current data');
      }
      // The -wal/-shm files belong to the replaced database (kept above).
      for (final ext in ['-wal', '-shm']) {
        final f = File('${AppPaths.database}$ext');
        if (f.existsSync()) f.deleteSync();
      }
      src.copySync(AppPaths.database);
      m.deleteSync();
      Log.info('restore: ${src.path} restored; previous data kept as $keep.db');
    } catch (e, s) {
      Log.error('restore failed; the current database was left in place', e, s);
    }
  }
}
