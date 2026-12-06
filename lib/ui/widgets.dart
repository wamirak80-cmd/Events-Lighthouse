import 'package:material_ui/material_ui.dart';

import '../core/dates.dart';
import '../core/i18n.dart';
import '../core/settings.dart';
import '../core/system.dart';
import '../data/news_repo.dart';
import 'theme.dart';

/// Shared navigation state: pages can open a country from anywhere (map, board, home).
class AppNav {
  static final page = ValueNotifier<String>('p_home');
  static final country = ValueNotifier<int?>(null);

  static void openCountry(int id) {
    country.value = id;
    page.value = 'p_country';
  }
}

/// Tension 1–5: calm green → critical red. Null = no assessment.
Color tensionColor(int? t) => switch (t) {
      1 => const Color(0xFF3E8E5E),
      2 => const Color(0xFF8DB85A),
      3 => const Color(0xFFE0BE45),
      4 => const Color(0xFFE07B35),
      5 => const Color(0xFFC6352B),
      _ => const Color(0xFF2A4470),
    };

class TensionBadge extends StatelessWidget {
  const TensionBadge(this.tension, {super.key, this.size = 18});
  final int? tension;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: context.s(size * 0.6), vertical: context.s(size * 0.12)),
      decoration: BoxDecoration(color: tensionColor(tension), borderRadius: BorderRadius.circular(context.s(6))),
      child: Text(
        tension == null ? tr('t_none') : '${tr('tension')} $tension/5 · ${tr('tension_$tension')}',
        style: TextStyle(fontSize: context.s(size), fontWeight: FontWeight.w800, color: tension == 3 ? AppColors.navyDeep : Colors.white),
      ),
    );
  }
}

class TrendChip extends StatelessWidget {
  const TrendChip(this.trend, {super.key, this.size = 17});
  final String? trend;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (trend == null) return const SizedBox.shrink();
    final (icon, color) = switch (trend) {
      'escalation' => (Icons.trending_up, const Color(0xFFE07B35)),
      'deescalation' => (Icons.trending_down, AppColors.ok),
      _ => (Icons.trending_flat, AppColors.textDim),
    };
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, color: color, size: context.s(size * 1.4)),
      SizedBox(width: context.s(4)),
      Text(tr('trend_$trend'), style: TextStyle(fontSize: context.s(size), color: color, fontWeight: FontWeight.w700)),
    ]);
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(top: context.s(14), bottom: context.s(6)),
      child: Row(children: [
        Container(width: context.s(4), height: context.s(22), color: AppColors.gold),
        SizedBox(width: context.s(8)),
        Expanded(
          child: Text(text,
              style: TextStyle(fontSize: context.s(21), fontWeight: FontWeight.w800, color: AppColors.goldLight)),
        ),
        ?trailing,
      ]),
    );
  }
}

class DimNote extends StatelessWidget {
  const DimNote(this.text, {super.key, this.size = 18, this.color});
  final String text;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) =>
      Text(text, style: TextStyle(fontSize: context.s(size), color: color ?? AppColors.textDim, height: 1.5));
}

/// Small numbered markers after a point; each opens its source.
class RefMarks extends StatelessWidget {
  const RefMarks(this.items, {super.key});
  final List<NewsItem> items;

  @override
  Widget build(BuildContext context) {
    final ar = Settings.instance.isArabic;
    return Wrap(spacing: context.s(6), runSpacing: context.s(4), children: [
      for (final n in items)
        Tooltip(
          message: '${n.sourceLabel(ar)} — ${Dates.stamp(n.published, ar)}\n${n.title}',
          child: InkWell(
            onTap: () => SystemHelper.openUrl(n.url),
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: context.s(7), vertical: context.s(1)),
              decoration: BoxDecoration(
                border: Border.all(color: AppColors.gold.withValues(alpha: 0.6)),
                borderRadius: BorderRadius.circular(context.s(4)),
              ),
              child: Text(n.sourceLabel(ar), style: TextStyle(fontSize: context.s(14), color: AppColors.gold)),
            ),
          ),
        ),
    ]);
  }
}

/// Full list of sources: name, date and title, each a link.
class SourceList extends StatelessWidget {
  const SourceList(this.items, {super.key});
  final List<NewsItem> items;

  @override
  Widget build(BuildContext context) {
    final ar = Settings.instance.isArabic;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final n in items)
        InkWell(
          onTap: () => SystemHelper.openUrl(n.url),
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: context.s(3)),
            child: Text.rich(TextSpan(children: [
              TextSpan(
                  text: '(${n.sourceLabel(ar)} · ${Dates.stamp(n.published, ar)})  ',
                  style: TextStyle(color: AppColors.gold, fontWeight: FontWeight.w700, fontSize: context.s(15))),
              TextSpan(text: n.title, style: TextStyle(fontSize: context.s(16), color: AppColors.text)),
            ])),
          ),
        ),
    ]);
  }
}

/// Tension per day as small bars (empty slot = no assessment that day).
class TensionStrip extends StatelessWidget {
  const TensionStrip({super.key, required this.days, required this.values, this.height = 60});
  final List<String> days; // oldest → newest
  final Map<String, int?> values;
  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: context.s(height),
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        for (final d in days)
          Expanded(
            child: Tooltip(
              message: '$d: ${values[d] == null ? tr('t_none') : '${values[d]}/5'}',
              child: Container(
                margin: EdgeInsets.symmetric(horizontal: context.s(1)),
                height: values[d] == null ? context.s(3) : context.s(height) * values[d]! / 5,
                decoration: BoxDecoration(
                  color: values[d] == null ? AppColors.navyLight : tensionColor(values[d]),
                  borderRadius: BorderRadius.vertical(top: Radius.circular(context.s(2))),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}

/// Asks before any action that hides, replaces or restores data.
Future<bool> confirmAction(BuildContext context, String message) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      backgroundColor: AppColors.navy,
      title: Text(tr('confirm')),
      content: SizedBox(width: c.s(620), child: Text(message, style: TextStyle(fontSize: c.s(18), height: 1.6))),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('cancel'))),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('confirm'))),
      ],
    ),
  );
  return ok == true;
}

/// A small coloured label.
class Pill extends StatelessWidget {
  const Pill(this.text, {super.key, this.color = AppColors.navyLight, this.textColor = AppColors.text, this.size = 15});
  final String text;
  final Color color, textColor;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        padding: EdgeInsets.symmetric(horizontal: context.s(8), vertical: context.s(2)),
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(context.s(5))),
        child: Text(text, style: TextStyle(fontSize: context.s(size), color: textColor, fontWeight: FontWeight.w700)),
      );
}

/// "The other language was edited by hand" with a button that clears the flag.
class ReviewFlag extends StatelessWidget {
  const ReviewFlag({super.key, required this.onReviewed});
  final VoidCallback onReviewed;

  @override
  Widget build(BuildContext context) => Container(
        margin: EdgeInsets.only(top: context.s(6)),
        padding: EdgeInsets.symmetric(horizontal: context.s(10), vertical: context.s(4)),
        decoration: BoxDecoration(
          color: AppColors.warn.withValues(alpha: 0.12),
          border: Border.all(color: AppColors.warn.withValues(alpha: 0.6)),
          borderRadius: BorderRadius.circular(context.s(6)),
        ),
        child: Row(children: [
          Icon(Icons.rate_review_outlined, color: AppColors.warn, size: context.s(20)),
          SizedBox(width: context.s(8)),
          Expanded(child: Text(tr('needs_review_note'), style: TextStyle(fontSize: context.s(15), color: AppColors.warn))),
          TextButton(onPressed: onReviewed, child: Text(tr('mark_reviewed'))),
        ]),
      );
}

/// Sources for an item: links to the stored articles, or the note given for a manual entry.
class ItemSources extends StatelessWidget {
  const ItemSources({super.key, required this.refs, this.sourceNote});
  final List<int> refs;
  final String? sourceNote;

  @override
  Widget build(BuildContext context) {
    if (refs.isNotEmpty) return RefMarks(NewsRepo.byIds(refs));
    if (sourceNote != null && sourceNote!.trim().isNotEmpty) {
      return Text('${tr('source_note')}: $sourceNote', style: TextStyle(fontSize: context.s(15), color: AppColors.gold));
    }
    return Text(tr('no_source'), style: TextStyle(fontSize: context.s(15), color: AppColors.warn));
  }
}

/// A text field that is required (marked) for dialogs.
TextField dialogField(TextEditingController c, String label, {int maxLines = 1, bool required = false}) => TextField(
      controller: c,
      maxLines: maxLines,
      minLines: 1,
      decoration: InputDecoration(labelText: required ? '$label *' : label),
    );

/// Last [n] Baghdad days as YYYY-MM-DD, oldest first.
List<String> lastDays(int n) {
  final t = Dates.baghdadNow();
  return [
    for (var i = n - 1; i >= 0; i--)
      () {
        final d = DateTime.utc(t.year, t.month, t.day).subtract(Duration(days: i));
        return '${d.year}-${Dates.two(d.month)}-${Dates.two(d.day)}';
      }(),
  ];
}
