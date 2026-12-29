import 'dart:convert';
import 'dart:io';

import 'package:events_lighthouse/core/paths.dart';
import 'package:events_lighthouse/core/settings.dart';
import 'package:events_lighthouse/data/database.dart';
import 'package:events_lighthouse/services/ai/analysis_service.dart';
import 'package:events_lighthouse/services/ai/iraq_status_service.dart';
import 'package:events_lighthouse/services/mobile_publish_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// Builds a fresh database with sample rows and checks the mobile snapshot.
/// Writes the snapshot to MOBILE_SNAPSHOT_OUT when set (used to preview the phone page).
void main() {
  test('mobile snapshot', () {
    AppPaths.init();
    final db = File(AppPaths.database);
    if (db.existsSync()) db.deleteSync();
    Settings.instance.load();
    final d = AppDatabase.open().db;
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    final today = AnalysisService.today();
    final src = d.select('SELECT id FROM sources ORDER BY id LIMIT 1').first['id'] as int;
    final tt = d.select("SELECT id FROM sources WHERE type = 'think_tank' LIMIT 1");
    final iran = d.select("SELECT id FROM countries WHERE iso2 = 'IR'").first['id'] as int;
    final tr = d.select("SELECT id FROM countries WHERE iso2 = 'TR'").first['id'] as int;
    for (var i = 1; i <= 30; i++) {
      final think = i % 6 == 0 && tt.isNotEmpty;
      d.execute('''INSERT INTO articles (source_id, url, published_at, fetched_at, lang_orig, title_orig, summary_orig,
        title_ar, title_en, summary_ar, summary_en, is_breaking, translated) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,1)''', [
        think ? tt.first['id'] : src, 'https://example.org/n$i', now - i * 1800000, now, 'en',
        'Headline number $i about regional security', 'Summary $i in English.',
        'عنوان الخبر رقم $i عن الأمن الإقليمي والتطورات على الحدود', 'Headline number $i about regional security',
        'ملخص الخبر رقم $i بإيجاز.', 'Summary $i in English.', i == 1 ? 1 : 0,
      ]);
      d.execute('INSERT INTO article_countries VALUES (?, ?)', [d.lastInsertRowId, i.isEven ? iran : tr]);
    }
    d.execute('''INSERT INTO country_assessments (country_id, day, depth, article_count, source_count, tension, trend,
      summary_ar, summary_en, iraq_impact_ar, iraq_impact_en, points_ar, points_en) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)''',
        [iran, today, 'deep', 8, 5, 4, 'escalation', 'خلاصة تقييم إيران لهذا اليوم.', 'Iran summary today.',
          'انعكاس محتمل على الحدود الشرقية.', 'Possible effect on the eastern border.', 'نقطة أولى\nنقطة ثانية', 'Point one\nPoint two']);
    final aid = d.lastInsertRowId;
    d.execute('INSERT INTO assessment_refs VALUES (?, 2, 0), (?, 4, 1)', [aid, aid]);
    d.execute('''INSERT INTO assessment_topics (assessment_id, title_ar, title_en, source_count, article_count, article_ids)
      VALUES (?, 'موضوع المحادثات النووية', 'Nuclear talks', 5, 3, '2,4,6')''', [aid]);
    d.execute('''INSERT INTO country_assessments (country_id, day, depth, article_count, source_count, tension, trend,
      summary_ar, summary_en) VALUES (?,?,?,?,?,?,?,?,?)''', [tr, today, 'deep', 4, 3, 2, 'stable', 'تركيا: وضع مستقر.', 'Turkey: stable.']);
    d.execute('''INSERT INTO threats (category, title_ar, title_en, desc_ar, mitigation_ar, country_id, severity, likelihood, first_day, last_day)
      VALUES ('border', 'تسلل عبر الحدود', 'Border infiltration', 'وصف التهديد.', 'تعزيز المنافذ\nتبادل المعلومات', ?, 4, 3, ?, ?)''', [iran, today, today]);
    d.execute('INSERT INTO threat_refs VALUES (?, 3, ?)', [d.lastInsertRowId, today]);
    d.execute('''INSERT INTO scenarios (day, subject_ar, subject_en, country_id, kind, probability, narrative_ar, narrative_en,
      indicators_ar, recommendations_ar) VALUES (?, 'الملف النووي', 'Nuclear file', ?, 'worst', 20, 'سرد الأسوأ', 'Worst', 'مؤشر', 'إجراء')''', [today, iran]);
    d.execute('''INSERT INTO scenarios (day, subject_ar, subject_en, country_id, kind, probability, narrative_ar, narrative_en)
      VALUES (?, 'الملف النووي', 'Nuclear file', ?, 'likely', 60, 'سرد المرجّح', 'Likely')''', [today, iran]);
    d.execute('''INSERT INTO calendar_events (event_date, title_ar, title_en, category, country_id) VALUES (date(?, '+5 days'), 'قمة إقليمية', 'Regional summit', 'summit', ?)''', [today, tr]);
    d.execute('INSERT INTO analyst_views (article_id, author, gist_ar, gist_en, relevance_ar, relevant) VALUES (6, NULL, ?, ?, ?, 1)',
        ['خلاصة رأي المحلل.', 'Analyst gist.', 'صلة الرأي بالعراق.']);

    Settings.instance.set('iraqStatus', jsonEncode({'level': 4, 'at': DateTime.now().toUtc().toIso8601String(), 'reasons': [{'ar': 'سبب', 'en': 'Reason', 'day': today}], 'maxId': 1}));
    final s = MobilePublishService.instance.buildSnapshot();
    final json = jsonEncode(s);
    expect((s['feed'] as List).length, 30);
    expect((s['countries'] as List).any((c) => c['iso2'] == 'IL'), isFalse);
    final ir = (s['countries'] as List).firstWhere((c) => c['iso2'] == 'IR');
    expect(ir['a']['tension'], 4);
    expect((ir['a']['points']['ar'] as List).length, 2);
    expect((s['threats'] as List).length, 1);
    // Every state of the world is followed (Israel is never listed, Iraq has its own status).
    expect((s['countries'] as List).length, 194);
    expect((s['countries'] as List).any((c) => c['iso2'] == 'IL' || c['iso2'] == 'IQ'), false);
    // Iraq's status is the last judgement of the news, and lapses after 24 hours.
    expect((s['iraq'] as Map)['level'], 4);
    expect(((s['iraq'] as Map)['reasons'] as List).length, 1);
    Settings.instance.set('iraqStatus', jsonEncode({'level': 5, 'at': DateTime.now().toUtc().subtract(const Duration(hours: 25)).toIso8601String(), 'reasons': [], 'maxId': 1}));
    expect(IraqStatusService.current().level, isNull);
    Settings.instance.set('iraqStatus', '');
    expect((s['scenarios'] as List).first['cases'].first['kind'], 'likely');
    expect((s['digest'] as Map)['index'], isNotNull);
    expect((s['articles'] as Map).containsKey('3'), isTrue);
    // Map colours follow the desktop map rule.
    expect((s['tension'] as Map)['IR'], 4);
    expect((s['tension'] as Map)['TR'], 2);
    expect((s['tension'] as Map).containsKey('IL'), isFalse);
    final out = Platform.environment['MOBILE_SNAPSHOT_OUT'];
    if (out != null) File(out).writeAsStringSync(json);
    // ignore: avoid_print
    print('snapshot: ${json.length} bytes, ${(s['countries'] as List).length} countries');
  });
}
