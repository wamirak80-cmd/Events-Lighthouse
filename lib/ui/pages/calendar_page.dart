import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../core/i18n.dart';
import '../../core/settings.dart';
import '../../data/insights_repo.dart';
import '../../services/ai/analysis_service.dart';
import '../theme.dart';
import '../widgets.dart';

const eventCategories = ['election', 'summit', 'visit', 'deadline', 'anniversary', 'military', 'other'];

/// Coming dates that matter (elections, summits, visits, deadlines), grouped by month.
class CalendarPage extends StatefulWidget {
  const CalendarPage({super.key});

  @override
  State<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends State<CalendarPage> {
  String get _lang => Settings.instance.isArabic ? 'ar' : 'en';

  static IconData _icon(String c) => switch (c) {
        'election' => Icons.how_to_vote_outlined,
        'summit' => Icons.groups_outlined,
        'visit' => Icons.flight_takeoff,
        'deadline' => Icons.timer_outlined,
        'anniversary' => Icons.history,
        'military' => Icons.shield_outlined,
        _ => Icons.event,
      };

  @override
  Widget build(BuildContext context) {
    final ar = Settings.instance.isArabic;
    return ValueListenableBuilder<int>(
      valueListenable: AnalysisService.instance.revision,
      builder: (context, _, _) {
        final today = AnalysisService.today();
        final list = InsightsRepo.upcoming(today, days: 365);
        final t0 = DateTime.parse(today);
        final byMonth = <String, List<EventRow>>{};
        for (final e in list) {
          byMonth.putIfAbsent(e.date.substring(0, 7), () => []).add(e);
        }
        return Padding(
          padding: EdgeInsets.all(context.s(18)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Text(tr('p_calendar'), style: TextStyle(fontSize: context.s(30), fontWeight: FontWeight.w800, color: AppColors.goldLight)),
              const Spacer(),
              FilledButton.icon(onPressed: _add, icon: const Icon(Icons.add), label: Text(tr('cal_add'))),
            ]),
            SizedBox(height: context.s(6)),
            DimNote(tr('cal_note'), size: 15),
            SizedBox(height: context.s(10)),
            Expanded(
              child: list.isEmpty
                  ? Center(child: DimNote(tr('no_events')))
                  : ListView(children: [
                      for (final m in byMonth.entries) ...[
                        SectionTitle(() {
                          final d = DateTime.parse('${m.key}-01');
                          return ar
                              ? '${Dates.monthsIraqi[d.month - 1]} ${d.year}'
                              : '${Dates.monthsEn[d.month - 1]} ${d.year}';
                        }()),
                        for (final e in m.value) _row(context, e, DateTime.parse(e.date).difference(t0).inDays),
                      ],
                    ]),
            ),
          ]),
        );
      },
    );
  }

  Widget _row(BuildContext context, EventRow e, int inDays) {
    final d = DateTime.parse(e.date);
    final ar = Settings.instance.isArabic;
    final soon = inDays <= 7;
    return Padding(
      padding: EdgeInsets.only(bottom: context.s(8)),
      child: GoldPanel(
        padding: EdgeInsets.all(context.s(12)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: context.s(84),
            padding: EdgeInsets.symmetric(vertical: context.s(6)),
            decoration: BoxDecoration(
              color: soon ? AppColors.gold : AppColors.navyLight,
              borderRadius: BorderRadius.circular(context.s(8)),
            ),
            child: Column(children: [
              Text('${d.day}', style: TextStyle(fontSize: context.s(28), fontWeight: FontWeight.w900,
                  color: soon ? AppColors.navyDeep : AppColors.text)),
              Text(ar ? Dates.monthsIraqi[d.month - 1] : Dates.monthsEn[d.month - 1].substring(0, 3),
                  style: TextStyle(fontSize: context.s(13), color: soon ? AppColors.navyDeep : AppColors.textDim)),
            ]),
          ),
          SizedBox(width: context.s(14)),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(_icon(e.category), color: AppColors.gold, size: context.s(22)),
                SizedBox(width: context.s(6)),
                Expanded(
                  child: Text(e.title ?? '—', style: TextStyle(fontSize: context.s(20), fontWeight: FontWeight.w800)),
                ),
              ]),
              SizedBox(height: context.s(4)),
              Wrap(spacing: context.s(6), runSpacing: context.s(4), children: [
                Pill(inDays == 0 ? tr('today') : '${tr('in')} $inDays ${tr('days')}',
                    color: soon ? AppColors.warn : AppColors.navyLight, textColor: soon ? AppColors.navyDeep : AppColors.text),
                Pill(tr('ecat_${e.category}')),
                if (e.countryName != null) Pill(e.countryName!),
                if (e.manual) Pill(tr('manual_entry'), color: AppColors.gold, textColor: AppColors.navyDeep),
              ]),
              SizedBox(height: context.s(6)),
              ItemSources(refs: e.refs, sourceNote: e.sourceNote),
              if (e.needsReview)
                ReviewFlag(onReviewed: () => setState(() => InsightsRepo.markReviewed('calendar_events', e.id, _lang))),
            ]),
          ),
          PopupMenuButton<String>(
            color: AppColors.navy,
            icon: const Icon(Icons.more_vert, color: AppColors.goldLight),
            onSelected: (v) async {
              if (v == 'edit') return _edit(e);
              if (await confirmAction(context, tr('confirm_hide'))) setState(() => InsightsRepo.hide('calendar_events', e.id));
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 'edit', child: Text(tr('edit_text'))),
              PopupMenuItem(value: 'hide', child: Text(tr('hide'))),
            ],
          ),
        ]),
      ),
    );
  }

  static String _fmt(DateTime d) => '${d.year}-${Dates.two(d.month)}-${Dates.two(d.day)}';

  Future<String?> _pickDate(BuildContext c, String initial) async {
    final init = DateTime.parse(initial);
    final now = DateTime.parse(AnalysisService.today());
    final d = await showDatePicker(
      context: c,
      initialDate: init,
      firstDate: init.isBefore(now) ? init : now.subtract(const Duration(days: 30)),
      lastDate: now.add(const Duration(days: 3 * 365)),
    );
    return d == null ? null : _fmt(d);
  }

  Future<void> _edit(EventRow e) async {
    final title = TextEditingController(text: e.title ?? '');
    var date = e.date;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          backgroundColor: AppColors.navy,
          title: Text(tr('edit_text')),
          content: SizedBox(
            width: c.s(760),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              DimNote(tr('edit_note'), size: 15),
              dialogField(title, tr('title'), required: true),
              SizedBox(height: c.s(10)),
              Row(children: [
                Text('${tr('cal_date')}: $date', style: TextStyle(fontSize: c.s(17))),
                TextButton(
                  onPressed: () async {
                    final d = await _pickDate(c, date);
                    if (d != null) set(() => date = d);
                  },
                  child: Text(tr('change')),
                ),
              ]),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('cancel'))),
            FilledButton(onPressed: () => Navigator.pop(c, title.text.trim().isNotEmpty), child: Text(tr('save'))),
          ],
        ),
      ),
    );
    if (ok == true) {
      InsightsRepo.editEvent(e.id, _lang, title: title.text.trim(), date: date);
      setState(() {});
    }
  }

  Future<void> _add() async {
    final title = TextEditingController();
    final src = TextEditingController();
    var date = _fmt(DateTime.parse(AnalysisService.today()).add(const Duration(days: 7)));
    var cat = 'other';
    int? country;
    final countries = InsightsRepo.countryOptions();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) {
          final valid = title.text.trim().isNotEmpty && src.text.trim().isNotEmpty;
          return AlertDialog(
            backgroundColor: AppColors.navy,
            title: Text(tr('cal_add')),
            content: SizedBox(
              width: c.s(820),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                DimNote(tr('source_note_required'), size: 15, color: AppColors.warn),
                TextField(controller: title, onChanged: (_) => set(() {}), decoration: InputDecoration(labelText: '${tr('title')} *')),
                TextField(
                  controller: src,
                  onChanged: (_) => set(() {}),
                  decoration: InputDecoration(labelText: '${tr('source_note')} *', hintText: tr('source_note_hint')),
                ),
                SizedBox(height: c.s(10)),
                Row(children: [
                  Text('${tr('cal_date')}: $date', style: TextStyle(fontSize: c.s(17))),
                  TextButton(
                    onPressed: () async {
                      final d = await _pickDate(c, date);
                      if (d != null) set(() => date = d);
                    },
                    child: Text(tr('change')),
                  ),
                ]),
                Row(children: [
                  Text('${tr('category')}: ', style: TextStyle(fontSize: c.s(17))),
                  DropdownButton<String>(
                    value: cat,
                    dropdownColor: AppColors.navy,
                    items: [for (final x in eventCategories) DropdownMenuItem(value: x, child: Text(tr('ecat_$x')))],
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
              ]),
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
      InsightsRepo.addEvent(
          lang: _lang, date: date, title: title.text.trim(), category: cat, sourceNote: src.text.trim(), countryId: country);
      setState(() {});
    }
  }
}
