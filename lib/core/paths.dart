import 'dart:io';

import 'package:path/path.dart' as p;

/// Every file the app writes lives under the folder that holds the .exe,
/// so the whole app can be copied to any drive and run without installation.
class AppPaths {
  AppPaths._(this.root);

  final String root;

  static late final AppPaths instance;

  static AppPaths init() {
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    instance = AppPaths._(exeDir);
    for (final d in [storage, config, logs, reports, backups]) {
      Directory(d).createSync(recursive: true);
    }
    return instance;
  }

  static String get exePath => Platform.resolvedExecutable;
  static String get storage => p.join(instance.root, 'storage');
  static String get config => p.join(storage, 'config');
  static String get logs => p.join(storage, 'logs');
  static String get reports => p.join(storage, 'reports');
  static String get backups => p.join(storage, 'backups');
  static String get database => p.join(storage, 'events_lighthouse.db');
  static String get settingsFile => p.join(config, 'settings.json');
  static String get secretsFile => p.join(config, 'secrets.json');

  /// Country shapes for the world map (Natural Earth, prepared by tools\make_map.ps1).
  /// Read from the app folder so it can be added or replaced without rebuilding.
  static String get mapFile => p.join(instance.root, 'data', 'map', 'world.geojson');
}
