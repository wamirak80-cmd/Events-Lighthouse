import 'package:sqlite3/sqlite3.dart';
import 'world_seed.dart';

/// Initial data, written once when the database is created.
/// Everything here can be edited later from Settings.
class Seed {
  static void apply(Database db) {
    _sources(db);
    _blocked(db);
    _groups(db);
    _countries(db);
  }

  // ---------------------------------------------------------------- sources
  // Feeds marked enabled were tested live on 3 Dec 2026.
  // Sources with no working public feed are kept, disabled, with the reason.
  static const _sourceRows = <List<Object?>>[
    // code, name_ar, name_en, type, lang, kind, feed_url, homepage, enabled, note
    ['bbc_world', 'بي بي سي — العالم', 'BBC News — World', 'newspaper', 'en', 'rss',
      'https://feeds.bbci.co.uk/news/world/rss.xml', 'https://www.bbc.com/news/world', 1, null],
    ['bbc_mideast', 'بي بي سي — الشرق الأوسط', 'BBC News — Middle East', 'newspaper', 'en', 'rss',
      'https://feeds.bbci.co.uk/news/world/middle_east/rss.xml', 'https://www.bbc.com/news/world/middle_east', 1, null],
    ['bbc_arabic', 'بي بي سي عربي', 'BBC Arabic', 'newspaper', 'ar', 'rss',
      'https://feeds.bbci.co.uk/arabic/rss.xml', 'https://www.bbc.com/arabic', 1, null],
    ['dw_world', 'دويتشه فيله — العالم', 'DW — World', 'newspaper', 'en', 'rss',
      'https://rss.dw.com/rdf/rss-en-world', 'https://www.dw.com/en', 1, null],
    ['dw_arabic', 'دويتشه فيله عربية', 'DW Arabic', 'newspaper', 'ar', 'rss',
      'https://rss.dw.com/rdf/rss-ar-all', 'https://www.dw.com/ar', 1, null],
    ['f24_en', 'فرانس 24', 'France 24', 'newspaper', 'en', 'rss',
      'https://www.france24.com/en/rss', 'https://www.france24.com/en/', 1, null],
    ['f24_mideast', 'فرانس 24 — الشرق الأوسط', 'France 24 — Middle East', 'newspaper', 'en', 'rss',
      'https://www.france24.com/en/middle-east/rss', 'https://www.france24.com/en/middle-east/', 1, null],
    ['f24_ar', 'فرانس 24 عربي', 'France 24 Arabic', 'newspaper', 'ar', 'rss',
      'https://www.france24.com/ar/rss', 'https://www.france24.com/ar/', 1, null],
    ['ft_world', 'فايننشال تايمز', 'Financial Times', 'newspaper', 'en', 'rss',
      'https://www.ft.com/world?format=rss', 'https://www.ft.com/world', 1, null],
    ['politico_eu', 'بوليتيكو أوروبا', 'Politico Europe', 'newspaper', 'en', 'rss',
      'https://www.politico.eu/feed/', 'https://www.politico.eu', 1, null],
    ['politico_us', 'بوليتيكو — السياسة الأمريكية', 'Politico — Politics', 'newspaper', 'en', 'rss',
      'https://rss.politico.com/politics-news.xml', 'https://www.politico.com', 1, null],
    ['politico_def', 'بوليتيكو — الدفاع', 'Politico — Defense', 'newspaper', 'en', 'rss',
      'https://rss.politico.com/defense.xml', 'https://www.politico.com/defense', 1, null],
    ['crisisgroup', 'مجموعة الأزمات الدولية', 'International Crisis Group', 'think_tank', 'en', 'rss',
      'https://www.crisisgroup.org/rss.xml', 'https://www.crisisgroup.org', 1, null],
    ['ecfr', 'المجلس الأوروبي للعلاقات الخارجية', 'European Council on Foreign Relations', 'think_tank', 'en', 'rss',
      'https://ecfr.eu/feed/', 'https://ecfr.eu', 1, null],
    ['cfr', 'مجلس العلاقات الخارجية', 'Council on Foreign Relations', 'think_tank', 'en', 'rss',
      'https://feeds.cfr.org/cfr_main', 'https://www.cfr.org', 1,
      'أغلب محتوى الخلاصة حلقات صوتية وجلسات'],
    ['aljazeera_en', 'الجزيرة الإنجليزية', 'Al Jazeera English', 'newspaper', 'en', 'rss',
      'https://www.aljazeera.com/xml/rss/all.xml', 'https://www.aljazeera.com', 1, null],
    ['aljazeera_ar', 'الجزيرة نت', 'Al Jazeera Arabic', 'newspaper', 'ar', 'rss',
      'https://www.aljazeera.net/aljazeerarss/a7c186be-1baa-4bd4-9d80-a84db769f779/73d0e1b4-532f-45ef-b135-bfdff8b8cab9',
      'https://www.aljazeera.net', 1, null],
    ['aawsat_ar', 'الشرق الأوسط', 'Asharq Al-Awsat (Arabic)', 'newspaper', 'ar', 'rss',
      'https://aawsat.com/feed', 'https://aawsat.com', 1, null],
    ['aawsat_en', 'الشرق الأوسط (الإنجليزية)', 'Asharq Al-Awsat', 'newspaper', 'en', 'rss',
      'https://english.aawsat.com/feed', 'https://english.aawsat.com', 1, null],
    ['skynews_ar', 'سكاي نيوز عربية', 'Sky News Arabia', 'newspaper', 'ar', 'rss',
      'https://www.skynewsarabia.com/rss', 'https://www.skynewsarabia.com', 1, null],
    // Official API, needs a free key the user registers (Settings).
    ['guardian', 'الغارديان', 'The Guardian', 'newspaper', 'en', 'guardian_api',
      'https://content.guardianapis.com/search', 'https://www.theguardian.com/world', 0,
      'تعمل عبر الواجهة الرسمية بعد إدخال مفتاح Guardian في الإعدادات'],
    // No working public feed (tested 3 Dec 2026).
    ['reuters', 'رويترز', 'Reuters', 'agency', 'en', 'rss', null, 'https://www.reuters.com', 0,
      'لا خلاصة عامة تعمل؛ أخبارها تُنسب عند نقلها في مصادر أخرى'],
    ['ap', 'أسوشيتد برس', 'Associated Press', 'agency', 'en', 'rss', null, 'https://apnews.com', 0,
      'لا خلاصة عامة تعمل؛ أخبارها تُنسب عند نقلها في مصادر أخرى'],
    ['afp', 'فرانس برس', 'Agence France-Presse', 'agency', 'en', 'rss', null, 'https://www.afp.com', 0,
      'لا خلاصة عامة تعمل؛ أخبارها تُنسب عند نقلها في مصادر أخرى'],
    ['chatham', 'تشاتام هاوس', 'Chatham House', 'think_tank', 'en', 'rss', null, 'https://www.chathamhouse.org', 0,
      'الخلاصة ترفض البرامج الآلية (403)'],
    ['iiss', 'المعهد الدولي للدراسات الاستراتيجية', 'International Institute for Strategic Studies', 'think_tank', 'en', 'rss',
      null, 'https://www.iiss.org', 0, 'الخلاصة ترفض البرامج الآلية (403)'],
    ['carnegie', 'كارنيغي', 'Carnegie Endowment for International Peace', 'think_tank', 'en', 'rss',
      null, 'https://carnegieendowment.org', 0, 'لم توجد خلاصة تعمل'],
    ['brookings', 'بروكنغز', 'Brookings Institution', 'think_tank', 'en', 'rss',
      null, 'https://www.brookings.edu', 0, 'لم توجد خلاصة تعمل'],
    ['alarabiya', 'العربية', 'Al Arabiya', 'newspaper', 'ar', 'rss',
      null, 'https://www.alarabiya.net', 0, 'الخادم يقطع الاتصال مع البرامج الآلية'],
  ];

  static void _sources(Database db) {
    final st = db.prepare('''
INSERT INTO sources (code, name_ar, name_en, type, lang, kind, feed_url, homepage, enabled, note, verified_at)
VALUES (?,?,?,?,?,?,?,?,?,?, CASE WHEN ? = 1 THEN '2026-12-03' END)''');
    for (final r in _sourceRows) {
      st.execute([...r, r[8]]);
    }
    st.close();
  }

  // ----------------------------------------------------------- blocked media
  // Israeli media is never used as a source. Any host ending in .il is also refused.
  static const blockedDomains = [
    'haaretz.com', 'haaretz.co.il', 'timesofisrael.com', 'jpost.com', 'ynetnews.com',
    'ynet.co.il', 'i24news.tv', 'israelhayom.com', 'israelhayom.co.il',
    'israelnationalnews.com', 'maariv.co.il', 'walla.co.il', 'globes.co.il',
    'kan.org.il', 'mako.co.il', 'calcalistech.com', 'n12.co.il', 'jns.org',
    'tps.co.il', 'idf.il', 'gov.il',
  ];

  static void _blocked(Database db) {
    final st = db.prepare('INSERT INTO blocked_domains (domain, reason) VALUES (?, ?)');
    for (final d in blockedDomains) {
      st.execute([d, 'israeli_media']);
    }
    st.close();
  }

  // ------------------------------------------------------------------ groups
  static const _groupRows = [
    ['neighbors', 'دول الجوار', 'Neighbouring Countries', 1],
    ['powers', 'القوى الكبرى', 'Major Powers', 2],
    ['nato', 'دول حلف الناتو', 'NATO Members', 3],
    ['eu', 'دول الاتحاد الأوروبي', 'European Union Members', 4],
    ['partners', 'دول الشراكات مع العراق', 'Iraq\'s Partner Countries', 5],
    ['regional', 'الدول العربية والإقليمية', 'Arab & Regional Countries', 6],
  ];

  static void _groups(Database db) {
    final st = db.prepare('INSERT INTO country_groups (code, name_ar, name_en, sort) VALUES (?,?,?,?)');
    for (final g in _groupRows) {
      st.execute(g);
    }
    st.close();
  }

  // --------------------------------------------------------------- countries
  // iso2, legacy id (previous directorate app), name_ar, name_en,
  // extra Arabic keywords, extra English keywords, groups.
  // Israel is deliberately absent. The "partners" group (every agreement state,
  // as decided) is filled in v3 from the previous app's agreements — see [applyV3].
  static const _c = <List<Object?>>[
    // Neighbours
    ['IR', 71, 'إيران', 'Iran', 'طهران', 'Tehran|Iranian', 'neighbors'],
    ['TR', 70, 'تركيا', 'Turkey', 'أنقرة|التركي|التركية|أردوغان', 'Türkiye|Ankara|Turkish|Erdogan', 'neighbors|nato'],
    ['SY', 19, 'سوريا', 'Syria', 'سورية|دمشق|السوري', 'Damascus|Syrian', 'neighbors|regional'],
    ['JO', 11, 'الأردن', 'Jordan', 'الأردني|الأردنية', 'Jordanian', 'neighbors|regional'],
    ['SA', 10, 'السعودية', 'Saudi Arabia', 'الرياض|السعودي', 'Saudi|Riyadh', 'neighbors|regional'],
    ['KW', 13, 'الكويت', 'Kuwait', 'الكويتي|الكويتية', 'Kuwaiti', 'neighbors|regional'],
    // Major powers
    ['US', 100, 'الولايات المتحدة', 'United States', 'واشنطن|الأمريكي|الأمريكية|الأميركي|الأميركية|البيت الأبيض|البنتاغون|ترامب',
      'U.S.|USA|Washington|American|White House|Pentagon|Trump', 'powers|nato'],
    ['RU', 65, 'روسيا', 'Russia', 'موسكو|الروسي|الروسية|الكرملين|بوتين', 'Moscow|Russian|Kremlin|Putin', 'powers'],
    ['CN', 75, 'الصين', 'China', 'بكين|الصيني|الصينية', 'Beijing|Chinese', 'powers'],
    ['GB', 40, 'بريطانيا', 'United Kingdom', 'المملكة المتحدة|لندن|البريطاني|البريطانية', 'Britain|UK|London|British', 'powers|nato'],
    ['FR', 41, 'فرنسا', 'France', 'باريس|الفرنسي|الفرنسية|ماكرون', 'Paris|French|Macron', 'powers|nato|eu'],
    ['DE', 42, 'ألمانيا', 'Germany', 'برلين|الألماني|الألمانية', 'Berlin|German', 'powers|nato|eu'],
    // NATO / EU members
    ['AL', 64, 'ألبانيا', 'Albania', 'تيرانا', 'Albanian|Tirana', 'nato'],
    ['BE', 46, 'بلجيكا', 'Belgium', 'بروكسل|البلجيكي', 'Belgian|Brussels', 'nato|eu'],
    ['BG', 68, 'بلغاريا', 'Bulgaria', 'صوفيا', 'Bulgarian|Sofia', 'nato|eu'],
    ['CA', 101, 'كندا', 'Canada', 'أوتاوا|الكندي', 'Canadian|Ottawa', 'nato'],
    ['HR', 62, 'كرواتيا', 'Croatia', 'زغرب', 'Croatian|Zagreb', 'nato|eu'],
    ['CZ', 58, 'التشيك', 'Czechia', 'براغ|التشيكي', 'Czech|Prague', 'nato|eu'],
    ['DK', 49, 'الدنمارك', 'Denmark', 'كوبنهاغن|الدنماركي', 'Danish|Copenhagen', 'nato|eu'],
    ['EE', 157, 'إستونيا', 'Estonia', 'تالين', 'Estonian|Tallinn', 'nato|eu'],
    ['FI', 50, 'فنلندا', 'Finland', 'هلسنكي|الفنلندي', 'Finnish|Helsinki', 'nato|eu'],
    ['GR', 54, 'اليونان', 'Greece', 'أثينا|اليوناني', 'Greek|Athens', 'nato|eu'],
    ['HU', 57, 'المجر', 'Hungary', 'بودابست|المجري', 'Hungarian|Budapest', 'nato|eu'],
    ['IS', 160, 'آيسلندا', 'Iceland', 'ريكيافيك', 'Icelandic|Reykjavik', 'nato'],
    ['IT', 43, 'إيطاليا', 'Italy', 'روما|الإيطالي|الإيطالية', 'Italian|Rome', 'nato|eu'],
    ['LV', 156, 'لاتفيا', 'Latvia', 'ريغا', 'Latvian|Riga', 'nato|eu'],
    ['LT', 155, 'ليتوانيا', 'Lithuania', 'فيلنيوس', 'Lithuanian|Vilnius', 'nato|eu'],
    ['LU', 67, 'لوكسمبورغ', 'Luxembourg', '', '', 'nato|eu'],
    ['ME', 162, 'الجبل الأسود', 'Montenegro', 'بودغوريتسا', 'Podgorica', 'nato'],
    ['NL', 45, 'هولندا', 'Netherlands', 'أمستردام|لاهاي|الهولندي', 'Dutch|Amsterdam|The Hague', 'nato|eu'],
    ['MK', 161, 'مقدونيا الشمالية', 'North Macedonia', 'سكوبيه', 'Skopje', 'nato'],
    ['NO', 48, 'النرويج', 'Norway', 'أوسلو|النرويجي', 'Norwegian|Oslo', 'nato'],
    ['PL', 55, 'بولندا', 'Poland', 'وارسو|البولندي', 'Polish|Warsaw', 'nato|eu'],
    ['PT', 53, 'البرتغال', 'Portugal', 'لشبونة|البرتغالي', 'Portuguese|Lisbon', 'nato|eu'],
    ['RO', 56, 'رومانيا', 'Romania', 'بوخارست|الروماني', 'Romanian|Bucharest', 'nato|eu'],
    ['SK', 59, 'سلوفاكيا', 'Slovakia', 'براتيسلافا', 'Slovak|Bratislava', 'nato|eu'],
    ['SI', 69, 'سلوفينيا', 'Slovenia', 'ليوبليانا', 'Slovenian|Ljubljana', 'nato|eu'],
    ['ES', 44, 'إسبانيا', 'Spain', 'مدريد|الإسباني|الإسبانية', 'Spanish|Madrid', 'nato|eu'],
    ['SE', 47, 'السويد', 'Sweden', 'ستوكهولم|السويدي', 'Swedish|Stockholm', 'nato|eu'],
    ['AT', 51, 'النمسا', 'Austria', 'فيينا|النمساوي', 'Austrian|Vienna', 'eu'],
    ['CY', 158, 'قبرص', 'Cyprus', 'نيقوسيا|القبرصي', 'Cypriot|Nicosia', 'eu'],
    ['IE', 66, 'أيرلندا', 'Ireland', 'دبلن|الأيرلندي', 'Irish|Dublin', 'eu'],
    ['MT', 159, 'مالطا', 'Malta', 'فاليتا', 'Maltese|Valletta', 'eu'],
    // Arab & regional
    ['AE', 12, 'الإمارات', 'United Arab Emirates', 'أبوظبي|أبو ظبي|دبي|الإماراتي', 'UAE|Emirati|Abu Dhabi|Dubai', 'regional'],
    ['QA', 15, 'قطر', 'Qatar', 'الدوحة|القطري', 'Qatari|Doha', 'regional'],
    ['BH', 14, 'البحرين', 'Bahrain', 'المنامة|البحريني', 'Bahraini|Manama', 'regional'],
    ['OM', 16, 'سلطنة عمان', 'Oman', 'مسقط|العماني', 'Omani|Muscat', 'regional'],
    ['EG', 17, 'مصر', 'Egypt', 'القاهرة|المصري|المصرية', 'Egyptian|Cairo', 'regional'],
    ['LB', 18, 'لبنان', 'Lebanon', 'بيروت|اللبناني|اللبنانية|حزب الله', 'Lebanese|Beirut|Hezbollah', 'regional'],
    ['YE', 20, 'اليمن', 'Yemen', 'صنعاء|اليمني|الحوثي|الحوثيين', 'Yemeni|Sanaa|Houthi', 'regional'],
    ['LY', 21, 'ليبيا', 'Libya', 'طرابلس الليبية|الليبي|بنغازي', 'Libyan|Tripoli|Benghazi', 'regional'],
    ['PS', 29, 'فلسطين', 'Palestine', 'غزة|الضفة الغربية|الفلسطيني|الفلسطينية|القدس', 'Palestinian|Gaza|West Bank|Jerusalem', 'regional'],
    ['SD', 28, 'السودان', 'Sudan', 'الخرطوم|السوداني', 'Sudanese|Khartoum', 'regional'],
    ['DZ', 23, 'الجزائر', 'Algeria', 'الجزائري', 'Algerian|Algiers', 'regional'],
    ['MA', 24, 'المغرب', 'Morocco', 'الرباط|المغربي', 'Moroccan|Rabat', 'regional'],
    ['TN', 22, 'تونس', 'Tunisia', 'التونسي', 'Tunisian|Tunis', 'regional'],
    ['PK', 73, 'باكستان', 'Pakistan', 'إسلام آباد|الباكستاني', 'Pakistani|Islamabad', 'regional'],
    ['AF', 74, 'أفغانستان', 'Afghanistan', 'كابل|الأفغاني|طالبان', 'Afghan|Kabul|Taliban', 'regional'],
    ['IN', 72, 'الهند', 'India', 'نيودلهي|الهندي', 'Indian|New Delhi', 'regional'],
    ['JP', 76, 'اليابان', 'Japan', 'طوكيو|الياباني', 'Japanese|Tokyo', 'regional'],
    ['KR', 77, 'كوريا الجنوبية', 'South Korea', 'سيول|الكوري الجنوبي', 'Seoul|South Korean', 'regional'],
    ['AZ', 80, 'أذربيجان', 'Azerbaijan', 'باكو|الأذربيجاني', 'Azerbaijani|Baku', 'regional'],
    ['UA', 60, 'أوكرانيا', 'Ukraine', 'كييف|الأوكراني|الأوكرانية|زيلينسكي', 'Ukrainian|Kyiv|Zelensky', 'regional'],
    ['CH', 52, 'سويسرا', 'Switzerland', 'جنيف|برن|السويسري', 'Swiss|Geneva|Bern', 'regional'],
  ];

  static void _countries(Database db) => _insertCountries(db, _c);

  /// Idempotent: existing countries (same iso2) and memberships are left as they are.
  static void _insertCountries(Database db, List<List<Object?>> rows) {
    final groupIds = {
      for (final r in db.select('SELECT id, code FROM country_groups')) r['code'] as String: r['id'] as int,
    };
    final ins = db.prepare('''
INSERT OR IGNORE INTO countries (iso2, legacy_id, name_ar, name_en, keywords_ar, keywords_en, monitor_level)
VALUES (?,?,?,?,?,?,?)''');
    final mem = db.prepare('INSERT OR IGNORE INTO country_group_members (country_id, group_id) VALUES (?,?)');
    for (final c in rows) {
      final groups = (c[6] as String).split('|');
      final deep = groups.contains('neighbors') || groups.contains('powers');
      ins.execute([c[0], c[1], c[2], c[3], c[4], c[5], deep ? 'deep' : 'brief']);
      final id = db.select('SELECT id FROM countries WHERE iso2 = ?', [c[0]]).first['id'] as int;
      for (final g in groups) {
        mem.execute([id, groupIds[g]]);
      }
    }
    ins.close();
    mem.close();
  }

  // ------------------------------------------------------ v3: partner states
  // Countries that have agreements with Iraq in the previous directorate app but were not
  // in the first list. Ids are the previous app's ids. Names whose bare form is ambiguous
  // (Mali = "financial" in Arabic, Georgia = US state, Guinea = several states) are matched
  // through their keywords only (see [nameOnlyViaKeywords]).
  static const partnerCountries = <List<Object?>>[
    ['MR', 25, 'موريتانيا', 'Mauritania', 'نواكشوط|الموريتاني', 'Mauritanian|Nouakchott', 'partners|regional'],
    ['SO', 26, 'الصومال', 'Somalia', 'مقديشو|الصومالي', 'Somali|Mogadishu', 'partners|regional'],
    ['DJ', 27, 'جيبوتي', 'Djibouti', '', '', 'partners|regional'],
    ['KM', 30, 'جزر القمر', 'Comoros', 'موروني', 'Comorian|Moroni', 'partners|regional'],
    ['RS', 61, 'صربيا', 'Serbia', 'بلغراد|الصربي', 'Serbian|Belgrade', 'partners'],
    ['PH', 88, 'الفلبين', 'Philippines', 'مانيلا|الفلبيني', 'Philippine|Filipino|Manila', 'partners'],
    ['NP', 95, 'نيبال', 'Nepal', 'كاتماندو|النيبالي', 'Nepalese|Nepali|Kathmandu', 'partners'],
    ['NG', 121, 'نيجيريا', 'Nigeria', 'أبوجا|النيجيري', 'Nigerian|Abuja', 'partners'],
    ['ET', 122, 'إثيوبيا', 'Ethiopia', 'أديس أبابا|الإثيوبي', 'Ethiopian|Addis Ababa', 'partners'],
    ['KE', 123, 'كينيا', 'Kenya', 'نيروبي|الكيني', 'Kenyan|Nairobi', 'partners'],
    ['GH', 124, 'غانا', 'Ghana', 'أكرا|الغاني', 'Ghanaian|Accra', 'partners'],
    ['SN', 125, 'السنغال', 'Senegal', 'داكار|السنغالي', 'Senegalese|Dakar', 'partners'],
    ['CI', 126, 'ساحل العاج', 'Côte d\'Ivoire', 'كوت ديفوار|أبيدجان', 'Ivory Coast|Ivorian|Abidjan', 'partners'],
    ['RW', 128, 'رواندا', 'Rwanda', 'كيغالي|الرواندي', 'Rwandan|Kigali', 'partners'],
    ['UG', 129, 'أوغندا', 'Uganda', 'كمبالا|الأوغندي', 'Ugandan|Kampala', 'partners'],
    ['TZ', 130, 'تنزانيا', 'Tanzania', 'دودوما|دار السلام|التنزاني', 'Tanzanian|Dodoma|Dar es Salaam', 'partners'],
    ['MZ', 133, 'موزمبيق', 'Mozambique', 'مابوتو', 'Mozambican|Maputo', 'partners'],
    ['CD', 134, 'الكونغو الديمقراطية', 'DR Congo', 'كينشاسا', 'Democratic Republic of the Congo|DRC|Kinshasa', 'partners'],
    ['NE', 136, 'النيجر', 'Niger', 'نيامي', 'Nigerien|Niamey', 'partners'],
    ['ML', 137, 'مالي', 'Mali', 'باماكو|دولة مالي|جمهورية مالي|في مالي', 'Malian|Bamako', 'partners'],
    ['BF', 138, 'بوركينا فاسو', 'Burkina Faso', 'واغادوغو', 'Burkinabe|Ouagadougou', 'partners'],
    ['AU', 140, 'أستراليا', 'Australia', 'كانبيرا|سيدني|الأسترالي', 'Australian|Canberra', 'partners'],
    ['TJ', 143, 'طاجيكستان', 'Tajikistan', 'دوشنبه|الطاجيكي', 'Tajik|Dushanbe', 'partners'],
    ['AM', 145, 'أرمينيا', 'Armenia', 'يريفان|الأرميني', 'Armenian|Yerevan', 'partners'],
    ['GE', 146, 'جورجيا', 'Georgia', 'تبليسي|الجورجي', 'Tbilisi|Georgian Dream', 'partners'],
    ['BY', 165, 'بيلاروسيا', 'Belarus', 'مينسك|البيلاروسي|لوكاشينكو', 'Belarusian|Minsk|Lukashenko', 'partners'],
    ['GN', 166, 'غينيا', 'Guinea', 'كوناكري|جمهورية غينيا', 'Conakry|Republic of Guinea', 'partners'],
    ['ER', 173, 'إريتريا', 'Eritrea', 'أسمرة|الإريتري', 'Eritrean|Asmara', 'partners'],
  ];

  /// iso2 → which bare names are not matched on their own ('ar', 'en' or both).
  static const nameOnlyViaKeywords = {'ML': 'ar', 'GE': 'en', 'GN': 'ar|en'};

  /// v8: the rest of the world's states, grouped by continent. Existing rows are left as they are.
  static void applyV8(Database db) {
    final group = db.prepare('INSERT OR IGNORE INTO country_groups (code, name_ar, name_en, sort) VALUES (?,?,?,?)');
    for (final g in worldGroups) {
      group.execute(g);
    }
    group.close();
    _insertCountries(db, [
      for (final e in worldCountries.entries)
        for (final c in e.value) [c[0], null, c[1], c[2], c[3], c[4], e.key],
    ]);
    worldNameOnlyViaKeywords.forEach((iso, langs) {
      db.execute('UPDATE countries SET match_name_ar = ?, match_name_en = ? WHERE iso2 = ?',
          [langs.contains('ar') ? 0 : 1, langs.contains('en') ? 0 : 1, iso]);
    });
  }

  /// v3: partner countries, their memberships, and the agreements list from the previous app.
  static void applyV3(Database db, List<dynamic> partners) {
    _insertCountries(db, partnerCountries);
    nameOnlyViaKeywords.forEach((iso, langs) {
      db.execute('UPDATE countries SET match_name_ar = ?, match_name_en = ? WHERE iso2 = ?',
          [langs.contains('ar') ? 0 : 1, langs.contains('en') ? 0 : 1, iso]);
    });
    final partnersGroup = db.select("SELECT id FROM country_groups WHERE code = 'partners'").first['id'] as int;
    final ins = db.prepare('INSERT INTO iraq_agreements (country_id, title_ar, date_text, status, origin) VALUES (?,?,?,?,?)');
    final mem = db.prepare('INSERT OR IGNORE INTO country_group_members (country_id, group_id) VALUES (?,?)');
    for (final p in partners) {
      final legacy = p['id'] as int;
      final row = db.select('SELECT id FROM countries WHERE legacy_id = ?', [legacy]);
      if (row.isEmpty) continue; // reported by the caller
      final cid = row.first['id'] as int;
      mem.execute([cid, partnersGroup]);
      for (final a in (p['agreements'] as List)) {
        final title = (a['title'] as String?)?.trim() ?? '';
        if (title.isEmpty) continue;
        ins.execute([cid, title, (a['date'] as String?)?.trim(), (a['status'] as String?)?.trim(), 'previous_app']);
      }
    }
    ins.close();
    mem.close();
  }
}
