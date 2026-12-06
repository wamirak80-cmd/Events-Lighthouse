import 'package:sqlite3/sqlite3.dart';

import '../core/settings.dart';
import '../services/ai/analysis_service.dart';
import 'database.dart';

class CountryRow {
  CountryRow(this.id, this.iso2, this.nameAr, this.nameEn, this.level, this.enabled, this.groups);
  final int id;
  final String iso2, nameAr, nameEn, level;
  final bool enabled;
  final Set<String> groups;
  String get name => Settings.instance.isArabic ? nameAr : nameEn;
}

class GroupRow {
  GroupRow(this.code, this.nameAr, this.nameEn);
  final String code, nameAr, nameEn;
  String get name => Settings.instance.isArabic ? nameAr : nameEn;
}

class Assessment {
  Assessment(this.r, this.refs, this.topics);
  final Map<String, dynamic> r;
  final Map<int, List<int>> refs; // point no → article ids (0 = summary / impact)
  final List<TopicRow> topics;

  bool get ar => Settings.instance.isArabic;
  String get _l => ar ? 'ar' : 'en';
  int get id => r['id'] as int;
  String get day => r['day'] as String;
  int? get tension => r['tension'] as int?;
  String? get trend => r['trend'] as String?;
  bool get deep => r['depth'] == 'deep';
  bool get escalated => r['escalated'] == 1;
  bool get noDevelopments => r['no_developments'] == 1;
  bool get insufficient => r['insufficient'] == 1;
  int get articleCount => r['article_count'] as int;
  int get sourceCount => r['source_count'] as int;
  String? get summary => r['summary_$_l'] as String?;
  String? get impact => r['iraq_impact_$_l'] as String?;
  List<String> get points =>
      ((r['points_$_l'] as String?) ?? '').split('\n').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
  bool get edited => r['${_l}_edited'] == 1;
  bool get needsReview => r['${_l}_needs_review'] == 1;
  String? get model => r['model'] as String?;
  String get updatedAt => r['updated_at'] as String;
  List<int> get allRefs => {for (final l in refs.values) ...l}.toList();
}

class TopicRow {
  TopicRow(this.titleAr, this.titleEn, this.sources, this.articles, this.ids, {this.country});
  final String titleAr, titleEn;
  final int sources, articles;
  final List<int> ids;
  final CountryRow? country;
  String get title => Settings.instance.isArabic ? titleAr : titleEn;
}

class DayPoint {
  DayPoint(this.day, this.tension, this.trend, this.noDev);
  final String day;
  final int? tension;
  final String? trend;
  final bool noDev;
}

class Agreement {
  Agreement(this.title, this.date, this.status);
  final String title;
  final String? date, status;
}

class ChangeRow {
  ChangeRow(this.country, this.before, this.after, this.trend);
  final CountryRow country;
  final int? before, after;
  final String? trend;
}

class AnalysisRepo {
  static Database get _db => AppDatabase.instance.db;

  static List<GroupRow> groups() => [
        for (final r in _db.select('SELECT code, name_ar, name_en FROM country_groups ORDER BY sort'))
          GroupRow(r['code'] as String, r['name_ar'] as String, r['name_en'] as String),
      ];

  static List<CountryRow> countries({String? group, bool onlyEnabled = true}) {
    final rows = _db.select('''
SELECT c.id, c.iso2, c.name_ar, c.name_en, c.monitor_level, c.enabled,
       (SELECT GROUP_CONCAT(g.code) FROM country_group_members m JOIN country_groups g ON g.id = m.group_id
        WHERE m.country_id = c.id) AS groups
FROM countries c
WHERE 1 = 1 ${onlyEnabled ? 'AND c.enabled = 1' : ''}
  ${group == null ? '' : 'AND c.id IN (SELECT m.country_id FROM country_group_members m JOIN country_groups g ON g.id = m.group_id WHERE g.code = ?)'}
''', [?group]);
    final list = [
      for (final r in rows)
        CountryRow(r['id'] as int, r['iso2'] as String, r['name_ar'] as String, r['name_en'] as String,
            r['monitor_level'] as String, r['enabled'] == 1, ((r['groups'] as String?) ?? '').split(',').toSet()),
    ];
    final ar = Settings.instance.isArabic;
    list.sort((a, b) => (ar ? a.nameAr : a.nameEn).compareTo(ar ? b.nameAr : b.nameEn));
    return list;
  }

  static CountryRow? country(int id) =>
      countries(onlyEnabled: false).where((c) => c.id == id).firstOrNull;

  static CountryRow? byIso(String iso2) =>
      countries(onlyEnabled: false).where((c) => c.iso2 == iso2).firstOrNull;

  /// Today's assessment, or the most recent one.
  static Assessment? latest(int countryId) {
    final rows = _db.select('SELECT * FROM country_assessments WHERE country_id = ? ORDER BY day DESC LIMIT 1', [countryId]);
    if (rows.isEmpty) return null;
    return _assessment(Map<String, dynamic>.from(rows.first));
  }

  static Assessment _assessment(Map<String, dynamic> r) {
    final id = r['id'] as int;
    final refs = <int, List<int>>{};
    for (final x in _db.select('SELECT article_id, point_no FROM assessment_refs WHERE assessment_id = ?', [id])) {
      refs.putIfAbsent(x['point_no'] as int, () => []).add(x['article_id'] as int);
    }
    final topics = [
      for (final t in _db.select(
          'SELECT * FROM assessment_topics WHERE assessment_id = ? ORDER BY source_count DESC, article_count DESC', [id]))
        TopicRow(t['title_ar'] as String, t['title_en'] as String, t['source_count'] as int, t['article_count'] as int,
            (t['article_ids'] as String).split(',').map(int.parse).toList()),
    ];
    return Assessment(r, refs, topics);
  }

  static List<DayPoint> timeline(int countryId, {int days = 30}) => [
        for (final r in _db.select('''
SELECT day, tension, trend, no_developments FROM country_assessments
WHERE country_id = ? AND day >= date(?, '-${days - 1} days') ORDER BY day''', [countryId, AnalysisService.today()]))
          DayPoint(r['day'] as String, r['tension'] as int?, r['trend'] as String?, r['no_developments'] == 1),
      ];

  static List<Agreement> agreements(int countryId) => [
        for (final r in _db.select(
            'SELECT title_ar, date_text, status FROM iraq_agreements WHERE country_id = ? AND hidden = 0 ORDER BY id',
            [countryId]))
          Agreement(r['title_ar'] as String, r['date_text'] as String?, r['status'] as String?),
      ];

  /// Latest tension per country (assessments from the last 3 days), for the map.
  static Map<String, int> tensionByIso() {
    final rows = _db.select('''
SELECT c.iso2, a.tension FROM country_assessments a JOIN countries c ON c.id = a.country_id
WHERE c.enabled = 1 AND a.tension IS NOT NULL AND a.day >= date(?, '-2 days')
  AND a.day = (SELECT MAX(day) FROM country_assessments x WHERE x.country_id = a.country_id)''',
        [AnalysisService.today()]);
    return {for (final r in rows) r['iso2'] as String: r['tension'] as int};
  }

  static String? latestDay() =>
      _db.select('SELECT MAX(day) AS d FROM country_assessments').first['d'] as String?;

  /// The five stories covered by the most distinct sources, across all countries, on [day].
  static List<TopicRow> topDevelopments(String day, {int limit = 5}) {
    final rows = _db.select('''
SELECT t.title_ar, t.title_en, t.source_count, t.article_count, t.article_ids, a.country_id
FROM assessment_topics t JOIN country_assessments a ON a.id = t.assessment_id
JOIN countries c ON c.id = a.country_id
WHERE a.day = ? AND c.enabled = 1
ORDER BY t.source_count DESC, t.article_count DESC''', [day]);
    final byId = {for (final c in countries()) c.id: c};
    final out = <TopicRow>[];
    final seen = <String>{};
    for (final r in rows) {
      final ids = (r['article_ids'] as String).split(',').map(int.parse).toList();
      // The same story often appears under two countries: keep it once.
      final key = (ids..sort()).take(3).join(',');
      if (!seen.add(key)) continue;
      out.add(TopicRow(r['title_ar'] as String, r['title_en'] as String, r['source_count'] as int,
          r['article_count'] as int, ids, country: byId[r['country_id']]));
      if (out.length == limit) break;
    }
    return out;
  }

  /// Weighted average of today's tension (neighbours ×3, major powers ×2, others ×1), as 0–100.
  static int? threatIndex(String day) {
    final rows = _db.select('''
SELECT a.tension,
  EXISTS (SELECT 1 FROM country_group_members m JOIN country_groups g ON g.id = m.group_id
          WHERE m.country_id = a.country_id AND g.code = 'neighbors') AS nb,
  EXISTS (SELECT 1 FROM country_group_members m JOIN country_groups g ON g.id = m.group_id
          WHERE m.country_id = a.country_id AND g.code = 'powers') AS pw
FROM country_assessments a JOIN countries c ON c.id = a.country_id
WHERE a.day = ? AND a.tension IS NOT NULL AND c.enabled = 1''', [day]);
    if (rows.isEmpty) return null;
    var sum = 0.0, w = 0.0;
    for (final r in rows) {
      final weight = r['nb'] == 1 ? 3.0 : (r['pw'] == 1 ? 2.0 : 1.0);
      sum += (r['tension'] as int) * weight;
      w += weight;
    }
    return (((sum / w) - 1) / 4 * 100).round();
  }

  /// Countries whose tension changed since the previous assessment day.
  static List<ChangeRow> changes(String day) {
    final rows = _db.select('''
SELECT a.country_id, a.tension AS t1, a.trend,
  (SELECT p.tension FROM country_assessments p WHERE p.country_id = a.country_id AND p.day < a.day
     AND p.tension IS NOT NULL ORDER BY p.day DESC LIMIT 1) AS t0
FROM country_assessments a JOIN countries c ON c.id = a.country_id
WHERE a.day = ? AND c.enabled = 1 AND a.tension IS NOT NULL''', [day]);
    final byId = {for (final c in countries()) c.id: c};
    final out = <ChangeRow>[];
    for (final r in rows) {
      final t0 = r['t0'] as int?, t1 = r['t1'] as int?;
      final c = byId[r['country_id']];
      if (c == null || t0 == null || t1 == null || t0 == t1) continue;
      out.add(ChangeRow(c, t0, t1, r['trend'] as String?));
    }
    out.sort((a, b) => ((b.after! - b.before!).abs()).compareTo((a.after! - a.before!).abs()));
    return out;
  }

  /// Staff edit in the interface language. The other language is flagged for review.
  static void saveEdit(int assessmentId, String lang, {String? summary, String? impact, String? points}) {
    final other = lang == 'ar' ? 'en' : 'ar';
    _db.execute('''
UPDATE country_assessments SET summary_$lang = ?, iraq_impact_$lang = ?, points_$lang = ?,
  ${lang}_edited = 1, ${lang}_needs_review = 0, ${other}_needs_review = 1, updated_at = datetime('now')
WHERE id = ?''', [summary, impact, points, assessmentId]);
  }

  static void markReviewed(int assessmentId, String lang) =>
      _db.execute('UPDATE country_assessments SET ${lang}_needs_review = 0 WHERE id = ?', [assessmentId]);

  static void setCountry(int id, {bool? enabled, String? level}) {
    if (enabled != null) _db.execute('UPDATE countries SET enabled = ? WHERE id = ?', [enabled ? 1 : 0, id]);
    if (level != null) _db.execute('UPDATE countries SET monitor_level = ? WHERE id = ?', [level, id]);
  }

  // ------------------------------------------------------------------ usage
  static Map<String, num> usage() {
    final r = _db.select('''
SELECT
  COALESCE(SUM(CASE WHEN at >= date('now') THEN cost_usd END), 0) AS today,
  COALESCE(SUM(CASE WHEN at >= strftime('%Y-%m-01','now') THEN cost_usd END), 0) AS month,
  COALESCE(SUM(CASE WHEN at >= strftime('%Y-%m-01','now') THEN input_tokens + cache_read_tokens END), 0) AS inTok,
  COALESCE(SUM(CASE WHEN at >= strftime('%Y-%m-01','now') THEN output_tokens END), 0) AS outTok,
  COALESCE(SUM(CASE WHEN at >= strftime('%Y-%m-01','now') THEN 1 END), 0) AS calls,
  COALESCE(SUM(CASE WHEN at >= strftime('%Y-%m-01','now') AND ok = 0 THEN 1 END), 0) AS failed
FROM ai_usage''').first;
    return {
      'today': r['today'] as num,
      'month': r['month'] as num,
      'inTok': r['inTok'] as num,
      'outTok': r['outTok'] as num,
      'calls': r['calls'] as num,
      'failed': r['failed'] as num,
    };
  }

  static Map<String, dynamic>? lastRun() {
    final r = _db.select('SELECT * FROM analysis_runs ORDER BY id DESC LIMIT 1');
    return r.isEmpty ? null : Map<String, dynamic>.from(r.first);
  }
}
