import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/dates.dart';
import '../core/i18n.dart';
import '../core/settings.dart';
import 'theme.dart';

/// Fixed header: the two logos, directorate and app names, live Baghdad clock
/// with Gregorian and Hijri dates, and the language button.
class AppHeader extends StatelessWidget {
  const AppHeader({super.key});

  @override
  Widget build(BuildContext context) {
    final h = context.s(118);
    Widget logo(String asset) => Padding(
          padding: EdgeInsets.symmetric(horizontal: context.s(8)),
          child: Image.asset(asset, height: context.s(92), fit: BoxFit.contain,
              errorBuilder: (_, _, _) => SizedBox(width: context.s(92))),
        );
    return Container(
      height: h,
      padding: EdgeInsets.symmetric(horizontal: context.s(20)),
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [AppColors.navy, AppColors.navyDeep, AppColors.navy]),
        border: Border(bottom: BorderSide(color: AppColors.gold, width: context.s(2.5))),
      ),
      child: Row(
        children: [
          logo('assets/logos/moi_logo.png'),
          logo('assets/logos/dept_logo.jpg'),
          SizedBox(width: context.s(14)),
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${tr('ministry')} — ${tr('directorate')}',
                  style: TextStyle(fontSize: context.s(20), color: AppColors.textDim, fontWeight: FontWeight.w600)),
              Text(tr('app_name'),
                  style: TextStyle(
                      fontSize: context.s(42), color: AppColors.goldLight, fontWeight: FontWeight.w800, height: 1.15)),
            ],
          ),
          const Spacer(),
          const _Clock(),
          SizedBox(width: context.s(22)),
          _LangButton(),
        ],
      ),
    );
  }
}

class _LangButton extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      onPressed: Settings.instance.toggleLanguage,
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.goldLight,
        side: BorderSide(color: AppColors.gold, width: context.s(1.5)),
        padding: EdgeInsets.symmetric(horizontal: context.s(20), vertical: context.s(14)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(context.s(8))),
      ),
      child: Text(tr('lang_switch'), style: TextStyle(fontSize: context.s(20), fontWeight: FontWeight.w700)),
    );
  }
}

class _Clock extends StatefulWidget {
  const _Clock();

  @override
  State<_Clock> createState() => _ClockState();
}

class _ClockState extends State<_Clock> {
  late Timer _timer;
  DateTime _now = Dates.baghdadNow();

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      final n = Dates.baghdadNow();
      if (n.second != _now.second) setState(() => _now = n);
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ar = Settings.instance.isArabic;
    final offset = Settings.instance.get<int>('hijriOffset');
    return Row(
      children: [
        Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(Dates.gregorianLine(_now, ar),
                style: TextStyle(fontSize: context.s(22), fontWeight: FontWeight.w700, color: AppColors.text)),
            Text(Dates.hijriLine(_now, ar, offset),
                style: TextStyle(fontSize: context.s(19), color: AppColors.textDim)),
          ],
        ),
        SizedBox(width: context.s(18)),
        Container(
          padding: EdgeInsets.symmetric(horizontal: context.s(16), vertical: context.s(4)),
          decoration: BoxDecoration(
            border: Border.all(color: AppColors.gold.withValues(alpha: 0.6), width: context.s(1.2)),
            borderRadius: BorderRadius.circular(context.s(8)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Directionality(
                textDirection: TextDirection.ltr,
                child: Text(Dates.time(_now),
                    style: TextStyle(
                        fontSize: context.s(38),
                        fontWeight: FontWeight.w700,
                        color: AppColors.goldLight,
                        height: 1.1,
                        fontFeatures: const [FontFeature.tabularFigures()])),
              ),
              Text(tr('baghdad_time'), style: TextStyle(fontSize: context.s(14), color: AppColors.textDim)),
            ],
          ),
        ),
      ],
    );
  }
}
