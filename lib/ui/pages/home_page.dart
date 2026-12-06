import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../core/i18n.dart';
import '../../core/settings.dart';
import '../../core/system.dart';
import '../../data/analysis_repo.dart';
import '../../data/news_repo.dart';
import '../../services/ai/ai_client.dart';
import '../../services/ai/analysis_service.dart';
import '../../services/news_service.dart';
import '../theme.dart';
import '../widgets.dart';

/// Home: today's digest (top five developments, threat index, what changed since the
/// previous day — all computed from the stored assessments), then the latest news.
class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([NewsService.instance.revision, AnalysisService.instance.revision]),
      builder: (context, _) {
        final news = NewsRepo.latest(limit: 40).where((n) => n.sourceType != 'think_tank').toList();
        final think = NewsRepo.latest(limit: 20, sourceType: 'think_tank');
        return Padding(
          padding: EdgeInsets.all(context.s(20)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _TopBar(),
              SizedBox(height: context.s(14)),
              SizedBox(height: context.s(330), child: const _Digest()),
              SizedBox(height: context.s(16)),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(flex: 3, child: GoldPanel(title: tr('latest_news'), child: _NewsList(items: news))),
                    SizedBox(width: context.s(18)),
                    Expanded(flex: 2, child: GoldPanel(title: tr('latest_think'), child: _NewsList(items: think))),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _TopBar extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: NewsService.instance,
      builder: (context, _) {
        final svc = NewsService.instance;
        return Row(
          children: [
            Text('${NewsRepo.countAll()} ${tr('stored_items')}',
                style: TextStyle(fontSize: context.s(19), color: AppColors.textDim)),
            SizedBox(width: context.s(18)),
            Expanded(
              child: ListenableBuilder(
                listenable: AnalysisService.instance,
                builder: (context, _) {
                  final an = AnalysisService.instance;
                  final String msg;
                  if (an.running) {
                    msg = '${tr('analysing')} ${an.done}/${an.total}';
                  } else if (!AiClient.current().hasKey) {
                    msg = tr('ai_needs_key');
                  } else {
                    msg = '';
                  }
                  return Text(msg,
                      style: TextStyle(fontSize: context.s(16), color: AppColors.textDim.withValues(alpha: 0.9)));
                },
              ),
            ),
            FilledButton.icon(
              onPressed: svc.busy ? null : svc.refreshNow,
              icon: Icon(Icons.refresh, size: context.s(22)),
              label: Text(svc.busy ? tr('updating') : tr('refresh_now'), style: TextStyle(fontSize: context.s(18))),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.gold,
                foregroundColor: AppColors.navyDeep,
                padding: EdgeInsets.symmetric(horizontal: context.s(18), vertical: context.s(12)),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _Digest extends StatelessWidget {
  const _Digest();

  @override
  Widget build(BuildContext context) {
    final day = AnalysisRepo.latestDay();
    if (day == null) {
      return GoldPanel(
        title: tr('top_five'),
        child: Center(child: DimNote(AiClient.current().hasKey ? tr('digest_waiting') : tr('ai_needs_key'), size: 19)),
      );
    }
    final top = AnalysisRepo.topDevelopments(day);
    final index = AnalysisRepo.threatIndex(day);
    final changes = AnalysisRepo.changes(day);
    return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(
        flex: 5,
        child: GoldPanel(
          title: '${tr('top_five')} · $day',
          child: top.isEmpty
              ? DimNote(tr('no_developments'))
              : ListView.separated(
                  itemCount: top.length,
                  separatorBuilder: (_, _) => Divider(height: context.s(10)),
                  itemBuilder: (context, i) {
                    final t = top[i];
                    return InkWell(
                      onTap: t.country == null ? null : () => AppNav.openCountry(t.country!.id),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${i + 1}', style: TextStyle(fontSize: context.s(24), fontWeight: FontWeight.w900, color: AppColors.gold)),
                        SizedBox(width: context.s(12)),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(t.title, style: TextStyle(fontSize: context.s(19), fontWeight: FontWeight.w700, height: 1.3)),
                            Row(children: [
                              if (t.country != null)
                                Text(t.country!.name, style: TextStyle(fontSize: context.s(15), color: AppColors.goldLight)),
                              Text('  ·  ${t.sources} ${tr('sources_n')}',
                                  style: TextStyle(fontSize: context.s(15), color: AppColors.textDim)),
                              SizedBox(width: context.s(10)),
                              Expanded(child: RefMarks(NewsRepo.byIds(t.ids.take(3).toList()))),
                            ]),
                          ]),
                        ),
                      ]),
                    );
                  },
                ),
        ),
      ),
      SizedBox(width: context.s(16)),
      SizedBox(
        width: context.s(300),
        child: GoldPanel(
          title: tr('threat_index'),
          child: index == null
              ? DimNote(tr('t_none'))
              : Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  SizedBox(
                    width: context.s(150),
                    height: context.s(150),
                    child: Stack(alignment: Alignment.center, children: [
                      SizedBox.expand(
                        child: CircularProgressIndicator(
                          value: index / 100,
                          strokeWidth: context.s(14),
                          backgroundColor: AppColors.navyLight,
                          color: tensionColor(1 + (index / 25).round()),
                        ),
                      ),
                      Text('$index', style: TextStyle(fontSize: context.s(46), fontWeight: FontWeight.w900)),
                    ]),
                  ),
                  SizedBox(height: context.s(8)),
                  DimNote(tr('threat_index_note'), size: 13),
                ]),
        ),
      ),
      SizedBox(width: context.s(16)),
      Expanded(
        flex: 3,
        child: GoldPanel(
          title: tr('changed_since'),
          child: changes.isEmpty
              ? DimNote(tr('no_changes'))
              : ListView(children: [
                  for (final c in changes)
                    InkWell(
                      onTap: () => AppNav.openCountry(c.country.id),
                      child: Padding(
                        padding: EdgeInsets.symmetric(vertical: context.s(4)),
                        child: Row(children: [
                          Icon(c.after! > c.before! ? Icons.arrow_upward : Icons.arrow_downward,
                              color: c.after! > c.before! ? const Color(0xFFE07B35) : AppColors.ok, size: context.s(22)),
                          SizedBox(width: context.s(8)),
                          Expanded(child: Text(c.country.name, style: TextStyle(fontSize: context.s(18), fontWeight: FontWeight.w700))),
                          Text('${c.before} → ${c.after}', style: TextStyle(fontSize: context.s(18), color: AppColors.goldLight)),
                        ]),
                      ),
                    ),
                ]),
        ),
      ),
    ]);
  }
}

class _NewsList extends StatelessWidget {
  const _NewsList({required this.items});

  final List<NewsItem> items;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return Center(child: Text(tr('no_news_yet'), style: TextStyle(fontSize: context.s(20), color: AppColors.textDim)));
    }
    final ar = Settings.instance.isArabic;
    return ListView.separated(
      itemCount: items.length,
      separatorBuilder: (_, _) => Divider(color: AppColors.navyLight, height: context.s(18)),
      itemBuilder: (context, i) {
        final n = items[i];
        return InkWell(
          onTap: () => SystemHelper.openUrl(n.url),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (n.breaking)
                    Container(
                      margin: EdgeInsetsDirectional.only(end: context.s(8)),
                      padding: EdgeInsets.symmetric(horizontal: context.s(8)),
                      decoration: BoxDecoration(
                          color: AppColors.breaking, borderRadius: BorderRadius.circular(context.s(4))),
                      child: Text(tr('breaking'),
                          style: TextStyle(fontSize: context.s(15), fontWeight: FontWeight.w800, color: Colors.white)),
                    ),
                  Text('(${n.sourceLabel(ar)})',
                      style: TextStyle(fontSize: context.s(16), color: AppColors.gold, fontWeight: FontWeight.w700)),
                  const Spacer(),
                  Text(Dates.stamp(n.published, ar), style: TextStyle(fontSize: context.s(15), color: AppColors.textDim)),
                ],
              ),
              Text(n.title, style: TextStyle(fontSize: context.s(21), fontWeight: FontWeight.w700, height: 1.35)),
              if (n.summary != null)
                Text(n.summary!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: context.s(16), color: AppColors.textDim, height: 1.4)),
            ],
          ),
        );
      },
    );
  }
}
