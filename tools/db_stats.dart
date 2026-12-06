// Prints a short summary of a database: dart run tools/db_stats.dart <path-to-db>
import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

void main(List<String> args) {
  final db = sqlite3.open(args.first, mode: OpenMode.readOnly);
  void q(String title, String sql) {
    stdout.writeln('--- $title');
    for (final r in db.select(sql)) {
      stdout.writeln(r.values.join(' | '));
    }
  }

  q('totals', '''SELECT COUNT(*) total, SUM(is_iraq_domestic) iraq_domestic, SUM(is_breaking) breaking,
    SUM(via_agency IS NOT NULL) via_agency, SUM(lang_orig='ar') ar, SUM(lang_orig='en') en FROM articles''');
  q('per source', '''SELECT s.code, COUNT(a.id) FROM sources s LEFT JOIN articles a ON a.source_id = s.id
    WHERE s.enabled = 1 GROUP BY s.id ORDER BY 2 DESC''');
  q('agencies', 'SELECT via_agency, COUNT(*) FROM articles WHERE via_agency IS NOT NULL GROUP BY 1');
  q('top countries', '''SELECT c.name_en, COUNT(*) n FROM article_countries ac JOIN countries c ON c.id = ac.country_id
    GROUP BY c.id ORDER BY n DESC LIMIT 12''');
  q('iraq domestic samples', 'SELECT title_orig FROM articles WHERE is_iraq_domestic = 1 LIMIT 8');
  q('breaking samples', 'SELECT title_orig FROM articles WHERE is_breaking = 1 LIMIT 5');
  q('oldest/newest', '''SELECT datetime(MIN(published_at)/1000,'unixepoch'), datetime(MAX(published_at)/1000,'unixepoch') FROM articles''');
  q('fts', "SELECT COUNT(*) FROM articles_fts WHERE articles_fts MATCH 'Iran'");
  db.close();
}
