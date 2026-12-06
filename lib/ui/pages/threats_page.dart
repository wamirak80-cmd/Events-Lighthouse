import 'package:material_ui/material_ui.dart';

import '../../core/i18n.dart';
import '../../core/settings.dart';
import '../../data/insights_repo.dart';
import '../../services/ai/analysis_service.dart';
import '../theme.dart';
import '../widgets.dart';

const threatCategories = ['terrorism', 'armed_groups', 'border', 'smuggling', 'cyber', 'military', 'unrest', 'other'];

/// The threat register: what may affect Iraq's internal security, each with its sources.
class ThreatsPage extends StatefulWidget {
  const ThreatsPage({super.key});

  @override
  State<ThreatsPage> createState() => _ThreatsPageState();
}

class _ThreatsPageState extends State<ThreatsPage> {
  String? _status = 'active';
  String? _category;

  String get _lang => Settings.instance.isArabic ? 'ar' : 'en';

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: AnalysisService.instance.revision,
      builder: (context, _, _) {
        final all = InsightsRepo.threats(status: _status);
        final list = _category == null ? all : all.where((t) => t.category == _category).toList();
        return Padding(
          padding: EdgeInsets.all(context.s(18)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Text(tr('p_threats'), style: TextStyle(fontSize: context.s(30), fontWeight: FontWeight.w800, color: AppColors.goldLight)),
              SizedBox(width: context.s(18)),
              for (final s in const [null, 'active', 'watch', 'closed'])
                Padding(
                  padding: EdgeInsetsDirectional.only(end: context.s(6)),
                  child: ChoiceChip(
                    label: Text(s == null ? tr('all') : tr('st_$s'), style: TextStyle(fontSize: context.s(16))),
                    selected: _status == s,
                    onSelected: (_) => setState(() => _status = s),
                  ),
                ),
              SizedBox(width: context.s(12)),
              DropdownButton<String?>(
                value: _category,
                dropdownColor: AppColors.navy,
                items: [
                  DropdownMenuItem(value: null, child: Text(tr('all_categories'))),
                  for (final c in threatCategories) DropdownMenuItem(value: c, child: Text(tr('cat_$c'))),
                ],
                onChanged: (v) => setState(() => _category = v),
              ),
              const Spacer(),
              FilledButton.icon(onPressed: _add, icon: const Icon(Icons.add), label: Text(tr('th_add'))),
            ]),
            SizedBox(height: context.s(6)),
            DimNote(tr('th_note'), size: 15),
            SizedBox(height: context.s(10)),
            Expanded(
              child: list.isEmpty
                  ? Center(child: DimNote(tr('no_threats')))
                  : ListView.separated(
                      itemCount: list.length,
                      separatorBuilder: (_, _) => SizedBox(height: context.s(12)),
                      itemBuilder: (context, i) => _card(context, list[i]),
                    ),
            ),
          ]),
        );
      },
    );
  }

  Color _scoreColor(int score) => score >= 16
      ? tensionColor(5)
      : score >= 10
          ? tensionColor(4)
          : score >= 5
              ? tensionColor(3)
              : tensionColor(2);

  Widget _card(BuildContext context, ThreatRow t) {
    return GoldPanel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: context.s(58),
            padding: EdgeInsets.symmetric(vertical: context.s(6)),
            decoration: BoxDecoration(color: _scoreColor(t.score), borderRadius: BorderRadius.circular(context.s(8))),
            child: Column(children: [
              Text('${t.score}', style: TextStyle(fontSize: context.s(24), fontWeight: FontWeight.w900, color: Colors.white)),
              Text('/25', style: TextStyle(fontSize: context.s(12), color: Colors.white)),
            ]),
          ),
          SizedBox(width: context.s(14)),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(t.title ?? '—', style: TextStyle(fontSize: context.s(22), fontWeight: FontWeight.w800)),
              SizedBox(height: context.s(4)),
              Wrap(spacing: context.s(6), runSpacing: context.s(4), children: [
                Pill(tr('cat_${t.category}'), color: AppColors.navyLight),
                if (t.countryName != null) Pill(t.countryName!, color: AppColors.navyLight),
                Pill('${tr('severity')} ${t.severity ?? '-'}/5'),
                Pill('${tr('likelihood')} ${t.likelihood ?? '-'}/5'),
                Pill(tr('st_${t.status}'),
                    color: t.status == 'active' ? AppColors.breaking : (t.status == 'watch' ? AppColors.warn : AppColors.navyLight)),
                if (t.manual) Pill(tr('manual_entry'), color: AppColors.gold, textColor: AppColors.navyDeep),
                if (t.edited) Pill(tr('edited_by_staff'), color: AppColors.gold, textColor: AppColors.navyDeep),
              ]),
            ]),
          ),
          _menu(t),
        ]),
        if (t.desc != null) ...[
          SizedBox(height: context.s(8)),
          Text(t.desc!, style: TextStyle(fontSize: context.s(19), height: 1.55)),
        ],
        if (t.actor != null && t.actor!.isNotEmpty) ...[
          SizedBox(height: context.s(4)),
          Text('${tr('actor')}: ${t.actor}', style: TextStyle(fontSize: context.s(16), color: AppColors.textDim)),
        ],
        if (t.mitigation.isNotEmpty) ...[
          SizedBox(height: context.s(8)),
          Text(tr('moi_measures'), style: TextStyle(fontSize: context.s(17), fontWeight: FontWeight.w800, color: AppColors.gold)),
          for (final m in t.mitigation)
            Padding(
              padding: EdgeInsets.only(top: context.s(2)),
              child: Text('▪ $m', style: TextStyle(fontSize: context.s(17), height: 1.45)),
            ),
        ],
        SizedBox(height: context.s(8)),
        Row(children: [
          Expanded(child: ItemSources(refs: t.refs, sourceNote: t.sourceNote)),
          DimNote('${tr('first_seen')} ${t.firstDay} · ${tr('last_seen')} ${t.lastDay}', size: 14),
        ]),
        if (t.needsReview)
          ReviewFlag(onReviewed: () => setState(() => InsightsRepo.markReviewed('threats', t.id, _lang))),
      ]),
    );
  }

  Widget _menu(ThreatRow t) => PopupMenuButton<String>(
        color: AppColors.navy,
        icon: const Icon(Icons.more_vert, color: AppColors.goldLight),
        onSelected: (v) async {
          if (v == 'edit') return _edit(t);
          if (v == 'hide') {
            if (await confirmAction(context, tr('confirm_hide'))) setState(() => InsightsRepo.hide('threats', t.id));
            return;
          }
          if (v.startsWith('st_')) {
            final s = v.substring(3);
            if (await confirmAction(context, '${tr('set_status')}: ${tr(v)}')) setState(() => InsightsRepo.setThreatStatus(t.id, s));
          }
        },
        itemBuilder: (_) => [
          PopupMenuItem(value: 'edit', child: Text(tr('edit_text'))),
          for (final s in const ['active', 'watch', 'closed'])
            if (s != t.status) PopupMenuItem(value: 'st_$s', child: Text('${tr('set_status')}: ${tr('st_$s')}')),
          PopupMenuItem(value: 'hide', child: Text(tr('hide'))),
        ],
      );

  Future<void> _edit(ThreatRow t) async {
    final title = TextEditingController(text: t.title ?? '');
    final desc = TextEditingController(text: t.desc ?? '');
    final mit = TextEditingController(text: t.mitigation.join('\n'));
    var sev = t.severity ?? 3, lik = t.likelihood ?? 3;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          backgroundColor: AppColors.navy,
          title: Text(tr('edit_text')),
          content: SizedBox(
            width: c.s(900),
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                DimNote(tr('edit_note'), size: 15),
                dialogField(title, tr('title'), required: true),
                dialogField(desc, tr('description'), maxLines: 5),
                dialogField(mit, tr('measures_lines'), maxLines: 6),
                _scale(c, tr('severity'), sev, (v) => set(() => sev = v)),
                _scale(c, tr('likelihood'), lik, (v) => set(() => lik = v)),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('cancel'))),
            FilledButton(onPressed: () => Navigator.pop(c, title.text.trim().isNotEmpty), child: Text(tr('save'))),
          ],
        ),
      ),
    );
    if (ok == true) {
      String? v(TextEditingController x) => x.text.trim().isEmpty ? null : x.text.trim();
      InsightsRepo.editThreat(t.id, _lang, title: v(title), desc: v(desc), mitigation: v(mit), severity: sev, likelihood: lik);
      setState(() {});
    }
  }

  Widget _scale(BuildContext c, String label, int value, ValueChanged<int> on) => Padding(
        padding: EdgeInsets.only(top: c.s(10)),
        child: Row(children: [
          SizedBox(width: c.s(120), child: Text(label, style: TextStyle(fontSize: c.s(17)))),
          for (var i = 1; i <= 5; i++)
            Padding(
              padding: EdgeInsetsDirectional.only(end: c.s(6)),
              child: ChoiceChip(label: Text('$i'), selected: value == i, onSelected: (_) => on(i)),
            ),
        ]),
      );

  Future<void> _add() async {
    final title = TextEditingController();
    final desc = TextEditingController();
    final mit = TextEditingController();
    final src = TextEditingController();
    var cat = 'other';
    int? country;
    var sev = 3, lik = 3;
    final countries = InsightsRepo.countryOptions();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) {
          final valid = title.text.trim().isNotEmpty && src.text.trim().isNotEmpty;
          return AlertDialog(
            backgroundColor: AppColors.navy,
            title: Text(tr('th_add')),
            content: SizedBox(
              width: c.s(900),
              child: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  DimNote(tr('source_note_required'), size: 15, color: AppColors.warn),
                  TextField(controller: title, onChanged: (_) => set(() {}), decoration: InputDecoration(labelText: '${tr('title')} *')),
                  dialogField(desc, tr('description'), maxLines: 4),
                  dialogField(mit, tr('measures_lines'), maxLines: 4),
                  TextField(
                    controller: src,
                    onChanged: (_) => set(() {}),
                    decoration: InputDecoration(labelText: '${tr('source_note')} *', hintText: tr('source_note_hint')),
                  ),
                  SizedBox(height: c.s(10)),
                  Row(children: [
                    Text('${tr('category')}: ', style: TextStyle(fontSize: c.s(17))),
                    DropdownButton<String>(
                      value: cat,
                      dropdownColor: AppColors.navy,
                      items: [for (final x in threatCategories) DropdownMenuItem(value: x, child: Text(tr('cat_$x')))],
                      onChanged: (v) => set(() => cat = v ?? 'other'),
                    ),
                    SizedBox(width: c.s(20)),
                    Text('${tr('country')}: ', style: TextStyle(fontSize: c.s(17))),
                    DropdownButton<int?>(
                      value: country,
                      dropdownColor: AppColors.navy,
                      items: [
                        DropdownMenuItem(value: null, child: Text(tr('none_country'))),
                        for (final (id, n) in countries) DropdownMenuItem(value: id, child: Text(n)),
                      ],
                      onChanged: (v) => set(() => country = v),
                    ),
                  ]),
                  _scale(c, tr('severity'), sev, (v) => set(() => sev = v)),
                  _scale(c, tr('likelihood'), lik, (v) => set(() => lik = v)),
                ]),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('cancel'))),
              FilledButton(onPressed: valid ? () => Navigator.pop(c, true) : null, child: Text(tr('save'))),
            ],
          );
        },
      ),
    );
    if (ok == true) {
      InsightsRepo.addThreat(
        lang: _lang,
        title: title.text.trim(),
        desc: desc.text.trim(),
        category: cat,
        severity: sev,
        likelihood: lik,
        sourceNote: src.text.trim(),
        mitigation: mit.text.trim().isEmpty ? null : mit.text.trim(),
        countryId: country,
        day: AnalysisService.today(),
      );
      setState(() {});
    }
  }
}
