import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../core/dates.dart';
import '../core/i18n.dart';
import '../core/settings.dart';
import '../data/news_repo.dart';
import '../services/news_service.dart';
import 'theme.dart';

/// Scrolling headlines at the bottom of every screen, with a fixed
/// "last update" block. New headlines are swapped in at the end of a loop,
/// so the text never jumps.
class NewsTicker extends StatefulWidget {
  const NewsTicker({super.key});

  @override
  State<NewsTicker> createState() => _NewsTickerState();
}

class _NewsTickerState extends State<NewsTicker> with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final _copyKey = GlobalKey();
  List<NewsItem> _items = [];
  List<NewsItem>? _pending;
  final _offset = ValueNotifier<double>(0);
  double _copyWidth = 0;
  Duration _last = Duration.zero;
  Timer? _reload;
  bool _arabic = Settings.instance.isArabic;

  @override
  void initState() {
    super.initState();
    _items = NewsRepo.tickerItems();
    _ticker = createTicker(_tick)..start();
    NewsService.instance.revision.addListener(_queueReload);
    Settings.instance.addListener(_onSettings);
    _scheduleReload();
    _measureLater();
  }

  void _scheduleReload() {
    _reload?.cancel();
    final m = Settings.instance.get<int>('tickerRefreshMin').clamp(1, 120);
    _reload = Timer.periodic(Duration(minutes: m), (_) => _queueReload());
  }

  void _queueReload() => _pending = NewsRepo.tickerItems();

  void _onSettings() {
    final ar = Settings.instance.isArabic;
    if (ar != _arabic) {
      // Language switch: change immediately.
      _arabic = ar;
      _offset.value = 0;
      setState(() => _items = NewsRepo.tickerItems());
    } else {
      setState(() {}); // speed or size may have changed
    }
    _measureLater();
    _scheduleReload();
  }

  void _measureLater() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final box = _copyKey.currentContext?.findRenderObject() as RenderBox?;
      if (box != null && box.hasSize) _copyWidth = box.size.width;
    });
  }

  void _tick(Duration elapsed) {
    final dt = (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    if (_copyWidth <= 0 || !mounted) return;
    final speed = Settings.instance.get<int>('tickerSpeed') * UiScale.of(context);
    var o = _offset.value + speed * dt;
    if (o >= _copyWidth) {
      o -= _copyWidth;
      if (_pending != null) {
        o = 0;
        setState(() {
          _items = _pending!;
          _pending = null;
        });
        _measureLater();
      }
    }
    _offset.value = o;
  }

  @override
  void dispose() {
    _ticker.dispose();
    _offset.dispose();
    _reload?.cancel();
    NewsService.instance.revision.removeListener(_queueReload);
    Settings.instance.removeListener(_onSettings);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fs = context.s(Settings.instance.get<int>('tickerFontSize').toDouble());
    final height = fs * 2.3;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return Container(
      height: height,
      decoration: BoxDecoration(
        color: AppColors.navy,
        border: Border(top: BorderSide(color: AppColors.gold, width: context.s(2.5))),
      ),
      child: Row(
        children: [
          _StatusBlock(fontSize: fs * 0.62),
          Expanded(
            child: ClipRect(
              child: _items.isEmpty
                  ? Center(child: Text(tr('no_news_yet'), style: TextStyle(fontSize: fs * 0.8, color: AppColors.textDim)))
                  : OverflowBox(
                      maxWidth: double.infinity,
                      alignment: AlignmentDirectional.centerStart,
                      child: ValueListenableBuilder<double>(
                        valueListenable: _offset,
                        // The text row is built once; only its position changes per frame.
                        child: RepaintBoundary(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(key: _copyKey, mainAxisSize: MainAxisSize.min, children: _buildItems(fs)),
                              Row(mainAxisSize: MainAxisSize.min, children: _buildItems(fs)),
                            ],
                          ),
                        ),
                        builder: (_, o, child) => Transform.translate(offset: Offset(rtl ? o : -o, 0), child: child),
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildItems(double fs) {
    final ar = Settings.instance.isArabic;
    final out = <Widget>[];
    for (final it in _items) {
      if (it.breaking) {
        out.add(Container(
          margin: EdgeInsetsDirectional.only(end: fs * 0.4),
          padding: EdgeInsets.symmetric(horizontal: fs * 0.4, vertical: fs * 0.05),
          decoration: BoxDecoration(color: AppColors.breaking, borderRadius: BorderRadius.circular(fs * 0.2)),
          child: Text(tr('breaking'), style: TextStyle(fontSize: fs * 0.8, fontWeight: FontWeight.w800, color: Colors.white)),
        ));
      }
      out.add(Text('(${it.sourceLabel(ar)}) ',
          style: TextStyle(fontSize: fs * 0.85, fontWeight: FontWeight.w700, color: AppColors.gold)));
      out.add(Text(it.title,
          style: TextStyle(
              fontSize: fs,
              fontWeight: FontWeight.w600,
              color: it.breaking ? const Color(0xFFFFB4A8) : AppColors.text)));
      out.add(Padding(
        padding: EdgeInsets.symmetric(horizontal: fs * 0.9),
        child: Text('◆', style: TextStyle(fontSize: fs * 0.55, color: AppColors.gold)),
      ));
    }
    return out;
  }
}

class _StatusBlock extends StatelessWidget {
  const _StatusBlock({required this.fontSize});

  final double fontSize;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: NewsService.instance,
      builder: (context, _) {
        final svc = NewsService.instance;
        final ar = Settings.instance.isArabic;
        final last = svc.lastSuccess;
        final when = svc.clockOff
            ? tr('clock_off')
            : last == null
                ? tr('never_updated')
                : '${tr('last_update')}: ${Dates.stamp(last.toUtc(), ar)}';
        final color = svc.clockOff ? AppColors.warn : svc.busy ? AppColors.goldLight : (svc.online ? AppColors.ok : AppColors.warn);
        return Container(
          padding: EdgeInsets.symmetric(horizontal: fontSize),
          decoration: BoxDecoration(
            color: AppColors.navyDeep,
            border: BorderDirectional(end: BorderSide(color: AppColors.gold.withValues(alpha: 0.6), width: context.s(1.5))),
          ),
          alignment: Alignment.center,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                  width: fontSize * 0.6,
                  height: fontSize * 0.6,
                  decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
              SizedBox(width: fontSize * 0.5),
              Text(svc.busy ? tr('updating') : when,
                  style: TextStyle(fontSize: fontSize, color: AppColors.textDim, fontWeight: FontWeight.w600)),
            ],
          ),
        );
      },
    );
  }
}
