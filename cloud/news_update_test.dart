import 'dart:convert';
import 'dart:io';

import 'package:events_lighthouse/core/paths.dart';
import 'package:events_lighthouse/core/settings.dart';
import 'package:events_lighthouse/data/database.dart';
import 'package:events_lighthouse/services/mobile_publish_service.dart';
import 'package:events_lighthouse/services/news_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// Run by GitHub every 30 minutes (.github/workflows/mobile-news.yml), not by `flutter test`:
///   flutter test cloud/news_update_test.dart
///
/// When neither PC has published the phone page for [MobilePublishService.pcQuietFor]
/// (both are off, e.g. at the weekend), this fetches the news with the app's own sources
/// and topic rules into a fresh database and brings the page's news list up to date.
/// The rest of the page (digest, assessments, threats, scenarios, calendar, reports) stays
/// as the PC left it. There is no AI key here: no translation and no model check; only the
/// rules screen the items. A PC that comes back on takes the page over at once.
///
/// GITHUB_TOKEN: the workflow's own token (contents and pages: write).
/// CLOUD_OUT: write the new data.json to this file instead of publishing (local trial).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null; // real network

  test('cloud news update', () async {
    final env = Platform.environment;
    final out = env['CLOUD_OUT'];
    AppPaths.init();
    final dbf = File(AppPaths.database);
    if (dbf.existsSync()) dbf.deleteSync();
    Settings.instance.load();
    Settings.instance.set('mobileRepo', env['GITHUB_REPOSITORY'] ?? 'wamirak80-cmd/Events-Lighthouse');
    Settings.instance.setSecret('githubToken', env['GITHUB_TOKEN'] ?? '');
    AppDatabase.open();

    final svc = MobilePublishService.instance;
    final now = DateTime.now().toUtc();
    final pub = await svc.remoteJson('publisher.json');
    if (pub != null && pub['id'] != MobilePublishService.cloudId && out == null) {
      final at = DateTime.tryParse('${pub['at']}');
      if (at != null && now.difference(at) < MobilePublishService.pcQuietFor) {
        stdout.writeln('cloud: a PC published at $at; nothing to do');
        return;
      }
    }
    final old = await svc.remoteJson('data.json');
    if (old == null) {
      stdout.writeln('cloud: no page yet; nothing to do');
      return;
    }

    await NewsService.instance.fetchAll();
    final news = svc.buildNewsFeed();
    final data = MobilePublishService.mergeCloudNews(old, news, now);
    stdout.writeln('cloud: ${(news['feed'] as List).length} items fetched, feed now ${(data['feed'] as List).length}');
    expect((data['feed'] as List), isNotEmpty);

    if (out != null) {
      File(out).writeAsStringSync(jsonEncode(data));
      stdout.writeln('cloud: written to $out');
      return;
    }
    await svc.pushFiles({
      'data.json': utf8.encode(jsonEncode(data)),
      'publisher.json': utf8.encode(jsonEncode({'id': MobilePublishService.cloudId, 'at': now.toIso8601String()})),
    }, baseTree: await svc.branchTree());
    stdout.writeln('cloud: published');
  }, timeout: const Timeout(Duration(minutes: 15)));
}
