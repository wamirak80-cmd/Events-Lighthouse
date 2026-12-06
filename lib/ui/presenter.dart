// The 0.5-style window API is still the simplest for full screen.
// ignore_for_file: deprecated_member_use
import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:window_manager/legacy.dart';

import '../core/settings.dart';
import 'widgets.dart';

/// Presentation mode for the display in front of the Minister: full screen, no side menu,
/// the main pages in turn every few seconds (Settings → General). F5 starts it, Esc ends it.
class Presenter {
  static final active = ValueNotifier<bool>(false);
  static const pages = ['p_home', 'p_neighbors', 'p_map', 'p_threats', 'p_scenarios', 'p_calendar'];
  static Timer? _timer;
  static bool _wasFullScreen = false;

  static Future<void> toggle() => active.value ? stop() : start();

  static Future<void> start() async {
    if (active.value) return;
    active.value = true;
    _wasFullScreen = await windowManager.isFullScreen();
    if (!_wasFullScreen) await windowManager.setFullScreen(true);
    if (!pages.contains(AppNav.page.value)) AppNav.page.value = pages.first;
    _schedule();
  }

  static void _schedule() {
    _timer?.cancel();
    final secs = Settings.instance.get<int>('presentSeconds').clamp(10, 600);
    _timer = Timer.periodic(Duration(seconds: secs), (_) {
      final i = pages.indexOf(AppNav.page.value);
      AppNav.page.value = pages[(i + 1) % pages.length];
    });
  }

  static Future<void> stop() async {
    if (!active.value) return;
    _timer?.cancel();
    _timer = null;
    active.value = false;
    if (!_wasFullScreen) await windowManager.setFullScreen(false);
  }
}
