import 'package:material_ui/material_ui.dart';

import '../../core/i18n.dart';
import '../../data/analysis_repo.dart';
import '../../services/ai/analysis_service.dart';
import '../theme.dart';
import '../widgets.dart';

/// Six neighbours side by side: tension, trend, main story, impact on Iraq, 14 days.
class NeighborsPage extends StatelessWidget {
  const NeighborsPage({super.key});

  static const _order = ['IR', 'TR', 'SY', 'JO', 'SA', 'KW'];

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: AnalysisService.instance.revision,
      builder: (context, _, _) {
        final list = AnalysisRepo.countries(group: 'neighbors')
          ..sort((a, b) => _idx(a.iso2).compareTo(_idx(b.iso2)));
        final days = lastDays(14);
        return Padding(
          padding: EdgeInsets.all(context.s(20)),
          child: GridView.count(
            crossAxisCount: 3,
            mainAxisSpacing: context.s(16),
            crossAxisSpacing: context.s(16),
            childAspectRatio: 1.32,
            children: [for (final c in list) _Card(c: c, days: days)],
          ),
        );
      },
    );
  }

  static int _idx(String iso) {
    final i = _order.indexOf(iso);
    return i < 0 ? 99 : i;
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.c, required this.days});
  final CountryRow c;
  final List<String> days;

  @override
  Widget build(BuildContext context) {
    final a = AnalysisRepo.latest(c.id);
    final tl = {for (final p in AnalysisRepo.timeline(c.id, days: 14)) p.day: p.tension};
    return InkWell(
      onTap: () => AppNav.openCountry(c.id),
      borderRadius: BorderRadius.circular(context.s(10)),
      child: GoldPanel(
        padding: EdgeInsets.all(context.s(16)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
              child: Text(c.name,
                  style: TextStyle(fontSize: context.s(28), fontWeight: FontWeight.w900, color: AppColors.goldLight)),
            ),
            TrendChip(a?.trend, size: 16),
          ]),
          SizedBox(height: context.s(4)),
          Align(alignment: AlignmentDirectional.centerStart, child: TensionBadge(a?.tension, size: 16)),
          SizedBox(height: context.s(10)),
          if (a == null)
            Expanded(child: DimNote(tr('no_assessment_yet'), size: 16))
          else
            Expanded(
              child: ClipRect(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (a.topics.isNotEmpty) ...[
                    DimNote(tr('top_topic'), size: 14, color: AppColors.gold),
                    Text(a.topics.first.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: context.s(18), fontWeight: FontWeight.w700, height: 1.35)),
                    SizedBox(height: context.s(8)),
                  ],
                  DimNote(tr('iraq_impact'), size: 14, color: AppColors.gold),
                  Expanded(
                    child: Text(a.impact ?? a.summary ?? '—',
                        overflow: TextOverflow.fade,
                        style: TextStyle(fontSize: context.s(17), height: 1.45)),
                  ),
                ]),
              ),
            ),
          SizedBox(height: context.s(8)),
          TensionStrip(days: days, values: tl, height: 34),
          DimNote(a == null ? '' : '${tr('assessment_of')} ${a.day}', size: 13),
        ]),
      ),
    );
  }
}
