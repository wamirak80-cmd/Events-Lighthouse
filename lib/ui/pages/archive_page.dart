import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../core/i18n.dart';
import '../../core/settings.dart';
import '../../core/system.dart';
import '../../data/insights_repo.dart';
import '../../data/news_repo.dart';
import '../theme.dart';
import '../widgets.dart';

/// Search everything ever stored: news in both languages and the daily country assessments.
/// Nothing is removed from the archive.
class ArchivePage extends StatefulWidget {
  const ArchivePage({super.key});

  @override
  State<ArchivePage> createState() => _ArchivePageState();
}

class _ArchivePageState extends State<ArchivePage> {
  final _q = TextEditingController();
  DateTime? _from, _to; // Baghdad calendar days
  int? _country;
  int _tab = 0; // 0 news, 1 assessments
  List<NewsItem> _news = const [];
  List<Map<String, dynamic>> _assess = const [];
  bool _searched = false;
  bool _excluded = false; // show the items hidden as outside the app's field

  static String _day(DateTime d) => '${d.year}-${Dates.two(d.month)}-${Dates.two(d.day)}';

  void _search() {
    // Baghdad midnight = 21:00 UTC of the previous day.
    final from = _from == null ? null : DateTime.utc(_from!.year, _from!.month, _from!.day).subtract(const Duration(hours: 3));
    final to = _to == null ? null : DateTime.utc(_to!.year, _to!.month, _to!.day).add(const Duration(hours: 21));
    setState(() {
      _news = NewsRepo.search(_q.text, from: from, to: to, countryId: _country, excluded: _excluded);
      _assess = InsightsRepo.searchAssessments(_q.text,
          fromDay: _from == null ? null : _day(_from!), toDay: _to == null ? null : _day(_to!));
      if (_country != null) _assess = _assess.where((a) => a['country_id'] == _country).toList();
      _searched = true;
    });
  }

  Future<void> _pick(bool from) async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: (from ? _from : _to) ?? now,
      firstDate: DateTime(2025),
      lastDate: now.add(const Duration(days: 1)),
    );
    if (d != null) setState(() => from ? _from = d : _to = d);
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ar = Settings.instance.isArabic;
    final fs = context.s(18);
    final countries = InsightsRepo.countryOptions();
    return Padding(
      padding: EdgeInsets.all(context.s(18)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(tr('p_archive'), style: TextStyle(fontSize: context.s(30), fontWeight: FontWeight.w800, color: AppColors.goldLight)),
        SizedBox(height: context.s(10)),
        Row(children: [
          Expanded(
            child: TextField(
              controller: _q,
              onSubmitted: (_) => _search(),
              style: TextStyle(fontSize: fs),
              decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: tr('ar_search')),
            ),
          ),
          SizedBox(width: context.s(10)),
          OutlinedButton(onPressed: () => _pick(true), child: Text('${tr('ar_from')}: ${_from == null ? '—' : _day(_from!)}')),
          SizedBox(width: context.s(6)),
          OutlinedButton(onPressed: () => _pick(false), child: Text('${tr('ar_to')}: ${_to == null ? '—' : _day(_to!)}')),
          SizedBox(width: context.s(10)),
          DropdownButton<int?>(
            value: _country,
            dropdownColor: AppColors.navy,
            items: [
              DropdownMenuItem(value: null, child: Text(tr('all_countries'))),
              for (final (id, n) in countries) DropdownMenuItem(value: id, child: Text(n)),
            ],
            onChanged: (v) => setState(() => _country = v),
          ),
          SizedBox(width: context.s(10)),
          if (_from != null || _to != null || _country != null)
            IconButton(
              tooltip: tr('ar_clear'),
              onPressed: () => setState(() {
                _from = null;
                _to = null;
                _country = null;
              }),
              icon: const Icon(Icons.filter_alt_off, color: AppColors.goldLight),
            ),
          FilledButton(onPressed: _search, child: Text(tr('ar_go'))),
        ]),
        SizedBox(height: context.s(10)),
        Row(children: [
          ChoiceChip(label: Text('${tr('ar_news')} (${_news.length})'), selected: _tab == 0, onSelected: (_) => setState(() => _tab = 0)),
          SizedBox(width: context.s(8)),
          ChoiceChip(
              label: Text('${tr('ar_assess')} (${_assess.length})'), selected: _tab == 1, onSelected: (_) => setState(() => _tab = 1)),
          SizedBox(width: context.s(16)),
          FilterChip(
            label: Text(tr('ar_excluded')),
            selected: _excluded,
            onSelected: (v) {
              _excluded = v;
              _search();
            },
          ),
          const Spacer(),
          DimNote('${NewsRepo.countAll()} ${tr('stored_items')}', size: 15),
        ]),
        SizedBox(height: context.s(8)),
        Expanded(
          child: !_searched
              ? Center(child: DimNote(tr('ar_hint')))
              : _tab == 0
                  ? (_news.isEmpty
                      ? Center(child: DimNote(tr('ar_empty')))
                      : ListView.separated(
                          itemCount: _news.length,
                          separatorBuilder: (_, _) => Divider(height: context.s(10)),
                          itemBuilder: (context, i) {
                            final n = _news[i];
                            return InkWell(
                              onTap: () => SystemHelper.openUrl(n.url),
                              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text('(${n.sourceLabel(ar)}) · ${Dates.stamp(n.published, ar)}',
                                    style: TextStyle(fontSize: context.s(14), color: AppColors.gold)),
                                Text(n.title, style: TextStyle(fontSize: context.s(18), fontWeight: FontWeight.w700)),
                                if (n.summary != null && n.summary!.isNotEmpty)
                                  Text(n.summary!, maxLines: 2, overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontSize: context.s(15), color: AppColors.textDim)),
                                ])),
                                // Hiding is never a deletion: an excluded item can be shown again here.
                                TextButton.icon(
                                  onPressed: () {
                                    _excluded ? NewsRepo.restore(n.id) : NewsRepo.exclude(n.id);
                                    _search();
                                  },
                                  icon: Icon(_excluded ? Icons.visibility : Icons.visibility_off, size: context.s(18)),
                                  label: Text(tr(_excluded ? 'ar_restore' : 'ar_exclude'), style: TextStyle(fontSize: context.s(14))),
                                ),
                              ]),
                            );
                          },
                        ))
                  : (_assess.isEmpty
                      ? Center(child: DimNote(tr('ar_empty')))
                      : ListView.separated(
                          itemCount: _assess.length,
                          separatorBuilder: (_, _) => Divider(height: context.s(10)),
                          itemBuilder: (context, i) {
                            final a = _assess[i];
                            return InkWell(
                              onTap: () => AppNav.openCountry(a['country_id'] as int),
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Row(children: [
                                  Text('${a['day']} · ${a['country']}',
                                      style: TextStyle(fontSize: context.s(16), color: AppColors.gold, fontWeight: FontWeight.w700)),
                                  SizedBox(width: context.s(8)),
                                  TensionBadge(a['tension'] as int?, size: 13),
                                ]),
                                Text(a['summary'] as String, style: TextStyle(fontSize: context.s(17), height: 1.5)),
                              ]),
                            );
                          },
                        )),
        ),
      ]),
    );
  }
}
