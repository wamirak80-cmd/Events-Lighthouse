import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/log.dart';
import '../../core/settings.dart';
import '../../data/database.dart';

/// Thrown for any AI failure. [kind] lets the UI show a calm, specific message.
class AiError implements Exception {
  AiError(this.kind, this.message);
  final String kind; // no_key | network | timeout | auth | rate_limit | quota | region | refusal | truncated | bad_output | server | budget

  /// Errors after which a run stops: retrying the next item would fail the same way.
  static const fatalKinds = ['no_key', 'auth', 'budget', 'network', 'quota', 'region'];
  final String message;
  @override
  String toString() => 'AiError($kind): $message';
}

class AiResult {
  AiResult(this.json, this.model);
  final Map<String, dynamic> json;
  final String model;
}

/// Some models repeat the item ids inside the prose ("… in the strait [1239, 1195].").
/// The ids are kept apart as refs, so they are taken out of every text.
final _inlineIds = RegExp(r'[ \t\u00A0]*\[\s*(?:ids?\s*[:=]?\s*)?\d{1,7}(?:\s*[,،;]\s*\d{1,7})*\s*\]');

Map<String, dynamic> cleanAiJson(Map<String, dynamic> m) => _clean(m) as Map<String, dynamic>;

dynamic _clean(dynamic v) => switch (v) {
      String s => s.replaceAll(_inlineIds, ''),
      List l => [for (final x in l) _clean(x)],
      Map m => <String, dynamic>{for (final e in m.entries) '${e.key}': _clean(e.value)},
      _ => v,
    };

/// One provider-neutral call: system text + user text → JSON that matches [schema].
/// Providers are switchable from Settings; Claude is the first one.
abstract class AiClient {
  static AiClient current() {
    switch (Settings.instance.get<String>('aiProvider')) {
      case 'gemini':
        return GeminiClient();
      case 'claude':
      default:
        return ClaudeClient();
    }
  }

  bool get hasKey;

  Future<AiResult> json({
    required String purpose,
    required String system,
    required String user,
    required Map<String, dynamic> schema,
    String effort = 'low',
    int maxTokens = 8000,
    Duration timeout = const Duration(minutes: 4),
  });
}

/// Claude Messages API over raw HTTP (there is no official Dart SDK).
class ClaudeClient implements AiClient {
  static const _endpoint = 'https://api.anthropic.com/v1/messages';
  static const _version = '2026-10-21';

  /// USD per million tokens: input, output, cache read.
  static const _prices = <String, List<double>>{
    'claude-opus-5-5': [4, 20, 0.4],
    'claude-sonnet-5-5': [2, 10, 0.2],
    'claude-haiku-5-5': [0.10, 0.50, 0.01],
  };

  String get _key => Settings.instance.secret('claudeApiKey');
  String get _model => Settings.instance.get<String>('aiModel');

  @override
  bool get hasKey => _key.isNotEmpty;

  static double cost(String model, int input, int output, int cacheRead) {
    final p = _prices.entries.firstWhere((e) => model.startsWith(e.key), orElse: () => const MapEntry('', [0, 0, 0])).value;
    return (input * p[0] + output * p[1] + cacheRead * p[2]) / 1e6;
  }

  /// Spending this month (Baghdad calendar month is close enough to UTC here).
  static double monthSpend() {
    final r = AppDatabase.instance.db
        .select("SELECT COALESCE(SUM(cost_usd),0) AS c FROM ai_usage WHERE at >= strftime('%Y-%m-01','now')");
    return (r.first['c'] as num).toDouble();
  }

  @override
  Future<AiResult> json({
    required String purpose,
    required String system,
    required String user,
    required Map<String, dynamic> schema,
    String effort = 'low',
    int maxTokens = 8000,
    Duration timeout = const Duration(minutes: 4),
  }) async {
    if (!hasKey) throw AiError('no_key', 'Claude API key is not set');
    final budget = Settings.instance.get<num>('monthlyBudgetUsd').toDouble();
    if (budget > 0 && monthSpend() >= budget) throw AiError('budget', 'monthly AI budget reached');

    final model = _model;
    final body = <String, dynamic>{
      'model': model,
      'max_tokens': maxTokens,
      'system': [
        {'type': 'text', 'text': system, 'cache_control': {'type': 'ephemeral'}},
      ],
      'messages': [
        {'role': 'user', 'content': user},
      ],
      'output_config': {
        'effort': effort,
        'format': {'type': 'json_schema', 'schema': schema},
      },
    };
    final headers = {
      'content-type': 'application/json',
      'x-api-key': _key,
      'anthropic-version': _version,
    };
    // Refusal fallbacks exist for the Fable line only.
    if (model.startsWith('claude-fable')) {
      body['fallbacks'] = 'default';
      headers['anthropic-beta'] = 'server-side-fallback-2026-07-01';
    }

    http.Response res;
    try {
      res = await http
          .post(Uri.parse(_endpoint), headers: headers, body: utf8.encode(jsonEncode(body)))
          .timeout(timeout);
    } on TimeoutException {
      // A slow answer is not a lost connection: the run goes on with the next item.
      _usage(purpose, model, null, false, 'timeout');
      throw AiError('timeout', 'no answer within ${timeout.inSeconds}s');
    } catch (e) {
      _usage(purpose, model, null, false, 'network: $e');
      throw AiError('network', '$e');
    }

    Map<String, dynamic> data;
    try {
      data = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    } catch (_) {
      _usage(purpose, model, null, false, 'HTTP ${res.statusCode}');
      throw AiError('server', 'HTTP ${res.statusCode}');
    }

    if (res.statusCode != 200) {
      final msg = (data['error'] is Map ? data['error']['message'] : null) ?? 'HTTP ${res.statusCode}';
      _usage(purpose, model, null, false, 'HTTP ${res.statusCode}: $msg');
      final kind = switch (res.statusCode) {
        401 || 403 => 'auth',
        429 => 'rate_limit',
        >= 500 => 'server',
        _ => 'server',
      };
      throw AiError(kind, '$msg');
    }

    final usage = data['usage'] as Map<String, dynamic>?;
    final usedModel = (data['model'] as String?) ?? model;
    final stop = data['stop_reason'];
    if (stop == 'refusal') {
      _usage(purpose, usedModel, usage, false, 'refusal');
      throw AiError('refusal', 'the model declined this request');
    }
    if (stop == 'max_tokens') {
      _usage(purpose, usedModel, usage, false, 'max_tokens');
      throw AiError('truncated', 'output was cut at max_tokens');
    }
    final text = (data['content'] as List)
        .where((b) => b is Map && b['type'] == 'text')
        .map((b) => b['text'] as String)
        .join();
    try {
      final out = cleanAiJson(jsonDecode(text) as Map<String, dynamic>);
      _usage(purpose, usedModel, usage, true, null);
      return AiResult(out, usedModel);
    } catch (e) {
      _usage(purpose, usedModel, usage, false, 'bad json');
      throw AiError('bad_output', 'response was not valid JSON');
    }
  }

  void _usage(String purpose, String model, Map<String, dynamic>? u, bool ok, String? error) {
    try {
      final input = (u?['input_tokens'] as num?)?.toInt() ?? 0;
      final output = (u?['output_tokens'] as num?)?.toInt() ?? 0;
      final cacheRead = (u?['cache_read_input_tokens'] as num?)?.toInt() ?? 0;
      final cacheWrite = (u?['cache_creation_input_tokens'] as num?)?.toInt() ?? 0;
      // Cache writes are billed at 1.25× input; counted as input here for a simple, slightly high estimate.
      final c = cost(model, input + (cacheWrite * 1.25).round(), output, cacheRead);
      AppDatabase.instance.db.execute('''
INSERT INTO ai_usage (provider, model, purpose, input_tokens, output_tokens, cache_read_tokens, cost_usd, ok, error)
VALUES ('claude', ?, ?, ?, ?, ?, ?, ?, ?)''', [model, purpose, input + cacheWrite, output, cacheRead, c, ok ? 1 : 0, error]);
      if (!ok) Log.warn('ai: $purpose failed: $error');
    } catch (e) {
      Log.warn('ai: cannot record usage', e);
    }
  }
}

/// Google Gemini (AI Studio key) over raw HTTP — usable on the free tier.
/// Free-tier limits are per Google Cloud project and per model (about 20 requests a day
/// on a Flash model), so the work is spread over the free models: calls are made one at
/// a time with a gap between them, a 429 waits as Google asks, and a model whose daily
/// quota is used up is skipped until it resets (midnight Pacific time).
class GeminiClient implements AiClient {
  static const _base = 'https://generativelanguage.googleapis.com/v1beta/models';

  /// The free-tier text models, strongest first (model codes from Google's models page).
  static const models = [
    'gemini-4-hydrogen',
    'gemini-3.8-flash',
    'gemini-3.6-flash',
    'gemini-3.5-flash-lite',
    'gemini-3.1-flash-lite',
  ];

  /// Light work (headline translation, the topic check) runs on the Flash-Lite models
  /// only, so it never uses the daily requests the analysis needs.
  static const _lightModels = ['gemini-3.1-flash-lite', 'gemini-3.5-flash-lite'];
  static const lightPurposes = {'translate', 'scope'};

  // A normal answer takes seconds; a batch of countries on a loaded free-tier model can take minutes.
  static const _maxWait = Duration(seconds: 240);

  String get _key => Settings.instance.secret('geminiApiKey');

  @override
  bool get hasKey => _key.isNotEmpty;

  static Future<void> _gate = Future.value();
  static DateTime _lastCall = DateTime.fromMillisecondsSinceEpoch(0);
  static final Map<String, DateTime> _modelBlocked = {}; // daily quota used, or model not offered
  static final Map<String, DateTime> _modelBusy = {}; // 503 "high demand": tried last for a while
  static String? _lastOk; // the model that answered last
  static bool _schemaInPrompt = false; // set when the API rejects responseJsonSchema
  static bool _restored = false;

  /// The models a purpose may use, in order: the chosen model first for analysis work.
  static List<String> chainFor(String purpose) {
    if (lightPurposes.contains(purpose)) return _lightModels;
    final chosen = Settings.instance.get<String>('geminiModel');
    final first = models.contains(chosen) ? chosen : models.first;
    return [first, ...models.where((m) => m != first)];
  }

  /// After a restart, models whose daily quota was already used today stay skipped,
  /// instead of spending a request to find out again.
  static void _restoreBlocks() {
    if (_restored) return;
    _restored = true;
    try {
      final rows = AppDatabase.instance.db.select('''
SELECT DISTINCT model FROM ai_usage
WHERE provider = 'gemini' AND ok = 0 AND date(at, '-8 hours') = date('now', '-8 hours')
  AND ((error LIKE 'HTTP 429%' AND (error LIKE '%per day%' OR error LIKE '%PerDay%' OR error LIKE '%limit: 0%'))
       OR error LIKE 'HTTP 404%')''');
      for (final r in rows) {
        _modelBlocked['${r['model']}'] = _nextReset();
      }
      if (rows.isNotEmpty) Log.info('gemini: skipped until the daily reset: ${rows.map((r) => r['model']).join(', ')}');
    } catch (e) {
      Log.warn('gemini: cannot read today\'s quota state', e);
    }
  }

  static bool _isBlocked(String m, DateTime now) => _modelBlocked[m] != null && now.isBefore(_modelBlocked[m]!);

  /// Calls made since the daily quota last reset (midnight Pacific ≈ UTC−8).
  static int todayCalls({String? purpose}) {
    final r = AppDatabase.instance.db.select(
        "SELECT COUNT(*) AS n FROM ai_usage WHERE provider = 'gemini' AND date(at, '-8 hours') = date('now', '-8 hours')"
        "${purpose == null ? '' : ' AND purpose = ?'}",
        [?purpose]);
    return (r.first['n'] as num).toInt();
  }

  /// True when every model the purpose may use has run out of free requests for today.
  static bool blockedFor(String purpose) {
    _restoreBlocks();
    final now = DateTime.now().toUtc();
    return chainFor(purpose).every((m) => _isBlocked(m, now));
  }

  /// The analysis models are all used up for today.
  static bool get blocked => blockedFor('analyse_deep');

  static DateTime _nextReset() {
    final pacific = DateTime.now().toUtc().subtract(const Duration(hours: 8));
    return DateTime.utc(pacific.year, pacific.month, pacific.day + 1, 8, 5);
  }

  @override
  Future<AiResult> json({
    required String purpose,
    required String system,
    required String user,
    required Map<String, dynamic> schema,
    String effort = 'low',
    int maxTokens = 8000,
    Duration timeout = const Duration(minutes: 4),
  }) {
    // One request at a time, across the whole app.
    final c = Completer<AiResult>();
    _gate = _gate.then((_) async {
      try {
        c.complete(await _call(purpose, system, user, schema, maxTokens, timeout));
      } catch (e, s) {
        c.completeError(e, s);
      }
    });
    return c.future;
  }

  Future<AiResult> _call(String purpose, String system, String user, Map<String, dynamic> schema, int maxTokens,
      Duration timeout) async {
    if (!hasKey) throw AiError('no_key', 'Gemini API key is not set');
    _restoreBlocks();
    final cap = Settings.instance.get<int>('geminiDailyCap');
    if (cap > 0 && todayCalls() >= cap) throw AiError('quota', 'daily request cap ($cap) reached');

    // The purpose's models in order: a busy (503) or exhausted model hands over to the next.
    final now = DateTime.now().toUtc();
    final usable = chainFor(purpose).where((m) => !_isBlocked(m, now)).toList();
    bool isBusy(String m) => _modelBusy[m] != null && now.isBefore(_modelBusy[m]!);
    // Models that were busy a moment ago go to the end, so a call starts with one that answers;
    // when all are busy, the one that answered last goes first.
    final busyNow = usable.where(isBusy).toList()
      ..sort((a, b) => (b == _lastOk ? 1 : 0) - (a == _lastOk ? 1 : 0));
    final chain = [...usable.where((m) => !isBusy(m)), ...busyNow];
    if (chain.isEmpty) throw AiError('quota', 'daily free quota used on every model for $purpose');
    var mi = 0;
    var model = chain.first;
    var busy = 0; // 5xx answers from the current model
    for (var attempt = 0;; attempt++) {
      // Space requests out so the per-minute limit is not reached.
      final gap = Duration(seconds: Settings.instance.get<int>('geminiGapSec'));
      final wait = _lastCall.add(gap).difference(DateTime.now());
      if (wait > Duration.zero) await Future<void>.delayed(wait);
      _lastCall = DateTime.now();

      final body = <String, dynamic>{
        'systemInstruction': {
          'parts': [
            {'text': _schemaInPrompt ? '$system\n\nReply with JSON only, matching this JSON Schema:\n${jsonEncode(schema)}' : system},
          ],
        },
        'contents': [
          {
            'role': 'user',
            'parts': [
              {'text': user},
            ],
          },
        ],
        'generationConfig': {
          'responseMimeType': 'application/json',
          if (!_schemaInPrompt) 'responseJsonSchema': schema,
          // Thinking tokens share this limit on Gemini, so allow room beyond the answer itself.
          'maxOutputTokens': (maxTokens * 2).clamp(4096, 65536),
          'temperature': 0.2,
        },
      };

      final limit = timeout < _maxWait ? timeout : _maxWait;
      http.Response res;
      try {
        res = await http
            .post(Uri.parse('$_base/$model:generateContent'),
                headers: {'content-type': 'application/json', 'x-goog-api-key': _key},
                body: utf8.encode(jsonEncode(body)))
            .timeout(limit);
      } on TimeoutException {
        // A model that does not answer in time is treated like a busy one.
        _usage(purpose, model, null, false, 'timeout');
        _modelBusy[model] = DateTime.now().toUtc().add(const Duration(minutes: 15));
        if (mi + 1 < chain.length && attempt < 8) {
          model = chain[++mi];
          busy = 0;
          Log.info('gemini: no answer in time, switching to $model');
          continue;
        }
        throw AiError('timeout', 'no answer within ${limit.inSeconds}s');
      } catch (e) {
        _usage(purpose, model, null, false, 'network: $e');
        throw AiError('network', '$e');
      }

      Map<String, dynamic> data;
      try {
        data = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
      } catch (_) {
        _usage(purpose, model, null, false, 'HTTP ${res.statusCode}');
        throw AiError('server', 'HTTP ${res.statusCode}');
      }

      if (res.statusCode != 200) {
        final err = data['error'] is Map ? data['error'] as Map : const {};
        final msg = '${err['message'] ?? 'HTTP ${res.statusCode}'}';
        final status = '${err['status'] ?? ''}';
        _usage(purpose, model, null, false, 'HTTP ${res.statusCode} $status: $msg');
        if (res.statusCode == 404) {
          // A model this key is not offered (renamed or withdrawn): skip it for today.
          _modelBlocked[model] = _nextReset();
          if (mi + 1 < chain.length) {
            model = chain[++mi];
            busy = 0;
            Log.info('gemini: model not available, switching to $model');
            continue;
          }
          throw AiError('quota', 'no available model for $purpose: $msg');
        }
        if (res.statusCode == 429) {
          final details = jsonEncode(err['details'] ?? const []);
          final daily = details.contains('PerDay') || msg.contains('limit: 0') || msg.toLowerCase().contains('per day');
          if (daily) {
            // Free quotas are per model: move on to the next one before giving up for the day.
            _modelBlocked[model] = _nextReset();
            if (mi + 1 < chain.length) {
              model = chain[++mi];
              busy = 0;
              Log.info('gemini: daily quota used, switching to $model');
              continue;
            }
            throw AiError('quota', msg);
          }
          if (attempt < 3) {
            final m = RegExp(r'"retryDelay"\s*:\s*"(\d+)').firstMatch(details);
            final secs = (int.tryParse(m?.group(1) ?? '') ?? 30).clamp(5, 120);
            Log.info('gemini: rate limited, waiting ${secs}s');
            await Future<void>.delayed(Duration(seconds: secs + 2));
            continue;
          }
          throw AiError('rate_limit', msg);
        }
        if (res.statusCode == 400 && !_schemaInPrompt && msg.toLowerCase().contains('schema')) {
          // Older/other models: keep the schema in the instructions instead.
          _schemaInPrompt = true;
          Log.warn('gemini: responseJsonSchema rejected, schema moved to the prompt: $msg');
          if (attempt < 3) continue;
        }
        if (status == 'FAILED_PRECONDITION' || msg.toLowerCase().contains('location')) throw AiError('region', msg);
        final kind = switch (res.statusCode) {
          401 || 403 => 'auth',
          400 when msg.contains('API key') => 'auth',
          >= 500 => 'server',
          _ => 'server',
        };
        if (kind == 'server' && res.statusCode >= 500 && attempt < 8) {
          if (++busy >= 2 && mi + 1 < chain.length) {
            _modelBusy[model] = DateTime.now().toUtc().add(const Duration(minutes: 15));
            model = chain[++mi];
            busy = 0;
            Log.info('gemini: model busy, switching to $model');
          } else {
            await Future<void>.delayed(const Duration(seconds: 15));
          }
          continue;
        }
        throw AiError(kind, msg);
      }

      final usage = data['usageMetadata'] as Map<String, dynamic>?;
      final usedModel = (data['modelVersion'] as String?) ?? model;
      final block = (data['promptFeedback'] as Map?)?['blockReason'];
      final cands = data['candidates'] as List? ?? const [];
      if (block != null || cands.isEmpty) {
        _usage(purpose, usedModel, usage, false, 'blocked: ${block ?? 'no candidates'}');
        throw AiError('refusal', 'the model declined this request');
      }
      final cand = cands.first as Map<String, dynamic>;
      final finish = cand['finishReason'] as String? ?? 'STOP';
      if (finish == 'MAX_TOKENS') {
        _usage(purpose, usedModel, usage, false, 'max_tokens');
        throw AiError('truncated', 'output was cut at maxOutputTokens');
      }
      if (finish != 'STOP') {
        _usage(purpose, usedModel, usage, false, 'finish: $finish');
        throw AiError('refusal', 'stopped: $finish');
      }
      final parts = ((cand['content'] as Map?)?['parts'] as List?) ?? const [];
      var text = parts
          .where((p) => p is Map && p['thought'] != true && p['text'] is String)
          .map((p) => p['text'] as String)
          .join()
          .trim();
      // Tolerate a fenced reply when the schema was given in the prompt.
      final fence = RegExp(r'^```(?:json)?\s*([\s\S]*?)\s*```$').firstMatch(text);
      if (fence != null) text = fence.group(1)!;
      try {
        final out = cleanAiJson(jsonDecode(text) as Map<String, dynamic>);
        _usage(purpose, usedModel, usage, true, null);
        _modelBusy.remove(model);
        _lastOk = model;
        return AiResult(out, usedModel);
      } catch (e) {
        _usage(purpose, usedModel, usage, false, 'bad json');
        throw AiError('bad_output', 'response was not valid JSON');
      }
    }
  }

  void _usage(String purpose, String model, Map<String, dynamic>? u, bool ok, String? error) {
    try {
      final input = (u?['promptTokenCount'] as num?)?.toInt() ?? 0;
      final output = ((u?['candidatesTokenCount'] as num?)?.toInt() ?? 0) + ((u?['thoughtsTokenCount'] as num?)?.toInt() ?? 0);
      final cached = (u?['cachedContentTokenCount'] as num?)?.toInt() ?? 0;
      // Free tier: no charge.
      AppDatabase.instance.db.execute('''
INSERT INTO ai_usage (provider, model, purpose, input_tokens, output_tokens, cache_read_tokens, cost_usd, ok, error)
VALUES ('gemini', ?, ?, ?, ?, ?, 0, ?, ?)''', [model, purpose, input, output, cached, ok ? 1 : 0, error]);
      if (!ok) Log.warn('ai(gemini): $purpose failed: $error');
    } catch (e) {
      Log.warn('ai: cannot record usage', e);
    }
  }
}
