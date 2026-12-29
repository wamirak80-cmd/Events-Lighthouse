import 'dart:convert';

import 'package:sqlite3/sqlite3.dart';

import '../core/log.dart';
import '../core/paths.dart';
import '../core/settings.dart';
import '../services/classify.dart';
import 'partners_seed.dart';
import 'seed.dart';

/// Local SQLite database. Nothing is ever deleted automatically:
/// rows are hidden with `hidden = 1`, and manual deletion asks for confirmation.
class AppDatabase {
  AppDatabase._(this.db);

  final Database db;
  static late final AppDatabase instance;
  static bool ftsAvailable = false;

  static AppDatabase open() {
    final db = sqlite3.open(AppPaths.database);
    db.execute('PRAGMA journal_mode = WAL;');
    db.execute('PRAGMA foreign_keys = ON;');
    instance = AppDatabase._(db);
    instance._migrate();
    return instance;
  }

  int get _version => db.select('PRAGMA user_version').first.columnAt(0) as int;

  void _migrate() {
    var v = _version;
    if (v < 1) {
      Log.info('database: creating schema v1');
      db.execute('BEGIN');
      try {
        _schemaV1();
        Seed.apply(db);
        db.execute('PRAGMA user_version = 1');
        db.execute('COMMIT');
      } catch (e, s) {
        db.execute('ROLLBACK');
        Log.error('database: schema v1 failed', e, s);
        rethrow;
      }
      v = 1;
    }
    if (v < 2) {
      // v2: stricter "breaking" rule — re-evaluate the computed flag on stored items.
      final rows = db.select('SELECT id, title_orig FROM articles WHERE is_breaking = 1');
      for (final r in rows) {
        if (!Classifier.isBreakingTitle(r['title_orig'] as String)) {
          db.execute('UPDATE articles SET is_breaking = 0 WHERE id = ?', [r['id']]);
        }
      }
      db.execute('PRAGMA user_version = 2');
      v = 2;
    }
    if (v < 3) {
      Log.info('database: migrating to v3 (partners, agreements, analysis tables)');
      db.execute('BEGIN');
      try {
        _schemaV3();
        final partners = jsonDecode(partnersJson) as List;
        Seed.applyV3(db, partners);
        final known = db.select('SELECT legacy_id FROM countries').map((r) => r['legacy_id']).toSet();
        final missing = partners.map((p) => p['id']).where((id) => !known.contains(id)).toList();
        if (missing.isNotEmpty) Log.warn('database: agreements without a country (previous app ids): $missing');
        _retagArticles();
        db.execute('PRAGMA user_version = 3');
        db.execute('COMMIT');
      } catch (e, s) {
        db.execute('ROLLBACK');
        Log.error('database: v3 failed', e, s);
        rethrow;
      }
      v = 3;
    }
    if (v < 4) {
      Log.info('database: migrating to v4 (threats, analysts, scenarios, calendar, reports)');
      db.execute('BEGIN');
      try {
        _schemaV4();
        db.execute('PRAGMA user_version = 4');
        db.execute('COMMIT');
      } catch (e, s) {
        db.execute('ROLLBACK');
        Log.error('database: v4 failed', e, s);
        rethrow;
      }
      v = 4;
    }
    if (v < 5) {
      Log.info('database: migrating to v5 (topic screening)');
      db.execute('BEGIN');
      try {
        db.execute('ALTER TABLE articles ADD COLUMN scope INTEGER NOT NULL DEFAULT 0');
        _screenArticles();
        db.execute('PRAGMA user_version = 5');
        db.execute('COMMIT');
      } catch (e, s) {
        db.execute('ROLLBACK');
        Log.error('database: v5 failed', e, s);
        rethrow;
      }
      v = 5;
    }
    if (v < 6) {
      // v6: wider rules (road accidents; police or casualty words no longer keep a sports headline).
      db.execute('BEGIN');
      try {
        _screenArticles();
        db.execute('PRAGMA user_version = 6');
        db.execute('COMMIT');
      } catch (e, s) {
        db.execute('ROLLBACK');
        Log.error('database: v6 failed', e, s);
        rethrow;
      }
      v = 6;
    }
    if (v < 7) {
      // v7: beauty, health-tip and everyday-curiosity words (perfume, recipes, skin care…).
      db.execute('BEGIN');
      try {
        _screenArticles();
        db.execute('PRAGMA user_version = 7');
        db.execute('COMMIT');
      } catch (e, s) {
        db.execute('ROLLBACK');
        Log.error('database: v7 failed', e, s);
        rethrow;
      }
      v = 7;
    }
    if (v < 8) {
      // v8: the remaining states of the world; stored news is tagged with them.
      db.execute('BEGIN');
      try {
        Seed.applyV8(db);
        db.execute('PRAGMA user_version = 8');
        db.execute('COMMIT');
        // Tagging stored news takes minutes, so it runs after the window is up (retagRecent).
        Settings.instance.set('retagPending', true);
      } catch (e, s) {
        db.execute('ROLLBACK');
        Log.error('database: v8 failed', e, s);
        rethrow;
      }
      v = 8;
    }
    _ensureFts();
  }

  /// v5: headlines outside the app's field (sports, entertainment, family crime…) are hidden
  /// by the rules used at fetch time, and so are the items the model had marked as not news.
  /// Nothing is deleted; items the staff edited are left as they are.
  /// articles.scope: 0 not judged, 1 in scope (model), 2 out of scope (model),
  /// 3 out of scope (rules), 4 shown again by the staff.
  void _screenArticles() {
    final c = Classifier(db);
    final upd = db.prepare('UPDATE articles SET hidden = 2, scope = 3 WHERE id = ?');
    var n = 0;
    for (final r in db.select('SELECT id, url, title_orig FROM articles WHERE hidden = 0 AND scope <> 4 AND ar_edited = 0 AND en_edited = 0')) {
      if (Classifier.isOffTopicTitle(r['title_orig'] as String) || c.isOffTopic(r['url'] as String)) {
        upd.execute([r['id']]);
        n++;
      }
    }
    upd.close();
    db.execute('UPDATE articles SET hidden = 2, scope = 2 WHERE translated = 3 AND hidden = 0 AND scope <> 4 AND ar_edited = 0 AND en_edited = 0');
    Log.info('database: topic screening hid $n items by rule, ${db.updatedRows} marked not news');
  }

  /// Tags the last 3 days of stored news with countries added by an upgrade (screens and analysis
  /// use recent news only). Small steps with a pause between them, so the window stays usable.
  Future<void> retagRecent() async {
    final c = Classifier(db);
    final since = DateTime.now().toUtc().subtract(const Duration(days: 3)).millisecondsSinceEpoch;
    final rows = db.select(
        'SELECT id, title_orig, summary_orig, is_iraq_domestic FROM articles WHERE published_at >= ? ORDER BY published_at DESC',
        [since]);
    var n = 0;
    for (var i = 0; i < rows.length; i += 3) {
      for (final r in rows.skip(i).take(3)) {
        final tags = c.tag(r['title_orig'] as String, r['summary_orig'] as String?);
        for (final cid in tags.countryIds) {
          db.execute('INSERT OR IGNORE INTO article_countries (article_id, country_id) VALUES (?,?)', [r['id'], cid]);
          n += db.updatedRows;
        }
        if (r['is_iraq_domestic'] == 1 && !tags.iraqDomestic) {
          db.execute('UPDATE articles SET is_iraq_domestic = 0 WHERE id = ?', [r['id']]);
        }
      }
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    Settings.instance.set('retagPending', false);
    Log.info('database: re-tag of ${rows.length} recent items added $n country links');
  }

  /// Adds country tags for countries added after the articles were stored.
  /// Existing tags are kept; nothing is removed.
  void _retagArticles() {
    final c = Classifier(db);
    final ins = db.prepare('INSERT OR IGNORE INTO article_countries (article_id, country_id) VALUES (?,?)');
    var n = 0;
    for (final r in db.select('SELECT id, title_orig, summary_orig, is_iraq_domestic FROM articles')) {
      final tags = c.tag(r['title_orig'] as String, r['summary_orig'] as String?);
      for (final cid in tags.countryIds) {
        ins.execute([r['id'], cid]);
        n += db.updatedRows;
      }
      if (r['is_iraq_domestic'] == 1 && !tags.iraqDomestic) {
        db.execute('UPDATE articles SET is_iraq_domestic = 0 WHERE id = ?', [r['id']]);
      }
    }
    ins.close();
    Log.info('database: re-tag added $n country links');
  }

  /// Every text table keeps per-language "edited" flags: staff edits are never overwritten,
  /// and the other language is flagged for review. Rows are hidden, never deleted automatically.
  void _schemaV4() {
    db.execute('''
CREATE TABLE threats (
  id INTEGER PRIMARY KEY,
  category TEXT NOT NULL,               -- terrorism | armed_groups | border | smuggling | cyber | military | unrest | other
  title_ar TEXT, title_en TEXT,
  desc_ar TEXT, desc_en TEXT,
  mitigation_ar TEXT, mitigation_en TEXT,   -- Ministry of Interior measures only
  actor_ar TEXT, actor_en TEXT,         -- who is behind it, as named by the sources
  country_id INTEGER REFERENCES countries(id),
  severity INTEGER CHECK (severity BETWEEN 1 AND 5),
  likelihood INTEGER CHECK (likelihood BETWEEN 1 AND 5),
  status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active','watch','closed')),
  first_day TEXT NOT NULL,
  last_day TEXT NOT NULL,
  origin TEXT NOT NULL DEFAULT 'ai',    -- ai | manual
  source_note TEXT,                     -- manual entries: where the information comes from (required)
  ar_edited INTEGER NOT NULL DEFAULT 0, en_edited INTEGER NOT NULL DEFAULT 0,
  ar_needs_review INTEGER NOT NULL DEFAULT 0, en_needs_review INTEGER NOT NULL DEFAULT 0,
  hidden INTEGER NOT NULL DEFAULT 0,
  model TEXT,
  updated_at TEXT NOT NULL DEFAULT (datetime('now'))
);
CREATE TABLE threat_refs (
  threat_id INTEGER NOT NULL REFERENCES threats(id),
  article_id INTEGER NOT NULL REFERENCES articles(id),
  day TEXT NOT NULL,
  PRIMARY KEY (threat_id, article_id)
);

CREATE TABLE analyst_views (
  id INTEGER PRIMARY KEY,
  article_id INTEGER NOT NULL UNIQUE REFERENCES articles(id),
  author TEXT,                          -- only as given by the source, never generated
  gist_ar TEXT, gist_en TEXT,
  relevance_ar TEXT, relevance_en TEXT, -- why it matters for Iraq's internal security (may be empty)
  relevant INTEGER NOT NULL DEFAULT 0,
  status INTEGER NOT NULL DEFAULT 1,    -- 1 done, 2 failed once, 4 failed twice, 3 not analysis
  ar_edited INTEGER NOT NULL DEFAULT 0, en_edited INTEGER NOT NULL DEFAULT 0,
  ar_needs_review INTEGER NOT NULL DEFAULT 0, en_needs_review INTEGER NOT NULL DEFAULT 0,
  hidden INTEGER NOT NULL DEFAULT 0,
  model TEXT,
  created_at TEXT NOT NULL DEFAULT (datetime('now'))
);

CREATE TABLE scenarios (
  id INTEGER PRIMARY KEY,
  day TEXT NOT NULL,
  subject_ar TEXT NOT NULL, subject_en TEXT NOT NULL,
  country_id INTEGER REFERENCES countries(id),
  kind TEXT NOT NULL CHECK (kind IN ('likely','worst','best')),
  probability INTEGER,                  -- percent
  narrative_ar TEXT, narrative_en TEXT,
  indicators_ar TEXT, indicators_en TEXT,       -- one per line
  recommendations_ar TEXT, recommendations_en TEXT,  -- Ministry of Interior only, one per line
  ar_edited INTEGER NOT NULL DEFAULT 0, en_edited INTEGER NOT NULL DEFAULT 0,
  ar_needs_review INTEGER NOT NULL DEFAULT 0, en_needs_review INTEGER NOT NULL DEFAULT 0,
  hidden INTEGER NOT NULL DEFAULT 0,
  model TEXT,
  created_at TEXT NOT NULL DEFAULT (datetime('now'))
);
CREATE INDEX idx_scenarios_day ON scenarios(day);
CREATE TABLE scenario_refs (
  scenario_id INTEGER NOT NULL REFERENCES scenarios(id),
  article_id INTEGER NOT NULL REFERENCES articles(id),
  PRIMARY KEY (scenario_id, article_id)
);

CREATE TABLE calendar_events (
  id INTEGER PRIMARY KEY,
  event_date TEXT NOT NULL,             -- YYYY-MM-DD
  title_ar TEXT, title_en TEXT,
  category TEXT NOT NULL DEFAULT 'other',  -- election | summit | visit | deadline | anniversary | military | other
  country_id INTEGER REFERENCES countries(id),
  note TEXT,
  origin TEXT NOT NULL DEFAULT 'ai',
  source_note TEXT,                     -- manual entries: where the information comes from (required)
  ar_edited INTEGER NOT NULL DEFAULT 0, en_edited INTEGER NOT NULL DEFAULT 0,
  ar_needs_review INTEGER NOT NULL DEFAULT 0, en_needs_review INTEGER NOT NULL DEFAULT 0,
  hidden INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL DEFAULT (datetime('now'))
);
CREATE INDEX idx_calendar_date ON calendar_events(event_date);
CREATE TABLE calendar_refs (
  event_id INTEGER NOT NULL REFERENCES calendar_events(id),
  article_id INTEGER NOT NULL REFERENCES articles(id),
  PRIMARY KEY (event_id, article_id)
);

CREATE TABLE reports (
  id INTEGER PRIMARY KEY,
  day TEXT NOT NULL,
  kind TEXT NOT NULL CHECK (kind IN ('news','analysis')),
  lang TEXT NOT NULL DEFAULT 'ar',
  pdf_path TEXT, docx_path TEXT,
  created_at TEXT NOT NULL DEFAULT (datetime('now'))
);

CREATE TABLE backups_log (
  id INTEGER PRIMARY KEY,
  path TEXT NOT NULL,
  kind TEXT NOT NULL,                   -- auto | manual | before_restore
  created_at TEXT NOT NULL DEFAULT (datetime('now'))
);
''');
  }

  void _schemaV3() {
    db.execute('''
ALTER TABLE countries ADD COLUMN match_name_ar INTEGER NOT NULL DEFAULT 1;
ALTER TABLE countries ADD COLUMN match_name_en INTEGER NOT NULL DEFAULT 1;

-- 0 = not translated yet, 1 = done, 2 = failed once (retried), 3 = not news (skipped), 4 = failed twice
ALTER TABLE articles ADD COLUMN translated INTEGER NOT NULL DEFAULT 0;
CREATE INDEX IF NOT EXISTS idx_article_countries_country ON article_countries(country_id);

CREATE TABLE iraq_agreements (
  id INTEGER PRIMARY KEY,
  country_id INTEGER NOT NULL REFERENCES countries(id),
  title_ar TEXT NOT NULL,
  date_text TEXT,
  status TEXT,
  origin TEXT NOT NULL DEFAULT 'manual',   -- previous_app | manual
  hidden INTEGER NOT NULL DEFAULT 0
);
CREATE INDEX idx_agreements_country ON iraq_agreements(country_id);

-- One assessment per country per Baghdad day. Fields edited by staff are never overwritten.
CREATE TABLE country_assessments (
  id INTEGER PRIMARY KEY,
  country_id INTEGER NOT NULL REFERENCES countries(id),
  day TEXT NOT NULL,                       -- YYYY-MM-DD, Baghdad
  depth TEXT NOT NULL CHECK (depth IN ('deep','brief')),
  escalated INTEGER NOT NULL DEFAULT 0,    -- brief country analysed deeply because of a major event
  article_count INTEGER NOT NULL DEFAULT 0,
  source_count INTEGER NOT NULL DEFAULT 0,
  no_developments INTEGER NOT NULL DEFAULT 0,
  insufficient INTEGER NOT NULL DEFAULT 0,
  tension INTEGER CHECK (tension BETWEEN 1 AND 5),
  trend TEXT CHECK (trend IN ('escalation','stable','deescalation')),
  summary_ar TEXT, summary_en TEXT,
  iraq_impact_ar TEXT, iraq_impact_en TEXT,
  points_ar TEXT, points_en TEXT,          -- one point per line
  ar_edited INTEGER NOT NULL DEFAULT 0,
  en_edited INTEGER NOT NULL DEFAULT 0,
  ar_needs_review INTEGER NOT NULL DEFAULT 0,
  en_needs_review INTEGER NOT NULL DEFAULT 0,
  model TEXT,
  created_at TEXT NOT NULL DEFAULT (datetime('now')),
  updated_at TEXT NOT NULL DEFAULT (datetime('now')),
  UNIQUE (country_id, day)
);

-- Articles a point/topic relies on (validated: only articles given to the model).
CREATE TABLE assessment_refs (
  assessment_id INTEGER NOT NULL REFERENCES country_assessments(id),
  article_id INTEGER NOT NULL REFERENCES articles(id),
  point_no INTEGER NOT NULL DEFAULT 0,     -- 1-based point, 0 = summary/impact
  PRIMARY KEY (assessment_id, article_id, point_no)
);

-- Topics grouped by the model; ranking uses the number of distinct sources, computed here.
CREATE TABLE assessment_topics (
  id INTEGER PRIMARY KEY,
  assessment_id INTEGER NOT NULL REFERENCES country_assessments(id),
  title_ar TEXT NOT NULL,
  title_en TEXT NOT NULL,
  source_count INTEGER NOT NULL,
  article_count INTEGER NOT NULL,
  article_ids TEXT NOT NULL                -- comma separated
);
CREATE INDEX idx_topics_assessment ON assessment_topics(assessment_id);

CREATE TABLE analysis_runs (
  id INTEGER PRIMARY KEY,
  day TEXT NOT NULL,
  started_at TEXT NOT NULL,
  finished_at TEXT,
  trigger TEXT NOT NULL,                   -- schedule | manual
  countries INTEGER NOT NULL DEFAULT 0,
  status TEXT NOT NULL DEFAULT 'running',  -- running | done | partial | failed
  error TEXT
);

CREATE TABLE ai_usage (
  id INTEGER PRIMARY KEY,
  at TEXT NOT NULL DEFAULT (datetime('now')),
  provider TEXT NOT NULL,
  model TEXT NOT NULL,
  purpose TEXT NOT NULL,                   -- translate | analyse_deep | analyse_brief | test
  input_tokens INTEGER NOT NULL DEFAULT 0,
  output_tokens INTEGER NOT NULL DEFAULT 0,
  cache_read_tokens INTEGER NOT NULL DEFAULT 0,
  cost_usd REAL NOT NULL DEFAULT 0,
  ok INTEGER NOT NULL DEFAULT 1,
  error TEXT
);
''');
  }

  void _schemaV1() {
    db.execute('''
CREATE TABLE sources (
  id INTEGER PRIMARY KEY,
  code TEXT UNIQUE NOT NULL,
  name_ar TEXT NOT NULL,
  name_en TEXT NOT NULL,
  type TEXT NOT NULL CHECK (type IN ('agency','newspaper','think_tank')),
  lang TEXT NOT NULL CHECK (lang IN ('ar','en')),
  kind TEXT NOT NULL DEFAULT 'rss' CHECK (kind IN ('rss','guardian_api')),
  feed_url TEXT,
  homepage TEXT,
  enabled INTEGER NOT NULL DEFAULT 1,
  note TEXT,
  verified_at TEXT,
  last_ok_at TEXT,
  last_error TEXT,
  created_at TEXT NOT NULL DEFAULT (datetime('now'))
);

CREATE TABLE blocked_domains (
  domain TEXT PRIMARY KEY,
  reason TEXT
);

CREATE TABLE fetch_log (
  id INTEGER PRIMARY KEY,
  source_id INTEGER REFERENCES sources(id),
  started_at TEXT NOT NULL,
  status TEXT NOT NULL,
  new_items INTEGER NOT NULL DEFAULT 0,
  error TEXT
);

CREATE TABLE country_groups (
  id INTEGER PRIMARY KEY,
  code TEXT UNIQUE NOT NULL,
  name_ar TEXT NOT NULL,
  name_en TEXT NOT NULL,
  sort INTEGER NOT NULL
);

CREATE TABLE countries (
  id INTEGER PRIMARY KEY,
  iso2 TEXT UNIQUE NOT NULL,
  legacy_id INTEGER,
  name_ar TEXT NOT NULL,
  name_en TEXT NOT NULL,
  keywords_ar TEXT NOT NULL DEFAULT '',
  keywords_en TEXT NOT NULL DEFAULT '',
  monitor_level TEXT NOT NULL DEFAULT 'brief' CHECK (monitor_level IN ('deep','brief')),
  enabled INTEGER NOT NULL DEFAULT 1
);

CREATE TABLE country_group_members (
  country_id INTEGER NOT NULL REFERENCES countries(id),
  group_id INTEGER NOT NULL REFERENCES country_groups(id),
  PRIMARY KEY (country_id, group_id)
);

CREATE TABLE articles (
  id INTEGER PRIMARY KEY,
  source_id INTEGER NOT NULL REFERENCES sources(id),
  url TEXT UNIQUE NOT NULL,
  guid TEXT,
  published_at INTEGER NOT NULL,      -- epoch ms, UTC
  fetched_at INTEGER NOT NULL,
  lang_orig TEXT NOT NULL,
  title_orig TEXT NOT NULL,
  summary_orig TEXT,
  author TEXT,
  title_ar TEXT, title_en TEXT,
  summary_ar TEXT, summary_en TEXT,
  ar_edited INTEGER NOT NULL DEFAULT 0,
  en_edited INTEGER NOT NULL DEFAULT 0,
  ar_needs_review INTEGER NOT NULL DEFAULT 0,
  en_needs_review INTEGER NOT NULL DEFAULT 0,
  via_agency TEXT,                    -- reuters | ap | afp, when the item credits an agency
  is_breaking INTEGER NOT NULL DEFAULT 0,
  is_iraq_domestic INTEGER NOT NULL DEFAULT 0,
  importance INTEGER NOT NULL DEFAULT 0,
  hidden INTEGER NOT NULL DEFAULT 0
);
CREATE INDEX idx_articles_published ON articles(published_at DESC);
CREATE INDEX idx_articles_source ON articles(source_id);

CREATE TABLE article_countries (
  article_id INTEGER NOT NULL REFERENCES articles(id),
  country_id INTEGER NOT NULL REFERENCES countries(id),
  PRIMARY KEY (article_id, country_id)
);
''');
  }

  void _ensureFts() {
    try {
      db.execute('''
CREATE VIRTUAL TABLE IF NOT EXISTS articles_fts USING fts5(
  title_orig, summary_orig, title_ar, title_en, summary_ar, summary_en,
  content='articles', content_rowid='id', tokenize='unicode61 remove_diacritics 2'
);
CREATE TRIGGER IF NOT EXISTS articles_ai AFTER INSERT ON articles BEGIN
  INSERT INTO articles_fts(rowid, title_orig, summary_orig, title_ar, title_en, summary_ar, summary_en)
  VALUES (new.id, new.title_orig, new.summary_orig, new.title_ar, new.title_en, new.summary_ar, new.summary_en);
END;
CREATE TRIGGER IF NOT EXISTS articles_au AFTER UPDATE ON articles BEGIN
  INSERT INTO articles_fts(articles_fts, rowid, title_orig, summary_orig, title_ar, title_en, summary_ar, summary_en)
  VALUES ('delete', old.id, old.title_orig, old.summary_orig, old.title_ar, old.title_en, old.summary_ar, old.summary_en);
  INSERT INTO articles_fts(rowid, title_orig, summary_orig, title_ar, title_en, summary_ar, summary_en)
  VALUES (new.id, new.title_orig, new.summary_orig, new.title_ar, new.title_en, new.summary_ar, new.summary_en);
END;
''');
      ftsAvailable = true;
    } catch (e) {
      ftsAvailable = false;
      Log.warn('database: FTS5 not available, archive search will use LIKE', e);
    }
  }
}
