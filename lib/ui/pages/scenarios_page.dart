import 'package:material_ui/material_ui.dart';

import '../../core/i18n.dart';
import '../../core/settings.dart';
import '../../data/insights_repo.dart';
import '../../services/ai/analysis_service.dart';
import '../theme.dart';
import '../widgets.dart';

/// Outlook: for each subject, the likely, worst and best case side by side,
/// with warning indicators and Ministry of Interior measures.
class ScenariosPage extends StatefulWidget {
  const ScenariosPage({super.key});

  @override
  State<ScenariosPage> createState() => _ScenariosPageState();
}

class _ScenariosPageState extends State<ScenariosPage> {
  String? _day;

  String get _lang => Settings.instance.isArabic ? 'ar' : 'en';

  static const _kindColor = {
    'likely': Color(0xFFE0BE45),
    'worst': Color(0xFFC6352B),
    'best': Color(0xFF3E8E5E),
  };

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: AnalysisService.instance.revision,
      builder: (context, _, _) {
        final days = InsightsRepo.scenarioDays();
        final day = (_day != null && days.contains(_day)) ? _day! : (days.isEmpty ? null : days.first);
        final subjects = day == null ? const <String, List<ScenarioRow>>{} : InsightsRepo.scenarios(day);
        return Padding(
          padding: EdgeInsets.all(context.s(18)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Text(tr('p_scenarios'), style: TextStyle(fontSize: context.s(30), fontWeight: FontWeight.w800, color: AppColors.goldLight)),
              const Spacer(),
              if (days.isNotEmpty) ...[
                Text('${tr('sc_day')}: ', style: TextStyle(fontSize: context.s(17))),
                DropdownButton<String>(
                  value: day,
                  dropdownColor: AppColors.navy,
                  items: [for (final d in days) DropdownMenuItem(value: d, child: Text(d))],
                  onChanged: (v) => setState(() => _day = v),
                ),
              ],
            ]),
            SizedBox(height: context.s(6)),
            DimNote(tr('sc_note'), size: 15),
            SizedBox(height: context.s(10)),
            Expanded(
              child: subjects.isEmpty
                  ? Center(child: DimNote(tr('no_scenarios')))
                  : ListView(children: [
                      for (final e in subjects.entries) ...[
                        SectionTitle(e.key),
                        IntrinsicHeight(
                          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                            for (final k in const ['likely', 'worst', 'best'])
                              Expanded(
                                child: Padding(
                                  padding: EdgeInsetsDirectional.only(end: context.s(12)),
                                  child: _column(context, k, e.value.where((s) => s.kind == k).firstOrNull),
                                ),
                              ),
                          ]),
                        ),
                        SizedBox(height: context.s(14)),
                      ],
                    ]),
            ),
          ]),
        );
      },
    );
  }

  Widget _column(BuildContext context, String kind, ScenarioRow? s) {
    final color = _kindColor[kind]!;
    return Container(
      padding: EdgeInsets.all(context.s(14)),
      decoration: BoxDecoration(
        color: AppColors.panel,
        borderRadius: BorderRadius.circular(context.s(10)),
        border: Border(top: BorderSide(color: color, width: context.s(5))),
      ),
      child: s == null
          ? DimNote('${tr('sc_$kind')}: —')
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Text(tr('sc_$kind'), style: TextStyle(fontSize: context.s(20), fontWeight: FontWeight.w900, color: color)),
                SizedBox(width: context.s(8)),
                if (s.probability != null) Pill('${tr('sc_probability')} ${s.probability}%'),
                if (s.edited) ...[SizedBox(width: context.s(6)), Pill(tr('edited_by_staff'), color: AppColors.gold, textColor: AppColors.navyDeep)],
                const Spacer(),
                PopupMenuButton<String>(
                  color: AppColors.navy,
                  icon: Icon(Icons.more_vert, color: AppColors.goldLight, size: context.s(22)),
                  onSelected: (v) async {
                    if (v == 'edit') return _edit(s);
                    if (await confirmAction(context, tr('confirm_hide'))) setState(() => InsightsRepo.hide('scenarios', s.id));
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(value: 'edit', child: Text(tr('edit_text'))),
                    PopupMenuItem(value: 'hide', child: Text(tr('hide'))),
                  ],
                ),
              ]),
              SizedBox(height: context.s(6)),
              Text(s.narrative ?? '—', style: TextStyle(fontSize: context.s(17), height: 1.55)),
              if (s.indicators.isNotEmpty) ...[
                SizedBox(height: context.s(8)),
                Text(tr('sc_indicators'), style: TextStyle(fontSize: context.s(16), fontWeight: FontWeight.w800, color: AppColors.gold)),
                for (final x in s.indicators) Text('▪ $x', style: TextStyle(fontSize: context.s(16), height: 1.45)),
              ],
              if (s.recommendations.isNotEmpty) ...[
                SizedBox(height: context.s(8)),
                Text(tr('sc_recs'), style: TextStyle(fontSize: context.s(16), fontWeight: FontWeight.w800, color: AppColors.gold)),
                for (final x in s.recommendations) Text('▪ $x', style: TextStyle(fontSize: context.s(16), height: 1.45)),
              ],
              SizedBox(height: context.s(8)),
              ItemSources(refs: s.refs),
              if (s.needsReview)
                ReviewFlag(onReviewed: () => setState(() => InsightsRepo.markReviewed('scenarios', s.id, _lang))),
            ]),
    );
  }

  Future<void> _edit(ScenarioRow s) async {
    final n = TextEditingController(text: s.narrative ?? '');
    final ind = TextEditingController(text: s.indicators.join('\n'));
    final rec = TextEditingController(text: s.recommendations.join('\n'));
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: AppColors.navy,
        title: Text('${tr('edit_text')} — ${tr('sc_${s.kind}')}'),
        content: SizedBox(
          width: c.s(900),
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              DimNote(tr('edit_note'), size: 15),
              dialogField(n, tr('sc_narrative'), maxLines: 6),
              dialogField(ind, '${tr('sc_indicators')} ${tr('lines_hint')}', maxLines: 5),
              dialogField(rec, '${tr('sc_recs')} ${tr('lines_hint')}', maxLines: 5),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('save'))),
        ],
      ),
    );
    if (ok == true) {
      String? v(TextEditingController x) => x.text.trim().isEmpty ? null : x.text.trim();
      InsightsRepo.editScenario(s.id, _lang, narrative: v(n), indicators: v(ind), recommendations: v(rec));
      setState(() {});
    }
  }
}
