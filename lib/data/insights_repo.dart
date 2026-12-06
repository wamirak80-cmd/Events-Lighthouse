import 'package:sqlite3/sqlite3.dart';

import '../core/settings.dart';
import 'database.dart';

String get _l => Settings.instance.isArabic ? 'ar' : 'en';
String get _o => Settings.instance.isArabic ? 'en' : 'ar';

List<String> _split(String? s) =>
    (s ?? '').split('\n').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();

class ThreatRow {
  ThreatRow(this.r, this.refs, this.countryName);
  final Map<String, dynamic> r;
  final List<int> refs;
  final String? countryName;
  int get id => r['id'] as int;
  String get category => r['category'] as String;
  String? get title => r['title_$_l'] as String? ?? r['title_$_o'] as String?;
  String? get desc => r['desc_$_l'] as String?;
  String? get actor => r['actor_$_l'] as String?;
  List<String> get mitigation => _split(r['mitigation_$_l'] as String?);
  int? get severity => r['severity'] as int?;
  int? get likelihood => r['likelihood'] as int?;
  int get score => (severity ?? 0) * (likelihood ?? 0);
  String get status => r['status'] as String;
  String get firstDay => r['first_day'] as String;
  String get lastDay => r['last_day'] as String;
  bool get manual => r['origin'] == 'manual';
  String? get sourceNote => r['source_note'] as String?;
  bool get edited => r['${_l}_edited'] == 1;
  bool get needsReview => r['${_l}_needs_review'] == 1;
}

class AnalystRow {
  AnalystRow(this.r);
  final Map<String, dynamic> r;
  int get articleId => r['article_id'] as int;
  String get title => (r['title_$_l'] ?? r['title_orig']) as String;
  String get url => r['url'] as String;
  String get institution => r['source_$_l'] as String;
  String? get author => r['author'] as String?;
  String? get gist => r['gist_$_l'] as String?;
  String? get relevance => r['relevance_$_l'] as String?;
  bool get relevant => r['relevant'] == 1;
  DateTime get published => DateTime.fromMillisecondsSinceEpoch(r['published_at'] as int, isUtc: true);
  bool get needsReview => r['${_l}_needs_review'] == 1;
}

class ScenarioRow {
  ScenarioRow(this.r, this.refs);
  final Map<String, dynamic> r;
  final List<int> refs;
  int get id => r['id'] as int;
  String get subject => r['subject_$_l'] as String;
  String get kind => r['kind'] as String;
  int? get probability => r['probability'] as int?;
  String? get narrative => r['narrative_$_l'] as String?;
  List<String> get indicators => _split(r['indicators_$_l'] as String?);
  List<String> get recommendations => _split(r['recommendations_$_l'] as String?);
  bool get edited => r['${_l}_edited'] == 1;
  bool get needsReview => r['${_l}_needs_review'] == 1;
}

class EventRow {
  EventRow(this.r, this.refs, this.countryName);
  final Map<String, dynamic> r;
  final List<int> refs;
  final String? countryName;
  int get id => r['id'] as int;
  String get date => r['event_date'] as String;
  String? get title => r['title_$_l'] as String? ?? r['title_$_o'] as String?;
  String get category => r['category'] as String;
  bool get manual => r['origin'] == 'manual';
  String? get sourceNote => r['source_note'] as String?;
  bool get needsReview => r['${_l}_needs_review'] == 1;
}

class InsightsRepo {
  static Database get _db => AppDatabase.instance.db;

  static List<int> _ids(String table, String key, int id) =>
      _db.select('SELECT article_id FROM $table WHERE $key = ?', [id]).map((r) => r['article_id'] as int).toList();

  static String? _countryName(Object? id) {
    if (id == null) return null;
    final r = _db.select('SELECT name_$_l AS n FROM countries WHERE id = ?', [id]);
    return r.isEmpty ? null : r.first['n'] as String;
  }

  // ---------------------------------------------------------------- threats
  static List<ThreatRow> threats({String? status, int? countryId}) {
    final rows = _db.select('''
SELECT * FROM threats WHERE hidden = 0 ${status == null ? '' : 'AND status = ?'} ${countryId == null ? '' : 'AND country_id = ?'}
ORDER BY CASE status WHEN 'active' THEN 0 WHEN 'watch' THEN 1 ELSE 2 END,
         COALESCE(severity,0) * COALESCE(likelihood,0) DESC, last_day DESC''', [?status, ?countryId]);
    return [
      for (final r in rows)
        ThreatRow(Map<String, dynamic>.from(r), _ids('threat_refs', 'threat_id', r['id'] as int), _countryName(r['country_id'])),
    ];
  }

  static void addThreat({
    required String lang,
    required String title,
    required String desc,
    required String category,
    required int severity,
    required int likelihood,
    required String sourceNote,
    String? mitigation,
    int? countryId,
    required String day,
  }) {
    final other = lang == 'ar' ? 'en' : 'ar';
    _db.execute('''
INSERT INTO threats (category, title_$lang, desc_$lang, mitigation_$lang, country_id, severity, likelihood,
  first_day, last_day, origin, source_note, ${lang}_edited, ${other}_needs_review)
VALUES (?,?,?,?,?,?,?,?,?, 'manual', ?, 1, 1)''',
        [category, title, desc, mitigation, countryId, severity, likelihood, day, day, sourceNote]);
  }

  static void editThreat(int id, String lang, {String? title, String? desc, String? mitigation, int? severity, int? likelihood}) {
    final other = lang == 'ar' ? 'en' : 'ar';
    _db.execute('''
UPDATE threats SET title_$lang = ?, desc_$lang = ?, mitigation_$lang = ?, severity = COALESCE(?, severity),
  likelihood = COALESCE(?, likelihood), ${lang}_edited = 1, ${lang}_needs_review = 0, ${other}_needs_review = 1,
  updated_at = datetime('now') WHERE id = ?''', [title, desc, mitigation, severity, likelihood, id]);
  }

  static void setThreatStatus(int id, String status) =>
      _db.execute("UPDATE threats SET status = ?, updated_at = datetime('now') WHERE id = ?", [status, id]);

  static const _tables = {'threats', 'analyst_views', 'scenarios', 'calendar_events'};

  /// Hidden from the screens and reports; the row itself is kept.
  static void hide(String table, int id) {
    if (!_tables.contains(table)) return;
    _db.execute('UPDATE $table SET hidden = 1 WHERE id = ?', [id]);
  }

  /// Enabled countries for pickers, in the interface language.
  static List<(int, String)> countryOptions() => [
        for (final r in _db.select('SELECT id, name_$_l AS n FROM countries WHERE enabled = 1 ORDER BY n'))
          (r['id'] as int, r['n'] as String),
      ];

  /// Scenario days, newest first.
  static List<String> scenarioDays() =>
      [for (final r in _db.select('SELECT DISTINCT day FROM scenarios WHERE hidden = 0 ORDER BY day DESC LIMIT 60')) r['day'] as String];

  /// Daily assessments whose text matches [q] (archive search).
  static List<Map<String, dynamic>> searchAssessments(String q, {String? fromDay, String? toDay, int limit = 120}) {
    final args = <Object?>[];
    final where = StringBuffer();
    for (final w in q.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty)) {
      where.write(' AND (a.summary_$_l LIKE ? OR a.iraq_impact_$_l LIKE ? OR a.points_$_l LIKE ?)');
      args.addAll(List.filled(3, '%$w%'));
    }
    if (fromDay != null) {
      where.write(' AND a.day >= ?');
      args.add(fromDay);
    }
    if (toDay != null) {
      where.write(' AND a.day <= ?');
      args.add(toDay);
    }
    return [
      for (final r in _db.select('''
SELECT a.day, a.country_id, c.name_$_l AS country, a.tension, a.summary_$_l AS summary, a.iraq_impact_$_l AS impact
FROM country_assessments a JOIN countries c ON c.id = a.country_id
WHERE a.no_developments = 0 AND a.summary_$_l IS NOT NULL $where ORDER BY a.day DESC, c.name_$_l LIMIT ?''', [...args, limit]))
        Map<String, dynamic>.from(r),
    ];
  }

  static void markReviewed(String table, int id, String lang) =>
      _db.execute('UPDATE $table SET ${lang}_needs_review = 0 WHERE id = ?', [id]);

  // --------------------------------------------------------------- analysts
  static List<AnalystRow> analysts({bool onlyRelevant = false, int limit = 120}) {
    final rows = _db.select('''
SELECT v.*, a.title_orig, a.title_ar, a.title_en, a.url, a.published_at, s.name_ar AS source_ar, s.name_en AS source_en
FROM analyst_views v JOIN articles a ON a.id = v.article_id JOIN sources s ON s.id = a.source_id
WHERE v.status = 1 AND v.hidden = 0 AND a.hidden = 0 ${onlyRelevant ? 'AND v.relevant = 1' : ''}
ORDER BY a.published_at DESC LIMIT ?''', [limit]);
    return [for (final r in rows) AnalystRow(Map<String, dynamic>.from(r))];
  }

  static void editAnalyst(int articleId, String lang, {String? gist, String? relevance}) {
    final other = lang == 'ar' ? 'en' : 'ar';
    _db.execute('''
UPDATE analyst_views SET gist_$lang = ?, relevance_$lang = ?, ${lang}_edited = 1, ${lang}_needs_review = 0,
  ${other}_needs_review = 1 WHERE article_id = ?''', [gist, relevance, articleId]);
  }

  // -------------------------------------------------------------- scenarios
  static String? latestScenarioDay() =>
      _db.select('SELECT MAX(day) AS d FROM scenarios WHERE hidden = 0').first['d'] as String?;

  /// Subjects of [day], each with its scenarios in the order likely, worst, best.
  static Map<String, List<ScenarioRow>> scenarios(String day) {
    final rows = _db.select('''
SELECT * FROM scenarios WHERE day = ? AND hidden = 0
ORDER BY id, CASE kind WHEN 'likely' THEN 0 WHEN 'worst' THEN 1 ELSE 2 END''', [day]);
    final out = <String, List<ScenarioRow>>{};
    for (final r in rows) {
      final s = ScenarioRow(Map<String, dynamic>.from(r), _ids('scenario_refs', 'scenario_id', r['id'] as int));
      out.putIfAbsent(s.subject, () => []).add(s);
    }
    for (final l in out.values) {
      l.sort((a, b) => const ['likely', 'worst', 'best'].indexOf(a.kind).compareTo(const ['likely', 'worst', 'best'].indexOf(b.kind)));
    }
    return out;
  }

  static void editScenario(int id, String lang, {String? narrative, String? indicators, String? recommendations}) {
    final other = lang == 'ar' ? 'en' : 'ar';
    _db.execute('''
UPDATE scenarios SET narrative_$lang = ?, indicators_$lang = ?, recommendations_$lang = ?, ${lang}_edited = 1,
  ${lang}_needs_review = 0, ${other}_needs_review = 1 WHERE id = ?''', [narrative, indicators, recommendations, id]);
  }

  // --------------------------------------------------------------- calendar
  static List<EventRow> upcoming(String fromDay, {int days = 120}) {
    final rows = _db.select('''
SELECT * FROM calendar_events WHERE hidden = 0 AND event_date >= ? AND event_date <= date(?, '+$days days')
ORDER BY event_date, id''', [fromDay, fromDay]);
    return [
      for (final r in rows)
        EventRow(Map<String, dynamic>.from(r), _ids('calendar_refs', 'event_id', r['id'] as int), _countryName(r['country_id'])),
    ];
  }

  static void addEvent({
    required String lang,
    required String date,
    required String title,
    required String category,
    required String sourceNote,
    int? countryId,
  }) {
    final other = lang == 'ar' ? 'en' : 'ar';
    _db.execute('''
INSERT INTO calendar_events (event_date, title_$lang, category, country_id, origin, source_note, ${lang}_edited, ${other}_needs_review)
VALUES (?,?,?,?, 'manual', ?, 1, 1)''', [date, title, category, countryId, sourceNote]);
  }

  static void editEvent(int id, String lang, {required String title, required String date}) {
    final other = lang == 'ar' ? 'en' : 'ar';
    _db.execute('''
UPDATE calendar_events SET title_$lang = ?, event_date = ?, ${lang}_edited = 1, ${lang}_needs_review = 0,
  ${other}_needs_review = 1 WHERE id = ?''', [title, date, id]);
  }
}
