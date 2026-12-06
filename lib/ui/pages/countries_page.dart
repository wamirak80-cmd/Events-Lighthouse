import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../core/i18n.dart';
import '../../core/settings.dart';
import '../../core/system.dart';
import '../../data/analysis_repo.dart';
import '../../data/news_repo.dart';
import '../../services/ai/analysis_service.dart';
import '../../services/news_service.dart';
import '../theme.dart';
import '../widgets.dart';

/// Countries list (by group, with search) and the selected country's page.
class CountriesPage extends StatefulWidget {
  const CountriesPage({super.key});

  @override
  State<CountriesPage> createState() => _CountriesPageState();
}

class _CountriesPageState extends State<CountriesPage> {
  String? _group = 'neighbors';
  String _q = '';

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int?>(
      valueListenable: AppNav.country,
      builder: (context, selected, _) {
        final all = AnalysisRepo.countries(group: _q.isEmpty ? _group : null);
        final q = _q.trim().toLowerCase();
        final list = q.isEmpty
            ? all
            : all.where((c) => c.nameAr.contains(_q.trim()) || c.nameEn.toLowerCase().contains(q)).toList();
        final tensions = AnalysisRepo.tensionByIso();
        final sel = selected ?? (list.isEmpty ? null : list.first.id);
        return Padding(
          padding: EdgeInsets.all(context.s(20)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(
              width: context.s(380),
              child: GoldPanel(
                padding: EdgeInsets.all(context.s(12)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  TextField(
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search, color: AppColors.gold),
                      hintText: tr('search_country'),
                      isDense: true,
                    ),
                    style: TextStyle(fontSize: context.s(18)),
                    onChanged: (v) => setState(() => _q = v),
                  ),
                  SizedBox(height: context.s(8)),
                  Wrap(spacing: context.s(6), runSpacing: context.s(6), children: [
                    for (final g in [null, ...AnalysisRepo.groups()])
                      ChoiceChip(
                        label: Text(g == null ? tr('all') : g.name, style: TextStyle(fontSize: context.s(15))),
                        selected: _group == g?.code && _q.isEmpty,
                        onSelected: (_) => setState(() {
                          _group = g?.code;
                          _q = '';
                        }),
                        selectedColor: AppColors.gold,
                        labelStyle: TextStyle(color: _group == g?.code ? AppColors.navyDeep : AppColors.text),
                        backgroundColor: AppColors.navy,
                        side: BorderSide(color: AppColors.gold.withValues(alpha: 0.6)),
                        visualDensity: VisualDensity.compact,
                      ),
                  ]),
                  SizedBox(height: context.s(8)),
                  Expanded(
                    child: ListView.builder(
                      itemCount: list.length,
                      itemBuilder: (context, i) {
                        final c = list[i];
                        final isSel = c.id == sel;
                        return Material(
                          color: isSel ? AppColors.gold.withValues(alpha: 0.18) : Colors.transparent,
                          borderRadius: BorderRadius.circular(context.s(6)),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(context.s(6)),
                            onTap: () => AppNav.country.value = c.id,
                            child: Padding(
                              padding: EdgeInsets.symmetric(horizontal: context.s(10), vertical: context.s(8)),
                              child: Row(children: [
                                Container(
                                  width: context.s(12),
                                  height: context.s(12),
                                  decoration: BoxDecoration(shape: BoxShape.circle, color: tensionColor(tensions[c.iso2])),
                                ),
                                SizedBox(width: context.s(10)),
                                Expanded(
                                  child: Text(c.name,
                                      style: TextStyle(
                                          fontSize: context.s(19), fontWeight: isSel ? FontWeight.w800 : FontWeight.w600)),
                                ),
                                if (c.level == 'deep')
                                  Icon(Icons.manage_search, size: context.s(18), color: AppColors.goldLight),
                              ]),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ]),
              ),
            ),
            SizedBox(width: context.s(18)),
            Expanded(child: sel == null ? const SizedBox.shrink() : CountryDetail(key: ValueKey(sel), countryId: sel)),
          ]),
        );
      },
    );
  }
}

class CountryDetail extends StatefulWidget {
  const CountryDetail({super.key, required this.countryId});
  final int countryId;

  @override
  State<CountryDetail> createState() => _CountryDetailState();
}

class _CountryDetailState extends State<CountryDetail> {
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([AnalysisService.instance.revision, NewsService.instance.revision]),
      builder: (context, _) {
        final c = AnalysisRepo.country(widget.countryId);
        if (c == null) return const SizedBox.shrink();
        final a = AnalysisRepo.latest(c.id);
        final ar = Settings.instance.isArabic;
        final days = lastDays(30);
        final tl = {for (final p in AnalysisRepo.timeline(c.id)) p.day: p.tension};
        final agreements = AnalysisRepo.agreements(c.id);
        final news = NewsRepo.forCountry(c.id, limit: 30);
        return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            flex: 3,
            child: GoldPanel(
              child: ListView(children: [
                Row(children: [
                  Expanded(
                    child: Text(c.name,
                        style: TextStyle(fontSize: context.s(34), fontWeight: FontWeight.w900, color: AppColors.goldLight)),
                  ),
                  if (a != null) ...[
                    TensionBadge(a.tension, size: 19),
                    SizedBox(width: context.s(14)),
                    TrendChip(a.trend),
                  ],
                ]),
                if (a != null)
                  DimNote(
                    '${tr('assessment_of')} ${a.day} · ${a.deep ? tr('depth_deep') : tr('depth_brief')}'
                    '${a.escalated ? ' (${tr('escalated')})' : ''} · ${a.articleCount} ${tr('items_from')} ${a.sourceCount} ${tr('sources_n')}'
                    '${a.edited ? ' · ${tr('edited_by_staff')}' : ''}',
                    size: 15,
                  ),
                if (a != null && a.needsReview)
                  Container(
                    margin: EdgeInsets.only(top: context.s(8)),
                    padding: EdgeInsets.all(context.s(8)),
                    color: AppColors.warn.withValues(alpha: 0.18),
                    child: Row(children: [
                      Icon(Icons.rate_review_outlined, color: AppColors.warn, size: context.s(22)),
                      SizedBox(width: context.s(8)),
                      Expanded(child: DimNote(tr('needs_review_note'), size: 16, color: AppColors.warn)),
                      TextButton(
                        onPressed: () {
                          AnalysisRepo.markReviewed(a.id, ar ? 'ar' : 'en');
                          setState(() {});
                        },
                        child: Text(tr('mark_reviewed')),
                      ),
                    ]),
                  ),
                if (a == null) ...[
                  SizedBox(height: context.s(20)),
                  DimNote(tr('no_assessment_yet')),
                ] else ..._assessment(context, a),
                SectionTitle(tr('timeline_30')),
                TensionStrip(days: days, values: tl, height: 70),
                Row(children: [
                  DimNote(days.first, size: 13),
                  const Spacer(),
                  DimNote(days.last, size: 13),
                ]),
              ]),
            ),
          ),
          SizedBox(width: context.s(18)),
          Expanded(
            flex: 2,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(
                flex: 2,
                child: GoldPanel(
                  title: '${tr('agreements')} (${agreements.length})',
                  child: agreements.isEmpty
                      ? DimNote(tr('no_agreements'))
                      : ListView.separated(
                          itemCount: agreements.length,
                          separatorBuilder: (_, _) => Divider(height: context.s(12)),
                          itemBuilder: (context, i) {
                            final g = agreements[i];
                            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(g.title,
                                  textDirection: TextDirection.rtl,
                                  style: TextStyle(fontSize: context.s(17), fontWeight: FontWeight.w700)),
                              Text(
                                [if (g.status != null) g.status!, if (g.date != null && g.date!.isNotEmpty) g.date!].join(' · '),
                                textDirection: TextDirection.rtl,
                                style: TextStyle(fontSize: context.s(15), color: AppColors.gold),
                              ),
                            ]);
                          },
                        ),
                ),
              ),
              SizedBox(height: context.s(14)),
              Expanded(
                flex: 3,
                child: GoldPanel(
                  title: tr('latest_country_news'),
                  child: news.isEmpty
                      ? DimNote(tr('no_country_news'))
                      : ListView.separated(
                          itemCount: news.length,
                          separatorBuilder: (_, _) => Divider(height: context.s(12)),
                          itemBuilder: (context, i) {
                            final n = news[i];
                            return InkWell(
                              onTap: () => SystemHelper.openUrl(n.url),
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text('(${n.sourceLabel(ar)}) · ${Dates.stamp(n.published, ar)}',
                                    style: TextStyle(fontSize: context.s(14), color: AppColors.gold)),
                                Text(n.title, style: TextStyle(fontSize: context.s(17), fontWeight: FontWeight.w600)),
                              ]),
                            );
                          },
                        ),
                ),
              ),
            ]),
          ),
        ]);
      },
    );
  }

  List<Widget> _assessment(BuildContext context, Assessment a) {
    final points = a.points;
    final summarySources = NewsRepo.byIds(a.refs[0] ?? const []);
    return [
      SectionTitle(tr('situation'), trailing: a.noDevelopments ? null : IconButton(
        tooltip: tr('edit_text'),
        icon: Icon(Icons.edit_note, color: AppColors.goldLight, size: context.s(26)),
        onPressed: () => _edit(a),
      )),
      Text(a.summary ?? '—', style: TextStyle(fontSize: context.s(21), height: 1.6)),
      if (summarySources.isNotEmpty) ...[SizedBox(height: context.s(6)), RefMarks(summarySources)],
      if (a.topics.isNotEmpty) ...[
        SectionTitle(tr('top_topic')),
        Text(a.topics.first.title, style: TextStyle(fontSize: context.s(20), fontWeight: FontWeight.w700)),
        DimNote('${a.topics.first.sources} ${tr('sources_n')} · ${a.topics.first.articles} ${tr('items_n')}', size: 15),
        RefMarks(NewsRepo.byIds(a.topics.first.ids)),
      ],
      if (a.impact != null) ...[
        SectionTitle(tr('iraq_impact')),
        Container(
          padding: EdgeInsets.all(context.s(12)),
          decoration: BoxDecoration(
            color: AppColors.gold.withValues(alpha: 0.08),
            border: BorderDirectional(start: BorderSide(color: AppColors.gold, width: context.s(3))),
          ),
          child: Text(a.impact!, style: TextStyle(fontSize: context.s(20), height: 1.6)),
        ),
      ],
      if (points.isNotEmpty) ...[
        SectionTitle(tr('key_points')),
        for (var i = 0; i < points.length; i++)
          Padding(
            padding: EdgeInsets.only(bottom: context.s(10)),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${i + 1}. ', style: TextStyle(fontSize: context.s(19), color: AppColors.gold, fontWeight: FontWeight.w800)),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(points[i], style: TextStyle(fontSize: context.s(19), height: 1.5)),
                  // After a manual edit the numbering may differ: sources are listed in full below.
                  if (!a.edited) RefMarks(NewsRepo.byIds(a.refs[i + 1] ?? const [])),
                ]),
              ),
            ]),
          ),
      ],
      if (a.allRefs.isNotEmpty)
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          initiallyExpanded: a.edited,
          title: Text('${tr('all_sources')} (${a.allRefs.length})',
              style: TextStyle(fontSize: context.s(17), color: AppColors.goldLight)),
          children: [SourceList(NewsRepo.byIds(a.allRefs))],
        ),
      if (a.model != null) DimNote('${tr('generated_by')} ${a.model} · ${a.updatedAt} UTC', size: 13),
    ];
  }

  Future<void> _edit(Assessment a) async {
    final lang = Settings.instance.isArabic ? 'ar' : 'en';
    final s = TextEditingController(text: a.summary ?? '');
    final im = TextEditingController(text: a.impact ?? '');
    final p = TextEditingController(text: a.points.join('\n'));
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: AppColors.navy,
        title: Text(tr('edit_text')),
        content: SizedBox(
          width: c.s(900),
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              DimNote(tr('edit_note'), size: 15),
              TextField(controller: s, maxLines: 4, decoration: InputDecoration(labelText: tr('situation'))),
              TextField(controller: im, maxLines: 4, decoration: InputDecoration(labelText: tr('iraq_impact'))),
              TextField(controller: p, maxLines: 8, decoration: InputDecoration(labelText: tr('key_points_lines'))),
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
      String? v(TextEditingController t) => t.text.trim().isEmpty ? null : t.text.trim();
      AnalysisRepo.saveEdit(a.id, lang, summary: v(s), impact: v(im), points: v(p));
      setState(() {});
    }
  }
}
