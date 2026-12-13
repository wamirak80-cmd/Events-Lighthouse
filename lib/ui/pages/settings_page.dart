import 'dart:convert';

import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../core/i18n.dart';
import '../../core/paths.dart';
import '../../core/settings.dart';
import '../../core/system.dart';
import '../../data/analysis_repo.dart';
import '../../data/database.dart';
import '../../services/ai/ai_client.dart';
import '../../services/ai/analysis_service.dart';
import '../../services/backup_service.dart';
import '../../services/classify.dart';
import '../../services/mobile_publish_service.dart';
import '../../services/news_service.dart';
import '../../services/rss.dart';
import '../theme.dart';
import '../widgets.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final tabs = ['s_sources', 's_ai', 's_countries', 's_ticker', 's_general', 's_backup', 's_mobile', 's_keys'];
    return Padding(
      padding: EdgeInsets.all(context.s(20)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              for (var i = 0; i < tabs.length; i++)
                Padding(
                  padding: EdgeInsetsDirectional.only(end: context.s(10)),
                  child: ChoiceChip(
                    label: Text(tr(tabs[i]), style: TextStyle(fontSize: context.s(19))),
                    selected: _tab == i,
                    onSelected: (_) => setState(() => _tab = i),
                    selectedColor: AppColors.gold,
                    labelStyle: TextStyle(color: _tab == i ? AppColors.navyDeep : AppColors.text),
                    backgroundColor: AppColors.navy,
                    side: const BorderSide(color: AppColors.gold),
                  ),
                ),
            ],
          ),
          SizedBox(height: context.s(14)),
          Expanded(
            child: GoldPanel(
              child: switch (_tab) {
                0 => const _SourcesTab(),
                1 => const _AiTab(),
                2 => const _CountriesTab(),
                3 => const _TickerTab(),
                4 => const _GeneralTab(),
                5 => const _BackupTab(),
                6 => const _MobileTab(),
                _ => const _KeysTab(),
              },
            ),
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ sources
class _SourcesTab extends StatefulWidget {
  const _SourcesTab();

  @override
  State<_SourcesTab> createState() => _SourcesTabState();
}

class _SourcesTabState extends State<_SourcesTab> {
  List<Map<String, dynamic>> _rows = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _rows = AppDatabase.instance.db
        .select('SELECT * FROM sources ORDER BY enabled DESC, type, name_en')
        .map((r) => Map<String, dynamic>.from(r))
        .toList();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final ar = Settings.instance.isArabic;
    final fs = context.s(17);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: FilledButton.icon(
            onPressed: () => _edit(null),
            icon: const Icon(Icons.add),
            label: Text(tr('src_add'), style: TextStyle(fontSize: fs)),
            style: FilledButton.styleFrom(backgroundColor: AppColors.gold, foregroundColor: AppColors.navyDeep),
          ),
        ),
        SizedBox(height: context.s(10)),
        Expanded(
          child: ListView.separated(
            itemCount: _rows.length,
            separatorBuilder: (_, _) => const Divider(),
            itemBuilder: (context, i) {
              final r = _rows[i];
              final err = r['last_error'] as String?;
              final okAt = r['last_ok_at'] as String?;
              final note = r['note'] as String?;
              return Row(
                children: [
                  Switch(
                    value: r['enabled'] == 1,
                    activeThumbColor: AppColors.gold,
                    onChanged: (r['feed_url'] == null && r['kind'] == 'rss')
                        ? null
                        : (v) {
                            AppDatabase.instance.db.execute('UPDATE sources SET enabled = ? WHERE id = ?', [v ? 1 : 0, r['id']]);
                            _load();
                          },
                  ),
                  SizedBox(width: context.s(10)),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${r[ar ? 'name_ar' : 'name_en']}  ·  ${tr('src_type_${r['type']}')}  ·  ${r['lang'] == 'ar' ? tr('arabic') : tr('english')}',
                            style: TextStyle(fontSize: fs * 1.1, fontWeight: FontWeight.w700)),
                        Text(r['feed_url'] as String? ?? '—',
                            style: TextStyle(fontSize: fs * 0.8, color: AppColors.textDim), textDirection: TextDirection.ltr),
                        if (note != null) Text(note, style: TextStyle(fontSize: fs * 0.85, color: AppColors.warn)),
                        if (okAt != null)
                          Text('${tr('src_last_ok')}: ${Dates.stamp(DateTime.parse(okAt), ar)}',
                              style: TextStyle(fontSize: fs * 0.8, color: AppColors.ok)),
                        if (err != null && r['enabled'] == 1)
                          Text('${tr('src_error')}: $err',
                              style: TextStyle(fontSize: fs * 0.8, color: AppColors.warn), maxLines: 1, overflow: TextOverflow.ellipsis),
                      ],
                    ),
                  ),
                  IconButton(onPressed: () => _edit(r), icon: const Icon(Icons.edit, color: AppColors.goldLight)),
                  IconButton(onPressed: () => _delete(r), icon: const Icon(Icons.delete_outline, color: AppColors.textDim)),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Future<void> _delete(Map<String, dynamic> r) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(r[Settings.instance.isArabic ? 'name_ar' : 'name_en'] as String),
        content: Text(tr('confirm_delete_src')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('confirm'))),
        ],
      ),
    );
    if (ok != true) return;
    final db = AppDatabase.instance.db;
    final used = db.select('SELECT COUNT(*) AS n FROM articles WHERE source_id = ?', [r['id']]).first['n'] as int;
    if (used > 0) {
      // Keep the row (articles reference it) but take it out of service.
      db.execute("UPDATE sources SET enabled = 0, feed_url = NULL, note = 'محذوف من القائمة' WHERE id = ?", [r['id']]);
    } else {
      db.execute('DELETE FROM fetch_log WHERE source_id = ?', [r['id']]);
      db.execute('DELETE FROM sources WHERE id = ?', [r['id']]);
    }
    _load();
  }

  Future<void> _edit(Map<String, dynamic>? r) async {
    final saved = await showDialog<bool>(context: context, builder: (_) => _SourceDialog(row: r));
    if (saved == true) {
      _load();
      NewsService.instance.refreshNow();
    }
  }
}

class _SourceDialog extends StatefulWidget {
  const _SourceDialog({this.row});

  final Map<String, dynamic>? row;

  @override
  State<_SourceDialog> createState() => _SourceDialogState();
}

class _SourceDialogState extends State<_SourceDialog> {
  late final _ar = TextEditingController(text: widget.row?['name_ar'] as String?);
  late final _en = TextEditingController(text: widget.row?['name_en'] as String?);
  late final _url = TextEditingController(text: widget.row?['feed_url'] as String?);
  late String _type = widget.row?['type'] as String? ?? 'newspaper';
  late String _lang = widget.row?['lang'] as String? ?? 'en';
  String? _msg;
  bool _testing = false;

  Future<bool> _test() async {
    setState(() {
      _testing = true;
      _msg = null;
    });
    var ok = false;
    try {
      final res = await http.get(Uri.parse(_url.text.trim()), headers: {
        'User-Agent': 'EventsLighthouse/0.1 (RSS reader; International Cooperation Directorate)',
      }).timeout(const Duration(seconds: 25));
      if (res.statusCode != 200) throw 'HTTP ${res.statusCode}';
      final n = FeedParser.parse(utf8.decode(res.bodyBytes, allowMalformed: true)).length;
      ok = n > 0;
      _msg = ok ? '${tr('feed_ok')}: $n ${tr('items')}' : tr('feed_bad');
    } catch (e) {
      _msg = '${tr('feed_bad')}: $e';
    }
    if (mounted) setState(() => _testing = false);
    return ok;
  }

  Future<void> _save() async {
    final url = _url.text.trim();
    if (_ar.text.trim().isEmpty || _en.text.trim().isEmpty || url.isEmpty) return;
    if (Classifier(AppDatabase.instance.db).isBlockedUrl(url)) {
      setState(() => _msg = tr('blocked_source'));
      return;
    }
    // A feed is only saved after it has been checked to work.
    if (!await _test()) return;
    final db = AppDatabase.instance.db;
    final today = DateTime.now().toIso8601String().substring(0, 10);
    if (widget.row == null) {
      final code = 'user_${DateTime.now().millisecondsSinceEpoch}';
      db.execute('''
INSERT INTO sources (code, name_ar, name_en, type, lang, kind, feed_url, homepage, enabled, verified_at)
VALUES (?,?,?,?,?, 'rss', ?, ?, 1, ?)''', [code, _ar.text.trim(), _en.text.trim(), _type, _lang, url, Uri.parse(url).origin, today]);
    } else {
      db.execute('''
UPDATE sources SET name_ar = ?, name_en = ?, type = ?, lang = ?, feed_url = ?, verified_at = ?, enabled = 1, note = NULL
WHERE id = ?''', [_ar.text.trim(), _en.text.trim(), _type, _lang, url, today, widget.row!['id']]);
    }
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final fs = context.s(17);
    InputDecoration dec(String k) => InputDecoration(labelText: tr(k), labelStyle: TextStyle(fontSize: fs));
    return AlertDialog(
      backgroundColor: AppColors.navy,
      title: Text(tr(widget.row == null ? 'src_add' : 's_sources')),
      content: SizedBox(
        width: context.s(640),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: _ar, decoration: dec('name_ar'), textDirection: TextDirection.rtl),
            TextField(controller: _en, decoration: dec('name_en'), textDirection: TextDirection.ltr),
            TextField(controller: _url, decoration: dec('feed_url'), textDirection: TextDirection.ltr),
            SizedBox(height: context.s(10)),
            Row(
              children: [
                Text('${tr('type')}: '),
                DropdownButton<String>(
                  value: _type,
                  items: [
                    for (final t in ['agency', 'newspaper', 'think_tank'])
                      DropdownMenuItem(value: t, child: Text(tr('src_type_$t'))),
                  ],
                  onChanged: (v) => setState(() => _type = v!),
                ),
                SizedBox(width: context.s(24)),
                Text('${tr('language')}: '),
                DropdownButton<String>(
                  value: _lang,
                  items: [
                    DropdownMenuItem(value: 'ar', child: Text(tr('arabic'))),
                    DropdownMenuItem(value: 'en', child: Text(tr('english'))),
                  ],
                  onChanged: (v) => setState(() => _lang = v!),
                ),
              ],
            ),
            if (_msg != null)
              Padding(
                padding: EdgeInsets.only(top: context.s(10)),
                child: Text(_msg!, style: TextStyle(color: _msg!.startsWith(tr('feed_ok')) ? AppColors.ok : AppColors.warn)),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: _testing ? null : _test, child: Text(tr('src_test'))),
        TextButton(onPressed: () => Navigator.pop(context, false), child: Text(tr('cancel'))),
        FilledButton(onPressed: _testing ? null : _save, child: Text(tr('save'))),
      ],
    );
  }
}

// ----------------------------------------------------------------------- AI
class _AiTab extends StatefulWidget {
  const _AiTab();

  @override
  State<_AiTab> createState() => _AiTabState();
}

class _AiTabState extends State<_AiTab> {
  static const _models = ['claude-opus-5-5', 'claude-sonnet-5-5', 'claude-haiku-5-5'];

  @override
  Widget build(BuildContext context) {
    final s = Settings.instance;
    final fs = context.s(19);
    return ListenableBuilder(
      listenable: AnalysisService.instance,
      builder: (context, _) {
        final an = AnalysisService.instance;
        final u = AnalysisRepo.usage();
        final last = AnalysisRepo.lastRun();
        final hasKey = AiClient.current().hasKey;
        final gemini = s.get<String>('aiProvider') == 'gemini';
        final modelKey = gemini ? 'geminiModel' : 'aiModel';
        final models = gemini ? GeminiClient.models : _models;
        final model = s.get<String>(modelKey);
        return ListView(children: [
          Row(children: [
            Expanded(child: Text(tr('ai_provider'), style: TextStyle(fontSize: fs))),
            DropdownButton<String>(
              value: s.get<String>('aiProvider'),
              items: [
                DropdownMenuItem(value: 'gemini', child: Text(tr('ai_p_gemini'))),
                DropdownMenuItem(value: 'claude', child: Text(tr('ai_p_claude'))),
              ],
              onChanged: (v) => setState(() => s.set('aiProvider', v)),
            ),
          ]),
          Row(children: [
            Expanded(child: Text(tr('ai_model'), style: TextStyle(fontSize: fs))),
            DropdownButton<String>(
              value: models.contains(model) ? model : null,
              hint: Text(model),
              items: [for (final m in models) DropdownMenuItem(value: m, child: Text(m))],
              onChanged: (v) => setState(() => s.set(modelKey, v)),
            ),
          ]),
          DimNote(tr(gemini ? 'ai_model_note_gemini' : 'ai_model_note'), size: 15),
          if (gemini) ...[
            _NumberSetting(keyName: 'geminiDailyCap', label: 'ai_g_cap', min: 0, max: 5000, step: 50),
            _NumberSetting(keyName: 'geminiGapSec', label: 'ai_g_gap', min: 0, max: 60),
            _NumberSetting(keyName: 'geminiTranslateShare', label: 'ai_g_share', min: 0, max: 100, step: 10),
            DimNote('${tr('ai_g_today')}: ${GeminiClient.todayCalls()}'
                '${GeminiClient.blocked ? '   ·   ${tr('err_quota')}' : ''}', size: 15),
          ],
          const Divider(),
          _NumberSetting(keyName: 'analysisHour', label: 'ai_hour', min: 0, max: 23),
          _NumberSetting(keyName: 'eventSources', label: 'ai_event_sources', min: 2, max: 10),
          SwitchListTile(
            title: Text(tr('ai_translate'), style: TextStyle(fontSize: fs)),
            value: s.get<bool>('translateEnabled'),
            activeThumbColor: AppColors.gold,
            onChanged: (v) => s.set('translateEnabled', v),
          ),
          _NumberSetting(keyName: 'translateMaxPerRun', label: 'ai_translate_max', min: 0, max: 300, step: 20),
          if (!gemini) _NumberSetting(keyName: 'monthlyBudgetUsd', label: 'ai_budget', min: 0, max: 2000, step: 25),
          const Divider(),
          Row(children: [
            FilledButton.icon(
              onPressed: (!hasKey || an.running) ? null : () => an.run('manual'),
              icon: an.running
                  ? SizedBox(width: context.s(18), height: context.s(18), child: const CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.auto_awesome),
              label: Text(!an.running ? tr('analyse_now') : an.stage == null ? '${tr('analysing')} ${an.done}/${an.total}' : tr('ai_stage_${an.stage}'),
                  style: TextStyle(fontSize: fs)),
              style: FilledButton.styleFrom(backgroundColor: AppColors.gold, foregroundColor: AppColors.navyDeep),
            ),
            SizedBox(width: context.s(16)),
            Expanded(
              child: DimNote(
                !hasKey
                    ? tr('ai_needs_key')
                    : an.lastErrorKind != null
                        ? '${tr('ai_error')}: ${tr('err_${an.lastErrorKind}')}'
                        : NewsService.instance.clockOff
                            ? tr('err_clock')
                            : (last == null ? '' : '${tr('ai_last_run')}: ${last['day']} · ${tr('run_${last['status']}')} · ${last['countries']}'),
                size: 16,
                color: an.lastErrorKind != null ? AppColors.warn : null,
              ),
            ),
          ]),
          const Divider(),
          SectionTitle(tr('ai_usage')),
          DimNote('${tr('ai_today')}: \$${(u['today']!).toStringAsFixed(2)}   ·   '
              '${tr('ai_month')}: \$${(u['month']!).toStringAsFixed(2)}   ·   '
              '${u['calls']} ${tr('ai_calls')} (${u['failed']} ${tr('ai_failed')})   ·   '
              '${(u['inTok']! / 1000).round()}K / ${(u['outTok']! / 1000).round()}K ${tr('ai_tokens')}'),
          DimNote(tr(gemini ? 'ai_cost_note_gemini' : 'ai_cost_note'), size: 14),
        ]);
      },
    );
  }
}

// ---------------------------------------------------------------- countries
class _CountriesTab extends StatefulWidget {
  const _CountriesTab();

  @override
  State<_CountriesTab> createState() => _CountriesTabState();
}

class _CountriesTabState extends State<_CountriesTab> {
  @override
  Widget build(BuildContext context) {
    final list = AnalysisRepo.countries(onlyEnabled: false);
    final fs = context.s(18);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      DimNote(tr('countries_note'), size: 15),
      SizedBox(height: context.s(8)),
      Expanded(
        child: ListView.separated(
          itemCount: list.length,
          separatorBuilder: (_, _) => Divider(height: context.s(6)),
          itemBuilder: (context, i) {
            final c = list[i];
            return Row(children: [
              Switch(
                value: c.enabled,
                activeThumbColor: AppColors.gold,
                onChanged: (v) => setState(() => AnalysisRepo.setCountry(c.id, enabled: v)),
              ),
              SizedBox(width: context.s(8)),
              Expanded(child: Text(c.name, style: TextStyle(fontSize: fs, fontWeight: FontWeight.w700))),
              SegmentedButton<String>(
                segments: [
                  ButtonSegment(value: 'deep', label: Text(tr('depth_deep'))),
                  ButtonSegment(value: 'brief', label: Text(tr('depth_brief'))),
                ],
                selected: {c.level},
                onSelectionChanged: (v) => setState(() => AnalysisRepo.setCountry(c.id, level: v.first)),
              ),
            ]);
          },
        ),
      ),
    ]);
  }
}

// ------------------------------------------------------------------- ticker
class _TickerTab extends StatelessWidget {
  const _TickerTab();

  @override
  Widget build(BuildContext context) {
    return ListView(children: [
      _NumberSetting(keyName: 'tickerRefreshMin', label: 't_refresh', min: 1, max: 60),
      _NumberSetting(keyName: 'tickerSpeed', label: 't_speed', min: 20, max: 200, step: 10),
      _NumberSetting(keyName: 'tickerFontSize', label: 't_size', min: 16, max: 48, step: 2),
      _NumberSetting(keyName: 'tickerMaxAgeHours', label: 't_age', min: 6, max: 72, step: 6),
    ]);
  }
}

// ------------------------------------------------------------------ general
class _GeneralTab extends StatefulWidget {
  const _GeneralTab();

  @override
  State<_GeneralTab> createState() => _GeneralTabState();
}

class _GeneralTabState extends State<_GeneralTab> {
  String? _msg;

  @override
  Widget build(BuildContext context) {
    final s = Settings.instance;
    final fs = context.s(19);
    return ListView(children: [
      Row(children: [
        Text('${tr('language')}: ', style: TextStyle(fontSize: fs)),
        SegmentedButton<String>(
          segments: [
            ButtonSegment(value: 'ar', label: Text(tr('arabic'))),
            ButtonSegment(value: 'en', label: Text(tr('english'))),
          ],
          selected: {s.get<String>('language')},
          onSelectionChanged: (v) => s.set('language', v.first),
        ),
      ]),
      const Divider(),
      _NumberSetting(keyName: 'fetchIntervalMin', label: 'g_fetch', min: 5, max: 120, step: 5),
      _NumberSetting(keyName: 'hijriOffset', label: 'g_hijri', min: -2, max: 2),
      _NumberSetting(keyName: 'presentSeconds', label: 'g_present_secs', min: 10, max: 300, step: 5),
      const Divider(),
      SwitchListTile(
        title: Text(tr('g_autostart'), style: TextStyle(fontSize: fs)),
        value: s.get<bool>('autostart'),
        activeThumbColor: AppColors.gold,
        onChanged: (v) {
          s.set('autostart', v);
          SystemHelper.applyAutostart(v);
          setState(() {});
        },
      ),
      ListTile(
        title: Text(tr('g_desktop'), style: TextStyle(fontSize: fs)),
        subtitle: _msg == null ? null : Text(_msg!, style: const TextStyle(color: AppColors.ok)),
        trailing: const Icon(Icons.desktop_windows, color: AppColors.goldLight),
        onTap: () async {
          final ok = await SystemHelper.createDesktopShortcut(Settings.instance.isArabic ? 'فنار الأحداث' : 'Events Lighthouse');
          setState(() => _msg = ok ? tr('g_desktop_done') : 'error');
        },
      ),
      const Divider(),
      Text(tr('g_shortcuts'), style: TextStyle(fontSize: fs * 0.9, color: AppColors.textDim)),
    ]);
  }
}

// --------------------------------------------------------------------- keys
class _KeysTab extends StatefulWidget {
  const _KeysTab();

  @override
  State<_KeysTab> createState() => _KeysTabState();
}

class _KeysTabState extends State<_KeysTab> {
  final _claude = TextEditingController(text: Settings.instance.secret('claudeApiKey'));
  final _gemini = TextEditingController(text: Settings.instance.secret('geminiApiKey'));
  final _guardian = TextEditingController(text: Settings.instance.secret('guardianApiKey'));
  final _github = TextEditingController(text: Settings.instance.secret('githubToken'));
  String? _msg;

  void _save() {
    final s = Settings.instance;
    s.setSecret('claudeApiKey', _claude.text);
    s.setSecret('geminiApiKey', _gemini.text);
    // Use the provider that has a key: Gemini when it is the only one, Claude when it is.
    final hasG = _gemini.text.trim().isNotEmpty, hasC = _claude.text.trim().isNotEmpty;
    if (hasG && !hasC) s.set('aiProvider', 'gemini');
    if (hasC && !hasG) s.set('aiProvider', 'claude');
    Settings.instance.setSecret('guardianApiKey', _guardian.text);
    Settings.instance.setSecret('githubToken', _github.text);
    // The Guardian source works only with a key.
    AppDatabase.instance.db.execute(
        "UPDATE sources SET enabled = ? WHERE kind = 'guardian_api'", [_guardian.text.trim().isEmpty ? 0 : 1]);
    setState(() => _msg = tr('k_saved'));
    NewsService.instance.refreshNow();
  }

  @override
  Widget build(BuildContext context) {
    final fs = context.s(18);
    return ListView(children: [
      Text(tr('k_note'), style: TextStyle(fontSize: fs * 0.9, color: AppColors.textDim)),
      SizedBox(height: context.s(10)),
      TextField(
        controller: _gemini,
        obscureText: true,
        textDirection: TextDirection.ltr,
        decoration: InputDecoration(labelText: tr('k_gemini'), labelStyle: TextStyle(fontSize: fs)),
      ),
      DimNote(tr('k_gemini_note'), size: 14),
      TextField(
        controller: _claude,
        obscureText: true,
        textDirection: TextDirection.ltr,
        decoration: InputDecoration(labelText: tr('k_claude'), labelStyle: TextStyle(fontSize: fs)),
      ),
      TextField(
        controller: _guardian,
        obscureText: true,
        textDirection: TextDirection.ltr,
        decoration: InputDecoration(labelText: tr('k_guardian'), labelStyle: TextStyle(fontSize: fs)),
      ),
      TextField(
        controller: _github,
        obscureText: true,
        textDirection: TextDirection.ltr,
        decoration: InputDecoration(labelText: tr('k_github'), labelStyle: TextStyle(fontSize: fs)),
      ),
      DimNote(tr('k_github_note'), size: 14),
      SizedBox(height: context.s(14)),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: FilledButton(onPressed: _save, child: Text(tr('save'), style: TextStyle(fontSize: fs))),
      ),
      if (_msg != null) Text(_msg!, style: const TextStyle(color: AppColors.ok)),
    ]);
  }
}

// ------------------------------------------------------------------- mobile
class _MobileTab extends StatefulWidget {
  const _MobileTab();

  @override
  State<_MobileTab> createState() => _MobileTabState();
}

class _MobileTabState extends State<_MobileTab> {
  late final _repo = TextEditingController(text: Settings.instance.get<String>('mobileRepo'));
  String? _msg;

  @override
  Widget build(BuildContext context) {
    final fs = context.s(18);
    final ar = Settings.instance.isArabic;
    final s = Settings.instance;
    return ListenableBuilder(
      listenable: MobilePublishService.instance,
      builder: (context, _) {
        final svc = MobilePublishService.instance;
        final url = svc.shareUrl;
        final String status;
        final Color color;
        if (!svc.hasToken) {
          status = tr('mb_no_token');
          color = AppColors.warn;
        } else if (svc.busy) {
          status = tr('updating');
          color = AppColors.textDim;
        } else if (svc.standby) {
          status = tr('mb_standby');
          color = AppColors.textDim;
        } else if (svc.lastError != null) {
          status = '${tr('mb_error')}: ${svc.lastError}';
          color = AppColors.warn;
        } else if (svc.lastOk != null) {
          status = '${tr('mb_last_ok')}: ${Dates.stamp(svc.lastOk!, ar)}';
          color = AppColors.ok;
        } else {
          status = tr('mb_never');
          color = AppColors.textDim;
        }
        return ListView(children: [
          DimNote(tr('mb_note'), size: 15),
          SizedBox(height: context.s(10)),
          SwitchListTile(
            title: Text(tr('mb_enabled'), style: TextStyle(fontSize: fs)),
            value: s.get<bool>('mobileEnabled'),
            activeThumbColor: AppColors.gold,
            onChanged: (v) => setState(() => s.set('mobileEnabled', v)),
          ),
          _NumberSetting(keyName: 'mobileIntervalMin', label: 'mb_interval', min: 10, max: 240, step: 10),
          TextField(
            controller: _repo,
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(labelText: tr('mb_repo'), labelStyle: TextStyle(fontSize: fs)),
            onSubmitted: (v) => setState(() {
              s.set('mobileRepo', v.trim());
              s.set('mobilePagesOk', false);
            }),
          ),
          SizedBox(height: context.s(14)),
          Text(tr('mb_link'), style: TextStyle(fontSize: fs * 0.9, color: AppColors.textDim)),
          SelectableText(url, textDirection: TextDirection.ltr, style: TextStyle(fontSize: fs, color: AppColors.goldLight)),
          SizedBox(height: context.s(10)),
          Wrap(spacing: context.s(10), runSpacing: context.s(8), children: [
            FilledButton.icon(
              onPressed: svc.busy || !svc.hasToken
                  ? null
                  : () {
                      final repo = _repo.text.trim();
                      if (repo != s.get<String>('mobileRepo')) {
                        s.set('mobileRepo', repo);
                        s.set('mobilePagesOk', false);
                      }
                      svc.publish(force: true);
                    },
              icon: const Icon(Icons.phone_iphone),
              label: Text(tr('mb_publish'), style: TextStyle(fontSize: fs)),
              style: FilledButton.styleFrom(backgroundColor: AppColors.gold, foregroundColor: AppColors.navyDeep),
            ),
            OutlinedButton.icon(
              onPressed: url.isEmpty
                  ? null
                  : () async {
                      await Clipboard.setData(ClipboardData(text: url));
                      setState(() => _msg = tr('mb_copied'));
                    },
              icon: const Icon(Icons.copy),
              label: Text(tr('mb_copy'), style: TextStyle(fontSize: fs)),
            ),
            OutlinedButton.icon(
              onPressed: url.isEmpty ? null : () => SystemHelper.openUrl(url),
              icon: const Icon(Icons.open_in_browser),
              label: Text(url.isEmpty ? '' : Uri.parse(url).host, style: TextStyle(fontSize: fs)),
            ),
          ]),
          SizedBox(height: context.s(10)),
          Text(status, style: TextStyle(fontSize: fs * 0.9, color: color)),
          if (_msg != null) Text(_msg!, style: TextStyle(fontSize: fs * 0.9, color: AppColors.ok)),
        ]);
      },
    );
  }
}

// ------------------------------------------------------------------- backup
class _BackupTab extends StatefulWidget {
  const _BackupTab();

  @override
  State<_BackupTab> createState() => _BackupTabState();
}

class _BackupTabState extends State<_BackupTab> {
  String? _msg;
  bool _ok = true;

  @override
  Widget build(BuildContext context) {
    final fs = context.s(18);
    final ar = Settings.instance.isArabic;
    final list = BackupService.list();
    final pending = BackupService.restorePending;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      DimNote(tr('bk_note'), size: 15),
      SizedBox(height: context.s(10)),
      Row(children: [
        FilledButton.icon(
          onPressed: () {
            final p = BackupService.backup('manual');
            setState(() {
              _ok = p != null;
              _msg = p != null ? '${tr('bk_done')}: ${p.split(RegExp(r'[\\/]')).last}' : tr('bk_failed');
            });
          },
          icon: const Icon(Icons.save_alt),
          label: Text(tr('bk_now'), style: TextStyle(fontSize: fs)),
          style: FilledButton.styleFrom(backgroundColor: AppColors.gold, foregroundColor: AppColors.navyDeep),
        ),
        SizedBox(width: context.s(10)),
        OutlinedButton.icon(
          onPressed: () => SystemHelper.openFolder(AppPaths.backups),
          icon: const Icon(Icons.folder_open),
          label: Text(tr('open_folder'), style: TextStyle(fontSize: fs)),
        ),
        SizedBox(width: context.s(14)),
        if (_msg != null) Expanded(child: Text(_msg!, style: TextStyle(color: _ok ? AppColors.ok : AppColors.warn, fontSize: fs * 0.9))),
      ]),
      if (pending)
        Container(
          margin: EdgeInsets.only(top: context.s(10)),
          padding: EdgeInsets.all(context.s(10)),
          color: AppColors.warn.withValues(alpha: 0.15),
          child: Row(children: [
            Expanded(child: Text(tr('bk_pending'), style: TextStyle(fontSize: fs, color: AppColors.warn))),
            TextButton(
              onPressed: () => setState(BackupService.cancelRestore),
              child: Text(tr('bk_cancel_restore')),
            ),
          ]),
        ),
      SizedBox(height: context.s(10)),
      Expanded(
        child: list.isEmpty
            ? DimNote(tr('bk_none'))
            : ListView.separated(
                itemCount: list.length,
                separatorBuilder: (_, _) => Divider(height: context.s(6)),
                itemBuilder: (context, i) {
                  final b = list[i];
                  return Row(children: [
                    Icon(Icons.storage, color: AppColors.goldLight, size: context.s(22)),
                    SizedBox(width: context.s(8)),
                    Expanded(
                      child: Text(b.name, textDirection: TextDirection.ltr, textAlign: ar ? TextAlign.right : TextAlign.left,
                          style: TextStyle(fontSize: fs * 0.9)),
                    ),
                    SizedBox(
                      width: context.s(170),
                      child: DimNote(Dates.stamp(b.modified.toUtc(), ar), size: 15),
                    ),
                    SizedBox(
                      width: context.s(100),
                      child: DimNote('${(b.size / 1048576).toStringAsFixed(1)} MB', size: 15),
                    ),
                    TextButton(
                      onPressed: pending
                          ? null
                          : () async {
                              if (await confirmAction(context, '${tr('bk_confirm')}\n\n${b.name}')) {
                                BackupService.scheduleRestore(b.path);
                                setState(() {
                                  _ok = true;
                                  _msg = tr('bk_restart');
                                });
                              }
                            },
                      child: Text(tr('bk_restore')),
                    ),
                  ]);
                },
              ),
      ),
    ]);
  }
}

// ------------------------------------------------------------------ helpers
class _NumberSetting extends StatelessWidget {
  const _NumberSetting({required this.keyName, required this.label, required this.min, required this.max, this.step = 1});

  final String keyName, label;
  final int min, max, step;

  @override
  Widget build(BuildContext context) {
    final s = Settings.instance;
    final v = s.get<int>(keyName);
    final fs = context.s(19);
    return Padding(
      padding: EdgeInsets.symmetric(vertical: context.s(6)),
      child: Row(children: [
        Expanded(child: Text(tr(label), style: TextStyle(fontSize: fs))),
        IconButton(
            onPressed: v - step >= min ? () => s.set(keyName, v - step) : null,
            icon: const Icon(Icons.remove_circle_outline, color: AppColors.goldLight)),
        SizedBox(
          width: context.s(60),
          child: Text('$v', textAlign: TextAlign.center, style: TextStyle(fontSize: fs, fontWeight: FontWeight.w700)),
        ),
        IconButton(
            onPressed: v + step <= max ? () => s.set(keyName, v + step) : null,
            icon: const Icon(Icons.add_circle_outline, color: AppColors.goldLight)),
      ]),
    );
  }
}
