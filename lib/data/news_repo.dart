import '../core/settings.dart';
import 'database.dart';

class NewsItem {
  NewsItem({
    required this.id,
    required this.title,
    required this.summary,
    required this.url,
    required this.published,
    required this.sourceName,
    required this.sourceType,
    required this.agency,
    required this.breaking,
  });

  final int id;
  final String title;
  final String? summary;
  final String url;
  final DateTime published; // UTC
  final String sourceName;
  final String sourceType;
  final String? agency;
  final bool breaking;

  static const _agencyNames = {
    'reuters': ['رويترز', 'Reuters'],
    'afp': ['فرانس برس', 'AFP'],
    'ap': ['أسوشيتد برس', 'AP'],
  };

  /// "(Source)" or, when the item credits an agency, "(Agency via Source)".
  String sourceLabel(bool arabic) {
    final a = agency == null ? null : _agencyNames[agency]?[arabic ? 0 : 1];
    if (a == null) return sourceName;
    return arabic ? '$a عبر $sourceName' : '$a via $sourceName';
  }
}

class NewsRepo {
  static String get _lang => Settings.instance.isArabic ? 'ar' : 'en';

  /// [strict]: only items already in the interface language (ticker, home).
  /// Otherwise the original-language text is shown until a translation exists.
  /// [excluded]: the items hidden as outside the app's field (hidden = 2) instead of the shown ones.
  static List<NewsItem> _query(String where, List<Object?> args, int limit, {bool strict = true, bool excluded = false}) {
    final ar = Settings.instance.isArabic;
    final rows = AppDatabase.instance.db.select('''
SELECT a.id, a.url, a.published_at, a.via_agency, a.is_breaking,
       COALESCE(a.title_$_lang, a.title_orig) AS title,
       CASE WHEN a.title_$_lang IS NULL THEN a.summary_orig ELSE a.summary_$_lang END AS summary,
       s.name_${ar ? 'ar' : 'en'} AS source_name, s.type AS source_type
FROM articles a JOIN sources s ON s.id = a.source_id
WHERE a.hidden = ${excluded ? 2 : 0} ${strict ? 'AND a.is_iraq_domestic = 0 AND a.title_$_lang IS NOT NULL' : ''} $where
ORDER BY a.published_at DESC
LIMIT ?''', [...args, limit]);
    return [
      for (final r in rows)
        NewsItem(
          id: r['id'] as int,
          title: r['title'] as String,
          summary: r['summary'] as String?,
          url: r['url'] as String,
          published: DateTime.fromMillisecondsSinceEpoch(r['published_at'] as int, isUtc: true),
          sourceName: r['source_name'] as String,
          sourceType: r['source_type'] as String,
          agency: r['via_agency'] as String?,
          breaking: (r['is_breaking'] as int) == 1,
        ),
    ];
  }

  /// Headlines for the ticker: recent ones first; falls back to the latest stored
  /// items when nothing is recent (e.g. after a long time offline).
  static List<NewsItem> tickerItems() {
    final s = Settings.instance;
    final since = DateTime.now().toUtc().subtract(Duration(hours: s.get<int>('tickerMaxAgeHours')));
    final max = s.get<int>('tickerMaxItems');
    final recent = _query('AND a.published_at >= ?', [since.millisecondsSinceEpoch], max);
    return recent.length >= 10 ? recent : _query('', [], max);
  }

  static List<NewsItem> latest({int limit = 40, String? sourceType}) =>
      sourceType == null ? _query('', [], limit) : _query('AND s.type = ?', [sourceType], limit);

  static List<NewsItem> forCountry(int countryId, {int limit = 40}) => _query(
      'AND a.is_iraq_domestic = 0 AND a.id IN (SELECT article_id FROM article_countries WHERE country_id = ?)',
      [countryId], limit, strict: false);

  /// The sources behind an assessment, in the order given; hidden items included
  /// (a source stays traceable even if it was later hidden from lists).
  static List<NewsItem> byIds(List<int> ids) {
    if (ids.isEmpty) return const [];
    final ar = Settings.instance.isArabic;
    final rows = AppDatabase.instance.db.select('''
SELECT a.id, a.url, a.published_at, a.via_agency, a.is_breaking,
       COALESCE(a.title_$_lang, a.title_orig) AS title, NULL AS summary,
       s.name_${ar ? 'ar' : 'en'} AS source_name, s.type AS source_type
FROM articles a JOIN sources s ON s.id = a.source_id
WHERE a.id IN (${ids.join(',')})
ORDER BY a.published_at DESC''');
    return [
      for (final r in rows)
        NewsItem(
          id: r['id'] as int,
          title: r['title'] as String,
          summary: null,
          url: r['url'] as String,
          published: DateTime.fromMillisecondsSinceEpoch(r['published_at'] as int, isUtc: true),
          sourceName: r['source_name'] as String,
          sourceType: r['source_type'] as String,
          agency: r['via_agency'] as String?,
          breaking: (r['is_breaking'] as int) == 1,
        ),
    ];
  }

  /// Archive search over everything stored (both languages and the original text).
  /// [from]/[to] are UTC bounds; [query] empty = all items in the range.
  /// [excluded]: search the items hidden as outside the app's field instead.
  static List<NewsItem> search(String query,
      {DateTime? from, DateTime? to, int? countryId, int limit = 300, bool excluded = false}) {
    final where = StringBuffer(' AND a.is_iraq_domestic = 0');
    final args = <Object?>[];
    final q = query.trim();
    if (q.isNotEmpty) {
      if (AppDatabase.ftsAvailable) {
        // Every word as a quoted prefix term: safe against FTS syntax in the input.
        final terms = q.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).map((w) => '"${w.replaceAll('"', '')}"*').join(' ');
        where.write(' AND a.id IN (SELECT rowid FROM articles_fts WHERE articles_fts MATCH ?)');
        args.add(terms);
      } else {
        for (final w in q.split(RegExp(r'\s+')).where((w) => w.isNotEmpty)) {
          where.write(' AND (a.title_orig LIKE ? OR a.title_ar LIKE ? OR a.title_en LIKE ? OR a.summary_orig LIKE ?)');
          args.addAll(List.filled(4, '%$w%'));
        }
      }
    }
    if (from != null) {
      where.write(' AND a.published_at >= ?');
      args.add(from.millisecondsSinceEpoch);
    }
    if (to != null) {
      where.write(' AND a.published_at < ?');
      args.add(to.millisecondsSinceEpoch);
    }
    if (countryId != null) {
      where.write(' AND a.id IN (SELECT article_id FROM article_countries WHERE country_id = ?)');
      args.add(countryId);
    }
    return _query(where.toString(), args, limit, strict: false, excluded: excluded);
  }

  /// Staff: show again an item hidden as outside the field. The automatic check will not hide
  /// it again, and it is translated if it was not.
  static void restore(int id) => AppDatabase.instance.db.execute(
      'UPDATE articles SET hidden = 0, scope = 4, translated = CASE WHEN translated = 3 THEN 0 ELSE translated END '
      'WHERE id = ? AND hidden = 2',
      [id]);

  /// Staff: hide an item as outside the field (kept in the archive, can be shown again).
  static void exclude(int id) =>
      AppDatabase.instance.db.execute('UPDATE articles SET hidden = 2, scope = 5 WHERE id = ? AND hidden = 0', [id]);

  static int countAll() =>
      AppDatabase.instance.db.select('SELECT COUNT(*) AS n FROM articles').first['n'] as int;
}
