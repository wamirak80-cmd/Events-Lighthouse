import 'dart:io';

import 'package:path/path.dart' as p;

import 'log.dart';
import 'paths.dart';

/// Small Windows helpers that use no console window and write nothing
/// outside the app folder, except the shortcuts the user asks for.
class SystemHelper {
  static void openUrl(String url) {
    final u = Uri.tryParse(url);
    if (u == null || !(u.scheme == 'http' || u.scheme == 'https')) return;
    Process.start('rundll32', ['url.dll,FileProtocolHandler', u.toString()]).catchError((Object e) {
      Log.warn('cannot open url', e);
      return Process.start('cmd', ['/c', 'exit']);
    });
  }

  /// Opens a local file with its associated program, or a folder in Explorer.
  static void openPath(String path) {
    if (!File(path).existsSync() && !Directory(path).existsSync()) return;
    Process.start('explorer.exe', [path]).catchError((Object e) {
      Log.warn('cannot open path', e);
      return Process.start('cmd', ['/c', 'exit']);
    });
  }

  static void openFolder(String path) {
    Directory(path).createSync(recursive: true);
    openPath(path);
  }

  /// Windows Script Host reads Unicode scripts only as UTF-16 with a BOM,
  /// which keeps Arabic folder and shortcut names intact.
  static void _writeUtf16(String path, String text) {
    final bytes = <int>[0xFF, 0xFE];
    for (final u in text.codeUnits) {
      bytes..add(u & 0xFF)..add(u >> 8);
    }
    File(path).writeAsBytesSync(bytes);
  }

  static String? get _appData => Platform.environment['APPDATA'];

  static String? get _startupFile {
    final a = _appData;
    if (a == null) return null;
    return p.join(a, 'Microsoft', 'Windows', 'Start Menu', 'Programs', 'Startup', 'Events_Lighthouse.vbs');
  }

  static String _vbsRun(String exe) =>
      'Set s = CreateObject("WScript.Shell")\r\n'
      's.CurrentDirectory = "${p.dirname(exe)}"\r\n'
      's.Run """$exe""", 1, False\r\n';

  /// Writes (or removes) a one-line starter in the Windows Startup folder.
  /// The path is refreshed on every launch, so moving the app folder keeps working.
  static void applyAutostart(bool enabled) {
    final f = _startupFile;
    if (f == null) return;
    try {
      final file = File(f);
      if (enabled) {
        _writeUtf16(file.path, _vbsRun(AppPaths.exePath));
      } else if (file.existsSync()) {
        file.deleteSync(); // only our own starter file, created by this option
      }
    } catch (e, s) {
      Log.error('autostart change failed', e, s);
    }
  }

  /// Creates a desktop shortcut with the lighthouse icon (the exe's own icon).
  static Future<bool> createDesktopShortcut(String name) async {
    try {
      final vbs = p.join(AppPaths.storage, 'make_shortcut.vbs');
      final exe = AppPaths.exePath;
      _writeUtf16(
        vbs,
        'Set s = CreateObject("WScript.Shell")\r\n'
        'Set l = s.CreateShortcut(s.SpecialFolders("Desktop") & "\\$name.lnk")\r\n'
        'l.TargetPath = "$exe"\r\n'
        'l.WorkingDirectory = "${p.dirname(exe)}"\r\n'
        'l.IconLocation = "$exe,0"\r\n'
        'l.Save\r\n',
      );
      final r = await Process.run('wscript.exe', ['//nologo', vbs]);
      return r.exitCode == 0;
    } catch (e, s) {
      Log.error('desktop shortcut failed', e, s);
      return false;
    }
  }
}
