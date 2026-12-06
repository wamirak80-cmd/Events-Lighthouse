import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../core/i18n.dart';
import '../../core/settings.dart';
import '../../core/system.dart';
import '../../data/insights_repo.dart';
import '../../services/ai/analysis_service.dart';
import '../theme.dart';
import '../widgets.dart';

/// Views of named analysts and research centres, condensed, each linked to the original piece.
/// The author is shown only when the source names one.
class AnalystsPage extends StatefulWidget {
  const AnalystsPage({super.key});

  @override
  State<AnalystsPage> createState() => _AnalystsPageState();
}

class _AnalystsPageState extends State<AnalystsPage> {
  bool _relevantOnly = true;

  String get _lang => Settings.instance.isArabic ? 'ar' : 'en';

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: AnalysisService.instance.revision,
      builder: (context, _, _) {
        final list = InsightsRepo.analysts(onlyRelevant: _relevantOnly);
        return Padding(
          padding: EdgeInsets.all(context.s(18)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Text(tr('p_analysts'), style: TextStyle(fontSize: context.s(30), fontWeight: FontWeight.w800, color: AppColors.goldLight)),
              const Spacer(),
              FilterChip(
                label: Text(tr('an_relevant_only'), style: TextStyle(fontSize: context.s(16))),
                selected: _relevantOnly,
                onSelected: (v) => setState(() => _relevantOnly = v),
              ),
            ]),
            SizedBox(height: context.s(6)),
            DimNote(tr('an_note'), size: 15),
            SizedBox(height: context.s(10)),
            Expanded(
              child: list.isEmpty
                  ? Center(child: DimNote(tr('no_analysts')))
                  : GridView.builder(
                      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: context.s(760),
                        mainAxisExtent: context.s(330),
                        crossAxisSpacing: context.s(14),
                        mainAxisSpacing: context.s(14),
                      ),
                      itemCount: list.length,
                      itemBuilder: (context, i) => _card(context, list[i]),
                    ),
            ),
          ]),
        );
      },
    );
  }

  Widget _card(BuildContext context, AnalystRow a) {
    final ar = Settings.instance.isArabic;
    return GoldPanel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: Text(
              '${a.institution} · ${a.author == null || a.author!.trim().isEmpty ? tr('an_author_unknown') : a.author}',
              style: TextStyle(fontSize: context.s(16), color: AppColors.gold, fontWeight: FontWeight.w700),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          DimNote(Dates.stamp(a.published, ar), size: 14),
          IconButton(
            tooltip: tr('edit_text'),
            icon: Icon(Icons.edit_note, color: AppColors.goldLight, size: context.s(24)),
            onPressed: () => _edit(a),
          ),
        ]),
        InkWell(
          onTap: () => SystemHelper.openUrl(a.url),
          child: Text(a.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: context.s(19), fontWeight: FontWeight.w800, decoration: TextDecoration.underline,
                  decorationColor: AppColors.gold.withValues(alpha: 0.5))),
        ),
        SizedBox(height: context.s(6)),
        Expanded(
          child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (a.gist != null) Text(a.gist!, style: TextStyle(fontSize: context.s(17), height: 1.5)),
              if (a.relevance != null && a.relevance!.trim().isNotEmpty) ...[
                SizedBox(height: context.s(6)),
                Container(
                  padding: EdgeInsets.all(context.s(8)),
                  decoration: BoxDecoration(
                    color: AppColors.gold.withValues(alpha: 0.08),
                    border: BorderDirectional(start: BorderSide(color: AppColors.gold, width: context.s(3))),
                  ),
                  child: Text('${tr('an_relevance')}: ${a.relevance}', style: TextStyle(fontSize: context.s(16), height: 1.5)),
                ),
              ],
              if (a.needsReview)
                ReviewFlag(onReviewed: () => setState(() => InsightsRepo.markReviewed('analyst_views', a.r['id'] as int, _lang))),
            ]),
          ),
        ),
      ]),
    );
  }

  Future<void> _edit(AnalystRow a) async {
    final g = TextEditingController(text: a.gist ?? '');
    final r = TextEditingController(text: a.relevance ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: AppColors.navy,
        title: Text(tr('edit_text')),
        content: SizedBox(
          width: c.s(860),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            DimNote(tr('edit_note'), size: 15),
            dialogField(g, tr('an_gist'), maxLines: 6),
            dialogField(r, tr('an_relevance'), maxLines: 4),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('save'))),
        ],
      ),
    );
    if (ok == true) {
      InsightsRepo.editAnalyst(a.articleId, _lang,
          gist: g.text.trim().isEmpty ? null : g.text.trim(), relevance: r.text.trim().isEmpty ? null : r.text.trim());
      setState(() {});
    }
  }
}
