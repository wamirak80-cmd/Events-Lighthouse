import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'log.dart';
import 'paths.dart';

/// App settings, stored in storage\config\settings.json.
/// Secrets (API keys) are kept apart in storage\config\secrets.json and never in code.
class Settings extends ChangeNotifier {
  Settings._();
  static final Settings instance = Settings._();

  static const Map<String, Object> defaults = {
    'language': 'ar', // ar | en
    'fetchIntervalMin': 10, // how often feeds are fetched
    'tickerRefreshMin': 10, // how often the ticker reloads headlines
    'tickerSpeed': 70, // pixels per second at 1080p
    'tickerFontSize': 26, // at 1080p
    'tickerMaxAgeHours': 24,
    'tickerMaxItems': 60,
    'hijriOffset': 0, // -2..+2 days, to follow the official announcement
    'autostart': false,
    // AI (phase 2). The key itself is in secrets.json.
    'aiProvider': 'gemini', // gemini (free tier) | claude (paid)
    'aiModel': 'claude-opus-5-5',
    'analysisHour': 6, // Baghdad time, daily country assessments
    'translateEnabled': true,
    'translateMaxPerRun': 60, // headlines translated after each fetch cycle
    'eventSources': 4, // distinct sources on one topic that make a brief country "deep" for the day
    'monthlyBudgetUsd': 0, // 0 = no limit; otherwise AI work pauses when reached
    // Gemini (Google AI Studio, free tier). The key itself is in secrets.json.
    'geminiModel': 'gemini-4-hydrogen',
    'geminiGapSec': 8, // seconds between requests (free tier: few requests per minute)
    'geminiDailyCap': 200, // requests per day the app allows itself (0 = none)
    'geminiTranslateShare': 40, // % of the daily cap translation may use; the rest is kept for analysis
    'presentSeconds': 40, // presentation mode: time on each page
    // Mobile version (a web page on GitHub Pages). The GitHub token itself is in secrets.json.
    'mobileEnabled': true,
    'mobileIntervalMin': 30, // how often the snapshot is published
    'mobileRepo': 'wamirak80-cmd/Events-Lighthouse',
    'mobilePagesOk': false, // GitHub Pages already turned on for the branch
    // Random id of this PC for the mobile page (two PCs share one page; no PC name is published).
    'mobilePublisherId': '',
    // Last judgement of the effect of events on Iraq (JSON, iraq_status_service.dart).
    'iraqStatus': '',
    // Stored news still to be tagged with newly added countries (database.dart).
    'retagPending': false,
  };

  final Map<String, Object?> _values = Map.of(defaults);
  Map<String, String> _secrets = {};

  void load() {
    try {
      final f = File(AppPaths.settingsFile);
      if (f.existsSync()) {
        final m = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
        _values.addAll(m);
        _upgrade();
      } else {
        _save();
      }
    } catch (e, s) {
      Log.error('settings.json unreadable, using defaults', e, s);
    }
    try {
      final f = File(AppPaths.secretsFile);
      if (f.existsSync()) {
        final m = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
        _secrets = m.map((k, v) => MapEntry(k, '$v'));
      } else {
        _secrets = {'claudeApiKey': '', 'geminiApiKey': '', 'guardianApiKey': '', 'githubToken': ''};
        _saveSecrets();
      }
    } catch (e, s) {
      Log.error('secrets.json unreadable', e, s);
    }
  }

  /// One-time changes to settings saved by an older version. Only values that were the old
  /// default are changed; a value the user picked stays.
  void _upgrade() {
    final rev = (_values['settingsRev'] as num?)?.toInt() ?? 0;
    if (rev >= 1) return;
    // v1: the analysis model moves from the old default to the newest free model.
    if (_values['geminiModel'] == 'gemini-3.8-flash') _values['geminiModel'] = defaults['geminiModel'];
    _values['settingsRev'] = 1;
    _save();
  }

  void _save() {
    try {
      File(AppPaths.settingsFile)
          .writeAsStringSync(const JsonEncoder.withIndent('  ').convert(_values));
    } catch (e, s) {
      Log.error('cannot save settings', e, s);
    }
  }

  void _saveSecrets() {
    try {
      File(AppPaths.secretsFile)
          .writeAsStringSync(const JsonEncoder.withIndent('  ').convert(_secrets));
    } catch (e, s) {
      Log.error('cannot save secrets', e, s);
    }
  }

  T get<T>(String key) {
    final v = _values[key] ?? defaults[key];
    if (T == int && v is num) return v.toInt() as T;
    if (T == double && v is num) return v.toDouble() as T;
    return v as T;
  }

  void set(String key, Object? value) {
    _values[key] = value;
    _save();
    notifyListeners();
  }

  String secret(String key) => _secrets[key] ?? '';

  void setSecret(String key, String value) {
    _secrets[key] = value.trim();
    _saveSecrets();
    notifyListeners();
  }

  bool get isArabic => get<String>('language') == 'ar';

  void toggleLanguage() => set('language', isArabic ? 'en' : 'ar');
}
