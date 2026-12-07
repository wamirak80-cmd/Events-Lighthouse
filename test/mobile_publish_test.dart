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
    expect(paths, containsAll(['index.html', 'manifest.webmanifest', 'icon.png', '.nojekyll', 'data.json', 'world.json']));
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

    // Unchanged data without force: nothing is sent.
    calls.clear();
    expect(await svc.publish(), isTrue);
    expect(calls, isEmpty);

    Settings.instance.setSecret('githubToken', '');
    await server.close(force: true);
  });
}
