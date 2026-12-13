import 'dart:convert';
import 'dart:io';

import 'package:events_lighthouse/core/paths.dart';
import 'package:events_lighthouse/core/settings.dart';
import 'package:events_lighthouse/data/database.dart';
import 'package:events_lighthouse/services/mobile_publish_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// Publishes to a fake GitHub API and checks the calls: blobs, one tree, one commit with
/// no parent, the branch created (then force-updated on the next run), Pages turned on.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null; // the fake GitHub below is a real local server

  test('publish to GitHub', () async {
    AppPaths.init();
    final dbf = File(AppPaths.database);
    if (dbf.existsSync()) dbf.deleteSync();
    Settings.instance.load();
    Settings.instance.set('mobilePagesOk', false);
    Settings.instance.setSecret('githubToken', 'test-token');
    AppDatabase.open();

    final calls = <String>[];
    final blobs = <String, String>{}; // sha → content
    var branchExists = false, pagesOn = false;
    Map<String, dynamic>? lastTree, lastCommit;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      final body = await utf8.decoder.bind(req).join();
      final path = req.uri.path.replaceFirst('/repos/wamirak80-cmd/Events-Lighthouse', '');
      calls.add('${req.method} $path');
      expect(req.headers.value('authorization'), 'Bearer test-token');
      var status = 201;
      Object out = {};
      if (path == '/git/blobs') {
        final m = jsonDecode(body) as Map;
        final sha = 'b${blobs.length}';
        blobs[sha] = utf8.decode(base64Decode(m['content'] as String), allowMalformed: true);
        out = {'sha': sha};
      } else if (path == '/git/trees') {
        lastTree = jsonDecode(body) as Map<String, dynamic>;
        out = {'sha': 't1'};
      } else if (path == '/git/commits') {
        lastCommit = jsonDecode(body) as Map<String, dynamic>;
        out = {'sha': 'c1'};
      } else if (path == '/git/refs/heads/mobile' && req.method == 'PATCH') {
        status = branchExists ? 200 : 422;
        out = branchExists ? {} : {'message': 'Reference does not exist'};
      } else if (path == '/git/refs') {
        branchExists = true;
      } else if (path == '/pages' && req.method == 'GET') {
        status = pagesOn ? 200 : 404;
      } else if (path == '/pages' && req.method == 'POST') {
        pagesOn = true;
      } else if (path == '/pages/builds') {
        status = 201;
      } else {
        status = 404;
      }
      req.response
        ..statusCode = status
        ..headers.contentType = ContentType.json
        ..write(jsonEncode(out));
      await req.response.close();
    });
    MobilePublishService.api = 'http://127.0.0.1:${server.port}';

    final svc = MobilePublishService.instance;
    expect(await svc.publish(force: true), isTrue, reason: svc.lastError);
    expect(calls.where((c) => c == 'POST /git/blobs').length, greaterThanOrEqualTo(5));
    expect(calls, containsAllInOrder(['POST /git/trees', 'POST /git/commits', 'PATCH /git/refs/heads/mobile', 'POST /git/refs', 'GET /pages', 'POST /pages']));
    expect(lastCommit!['parents'], isEmpty);
    final paths = [for (final e in lastTree!['tree'] as List) e['path']];
    expect(paths, containsAll(['index.html', 'manifest.webmanifest', 'icon.png', 'directorate.png', 'moi.png', '.nojekyll', 'data.json', 'world.json', 'publisher.json']));
    final pubSha = (lastTree!['tree'] as List).firstWhere((e) => e['path'] == 'publisher.json')['sha'];
    final pub = jsonDecode(blobs[pubSha]!) as Map;
    expect(pub['id'], svc.publisherId);
    expect(pub.keys, containsAll(['id', 'at', 'activeAt']));
    // The map file: every territory has a code and rings; Israel has no colour of its own (neutral land in the page).
    final worldSha = (lastTree!['tree'] as List).firstWhere((e) => e['path'] == 'world.json')['sha'];
    final world = jsonDecode(blobs[worldSha]!) as Map;
    final isos = [for (final f in world['f'] as List) f[0]];
    expect(isos, containsAll(['IQ', 'IR', 'TR', 'SY', 'SA', 'JO', 'KW']));
    expect(isos, isNot(contains('AQ')));
    final dataSha = (lastTree!['tree'] as List).firstWhere((e) => e['path'] == 'data.json')['sha'];
    expect((jsonDecode(blobs[dataSha]!) as Map)['version'], 1);
    final html = (lastTree!['tree'] as List).firstWhere((e) => e['path'] == 'index.html')['sha'];
    expect(blobs[html], contains('فنار الأحداث'));
    expect(Settings.instance.get<bool>('mobilePagesOk'), isTrue);

    // Second run: the branch exists and is force-updated; Pages is already on (a build is asked for).
    calls.clear();
    expect(await svc.publish(force: true), isTrue, reason: svc.lastError);
    expect(calls, contains('PATCH /git/refs/heads/mobile'));
    expect(calls, isNot(contains('POST /git/refs')));
    expect(calls, contains('POST /pages/builds'));

    // Unchanged data without force: only publisher.json is read, nothing is sent.
    calls.clear();
    expect(await svc.publish(), isTrue);
    expect(calls, ['GET /contents/publisher.json']);

    Settings.instance.setSecret('githubToken', '');
    await server.close(force: true);
  });

  test('two PCs share the page: who publishes', () {
    final now = DateTime.utc(2026, 12, 7, 18);
    const after = Duration(minutes: 65);
    Map<String, dynamic> other({required int minutesAgo, int? activeMinutesBefore}) => {
          'id': 'other',
          'at': now.subtract(Duration(minutes: minutesAgo)).toIso8601String(),
          'activeAt': activeMinutesBefore == null
              ? null
              : now.subtract(Duration(minutes: minutesAgo + activeMinutesBefore)).toIso8601String(),
        };
    bool go(Map<String, dynamic>? remote, {int? myIdleMinutes}) => MobilePublishService.shouldPublish(
          remote: remote,
          me: 'me',
          now: now,
          myInput: myIdleMinutes == null ? null : now.subtract(Duration(minutes: myIdleMinutes)),
          takeOverAfter: after,
        );

    // Nobody published yet, or this PC published last: publish.
    expect(go(null), isTrue);
    expect(go({'id': 'me', 'at': now.toIso8601String()}), isTrue);
    // The other PC is publishing and nobody uses this one: wait.
    expect(go(other(minutesAgo: 10, activeMinutesBefore: 120), myIdleMinutes: 90), isFalse);
    expect(go(other(minutesAgo: 10)), isFalse);
    // The other PC stopped publishing: take over.
    expect(go(other(minutesAgo: 70, activeMinutesBefore: 0)), isTrue);
    // Someone uses this PC and nobody used the other one: take over.
    expect(go(other(minutesAgo: 10, activeMinutesBefore: 120), myIdleMinutes: 2), isTrue);
    expect(go(other(minutesAgo: 10), myIdleMinutes: 2), isTrue);
    // Both PCs in use: the one publishing keeps the page (no back and forth).
    expect(go(other(minutesAgo: 10, activeMinutesBefore: 1), myIdleMinutes: 2), isFalse);
    // The GitHub job published last: any PC takes over at once.
    expect(go({'id': MobilePublishService.cloudId, 'at': now.toIso8601String()}), isTrue);
  });

  test('GitHub job: news merged into the last page data', () {
    final now = DateTime.utc(2026, 12, 12, 9);
    int ago(int h) => now.subtract(Duration(hours: h)).millisecondsSinceEpoch;
    final old = {
      'generatedAt': '2026-12-11T15:00:00.000Z',
      'feed': [10, 11, 12],
      'articles': {
        '10': {'url': 'https://a/1', 'pub': ago(20)},
        '11': {'url': 'https://a/2', 'pub': ago(60)}, // older than 48 h: leaves the list
        '12': {'url': 'https://a/3', 'pub': ago(30)},
        '7': {'url': 'https://a/ref', 'pub': ago(100)}, // cited by an assessment: kept
      },
      'threats': ['kept'],
    };
    final news = {
      'feed': [1, 2],
      'articles': {
        '1': {'url': 'https://b/new', 'pub': ago(1)},
        '2': {'url': 'https://a/1', 'pub': ago(20)}, // already listed: not twice
      },
    };
    final m = MobilePublishService.mergeCloudNews(old, news, now);
    final cid = MobilePublishService.cloudArticleId('https://b/new');
    expect(m['feed'], [cid, 10, 12]);
    expect((m['articles'] as Map).keys, containsAll(['7', '10', '12', '$cid']));
    expect(m['threats'], ['kept']);
    expect(m['analysisAt'], '2026-12-11T15:00:00.000Z');
    expect(m['generatedAt'], now.toIso8601String());

    // Next run: the earlier cloud item stays (same id), its analysis time is kept.
    final m2 = MobilePublishService.mergeCloudNews(m, {'feed': <int>[], 'articles': {}}, now.add(const Duration(minutes: 30)));
    expect(m2['feed'], [cid, 10, 12]);
    expect(m2['analysisAt'], '2026-12-11T15:00:00.000Z');
  });
}
