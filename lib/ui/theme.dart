import 'package:material_ui/material_ui.dart';

/// Navy and gold identity of the directorate.
class AppColors {
  static const navyDeep = Color(0xFF07142B);
  static const navy = Color(0xFF0B1F44);
  static const navyLight = Color(0xFF14305F);
  static const panel = Color(0xFF102850);
  static const gold = Color(0xFFC9A54C);
  static const goldLight = Color(0xFFE6CC85);
  static const text = Color(0xFFF2F4F8);
  static const textDim = Color(0xFFA9B4C8);
  static const breaking = Color(0xFFB3261E);
  static const ok = Color(0xFF5FB47A);
  static const warn = Color(0xFFE0A43A);
}

/// Everything is designed for 1920×1080 and scaled to the window,
/// so the same layout reads well on a laptop and on a 4K display screen.
class UiScale extends InheritedWidget {
  const UiScale({super.key, required this.factor, required super.child});

  final double factor;

  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<UiScale>()?.factor ?? 1.0;

  static double compute(Size size) {
    final f = (size.width / 1920).clamp(0.55, 2.4);
    final g = (size.height / 1080).clamp(0.55, 2.4);
    return f < g ? f : g;
  }

  @override
  bool updateShouldNotify(UiScale old) => old.factor != factor;
}

extension Sized on BuildContext {
  /// Design pixels (at 1080p) to real pixels.
  double s(double v) => v * UiScale.of(this);
}

ThemeData buildTheme() {
  const base = TextStyle(fontFamily: 'Cairo', color: AppColors.text);
  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    fontFamily: 'Cairo',
    scaffoldBackgroundColor: AppColors.navyDeep,
    colorScheme: const ColorScheme.dark(
      primary: AppColors.gold,
      secondary: AppColors.goldLight,
      surface: AppColors.navy,
      onPrimary: AppColors.navyDeep,
      onSurface: AppColors.text,
    ),
    textTheme: const TextTheme(bodyMedium: base, bodyLarge: base, titleLarge: base),
    dividerColor: AppColors.navyLight,
  );
}

/// Panel with a thin gold edge used across all pages.
class GoldPanel extends StatelessWidget {
  const GoldPanel({super.key, required this.child, this.padding, this.title});

  final Widget child;
  final EdgeInsets? padding;
  final String? title;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.panel.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(context.s(10)),
        border: Border.all(color: AppColors.gold.withValues(alpha: 0.45), width: context.s(1.2)),
      ),
      padding: padding ?? EdgeInsets.all(context.s(18)),
      child: title == null
          ? child
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(title!,
                    style: TextStyle(
                        fontSize: context.s(24), fontWeight: FontWeight.w700, color: AppColors.goldLight)),
                Container(
                  margin: EdgeInsets.symmetric(vertical: context.s(10)),
                  height: context.s(1.5),
                  color: AppColors.gold.withValues(alpha: 0.5),
                ),
                Expanded(child: child),
              ],
            ),
    );
  }
}
