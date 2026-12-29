// The 0.5-style window API is still the simplest for maximize/full screen/title.
// ignore_for_file: deprecated_member_use
import 'dart:async';
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:window_manager/legacy.dart';

import 'core/i18n.dart';
import 'core/log.dart';
import 'core/paths.dart';
import 'core/settings.dart';
import 'core/system.dart';
import 'data/database.dart';
import 'services/ai/analysis_service.dart';
import 'services/backup_service.dart';
import 'services/mobile_publish_service.dart';
import 'services/news_service.dart';
import 'ui/presenter.dart';
import 'ui/shell.dart';
import 'ui/theme.dart';

Future<void> main() async {
  AppPaths.init();
  runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();
    FlutterError.onError = (d) => Log.error('flutter', d.exception, d.stack);
    PlatformDispatcher.instance.onError = (e, s) {
      Log.error('platform', e, s);
      return true; // handled: never show an error screen
    };
    ErrorWidget.builder = (d) {
      Log.error('widget', d.exception, d.stack);
      return const SizedBox.shrink();
    };

    Log.info('start: ${AppPaths.exePath}');
    Settings.instance.load();

    // Window first (navy, maximized), so a one-time database upgrade never leaves a blank frame.
    await windowManager.ensureInitialized();
    await windowManager.waitUntilReadyToShow(
      const WindowOptions(minimumSize: Size(1100, 680), title: 'فنار الأحداث', backgroundColor: AppColors.navyDeep),
      () async {
        await windowManager.show();
        await windowManager.maximize();
        await windowManager.focus();
      },
    );

    BackupService.applyPendingRestore(); // a restore confirmed by staff before the last exit
    AppDatabase.open();
    // Keep the startup entry pointing at this copy of the app, wherever it was moved.
    if (Settings.instance.get<bool>('autostart')) SystemHelper.applyAutostart(true);

    runApp(const LighthouseApp());
    // Some launches ignore the first request, or keep the view at its pre-maximize size;
    // restoring and maximizing once more makes the window and the view agree.
    // (Seen: the layout takes the maximized size while the drawing surface keeps the
    // first size and is stretched. A spaced-out restore and maximize resyncs both.)
    Timer(const Duration(seconds: 2), () async {
      if (await windowManager.isFullScreen()) return;
      if (await windowManager.isMaximized()) {
        await windowManager.unmaximize();
        await Future<void>.delayed(const Duration(milliseconds: 600));
      }
      await windowManager.maximize();
    });
    if (Settings.instance.get<bool>('retagPending')) unawaited(AppDatabase.instance.retagRecent());
    NewsService.instance.start();
    AnalysisService.instance.start();
    MobilePublishService.instance.start();
  }, (e, s) => Log.error('zone', e, s));
}

class LighthouseApp extends StatelessWidget {
  const LighthouseApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Settings.instance,
      builder: (context, _) {
        final ar = Settings.instance.isArabic;
        windowManager.setTitle(tr('app_name'));
        return MaterialApp(
          debugShowCheckedModeBanner: false,
          title: tr('app_name'),
          theme: buildTheme(),
          builder: (context, child) => Directionality(
            textDirection: ar ? TextDirection.rtl : TextDirection.ltr,
            child: LayoutBuilder(
              builder: (context, c) => UiScale(
                factor: UiScale.compute(c.biggest),
                child: _Shortcuts(child: child!),
              ),
            ),
          ),
          // The key makes the whole UI rebuild when the language changes: AppShell and its pages are const and
          // read tr() in build, so without it only the text direction flipped and the texts stayed in the old language.
          home: AppShell(key: ValueKey(ar ? 'ar' : 'en')),
        );
      },
    );
  }
}

/// Ctrl+L switches language; F11 toggles full screen; F5 presentation mode, Esc leaves it.
class _Shortcuts extends StatelessWidget {
  const _Shortcuts({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyL, control: true): Settings.instance.toggleLanguage,
        const SingleActivator(LogicalKeyboardKey.f11): () async {
          await windowManager.setFullScreen(!await windowManager.isFullScreen());
        },
        const SingleActivator(LogicalKeyboardKey.f5): Presenter.toggle,
        const SingleActivator(LogicalKeyboardKey.escape): Presenter.stop,
      },
      child: Focus(autofocus: true, child: child),
    );
  }
}
