import 'dart:async';
import 'dart:convert';
import 'dart:io' show HttpDate;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../core/log.dart';
import '../core/settings.dart';
import '../data/database.dart';
import 'ai/analysis_service.dart';
import 'ai/iraq_status_service.dart';
import 'ai/translation_service.dart';
import 'classify.dart';
import 'rss.dart';

/// Fetches all enabled sources in the background and stores new items.
/// Network failures never reach the screen: the UI keeps showing stored data
/// with "last updated", and fetching retries on its own.
class NewsService extends ChangeNotifier {
  NewsService._();
  static final NewsService instance = NewsService._();

  static const _userAgent = 'EventsLighthouse/0.1 (RSS reader; International Cooperation Directorate)';
  static const _retrySteps = [1, 2, 5, 10]; // minutes

  DateTime? lastSuccess; // last time at least one source answered
  bool online = true;
  bool busy = false;
  int lastNewItems = 0;
  int _failStreak = 0;
  Timer? _timer;

  /// The news servers' clock minus this PC's clock (median of the Date headers of the
  /// last round that answered). Null until a round has answered since the app started.
  /// A PC with a flat clock battery starts after a power cut with the time it stopped at,
  /// until Windows sets it from the internet.
  Duration? clockSkew;
  static const _clockTolerance = Duration(minutes: 10);
  bool get clockChecked => clockSkew != null;
  bool get clockOff => clockSkew != null && clockSkew!.abs() >= _clockTolerance;

  /// Bumped whenever new items are stored, so lists and the ticker can reload.
  final ValueNotifier<int> revision = ValueNotifier(0);

  void start() {
    final row = AppDatabase.instance.db.select('SELECT MAX(last_ok_at) AS t FROM sources').first;
    final t = row['t'] as String?;
    if (t != null) lastSuccess = DateTime.tryParse(t);
    _runAndSchedule();
  }

  Future<void> refreshNow() async {
    _timer?.cancel();
    await _runAndSchedule();
  }

  Future<void> _runAndSchedule() async {
    await fetchAll();
    final Duration next;
    if (online) {
      _failStreak = 0;
      next = Duration(minutes: Settings.instance.get<int>('fetchIntervalMin').clamp(2, 240));
    } else {
      next = Duration(minutes: _retrySteps[_failStreak.clamp(0, _retrySteps.length - 1)]);
      _failStreak++;
    }
    _timer?.cancel();
    _timer = Timer(next, _runAndSchedule);
    if (online) {
      // Fill the other language of new headlines in the background.
      unawaited(TranslationService.run().then((n) async {
        if (n > 0) revision.value++;
        if (await IraqStatusService.run()) AnalysisService.instance.revision.value++;
      }));
    }
  }

  Future<void> fetchAll() async {
    if (busy) return;
    busy = true;
    notifyListeners();
    final db = AppDatabase.instance.db;
    final sources = db.select('''
SELECT id, code, lang, kind, feed_url FROM sources
WHERE enabled = 1 AND feed_url IS NOT NULL AND feed_url <> ''
''');
    final classifier = Classifier(db);
    var ok = 0, added = 0;
    final offsets = <Duration>[];
    final client = http.Client();
    try {
      // A few at a time, to stay light on the network.
      for (var i = 0; i < sources.length; i += 5) {
        final batch = sources.skip(i).take(5);
        final results = await Future.wait(batch.map((s) => _fetchSource(client, classifier, s, offsets)));
        for (final r in results) {
          if (r >= 0) {
            ok++;
            added += r;
          }
        }
      }
    } finally {
      client.close();
    }
    if (offsets.isNotEmpty) {
      offsets.sort();
      final mid = offsets.length ~/ 2;
      clockSkew = offsets.length.isOdd ? offsets[mid] : (offsets[mid - 1] + offsets[mid]) ~/ 2;
      if (clockOff) Log.warn('clock', 'this PC clock differs from the news servers by ${clockSkew!.inMinutes} min');
    }
    online = sources.isEmpty || ok > 0;
    if (ok > 0) lastSuccess = DateTime.now();
    lastNewItems = added;
    busy = false;
    if (added > 0) revision.value++;
    Log.info('fetch: ${sources.length} sources, $ok answered, $added new items');
    notifyListeners();
  }

  /// Returns the number of new items, or -1 on failure.
  /// [offsets] collects the server-minus-local clock difference of each answer.
  Future<int> _fetchSource(http.Client client, Classifier cls, Map<String, dynamic> s, List<Duration> offsets) async {
    final db = AppDatabase.instance.db;
    final id = s['id'] as int;
    final started = DateTime.now().toUtc().toIso8601String();
    try {
      final List<FeedItem> items;
      Duration? offset;
      if (s['kind'] == 'guardian_api') {
        items = await _guardian(client, s['feed_url'] as String);
      } else {
        final res = await client
            .get(Uri.parse(s['feed_url'] as String), headers: {'User-Agent': _userAgent})
            .timeout(const Duration(seconds: 30));
        if (res.statusCode != 200) throw 'HTTP ${res.statusCode}';
        offset = _serverOffset(res.headers['date']);
        if (offset != null) offsets.add(offset);
        items = FeedParser.parse(utf8.decode(res.bodyBytes, allowMalformed: true));
      }
      final added = _store(cls, id, s['lang'] as String, items, offset ?? clockSkew);
      db.execute('UPDATE sources SET last_ok_at = ?, last_error = NULL WHERE id = ?', [started, id]);
      db.execute('INSERT INTO fetch_log (source_id, started_at, status, new_items) VALUES (?,?,?,?)',
          [id, started, 'ok', added]);
      return added;
    } catch (e) {
      final msg = e.toString();
      Log.warn('fetch failed: ${s['code']}', msg);
      db.execute('UPDATE sources SET last_error = ? WHERE id = ?', [msg, id]);
      db.execute('INSERT INTO fetch_log (source_id, started_at, status, error) VALUES (?,?,?,?)',
          [id, started, 'error', msg]);
      return -1;
    }
  }

  Future<List<FeedItem>> _guardian(http.Client client, String base) async {
    final key = Settings.instance.secret('guardianApiKey');
    if (key.isEmpty) throw 'Guardian API key not set';
    final uri = Uri.parse(base).replace(queryParameters: {
      'section': 'world',
      'order-by': 'newest',
      'page-size': '30',
      'show-fields': 'trailText,byline',
      'api-key': key,
    });
    final res = await client.get(uri, headers: {'User-Agent': _userAgent}).timeout(const Duration(seconds: 30));
    if (res.statusCode != 200) throw 'HTTP ${res.statusCode}';
    final j = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    final results = (j['response']?['results'] as List?) ?? const [];
    return [
      for (final r in results.cast<Map<String, dynamic>>())
        FeedItem(
          title: FeedParser.cleanText(r['webTitle'] as String?),
          link: r['webUrl'] as String,
          summary: FeedParser.cleanText(r['fields']?['trailText'] as String?),
          published: DateTime.tryParse(r['webPublicationDate'] as String? ?? '')?.toUtc(),
          guid: r['id'] as String?,
          author: r['fields']?['byline'] as String?,
        ),
    ];
  }

  /// Server time minus this PC's time, from an HTTP Date header.
  static Duration? _serverOffset(String? date) {
    if (date == null) return null;
    try {
      return HttpDate.parse(date).difference(DateTime.now().toUtc());
    } catch (_) {
      return null;
    }
  }

  /// [offset]: server minus local clock. When this PC's clock is clearly wrong, the
  /// server's time is used, otherwise every newer item would be stamped with the
  /// stale "now" and drop out of the day's analysis.
  int _store(Classifier cls, int sourceId, String lang, List<FeedItem> items, Duration? offset) {
    final db = AppDatabase.instance.db;
    var now = DateTime.now().toUtc();
    if (offset != null && offset.abs() >= _clockTolerance) now = now.add(offset);
    final ins = db.prepare('''
INSERT OR IGNORE INTO articles
 (source_id, url, guid, published_at, fetched_at, lang_orig, title_orig, summary_orig, author,
  title_ar, title_en, summary_ar, summary_en, via_agency, is_breaking, is_iraq_domestic, hidden, scope)
VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)''');
    final link = db.prepare('INSERT OR IGNORE INTO article_countries (article_id, country_id) VALUES (?,?)');
    var added = 0;
    db.execute('BEGIN');
    try {
      for (final it in items) {
        if (cls.isBlockedUrl(it.link)) continue;
        final summary = _shorten(it.summary);
        final tags = cls.tag(it.title, summary);
        // Outside the app's field (sports, entertainment, family crime…): stored, but hidden;
        // the staff can show it again from the archive.
        final off = tags.offTopic || cls.isOffTopic(it.link);
        // A date in the future (bad feed clock) is clamped to now.
        var pub = it.published ?? now;
        if (pub.isAfter(now)) pub = now;
        ins.execute([
          sourceId, it.link, it.guid, pub.millisecondsSinceEpoch, now.millisecondsSinceEpoch,
          lang, it.title, summary, it.author,
          lang == 'ar' ? it.title : null, lang == 'en' ? it.title : null,
          lang == 'ar' ? summary : null, lang == 'en' ? summary : null,
          tags.agency, tags.breaking ? 1 : 0, tags.iraqDomestic ? 1 : 0, off ? 2 : 0, off ? 3 : 0,
        ]);
        if (db.updatedRows == 0) continue; // already stored
        added++;
        final aid = db.lastInsertRowId;
        for (final c in tags.countryIds) {
          link.execute([aid, c]);
        }
      }
      db.execute('COMMIT');
    } catch (e) {
      db.execute('ROLLBACK');
      rethrow;
    } finally {
      ins.close();
      link.close();
    }
    return added;
  }

  /// Keeps only a short excerpt of the feed summary (no full paragraphs).
  static String? _shorten(String? s) {
    if (s == null || s.isEmpty) return null;
    if (s.length <= 280) return s;
    final cut = s.lastIndexOf(' ', 280);
    return '${s.substring(0, cut > 200 ? cut : 280)}…';
  }
}
