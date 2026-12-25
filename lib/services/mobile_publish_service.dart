import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:sqlite3/sqlite3.dart';

import '../core/dates.dart';
import '../core/log.dart';
import '../core/settings.dart';
import '../core/user_activity.dart';
import '../data/analysis_repo.dart';
import '../data/database.dart';
import 'ai/ai_client.dart';
import 'ai/iraq_status_service.dart';
import 'ai/analysis_service.dart';
import 'classify.dart';
import 'news_service.dart';
import 'reports/report_service.dart';

/// Mobile version: a read-only web page that opens on any phone (iPhone or Android).
///
/// Every few minutes the app writes a snapshot of what it shows (latest news, today's
/// digest, country assessments, threats, analysts, scenarios, calendar and the latest
/// reports) and publishes it, together with the page itself, to the branch `mobile` of
/// the GitHub repository. GitHub Pages serves that branch as the web page.
///
/// It uses the GitHub web API with the token the staff enter in Settings → API Keys
/// (no command window, no git on the PC needed). The branch is replaced on each publish
/// (one commit, no history), so the repository does not grow. Nothing on the PC is
/// changed or removed. Failures are logged and shown in Settings; the app is unaffected.
///
/// Two PCs (work and home) can publish to the same page. Only one does at a time: the
/// branch carries publisher.json (a random id per PC, the publish time and the last
/// keyboard/mouse use). A PC publishes when it published last, when the other PC has
/// stopped publishing, or when someone uses this PC and nobody used the other one
/// recently. Otherwise it waits and checks again on the next tick. "Update now" always
/// publishes and takes the page over.
class MobilePublishService extends ChangeNotifier {
  MobilePublishService._();
  static final MobilePublishService instance = MobilePublishService._();

  static const branch = 'mobile';
  /// The GitHub API address (replaced by a local server in tests).
  @visibleForTesting
  static String api = 'https://api.github.com';

  /// Someone who used the PC within this time counts as being at it.
  static const activeWindow = Duration(minutes: 10);

  /// Reads when the keyboard or mouse was last used here (replaced in tests).
  @visibleForTesting
  static DateTime? Function() lastInput = UserActivity.lastInput;

  Timer? _timer;
  bool busy = false;
  DateTime? lastOk; // UTC
  String? lastError;
  /// True while the other PC is publishing the page and this one waits.
  bool standby = false;
  String? _lastHash;
  DateTime? _lastPush; // UTC

  /// After this long without a publish from the other PC, this PC takes the page over.
  Duration get takeOverAfter {
    final every = Settings.instance.get<int>('mobileIntervalMin').clamp(10, 720);
    return Duration(minutes: max(45, every * 2 + 5));
  }

  String get publisherId {
    var id = Settings.instance.get<String>('mobilePublisherId');
    if (id.isEmpty) {
      final r = Random.secure();
      id = List.generate(8, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
      Settings.instance.set('mobilePublisherId', id);
    }
    return id;
  }

  String get repo => Settings.instance.get<String>('mobileRepo').trim();
  String get _token => Settings.instance.secret('githubToken');
  bool get enabled => Settings.instance.get<bool>('mobileEnabled');
  bool get hasToken => _token.isNotEmpty;

  /// https://owner.github.io/Repo/
  String get pageUrl {
    final parts = repo.split('/');
    if (parts.length != 2) return '';
    return 'https://${parts[0].toLowerCase()}.github.io/${parts[1]}/';
  }

  /// The link to hand out: the short relay (cloud/short_link) for this project's repo, else the Pages address.
  String get shareUrl =>
      repo.toLowerCase() == 'wamirak80-cmd/events-lighthouse' ? 'https://fanar-iq.pages.dev/' : pageUrl;

  void start() {
    _timer?.cancel();
    // First publish shortly after start (after the first news fetch), then on a schedule.
    Timer(const Duration(minutes: 3), () => _tick());
    _timer = Timer.periodic(const Duration(minutes: 5), (_) => _tick());
  }

  Future<void> _tick() async {
    if (!enabled || !hasToken || busy) return;
    final every = Duration(minutes: Settings.instance.get<int>('mobileIntervalMin').clamp(10, 720));
    // While waiting for the other PC, check on every tick, so this PC takes over soon after use.
    if (!standby && lastOk != null && DateTime.now().toUtc().difference(lastOk!) < every) return;
    await publish();
  }

  /// Whether this PC should publish now, given the other PC's publisher.json ([remote]).
  @visibleForTesting
  static bool shouldPublish({
    required Map<String, dynamic>? remote,
    required String me,
    required DateTime now,
    required DateTime? myInput,
    required Duration takeOverAfter,
  }) {
    // The GitHub job (cloud/news_update_test.dart) only fills in while both PCs are off.
    if (remote == null || remote['id'] == me || remote['id'] == cloudId) return true;
    final at = DateTime.tryParse('${remote['at']}');
    if (at == null || now.difference(at) > takeOverAfter) return true; // the other PC stopped
    final meActive = myInput != null && now.difference(myInput) < activeWindow;
    if (!meActive) return false;
    final theirInput = DateTime.tryParse('${remote['activeAt']}');
    // Someone is at this PC: take over unless the other PC was in use at its last publish.
    return theirInput == null || at.difference(theirInput) >= activeWindow;
  }

  /// A JSON file of the branch (publisher.json, data.json), or null when there is none.
  Future<Map<String, dynamic>?> remoteJson(String file) async {
    try {
      return await _call('GET', '/contents/$file?ref=$branch', null, 'application/vnd.github.raw+json');
    } on HttpException catch (e) {
      if ('$e'.contains('→ 404')) return null;
      rethrow;
    } on FormatException {
      return null;
    }
  }

  Future<Map<String, dynamic>?> _remotePublisher() => remoteJson('publisher.json');

  /// The tree of the branch's current commit, so a publish can change only some files.
  Future<String> branchTree() async {
    final ref = await _call('GET', '/git/ref/heads/$branch');
    final commit = await _call('GET', '/git/commits/${(ref['object'] as Map)['sha']}');
    return (commit['tree'] as Map)['sha'] as String;
  }

  /// Publishes [files] (on top of [baseTree], when given) and asks Pages to rebuild.
  Future<void> pushFiles(Map<String, List<int>> files, {String? baseTree}) async {
    await _push(files, baseTree: baseTree);
    try {
      await _call('POST', '/pages/builds');
    } catch (_) {/* a build also starts by itself after each push */}
  }

  // ------------------------------------------------------------ cloud fill-in
  /// publisher.json id of the GitHub job that updates the news while both PCs are off.
  static const cloudId = 'cloud';

  /// The job publishes only when no PC has published for this long.
  static const pcQuietFor = Duration(minutes: 75);

  /// Ids of news items added by the job: far above the PCs' ids, from a hash of the link.
  static const cloudIdBase = 1000000000000;

  static int cloudArticleId(String url) =>
      cloudIdBase + (int.parse(_hash(url), radix: 16) & 0x3FFFFFFF);

  /// The page data of the last publish ([old]) with the news of the last 48 hours brought up
  /// to date from [news] (`buildNewsFeed()` of the job's own fresh database). Everything
  /// else (digest, assessments, threats, scenarios, calendar, reports) stays as the PC left
  /// it; `analysisAt` tells the page when that was.
  static Map<String, dynamic> mergeCloudNews(Map<String, dynamic> old, Map<String, dynamic> news, DateTime now) {
    final out = Map<String, dynamic>.from(old);
    final articles = Map<String, dynamic>.from(old['articles'] as Map? ?? const {});
    final cutoff = now.subtract(const Duration(hours: 48)).millisecondsSinceEpoch;
    final seen = <String>{};
    final items = <MapEntry<int, int>>[]; // id → published (ms)
    for (final id in (old['feed'] as List? ?? const []).cast<int>()) {
      final a = articles['$id'] as Map?;
      if (a == null || (a['pub'] as int? ?? 0) < cutoff) continue;
      seen.add('${a['url']}');
      items.add(MapEntry(id, a['pub'] as int));
    }
    final newArticles = news['articles'] as Map;
    for (final id in (news['feed'] as List).cast<int>()) {
      final a = newArticles['$id'] as Map?;
      if (a == null || !seen.add('${a['url']}')) continue;
      final cid = cloudArticleId('${a['url']}');
      articles['$cid'] = a;
      items.add(MapEntry(cid, a['pub'] as int));
    }
    items.sort((a, b) => b.value.compareTo(a.value));
    final feed = [for (final e in items.take(400)) e.key];
    // Items the job added earlier and no longer listed are dropped, so the file stays small.
    final keep = feed.toSet();
    articles.removeWhere((k, _) => (int.tryParse(k) ?? 0) >= cloudIdBase && !keep.contains(int.parse(k)));
    out['feed'] = feed;
    out['articles'] = articles;
    out['analysisAt'] = old['analysisAt'] ?? old['generatedAt'];
    out['generatedAt'] = now.toIso8601String();
    out['lastFetch'] = now.toIso8601String();
    return out;
  }

  /// Builds the snapshot and publishes it. [force]: publish even if nothing changed.
  Future<bool> publish({bool force = false}) async {
    if (busy) return false;
    if (!hasToken) {
      lastError = 'no_token';
      notifyListeners();
      return false;
    }
    busy = true;
    notifyListeners();
    try {
      final now = DateTime.now().toUtc();
      final myInput = lastInput();
      if (!force) {
        final remote = await _remotePublisher();
        final go = shouldPublish(
            remote: remote, me: publisherId, now: now, myInput: myInput, takeOverAfter: takeOverAfter);
        if (!go) {
          if (!standby) Log.info('mobile: the other PC is publishing the page; this PC waits');
          standby = true;
          lastError = null;
          return true;
        }
        if (standby) Log.info('mobile: this PC takes over publishing the page');
      }
      standby = false;

      final data = buildSnapshot();
      final reports = _latestReports();
      final hash = _hash(jsonEncode({...data, 'generatedAt': null}) + reports.keys.join() +
          reports.values.map((f) => f.file.lengthSync()).join(','));
      // Unchanged data is not sent again, but publisher.json must stay fresh so that the
      // other PC does not take over while this one is on.
      final heartbeatDue = _lastPush == null || now.difference(_lastPush!) > takeOverAfter ~/ 2;
      if (!force && hash == _lastHash && !heartbeatDue) {
        lastOk = now;
        lastError = null;
        return true;
      }
      data['reports'] = [
        for (final e in reports.entries) {...e.value.meta, 'file': e.key},
      ];

      final files = <String, List<int>>{
        'index.html': utf8.encode(await rootBundle.loadString('assets/mobile/index.html')),
        'manifest.webmanifest': utf8.encode(await rootBundle.loadString('assets/mobile/manifest.webmanifest')),
        // Country borders for the Map tab (tools/make_mobile_map.dart, from map/world.geojson).
        'world.json': utf8.encode(await rootBundle.loadString('assets/mobile/world.json')),
        'icon.png': (await rootBundle.load('assets/icon/lighthouse_crop_512.png')).buffer.asUint8List(),
        'directorate.png': (await rootBundle.load('assets/mobile/directorate.png')).buffer.asUint8List(),
        'moi.png': (await rootBundle.load('assets/mobile/moi.png')).buffer.asUint8List(),
        '.nojekyll': const [],
        'data.json': utf8.encode(jsonEncode(data)),
        'publisher.json': utf8.encode(jsonEncode({
          'id': publisherId,
          'at': now.toIso8601String(),
          'activeAt': myInput?.toIso8601String(),
        })),
        for (final e in reports.entries) e.key: e.value.file.readAsBytesSync(),
      };
      await _push(files);
      await _ensurePages();
      _lastHash = hash;
      _lastPush = now;
      lastOk = DateTime.now().toUtc();
      lastError = null;
      Log.info('mobile: published ${files.length} files to $repo@$branch');
      return true;
    } catch (e, s) {
      lastError = '$e';
      Log.error('mobile: publish failed', e, s);
      return false;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  // ------------------------------------------------------------------ GitHub
  Map<String, String> get _headers => {
        if (_token.isNotEmpty) 'Authorization': 'Bearer $_token',
        'Accept': 'application/vnd.github+json',
        'X-GitHub-Api-Version': '2022-11-28',
        'User-Agent': 'EventsLighthouse',
      };

  Future<Map<String, dynamic>> _call(String method, String path, [Object? body, String? accept]) async {
    final uri = Uri.parse('$api/repos/$repo$path');
    final req = http.Request(method, uri)..headers.addAll(_headers);
    if (accept != null) req.headers['Accept'] = accept;
    if (body != null) {
      req.headers['Content-Type'] = 'application/json';
      req.body = jsonEncode(body);
    }
    final res = await http.Response.fromStream(await req.send().timeout(const Duration(seconds: 60)));
    if (res.statusCode >= 300) {
      throw HttpException('GitHub $method $path → ${res.statusCode} ${_short(res.body)}');
    }
    return res.body.isEmpty ? {} : (jsonDecode(res.body) as Map<String, dynamic>);
  }

  static String _short(String s) => s.length > 200 ? s.substring(0, 200) : s;

  /// One commit with no parent, replacing the branch: the repository keeps no history of it.
  Future<void> _push(Map<String, List<int>> files, {String? baseTree}) async {
    final tree = <Map<String, String>>[];
    for (final e in files.entries) {
      final blob = await _call('POST', '/git/blobs', {'content': base64Encode(e.value), 'encoding': 'base64'});
      tree.add({'path': e.key, 'mode': '100644', 'type': 'blob', 'sha': blob['sha'] as String});
    }
    final t = await _call('POST', '/git/trees', {'tree': tree, 'base_tree': ?baseTree});
    final b = Dates.baghdadNow();
    final c = await _call('POST', '/git/commits', {
      'message': 'Mobile snapshot ${b.year}-${Dates.two(b.month)}-${Dates.two(b.day)} '
          '${Dates.two(b.hour)}:${Dates.two(b.minute)} Baghdad',
      'tree': t['sha'],
      'parents': <String>[],
    });
    try {
      await _call('PATCH', '/git/refs/heads/$branch', {'sha': c['sha'], 'force': true});
    } on HttpException catch (e) {
      if (!'$e'.contains('→ 422') && !'$e'.contains('→ 404')) rethrow;
      await _call('POST', '/git/refs', {'ref': 'refs/heads/$branch', 'sha': c['sha']});
    }
  }

  /// Turns on GitHub Pages for the branch the first time (needs Pages permission on the
  /// token; otherwise it is turned on once by hand in the repository settings).
  Future<void> _ensurePages() async {
    if (Settings.instance.get<bool>('mobilePagesOk')) {
      try {
        await _call('POST', '/pages/builds');
      } catch (_) {/* a build also starts by itself after each push */}
      return;
    }
    try {
      await _call('GET', '/pages');
      Settings.instance.set('mobilePagesOk', true);
    } on HttpException catch (e) {
      if (!'$e'.contains('→ 404')) {
        Log.warn('mobile: cannot read Pages settings', e);
        return;
      }
      try {
        await _call('POST', '/pages', {
          'source': {'branch': branch, 'path': '/'},
        });
        Settings.instance.set('mobilePagesOk', true);
        Log.info('mobile: GitHub Pages turned on for $branch');
      } catch (e2) {
        Log.warn('mobile: cannot turn on GitHub Pages (turn it on in the repository settings)', e2);
      }
    }
  }

  static String _hash(String s) {
    var h = 0xcbf29ce484222325;
    for (final c in utf8.encode(s)) {
      h = (h ^ c) * 0x100000001b3;
    }
    return h.toRadixString(16);
  }

  // --------------------------------------------------------------- snapshot
  static Database get _db => AppDatabase.instance.db;

  static List<String> _lines(Object? s) =>
      ((s as String?) ?? '').split('\n').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();

  /// The latest PDF of each kind (news, analysis) and language, for the latest report day.
  Map<String, _Report> _latestReports() {
    final out = <String, _Report>{};
    for (final r in ReportService.list(limit: 40)) {
      final pdf = r.pdf;
      if (pdf == null) continue;
      final name = 'reports/${r.kind}_${r.lang}.pdf';
      if (out.containsKey(name)) continue;
      final f = File(pdf);
      if (!f.existsSync()) continue;
      out[name] = _Report(f, {'day': r.day, 'kind': r.kind, 'lang': r.lang, 'created': r.created.toIso8601String()});
    }
    return out;
  }

  /// Everything the phone page shows, in both languages. Only what the app itself shows:
  /// hidden items, items outside the app's field and Iraqi domestic news are left out.
  Map<String, dynamic> buildSnapshot() {
    final today = AnalysisService.today();
    final day = AnalysisRepo.latestDay();
    final articleIds = <int>{};

    // News of the last 48 hours (translated ones, as on the ticker and home page). The page
    // is public, so when the app has an AI key only items the model has checked as within
    // the field are shown (scope 1, or 4 = put back by the staff); items still waiting for
    // that check (e.g. while the free daily quota is used up) appear once they pass it.
    final feed = _feedIds();
    articleIds.addAll(feed);

    // Countries and their latest assessment (last 7 days).
    final countries = <Map<String, dynamic>>[];
    for (final c in AnalysisRepo.countries()) {
      final m = <String, dynamic>{
        'id': c.id,
        'iso2': c.iso2,
        'ar': c.nameAr,
        'en': c.nameEn,
        'groups': c.groups.where((g) => g.isNotEmpty).toList(),
        'deep': c.level == 'deep',
      };
      final a = AnalysisRepo.latest(c.id);
      if (a != null && day != null && a.day.compareTo(_minusDays(today, 7)) >= 0) {
        final r = a.r;
        final refs = a.allRefs;
        articleIds.addAll(refs);
        m['a'] = {
          'day': a.day,
          'tension': a.tension,
          'trend': a.trend,
          'noDev': a.noDevelopments,
          'insufficient': a.insufficient,
          'articles': a.articleCount,
          'sources': a.sourceCount,
          'summary': {'ar': r['summary_ar'], 'en': r['summary_en']},
          'impact': {'ar': r['iraq_impact_ar'], 'en': r['iraq_impact_en']},
          'points': {'ar': _lines(r['points_ar']), 'en': _lines(r['points_en'])},
          'refs': refs,
          'topics': [
            for (final t in a.topics.take(6)) {'ar': t.titleAr, 'en': t.titleEn, 'sources': t.sources, 'ids': t.ids.take(6).toList()},
          ],
        };
        for (final t in a.topics.take(6)) {
          articleIds.addAll(t.ids.take(6));
        }
      }
      countries.add(m);
    }
    final isoById = {for (final c in countries) c['id'] as int: c['iso2'] as String};

    // Today's digest, as on the home page.
    Map<String, dynamic>? digest;
    if (day != null) {
      final top = AnalysisRepo.topDevelopments(day);
      for (final t in top) {
        articleIds.addAll(t.ids.take(6));
      }
      digest = {
        'day': day,
        'index': AnalysisRepo.threatIndex(day),
        'top': [
          for (final t in top)
            {'ar': t.titleAr, 'en': t.titleEn, 'sources': t.sources, 'iso2': t.country?.iso2, 'ids': t.ids.take(6).toList()},
        ],
        'changes': [
          for (final c in AnalysisRepo.changes(day).take(12))
            {'iso2': c.country.iso2, 'before': c.before, 'after': c.after, 'trend': c.trend},
        ],
      };
    }

    // Threats (not closed).
    final threats = <Map<String, dynamic>>[];
    for (final r in _db.select('''
SELECT * FROM threats WHERE hidden = 0 AND status <> 'closed'
ORDER BY CASE status WHEN 'active' THEN 0 ELSE 1 END,
         COALESCE(severity,0) * COALESCE(likelihood,0) DESC, last_day DESC LIMIT 80''')) {
      final refs = _ids('threat_refs', 'threat_id', r['id'] as int);
      articleIds.addAll(refs);
      threats.add({
        'category': r['category'],
        'status': r['status'],
        'title': {'ar': r['title_ar'], 'en': r['title_en']},
        'desc': {'ar': r['desc_ar'], 'en': r['desc_en']},
        'actor': {'ar': r['actor_ar'], 'en': r['actor_en']},
        'measures': {'ar': _lines(r['mitigation_ar']), 'en': _lines(r['mitigation_en'])},
        'severity': r['severity'],
        'likelihood': r['likelihood'],
        'first': r['first_day'],
        'last': r['last_day'],
        'iso2': isoById[r['country_id']],
        'sourceNote': r['origin'] == 'manual' ? r['source_note'] : null,
        'refs': refs,
      });
    }

    // Analysts' views of the last 14 days.
    final since14 = DateTime.now().toUtc().subtract(const Duration(days: 14)).millisecondsSinceEpoch;
    final analysts = <Map<String, dynamic>>[];
    for (final r in _db.select('''
SELECT v.*, a.published_at FROM analyst_views v JOIN articles a ON a.id = v.article_id
WHERE v.status = 1 AND v.hidden = 0 AND a.hidden = 0 AND a.published_at >= ?
ORDER BY a.published_at DESC LIMIT 80''', [since14])) {
      articleIds.add(r['article_id'] as int);
      analysts.add({
        'id': r['article_id'],
        'author': r['author'],
        'gist': {'ar': r['gist_ar'], 'en': r['gist_en']},
        'relevance': {'ar': r['relevance_ar'], 'en': r['relevance_en']},
        'relevant': r['relevant'] == 1,
      });
    }

    // Scenarios of the latest day.
    final scDay = _db.select('SELECT MAX(day) AS d FROM scenarios WHERE hidden = 0').first['d'] as String?;
    final scenarios = <Map<String, dynamic>>[];
    if (scDay != null) {
      final bySubject = <String, Map<String, dynamic>>{};
      for (final r in _db.select('SELECT * FROM scenarios WHERE day = ? AND hidden = 0 ORDER BY id', [scDay])) {
        final refs = _ids('scenario_refs', 'scenario_id', r['id'] as int);
        articleIds.addAll(refs);
        final s = bySubject.putIfAbsent(r['subject_ar'] as String, () => {
              'subject': {'ar': r['subject_ar'], 'en': r['subject_en']},
              'iso2': isoById[r['country_id']],
              'cases': <Map<String, dynamic>>[],
            });
        (s['cases'] as List).add({
          'kind': r['kind'],
          'probability': r['probability'],
          'narrative': {'ar': r['narrative_ar'], 'en': r['narrative_en']},
          'indicators': {'ar': _lines(r['indicators_ar']), 'en': _lines(r['indicators_en'])},
          'measures': {'ar': _lines(r['recommendations_ar']), 'en': _lines(r['recommendations_en'])},
          'refs': refs,
        });
      }
      const order = ['likely', 'worst', 'best'];
      for (final s in bySubject.values) {
        (s['cases'] as List).sort((a, b) => order.indexOf(a['kind'] as String).compareTo(order.indexOf(b['kind'] as String)));
        scenarios.add(s);
      }
    }

    // Calendar: the past week and the next 120 days.
    final calendar = <Map<String, dynamic>>[];
    for (final r in _db.select('''
SELECT * FROM calendar_events WHERE hidden = 0 AND event_date >= date(?, '-7 days') AND event_date <= date(?, '+120 days')
ORDER BY event_date, id''', [today, today])) {
      final refs = _ids('calendar_refs', 'event_id', r['id'] as int);
      articleIds.addAll(refs);
      calendar.add({
        'date': r['event_date'],
        'title': {'ar': r['title_ar'], 'en': r['title_en']},
        'category': r['category'],
        'iso2': isoById[r['country_id']],
        'sourceNote': r['origin'] == 'manual' ? r['source_note'] : null,
        'refs': refs,
      });
    }

    final groups = [for (final g in AnalysisRepo.groups()) {'code': g.code, 'ar': g.nameAr, 'en': g.nameEn}];

    return {
      'version': 1,
      'generatedAt': DateTime.now().toUtc().toIso8601String(),
      'lastFetch': NewsService.instance.lastSuccess?.toUtc().toIso8601String(),
      'today': today,
      'digest': digest,
      'feed': feed,
      'articles': _articles(articleIds, isoById),
      'groups': groups,
      // Map colours: the same rule as the desktop map (latest assessment of the last 2 days).
      'tension': AnalysisRepo.tensionByIso(),
      'iraq': () {
        final s = IraqStatusService.current();
        return {'level': s.level, 'at': s.at, 'reasons': s.reasons};
      }(),
      'countries': countries,
      'threats': threats,
      'analysts': analysts,
      'scenarioDay': scDay,
      'scenarios': scenarios,
      'calendar': calendar,
    };
  }

  static List<int> _feedIds() {
    final since = DateTime.now().toUtc().subtract(const Duration(hours: 48)).millisecondsSinceEpoch;
    final screened = AiClient.current().hasKey ? 1 : 0;
    return [
      for (final r in _db.select('''
SELECT a.id FROM articles a
WHERE a.hidden = 0 AND a.is_iraq_domestic = 0 AND (a.title_ar IS NOT NULL OR a.title_en IS NOT NULL)
  AND a.published_at >= ? AND (? = 0 OR a.scope IN (1, 4))
ORDER BY a.published_at DESC LIMIT 400''', [since, screened]))
        r['id'] as int,
    ];
  }

  /// Only the news of the last 48 hours, with their articles (for the GitHub job). No model
  /// checks these items, so only headlines that clearly carry a security or political word
  /// are kept ([Classifier.isClearlyInField]).
  Map<String, dynamic> buildNewsFeed() {
    final isoById = {for (final c in AnalysisRepo.countries()) c.id: c.iso2};
    final all = _feedIds();
    final articles = _articles(all.toSet(), isoById);
    final feed = [
      for (final id in all)
        if (Classifier.isClearlyInField('${((articles['$id'] as Map?)?['t'] as Map?)?['orig'] ?? ''}')) id,
    ];
    articles.removeWhere((k, _) => !feed.contains(int.parse(k)));
    return {'feed': feed, 'articles': articles};
  }

  static List<int> _ids(String table, String key, int id) =>
      _db.select('SELECT article_id FROM $table WHERE $key = ?', [id]).map((r) => r['article_id'] as int).toList();

  static String _minusDays(String day, int n) {
    final d = DateTime.parse(day).subtract(Duration(days: n));
    return '${d.year}-${Dates.two(d.month)}-${Dates.two(d.day)}';
  }

  /// Every article the page refers to: title, summary, source, link and date.
  static Map<String, dynamic> _articles(Set<int> ids, Map<int, String> isoById) {
    final out = <String, dynamic>{};
    final list = ids.toList();
    for (var i = 0; i < list.length; i += 500) {
      final chunk = list.sublist(i, (i + 500).clamp(0, list.length));
      final rows = _db.select('''
SELECT a.id, a.url, a.published_at, a.via_agency, a.is_breaking, a.lang_orig, a.title_orig, a.summary_orig,
       a.title_ar, a.title_en, a.summary_ar, a.summary_en, a.author,
       s.name_ar AS src_ar, s.name_en AS src_en, s.type AS src_type,
       (SELECT GROUP_CONCAT(country_id) FROM article_countries x WHERE x.article_id = a.id) AS cids
FROM articles a JOIN sources s ON s.id = a.source_id
WHERE a.id IN (${chunk.join(',')})''');
      for (final r in rows) {
        final orig = r['lang_orig'] as String;
        out['${r['id']}'] = {
          'url': r['url'],
          'pub': r['published_at'],
          't': {
            'ar': r['title_ar'] ?? (orig == 'ar' ? r['title_orig'] : null),
            'en': r['title_en'] ?? (orig == 'en' ? r['title_orig'] : null),
            'orig': r['title_orig'],
          },
          's': {
            'ar': r['summary_ar'] ?? (orig == 'ar' ? r['summary_orig'] : null),
            'en': r['summary_en'] ?? (orig == 'en' ? r['summary_orig'] : null),
          },
          'src': {'ar': r['src_ar'], 'en': r['src_en']},
          'type': r['src_type'],
          'agency': r['via_agency'],
          'breaking': r['is_breaking'] == 1,
          'author': r['author'],
          'c': [
            for (final id in ((r['cids'] as String?) ?? '').split(',').where((s) => s.isNotEmpty))
              ?isoById[int.parse(id)],
          ],
        };
      }
    }
    return out;
  }
}

class _Report {
  _Report(this.file, this.meta);
  final File file;
  final Map<String, dynamic> meta;
}
