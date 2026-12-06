import 'package:sqlite3/sqlite3.dart';

import '../../core/dates.dart';
import '../../core/settings.dart';
import '../../data/database.dart';

/// A piece of text; [url] makes it a link to the source.
class RSpan {
  const RSpan(this.text, {this.bold = false, this.url, this.dim = false});
  final String text;
  final bool bold, dim;
  final String? url;
}

sealed class RBlock {}

class RHeading extends RBlock {
  RHeading(this.text);
  final String text;
}

class RPara extends RBlock {
  RPara(this.spans, {this.bullet = false});
  final List<RSpan> spans;
  final bool bullet;
}

class RTable extends RBlock {
  RTable(this.header, this.rows, this.widths);
  final List<String> header;
  final List<List<List<RSpan>>> rows;
  final List<double> widths; // relative
}

class ReportDoc {
  ReportDoc({required this.lang, required this.kind, required this.title, required this.dateLines, required this.blocks});
  final String lang, kind, title;
  final List<String> dateLines;
  final List<RBlock> blocks;
  bool get rtl => lang == 'ar';
  bool get isEmpty => blocks.whereType<RPara>().isEmpty && blocks.whereType<RTable>().isEmpty;
}

/// Builds the two daily one-page reports from stored data only (no model call here).
/// Every item carries its source name, date and link; items without a source are left out.
class ReportBuilder {
  ReportBuilder(this.day, this.lang);
  final String day, lang;

  Database get _db => AppDatabase.instance.db;
  bool get _ar => lang == 'ar';
  String t(String ar, String en) => _ar ? ar : en;

  /// Sport and celebrity items are left out of the official reports (they stay in the archive).
  static final _offTopicRe = RegExp(
      r'\b(football|soccer|premier league|champions league|player of the year|world cup|olympic|tennis|nba|formula 1|grand prix|'
      r'meghan|prince harry|celebrity)\b|كرة القدم|دوري أبطال|كأس العالم|اللاعب|الأولمبي|ميغان',
      caseSensitive: false);
  static bool _offTopic(String title) => _offTopicRe.hasMatch(title);

  static String clip(String s, int n) => s.length <= n ? s : '${s.substring(0, s.lastIndexOf(' ', n).clamp(n ~/ 2, n))}…';

  List<String> _dateLines() {
    final d = DateTime.parse(day);
    return [
      Dates.gregorianLine(d, _ar),
      Dates.hijriLine(d, _ar, Settings.instance.get<int>('hijriOffset')),
    ];
  }

  /// "(BBC · 3 Dec)" linked, for up to [max] articles.
  List<RSpan> _sources(List<int> ids, {int max = 2}) {
    if (ids.isEmpty) return const [];
    final rows = _db.select('''
SELECT a.url, a.published_at, a.via_agency, s.name_$lang AS src FROM articles a JOIN sources s ON s.id = a.source_id
WHERE a.id IN (${ids.join(',')}) ORDER BY a.published_at DESC LIMIT $max''');
    final out = <RSpan>[const RSpan('  (', dim: true)];
    for (var i = 0; i < rows.length; i++) {
      final r = rows[i];
      final b = Dates.toBaghdad(DateTime.fromMillisecondsSinceEpoch(r['published_at'] as int, isUtc: true));
      final m = _ar ? Dates.monthsIraqi[b.month - 1] : Dates.monthsEn[b.month - 1].substring(0, 3);
      final agency = switch (r['via_agency']) {
        'reuters' => t('رويترز عبر ', 'Reuters via '),
        'afp' => t('فرانس برس عبر ', 'AFP via '),
        'ap' => t('أسوشيتد برس عبر ', 'AP via '),
        _ => '',
      };
      if (i > 0) out.add(const RSpan('؛ ', dim: true));
      out.add(RSpan('$agency${r['src']} · ${b.day} $m', url: r['url'] as String, dim: true));
    }
    out.add(const RSpan(')', dim: true));
    return out;
  }

  // ------------------------------------------------------------ news report
  ReportDoc news() {
    final blocks = <RBlock>[];
    final usedArticles = <int>{};

    // 1. Most covered stories (from today's assessments).
    final top = _db.select('''
SELECT t.title_$lang AS title, t.article_ids, t.source_count, c.name_$lang AS country
FROM assessment_topics t JOIN country_assessments a ON a.id = t.assessment_id JOIN countries c ON c.id = a.country_id
WHERE a.day = ? AND c.enabled = 1 ORDER BY t.source_count DESC, t.article_count DESC LIMIT 12''', [day]);
    final seen = <String>{};
    final topBlocks = <RBlock>[];
    for (final r in top) {
      final ids = (r['article_ids'] as String).split(',').map(int.parse).toList();
      final key = ([...ids]..sort()).take(3).join(',');
      if (!seen.add(key)) continue;
      usedArticles.addAll(ids);
      topBlocks.add(RPara([
        RSpan('${r['country']}: ', bold: true),
        RSpan(clip(r['title'] as String, 150)),
        ..._sources(ids),
      ], bullet: true));
      if (topBlocks.length == 5) break;
    }
    if (topBlocks.isNotEmpty) blocks..add(RHeading(t('أبرز التطورات', 'Top developments')))..addAll(topBlocks);

    // 2. Neighbours and 3. major powers: latest headlines in the report's language.
    // From 00:00 Baghdad time of the previous day.
    final since = DateTime.parse('${day}T00:00:00Z').subtract(const Duration(hours: 27)).millisecondsSinceEpoch;
    void group(String code, String heading, int perCountry) {
      final countries = _db.select('''
SELECT c.id, c.name_$lang AS name FROM countries c JOIN country_group_members m ON m.country_id = c.id
JOIN country_groups g ON g.id = m.group_id WHERE g.code = ? AND c.enabled = 1 ORDER BY c.id''', [code]);
      final lines = <RBlock>[];
      for (final c in countries) {
        // Prefer the most covered topics of the day's assessment; then the latest headlines.
        final topicIds = <int>[];
        for (final t in _db.select('''
SELECT t.article_ids FROM assessment_topics t JOIN country_assessments a ON a.id = t.assessment_id
WHERE a.country_id = ? AND a.day = ? ORDER BY t.source_count DESC, t.article_count DESC''', [c['id'], day])) {
          topicIds.add(int.parse((t['article_ids'] as String).split(',').first));
        }
        final fromTopics = <Row>[];
        if (topicIds.isNotEmpty) {
          fromTopics.addAll(_db.select('''
SELECT a.id, a.title_$lang AS title FROM articles a WHERE a.id IN (${topicIds.join(',')}) AND a.title_$lang IS NOT NULL'''));
          fromTopics.sort((x, y) => topicIds.indexOf(x['id'] as int).compareTo(topicIds.indexOf(y['id'] as int)));
        }
        final latest = _db.select('''
SELECT a.id, a.title_$lang AS title FROM articles a JOIN article_countries ac ON ac.article_id = a.id
WHERE ac.country_id = ? AND a.hidden = 0 AND a.is_iraq_domestic = 0 AND a.title_$lang IS NOT NULL AND a.published_at >= ?
ORDER BY a.published_at DESC LIMIT 12''', [c['id'], since]);
        final seenIds = <int>{};
        final arts = [...fromTopics, ...latest]
            .where((a) => seenIds.add(a['id'] as int) && !usedArticles.contains(a['id']) && !_offTopic(a['title'] as String))
            .take(perCountry)
            .toList();
        if (arts.isEmpty) continue;
        for (final a in arts) {
          usedArticles.add(a['id'] as int);
          lines.add(RPara([
            RSpan('${c['name']}: ', bold: true),
            RSpan(clip(a['title'] as String, 140)),
            ..._sources([a['id'] as int], max: 1),
          ], bullet: true));
        }
      }
      if (lines.isNotEmpty) blocks..add(RHeading(heading))..addAll(lines);
    }

    group('neighbors', t('دول الجوار', 'Neighbouring countries'), 2);
    group('powers', t('القوى الكبرى', 'Major powers'), 1);

    // 4. Other international news, most recent.
    final other = _db.select('''
SELECT a.id, a.title_$lang AS title FROM articles a JOIN sources s ON s.id = a.source_id
WHERE a.hidden = 0 AND a.is_iraq_domestic = 0 AND a.title_$lang IS NOT NULL AND a.published_at >= ? AND s.type <> 'think_tank'
  AND EXISTS (SELECT 1 FROM article_countries ac WHERE ac.article_id = a.id)
ORDER BY a.is_breaking DESC, a.published_at DESC LIMIT 40''', [since])
        .where((a) => !usedArticles.contains(a['id']) && !_offTopic(a['title'] as String))
        .take(5);
    final otherLines = [
      for (final a in other)
        RPara([RSpan(clip(a['title'] as String, 150)), ..._sources([a['id'] as int], max: 1)], bullet: true),
    ];
    if (otherLines.isNotEmpty) blocks..add(RHeading(t('شؤون إقليمية ودولية أخرى', 'Other regional and international news')))..addAll(otherLines);

    return ReportDoc(
      lang: lang,
      kind: 'news',
      title: t('التقرير الإخباري اليومي', 'Daily News Report'),
      dateLines: _dateLines(),
      blocks: blocks,
    );
  }

  // -------------------------------------------------------- analysis report
  ReportDoc analysis() {
    final blocks = <RBlock>[];
    final hasDay = _db.select('SELECT 1 FROM country_assessments WHERE day = ? LIMIT 1', [day]).isNotEmpty;
    if (!hasDay) {
      return ReportDoc(lang: lang, kind: 'analysis', title: t('التقرير التحليلي اليومي', 'Daily Analytical Report'),
          dateLines: _dateLines(), blocks: blocks);
    }

    // Threat index and changes.
    final rows = _db.select('''
SELECT a.tension,
  EXISTS (SELECT 1 FROM country_group_members m JOIN country_groups g ON g.id = m.group_id WHERE m.country_id = a.country_id AND g.code = 'neighbors') AS nb,
  EXISTS (SELECT 1 FROM country_group_members m JOIN country_groups g ON g.id = m.group_id WHERE m.country_id = a.country_id AND g.code = 'powers') AS pw
FROM country_assessments a JOIN countries c ON c.id = a.country_id WHERE a.day = ? AND a.tension IS NOT NULL AND c.enabled = 1''', [day]);
    if (rows.isNotEmpty) {
      var sum = 0.0, w = 0.0;
      for (final r in rows) {
        final wt = r['nb'] == 1 ? 3.0 : (r['pw'] == 1 ? 2.0 : 1.0);
        sum += (r['tension'] as int) * wt;
        w += wt;
      }
      final index = (((sum / w) - 1) / 4 * 100).round();
      final changes = _db.select('''
SELECT c.name_$lang AS name, a.tension AS t1,
  (SELECT p.tension FROM country_assessments p WHERE p.country_id = a.country_id AND p.day < a.day AND p.tension IS NOT NULL ORDER BY p.day DESC LIMIT 1) AS t0
FROM country_assessments a JOIN countries c ON c.id = a.country_id WHERE a.day = ? AND a.tension IS NOT NULL AND c.enabled = 1''', [day])
          .where((r) => r['t0'] != null && r['t0'] != r['t1'])
          .map((r) => t('${r['name']} من ${r['t0']} إلى ${r['t1']}', '${r['name']} ${r['t0']} to ${r['t1']}'))
          .take(6)
          .toList();
      blocks.add(RPara([
        RSpan(t('مؤشر التهديد العام: ', 'Overall threat index: '), bold: true),
        RSpan('$index/100'),
        RSpan(t('   ·   التغيّر عن اليوم السابق: ', '   ·   Change since previous day: '), bold: true),
        RSpan(changes.isEmpty ? t('لا تغيير', 'no change') : changes.join('، ')),
      ]));
    }

    // Neighbours table.
    final nb = _db.select('''
SELECT a.id, c.name_$lang AS name, a.tension, a.trend, a.iraq_impact_$lang AS impact, a.summary_$lang AS summary, a.no_developments
FROM country_assessments a JOIN countries c ON c.id = a.country_id
JOIN country_group_members m ON m.country_id = c.id JOIN country_groups g ON g.id = m.group_id
WHERE a.day = ? AND g.code = 'neighbors' AND c.enabled = 1 ORDER BY COALESCE(a.tension,0) DESC''', [day]);
    if (nb.isNotEmpty) {
      String trend(Object? v) => switch (v) {
            'escalation' => t('تصعيد', 'Escalating'),
            'deescalation' => t('تهدئة', 'De-escalating'),
            'stable' => t('مستقر', 'Stable'),
            _ => '—',
          };
      final tableRows = <List<List<RSpan>>>[];
      for (final r in nb) {
        final refs = _db.select('SELECT article_id FROM assessment_refs WHERE assessment_id = ? AND point_no = 0',
            [r['id']]).map((x) => x['article_id'] as int).toList();
        final text = r['no_developments'] == 1
            ? t('لا توجد تطورات', 'No developments')
            : (r['impact'] ?? r['summary'] ?? '—') as String;
        tableRows.add([
          [RSpan(r['name'] as String, bold: true)],
          [RSpan(r['tension'] == null ? '—' : '${r['tension']}/5')],
          [RSpan(trend(r['trend']))],
          [RSpan(clip(text, 210)), ..._sources(refs, max: 1)],
        ]);
      }
      blocks
        ..add(RHeading(t('دول الجوار — الوضع والأثر على أمن العراق', 'Neighbours — situation and impact on Iraq\'s security')))
        ..add(RTable([t('الدولة', 'Country'), t('التوتر', 'Tension'), t('الاتجاه', 'Trend'), t('الأثر على أمن العراق واستقراره', 'Impact on Iraq\'s security and stability')],
            tableRows, const [1.3, 0.8, 1, 6]));
    }

    // Top threats.
    final threats = _db.select('''
SELECT id, title_$lang AS title, desc_$lang AS d, severity, likelihood, origin, source_note FROM threats
WHERE hidden = 0 AND status = 'active' AND title_$lang IS NOT NULL AND last_day >= date(?, '-6 days')
ORDER BY COALESCE(severity,0) * COALESCE(likelihood,0) DESC, last_day DESC LIMIT 3''', [day]);
    if (threats.isNotEmpty) {
      blocks.add(RHeading(t('أبرز التهديدات', 'Main threats')));
      for (final th in threats) {
        final refs = _db.select('SELECT article_id FROM threat_refs WHERE threat_id = ? ORDER BY day DESC', [th['id']])
            .map((x) => x['article_id'] as int).toList();
        if (refs.isEmpty && th['origin'] != 'manual') continue;
        blocks.add(RPara([
          RSpan('${th['title']} ', bold: true),
          RSpan(t('(الخطورة ${th['severity'] ?? '-'}/5، الاحتمال ${th['likelihood'] ?? '-'}/5): ',
              '(severity ${th['severity'] ?? '-'}/5, likelihood ${th['likelihood'] ?? '-'}/5): ')),
          RSpan(clip((th['d'] ?? '') as String, 200)),
          if (refs.isNotEmpty) ..._sources(refs) else RSpan('  (${th['source_note'] ?? ''})', dim: true),
        ], bullet: true));
      }
    }

    // Likely scenarios with Ministry of Interior measures.
    final sc = _db.select('''
SELECT id, subject_$lang AS subject, narrative_$lang AS n, recommendations_$lang AS rec, probability FROM scenarios
WHERE day = ? AND hidden = 0 AND kind = 'likely' AND narrative_$lang IS NOT NULL ORDER BY id LIMIT 2''', [day]);
    if (sc.isNotEmpty) {
      blocks.add(RHeading(t('السيناريو المرجّح والإجراءات المقترحة لوزارة الداخلية', 'Likely scenario and proposed Ministry of Interior measures')));
      for (final s in sc) {
        final refs = _db.select('SELECT article_id FROM scenario_refs WHERE scenario_id = ?', [s['id']])
            .map((x) => x['article_id'] as int).toList();
        blocks.add(RPara([
          RSpan('${s['subject']} ', bold: true),
          RSpan('(${s['probability'] ?? '-'}%): '),
          RSpan(clip(s['n'] as String, 230)),
          ..._sources(refs),
        ], bullet: true));
        final recs = ((s['rec'] as String?) ?? '').split('\n').where((e) => e.trim().isNotEmpty).take(3);
        if (recs.isNotEmpty) {
          blocks.add(RPara([RSpan(t('الإجراءات: ', 'Measures: '), bold: true), RSpan(recs.map((e) => clip(e.trim(), 110)).join('؛ '))]));
        }
      }
    }

    // Coming week.
    final ev = _db.select('''
SELECT id, event_date, title_$lang AS title, origin, source_note FROM calendar_events
WHERE hidden = 0 AND title_$lang IS NOT NULL AND event_date >= ? AND event_date <= date(?, '+7 days') ORDER BY event_date LIMIT 5''', [day, day]);
    if (ev.isNotEmpty) {
      blocks.add(RHeading(t('مواعيد الأسبوع القادم', 'Coming week')));
      for (final e in ev) {
        final refs = _db.select('SELECT article_id FROM calendar_refs WHERE event_id = ?', [e['id']])
            .map((x) => x['article_id'] as int).toList();
        final d = DateTime.parse(e['event_date'] as String);
        final m = _ar ? Dates.monthsIraqi[d.month - 1] : Dates.monthsEn[d.month - 1];
        blocks.add(RPara([
          RSpan('${d.day} $m: ', bold: true),
          RSpan(clip(e['title'] as String, 140)),
          if (refs.isNotEmpty) ..._sources(refs, max: 1) else RSpan('  (${e['source_note'] ?? ''})', dim: true),
        ], bullet: true));
      }
    }

    return ReportDoc(
      lang: lang,
      kind: 'analysis',
      title: t('التقرير التحليلي اليومي', 'Daily Analytical Report'),
      dateLines: _dateLines(),
      blocks: blocks,
    );
  }
}
