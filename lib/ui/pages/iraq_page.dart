import 'package:material_ui/material_ui.dart';

import '../../core/i18n.dart';
import '../../core/settings.dart';
import '../../data/insights_repo.dart';
import '../../data/news_repo.dart';
import '../../services/ai/iraq_status_service.dart';
import '../theme.dart';
import '../widgets.dart';

/// The effect of events on Iraq: the status, what set it, and the news and threats naming Iraq.
class IraqPage extends StatelessWidget {
  const IraqPage({super.key});

  @override
  Widget build(BuildContext context) {
    final news = NewsRepo.byIds(IraqStatusService.recentNewsIds());
    final threats = InsightsRepo.threats(status: 'active')
        .where((t) => IraqStatusService.mentionsIraq('${t.title ?? ''} ${t.desc ?? ''}'))
        .toList();
    return ListView(padding: EdgeInsets.all(context.s(18)), children: [
      GoldPanel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const IraqStatusBox(),
          if (threats.isNotEmpty) SectionTitle(tr('p_threats')),
          for (final t in threats)
            Padding(
              padding: EdgeInsets.only(bottom: context.s(8)),
              child: Text('• ${t.title ?? ''}${t.desc == null ? '' : '\n${t.desc}'}',
                  style: TextStyle(fontSize: context.s(16))),
            ),
          if (news.isNotEmpty) SectionTitle(tr('iraq_news')),
          SourceList(news),
        ]),
      ),
    ]);
  }
}

/// The status in its colour, with its reasons.
class IraqStatusBox extends StatelessWidget {
  const IraqStatusBox({super.key});

  @override
  Widget build(BuildContext context) {
    final iraq = IraqStatusService.current();
    final arabic = Settings.instance.isArabic;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionTitle(tr('iraq_status')),
      Container(
        padding: EdgeInsets.all(context.s(10)),
        color: tensionColor(iraq.level),
        child: Text(iraq.level == null ? tr('iraq_unknown') : tr('iraq_lv_${iraq.level}'),
            textAlign: TextAlign.center,
            style: TextStyle(
                fontSize: context.s(24),
                fontWeight: FontWeight.w900,
                color: iraq.level == 2 || iraq.level == 3 ? Colors.black : Colors.white)),
      ),
      for (final r in iraq.reasons)
        Padding(
          padding: EdgeInsets.only(top: context.s(6)),
          child: Text('• ${(arabic ? r['ar'] : r['en']) ?? r['ar'] ?? r['en']} (${r['day']})',
              style: TextStyle(fontSize: context.s(16))),
        ),
      DimNote(tr('iraq_auto'), size: 14),
    ]);
  }
}
