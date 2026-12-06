import 'package:sqlite3/sqlite3.dart';

/// Rule-based tagging done at fetch time (no AI needed):
/// countries mentioned, Iraqi domestic news, breaking news, agency credit,
/// off-topic sections and blocked (Israeli) domains.
class Classifier {
  Classifier(Database db) {
    final cols = db.select('PRAGMA table_info(countries)').map((r) => r['name']).toSet();
    final hasMatch = cols.contains('match_name_ar');
    final sql = hasMatch
        ? 'SELECT id, name_ar, name_en, keywords_ar, keywords_en, match_name_ar, match_name_en FROM countries WHERE enabled = 1'
        : 'SELECT id, name_ar, name_en, keywords_ar, keywords_en, 1 AS match_name_ar, 1 AS match_name_en FROM countries WHERE enabled = 1';
    for (final r in db.select(sql)) {
      // Ambiguous bare names (e.g. «مالي» = financial) are matched through keywords only.
      final ar = [if (r['match_name_ar'] == 1) r['name_ar'] as String, ...(r['keywords_ar'] as String).split('|')]
          .where((k) => k.trim().isNotEmpty)
          .toList();
      final en = [if (r['match_name_en'] == 1) r['name_en'] as String, ...(r['keywords_en'] as String).split('|')]
          .where((k) => k.trim().isNotEmpty)
          .toList();
      // One combined pattern per language and letter case: far fewer regex passes per item.
      final enExact = en.where(_isExactCase).toList(), enLoose = en.where((k) => !_isExactCase(k)).toList();
      _countries.add(_CountryMatcher(r['id'] as int, [
        if (ar.isNotEmpty) _arPatternAny(ar),
        if (enExact.isNotEmpty) _enPatternAny(enExact, caseSensitive: true),
        if (enLoose.isNotEmpty) _enPatternAny(enLoose, caseSensitive: false),
      ]));
    }
    _blocked = db.select('SELECT domain FROM blocked_domains').map((r) => r['domain'] as String).toSet();
  }

  final _countries = <_CountryMatcher>[];
  late final Set<String> _blocked;

  // -------------------------------------------------------------- patterns
  static String normalizeAr(String s) => s
      .replaceAll(RegExp('[ً-ْـ]'), '') // diacritics, tatweel
      .replaceAll(RegExp('[أإآ]'), 'ا')
      .replaceAll('ى', 'ي');

  static RegExp _arPattern(String keyword) {
    final k = RegExp.escape(normalizeAr(keyword.trim()));
    // Optional attached prefixes (و ف ب ل ك + ال) and adjective/plural endings.
    return RegExp('(?:^|[^\\p{L}])(?:[وفبلك])?(?:ال)?$k(?:ي|ية|يه|يون|يين|ين|يا|ان)?(?=\$|[^\\p{L}])',
        unicode: true);
  }

  static RegExp _arPatternAny(List<String> keywords) {
    final alt = keywords.map((k) => RegExp.escape(normalizeAr(k.trim()))).join('|');
    return RegExp('(?:^|[^\\p{L}])(?:[وفبلك])?(?:ال)?(?:$alt)(?:ي|ية|يه|يون|يين|ين|يا|ان)?(?=\$|[^\\p{L}])',
        unicode: true);
  }

  static bool _isExactCase(String k) {
    final t = k.trim();
    return t.length <= 4 && t == t.toUpperCase();
  }

  static RegExp _enPatternAny(List<String> keywords, {required bool caseSensitive}) {
    final alt = keywords.map((k) => RegExp.escape(k.trim())).join('|');
    return RegExp('(?<![\\p{L}.])(?:$alt)(?![\\p{L}])', caseSensitive: caseSensitive, unicode: true);
  }

  static RegExp _enPattern(String keyword) {
    final k = keyword.trim();
    final exact = k.length <= 4 && k == k.toUpperCase(); // UK, UAE, USA, U.S.
    return RegExp('(?<![\\p{L}.])${RegExp.escape(k)}(?![\\p{L}])', caseSensitive: exact, unicode: true);
  }

  static final _iraq = [
    for (final k in ['العراق', 'عراقي', 'بغداد', 'البصرة', 'أربيل', 'الموصل', 'كركوك', 'النجف', 'كربلاء',
      'الأنبار', 'السليمانية', 'ديالى', 'نينوى', 'إقليم كردستان'])
      _arPattern(k),
    for (final k in ['Iraq', 'Iraqi', 'Iraqis', 'Baghdad', 'Basra', 'Erbil', 'Mosul', 'Kirkuk', 'Najaf',
      'Karbala', 'Anbar', 'Sulaymaniyah', 'Kurdistan Region'])
      _enPattern(k),
  ];

  // International bodies: news about Iraq with these is not purely domestic.
  static final _international = [
    for (final k in ['الأمم المتحدة', 'مجلس الأمن', 'الناتو', 'حلف شمال الأطلسي', 'الاتحاد الأوروبي',
      'الجامعة العربية', 'الإنتربول', 'الوكالة الدولية للطاقة الذرية', 'التحالف الدولي'])
      _arPattern(k),
    for (final k in ['United Nations', 'UN', 'Security Council', 'NATO', 'EU', 'European Union',
      'Arab League', 'Interpol', 'IAEA', 'coalition'])
      _enPattern(k),
  ];

  // Only an explicit marker at the start of the headline ("عاجل:", "Breaking:", "Breaking news -"),
  // not the words used inside a sentence ("تحرك عاجل", "urgent threat").
  static final _breaking = RegExp(r'^\s*[\[(]?\s*(عاجل|breaking(\s+news)?|urgent)\s*[\])]?\s*[:|\-–—]',
      caseSensitive: false);

  static final _agencies = <String, RegExp>{
    'reuters': RegExp(r'\(Reuters\)|Reuters reported|told Reuters|- Reuters|\(رويترز\)|وكالة رويترز|لرويترز|ذكرت رويترز|أفادت رويترز',
        caseSensitive: false),
    'afp': RegExp(r'\(AFP\)|AFP reported|told AFP|- AFP|\(أ ف ب\)|\(ا ف ب\)|وكالة فرانس برس|لفرانس برس|لوكالة فرانس برس'),
    'ap': RegExp(r'\(AP\)|Associated Press|- AP\b|\(أ ب\)|أسوشيتد برس|أسوشييتد برس'),
  };

  static final _offTopicPath = RegExp(
      r'/(sport|sports|football|soccer|lifestyle|culture|entertainment|celebrity|fashion|travel|food|tv-radio|music|film|'
      r'رياضة|منوعات|فن|فنون|ثقافة|سياحة|صحة-وعلوم|مشاهير)(/|$)',
      caseSensitive: false);

  // ------------------------------------------------------------------ api
  static bool isBreakingTitle(String title) => _breaking.hasMatch(title);

  bool isBlockedUrl(String url) {
    final host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
    if (host.isEmpty) return false;
    if (host.endsWith('.il')) return true;
    return _blocked.any((d) => host == d || host.endsWith('.$d'));
  }

  bool isOffTopic(String url) => _offTopicPath.hasMatch(Uri.decodeFull(Uri.tryParse(url)?.path ?? ''));

  ArticleTags tag(String title, String? summary) {
    final text = '$title ${summary ?? ''}';
    final norm = normalizeAr(text);
    final countries = <int>{};
    for (final c in _countries) {
      if (c.patterns.any((p) => p.hasMatch(norm))) countries.add(c.id);
    }
    final iraq = _iraq.any((p) => p.hasMatch(norm));
    final intl = _international.any((p) => p.hasMatch(norm));
    String? agency;
    for (final e in _agencies.entries) {
      if (e.value.hasMatch(text)) {
        agency = e.key;
        break;
      }
    }
    return ArticleTags(
      countryIds: countries,
      mentionsIraq: iraq,
      iraqDomestic: iraq && countries.isEmpty && !intl,
      breaking: _breaking.hasMatch(title),
      agency: agency,
    );
  }
}

class _CountryMatcher {
  _CountryMatcher(this.id, this.patterns);
  final int id;
  final List<RegExp> patterns;
}

class ArticleTags {
  ArticleTags({
    required this.countryIds,
    required this.mentionsIraq,
    required this.iraqDomestic,
    required this.breaking,
    required this.agency,
  });

  final Set<int> countryIds;
  final bool mentionsIraq;
  final bool iraqDomestic;
  final bool breaking;
  final String? agency;
}
