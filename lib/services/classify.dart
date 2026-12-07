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
      r'/(sport|sports|football|soccer|motorsport|formula1|tennis|golf|cricket|rugby|'
      r'lifestyle|lifeandstyle|life-style|style|beauty|culture|entertainment|celebrity|fashion|travel|food|food-and-drink|recipes|'
      r'tv-radio|music|film|games|gaming|puzzles|crosswords|horoscopes|obituaries|varieties|podcast|podcasts|'
      r'رياضة|منوعات|فن|فنون|ثقافة|سياحة|صحة-وعلوم|مشاهير|لايف-ستايل|سيارات)(/|$)',
      caseSensitive: false);

  // ------------------------------------------------------ topic screening
  // The app follows international politics, security, wars and agreements, and how they bear
  // on the region and on Iraq. Headlines plainly outside that field are stored but hidden:
  // sports, entertainment and lifestyle — unless the same headline carries a security or
  // political word («هجوم قرب ملعب» stays) — and family crime, always. Words with a common
  // political sense («منتخب», «لاعب», «الدوري» alone, «قمة», «الهلال», "Arsenal") are left out.

  /// Arabic words with their attached prefixes (و ف ب ل ك ال لل) and common endings.
  static RegExp _arWords(List<String> words) {
    final alt = words.map((k) => RegExp.escape(normalizeAr(k.trim()))).join('|');
    return RegExp(
        '(?:^|[^\\p{L}])(?:[وف]?(?:[بلك]?ال|لل|[بلك]))?(?:$alt)(?:ي|ية|يه|يون|يين|ين|يا|ان|ة|ه)?(?=\$|[^\\p{L}])',
        unicode: true);
  }

  static final _offAr = [
    _arWords([
      // sports
      'دوري الإسباني', 'دوري السعودي', 'دوري الألماني', 'دوري الإنجليزي', 'دوري الإنكليزي', 'دوري الإيطالي',
      'دوري الفرنسي', 'دوري المصري', 'دوري القطري', 'دوري الإماراتي', 'دوري الممتاز', 'دوري روشن', 'دوري أبطال',
      'أبطال أفريقيا', 'أبطال أوروبا', 'أبطال آسيا', 'بوندسليغا', 'بريميرليغ', 'بريمرليغ', 'لا ليغا', 'ليغا',
      'كالتشيو', 'ميركاتو', 'كأس ملك إسبانيا', 'كأس العالم للأندية', 'كأس السوبر', 'كأس الخليج', 'كأس أمم',
      'كأس آسيا', 'كأس أفريقيا', 'مونديال', 'فورمولا', 'رالي', 'غولف', 'جولف', 'تنس', 'كرة القدم', 'كرة السلة',
      'كرة اليد', 'كرة الطائرة', 'كرة المضرب', 'ريشة الطائرة', 'ملاكمة', 'ألعاب القوى', 'أولمبي', 'أولمبياد',
      'رياضة', 'رياضي', 'مباراة', 'مباريات', 'يلاعب', 'بطولة العالم', 'جماهير يونايتد', 'ركلة جزاء', 'ركلات الترجيح', 'ريمونتادا', 'هاتريك',
      // clubs and players
      'برشلونة', 'ريال مدريد', 'مانشستر سيتي', 'مانشستر يونايتد', 'مان يونايتد', 'مان سيتي', 'ليفربول', 'تشيلسي',
      'أرسنال', 'توتنهام', 'بايرن ميونخ', 'دورتموند', 'ليفركوزن', 'يوفنتوس', 'إنتر ميلان', 'سان جيرمان', 'زمالك',
      'بيراميدز', 'فلامنغو', 'ميسي', 'رونالدو', 'هالاند', 'مبابي', 'نيمار', 'فيرستابن', 'محمد صلاح', 'فيحاء',
      // entertainment and lifestyle
      'مسلسل درامي', 'مسلسل تلفزيوني', 'مسلسلات رمضان', 'دراما رمضان', 'دراما تلفزيونية', 'نتفليكس', 'هوليوود', 'أوسكار', 'غرامي', 'جرامي', 'غنائي', 'ألبوم', 'مطرب', 'أزياء', 'موضة',
      'مكياج', 'حمية غذائية', 'حظك اليوم', 'يانصيب', 'أطباق', 'مذاق', 'سينمائي', 'قطتها', 'قطته',
      'كلبها', 'كلبه',
      // beauty, health tips and everyday curiosities (2026-12-07: «لماذا تختلف رائحة العطر…»)
      'عطر', 'عطور', 'العطر', 'رائحة العطر', 'مستحضرات التجميل', 'تجميل', 'بشرتك', 'البشرة', 'شعرك', 'تساقط الشعر',
      'رشاقة', 'إنقاص الوزن', 'خسارة الوزن', 'سعرات حرارية', 'وصفات طبخ', 'حلويات', 'نصائح صحية',
      'فوائد صحية', 'نوم أفضل', 'الأرق', 'أبراج', 'برجك',
    ]),
    RegExp('جائزة\\s+\\S+(?:\\s+\\S+)?\\s+الكبري', unicode: true), // grand prix (normalized ى → ي)
  ];

  static final _offEn = _enPatternAny([
    // sports
    'Premier League', 'Champions League', 'Europa League', 'Conference League', 'La Liga', 'Serie A', 'Bundesliga',
    'Ligue 1', 'FA Cup', 'Copa del Rey', 'World Cup', 'Super Bowl', 'NBA', 'NFL', 'NHL', 'MLB', 'NCAA',
    'Formula One', 'Formula 1', 'F1', 'MotoGP', 'Grand Prix', 'Wimbledon', 'Australian Open', 'French Open',
    'Ryder Cup', 'Tour de France', "Ballon d'Or", 'Olympics', 'Olympic Games', 'Paralympics', 'footballer',
    'footballers', 'striker', 'midfielder', 'goalkeeper', 'tennis', 'golf', 'golfer', 'cricket', 'rugby', 'snooker',
    'boxing', 'boxer', 'UFC', 'Olympian', 'hat-trick', 'hat trick', 'relegation', 'transfer window',
    'head coach', 'penalty shootout', 'semi-final', 'quarter-final', 'Real Madrid', 'Manchester United', 'Man Utd',
    'Man City', 'Manchester City', 'Bayern Munich', 'Juventus', 'AC Milan', 'Inter Milan', 'PSG', 'Tottenham',
    'Leverkusen',
    // entertainment and lifestyle
    'celebrity', 'celebrities', 'Hollywood', 'Bollywood', 'box office', 'Oscars', 'Oscar-winning', 'Grammys',
    'Grammy', 'Emmys', 'Golden Globes', 'BAFTA', 'BAFTAs', 'K-pop', 'reality TV', 'reality show',
    'pop star', 'popstar', 'rapper', 'actress', 'film star', 'movie star', 'album', 'Netflix', 'horoscope', 'zodiac',
    'lottery', 'jackpot', 'Powerball', 'EuroMillions', 'fashion week', 'catwalk', 'makeup artist', 'cosmetics', 'skincare', 'wellness',
    'weight loss', 'weight-loss', 'dating app', 'royal baby', 'her cat', 'his cat', 'her dog', 'his dog',
    'lost cat', 'lost dog', 'missing cat', 'missing dog',
    // beauty, health tips and everyday curiosities
    'perfume', 'perfumes', 'fragrance', 'fragrances', 'beauty tips', 'hair loss', 'your skin', 'calories', 'healthy eating', 'better sleep', 'insomnia', 'diet tips',
  ], caseSensitive: false);

  // Family crime: always outside the field, whatever else the headline says.
  static final _familyAr = [
    RegExp(
        '(?:^|[^\\p{L}])[وف]?(?:قتل|قتلت|يقتل|تقتل|طعن|طعنت|ذبح|ذبحت|خنق|خنقت|سمم|سممت|حرق|حرقت)\\s+'
        '(?:زوجها|زوجته|طليقها|طليقته|خطيبها|خطيبته|ابنها|ابنه|ابنتها|ابنته|طفلها|طفله|طفلتها|طفلته|اطفالها|اطفاله|'
        'والدها|والده|والدتها|والدته|امها|امه|اباها|اباه|ابيها|ابيه|شقيقها|شقيقه|شقيقتها|شقيقته|عائلتها|عائلته|اسرتها|اسرته)'
        '(?=\$|[^\\p{L}])',
        unicode: true),
    _arWords(['العنف الأسري', 'جريمة أسرية', 'جريمة عائلية', 'خلاف عائلي']),
  ];

  static final _familyEn = RegExp(
      r'\b(?:kill(?:s|ed)?|murder(?:s|ed)?|stab(?:s|bed)?|strangl(?:es|ed)|poison(?:s|ed)?|shot|shoots|drown(?:s|ed)?)\s+'
      r'(?:his|her|their)\s+(?:own\s+)?(?:ex-?\s?)?(?:husband|wife|boyfriend|girlfriend|partner|fianc[ée]e?|sons?|daughters?|'
      r'mother|father|mum|mom|dad|parents|bab(?:y|ies)|child(?:ren)?|kids|toddler|newborn|family|stepson|stepdaughter|'
      r'brother|sister)\b|\bdomestic (?:violence|abuse)\b|\bhonou?r killing',
      caseSensitive: false);

  // Road and other everyday accidents: outside the field unless a security word says otherwise.
  static final _accidentAr = _arWords([
    'حادث سير', 'حوادث سير', 'حادث مروري', 'حوادث مرورية', 'حادث تصادم', 'نفق مروري', 'تصادم', 'دهس',
    'انقلاب حافلة', 'انقلاب شاحنة', 'حريق شاحنة', 'غرامات مرورية', 'مخالفات مرورية', 'السلامة المرورية', 'الازدحام المروري',
  ]);

  static final _accidentEn = _enPatternAny([
    'car crash', 'road accident', 'traffic accident', 'bus crash', 'bus accident', 'train crash', 'train derailment',
    'pile-up', 'drunk driver', 'hit-and-run', 'traffic fine',
  ], caseSensitive: false);

  // A clearly security or political word keeps a sports, entertainment or accident headline
  // visible. Casualty and police words are not enough («الشرطة تفض احتجاجات جماهير…»,
  // «مقتل 22 في حريق نفق») — the model's check still sees what is kept.
  static final _keepAr = _arWords([
    'هجوم', 'هجمات', 'انفجار', 'تفجير', 'إرهاب', 'إرهابي', 'مسلح', 'مسلحين', 'مسلحون', 'اغتيال', 'رهائن', 'رهينة',
    'صاروخ', 'صواريخ', 'طائرة مسيرة', 'طائرات مسيرة', 'عقوبات', 'حرب', 'جيش', 'حكومة', 'حكومي', 'وزير', 'وزراء',
    'رئيس الجمهورية', 'سفارة', 'قنصلية', 'اتفاقية', 'معاهدة', 'مفاوضات', 'انتخابات', 'برلمان', 'استخبارات', 'مخابرات',
    'تهريب', 'مخدرات', 'لاجئ', 'لاجئين', 'عسكري', 'قصف', 'غارة', 'غارات', 'نووي', 'داعش', 'حماس', 'حزب الله', 'حوثي',
    'حوثيين', 'طالبان', 'الحرس الثوري', 'ميليشيا', 'ميليشيات', 'فصائل', 'اشتباكات', 'معارك', 'هدنة',
    'وقف إطلاق النار', 'سيبراني', 'توترات', 'تصعيد', 'سياسي', 'دبلوماسي', 'ألغام', 'لغم', 'هرمز', 'ناقلة', 'ناقلات',
  ]);

  static final _keepEn = _enPatternAny([
    'attack', 'attacks', 'attacked', 'bomb', 'bombing', 'bombs', 'explosion', 'terror', 'terrorist', 'terrorism',
    'militant', 'militants', 'gunman', 'gunmen', 'hostage', 'hostages', 'war', 'wars', 'sanctions', 'military', 'army',
    'troops', 'soldiers', 'government', 'minister', 'embassy', 'missile', 'missiles', 'drone', 'drones', 'coup',
    'assassination', 'assassinated', 'ceasefire', 'treaty', 'summit', 'nuclear', 'smuggling', 'trafficking', 'cartel',
    'intelligence', 'espionage', 'election', 'elections', 'parliament', 'Kremlin', 'Pentagon', 'NATO', 'Hamas',
    'Hezbollah', 'Houthi', 'Houthis', 'ISIS', 'Taliban', 'IRGC', 'jihadist', 'extremist', 'refugee', 'refugees',
    'airstrike', 'airstrikes', 'invasion', 'political', 'politics', 'diplomatic', 'diplomacy', 'crackdown', 'regime', 'mines', 'Hormuz', 'tanker',
    'tankers',
  ], caseSensitive: false);

  // A few more political words, used only for the strict check below.
  static final _fieldAr = _arWords([
    'الرئيس', 'رئيس الوزراء', 'رئيس الحكومة', 'وزير الخارجية', 'وزيرة', 'مجلس الأمن', 'الأمم المتحدة', 'ناتو', 'الناتو', 'الأطلسي',
    'محادثات السلام', 'قمة', 'نازحين', 'نزوح', 'حصار', 'احتلال', 'انقلاب', 'احتجاجات', 'تظاهرات', 'معارضة', 'الكرملين',
    'البيت الأبيض', 'الاتحاد الأوروبي', 'جامعة الدول العربية', 'الجامعة العربية', 'الحوثيين', 'الحوثي',
  ]);
  static final _fieldEn = _enPatternAny([
    'president', 'prime minister', 'foreign minister', 'Security Council', 'United Nations', 'UN', 'peace talks',
    'negotiations', 'peace', 'protest', 'protests', 'opposition', 'White House', 'European Union', 'Arab League',
    'occupation', 'blockade', 'displaced', 'insurgent', 'insurgents', 'rebels', 'junta',
  ], caseSensitive: false);

  /// Strict check for news that no model has looked at (the GitHub job while the PCs are
  /// off): in the field only when the headline clearly carries a security or political word.
  static bool isClearlyInField(String title) {
    if (isOffTopicTitle(title)) return false;
    final norm = normalizeAr(title);
    return _keepAr.hasMatch(norm) || _keepEn.hasMatch(title) || _fieldAr.hasMatch(norm) || _fieldEn.hasMatch(title);
  }

  /// True for a headline plainly outside the app's field (see above).
  static bool isOffTopicTitle(String title) {
    final norm = normalizeAr(title);
    if (_familyAr.any((p) => p.hasMatch(norm)) || _familyEn.hasMatch(title)) return true;
    final off = _offAr.any((p) => p.hasMatch(norm)) || _offEn.hasMatch(title) ||
        _accidentAr.hasMatch(norm) || _accidentEn.hasMatch(title);
    return off && !_keepAr.hasMatch(norm) && !_keepEn.hasMatch(title);
  }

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
      offTopic: isOffTopicTitle(title),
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
    required this.offTopic,
  });

  final Set<int> countryIds;
  final bool mentionsIraq;
  final bool iraqDomestic;
  final bool breaking;
  final String? agency;
  final bool offTopic; // headline outside the app's field: stored, but hidden
}
