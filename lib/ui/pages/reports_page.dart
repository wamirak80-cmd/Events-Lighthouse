import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../core/i18n.dart';
import '../../core/paths.dart';
import '../../core/settings.dart';
import '../../core/system.dart';
import '../../services/ai/analysis_service.dart';
import '../../services/reports/report_service.dart';
import '../theme.dart';
import '../widgets.dart';

/// The daily reports, by day. Every run adds files; nothing is replaced or removed.
class ReportsPage extends StatefulWidget {
  const ReportsPage({super.key});

  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage> {
  bool _busy = false;
  String? _msg;

  Future<void> _create() async {
    setState(() {
      _busy = true;
      _msg = null;
    });
    try {
      final files = await ReportService.generate(AnalysisService.today(), force: true);
      _msg = files.isEmpty ? tr('rp_none_created') : '${tr('rp_created')}: ${files.length}';
    } catch (_) {
      _msg = tr('rp_failed');
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final ar = Settings.instance.isArabic;
    return ValueListenableBuilder<int>(
      valueListenable: ReportService.revision,
      builder: (context, _, _) {
        final all = ReportService.list();
        final byDay = <String, List<ReportFile>>{};
        for (final r in all) {
          byDay.putIfAbsent(r.day, () => []).add(r);
        }
        return Padding(
          padding: EdgeInsets.all(context.s(18)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Text(tr('p_reports'), style: TextStyle(fontSize: context.s(30), fontWeight: FontWeight.w800, color: AppColors.goldLight)),
              const Spacer(),
              if (_msg != null) Padding(padding: EdgeInsetsDirectional.only(end: context.s(12)), child: DimNote(_msg!, size: 16)),
              OutlinedButton.icon(
                onPressed: () => SystemHelper.openFolder(AppPaths.reports),
                icon: const Icon(Icons.folder_open),
                label: Text(tr('open_folder')),
              ),
              SizedBox(width: context.s(10)),
              FilledButton.icon(
                onPressed: _busy ? null : _create,
                icon: _busy
                    ? SizedBox(width: context.s(18), height: context.s(18), child: const CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.picture_as_pdf_outlined),
                label: Text(_busy ? tr('rp_creating') : tr('rp_create')),
                style: FilledButton.styleFrom(backgroundColor: AppColors.gold, foregroundColor: AppColors.navyDeep),
              ),
            ]),
            SizedBox(height: context.s(6)),
            DimNote(tr('rp_note'), size: 15),
            SizedBox(height: context.s(10)),
            Expanded(
              child: byDay.isEmpty
                  ? Center(child: DimNote(tr('rp_none')))
                  : ListView(children: [
                      for (final e in byDay.entries) ...[
                        SectionTitle(Dates.gregorianLine(DateTime.parse(e.key), ar),
                            trailing: TextButton.icon(
                              onPressed: () => SystemHelper.openFolder(ReportService.folderOf(e.key)),
                              icon: const Icon(Icons.folder_outlined),
                              label: Text(tr('open_folder')),
                            )),
                        for (final r in e.value) _row(context, r),
                      ],
                    ]),
            ),
          ]),
        );
      },
    );
  }

  Widget _row(BuildContext context, ReportFile r) {
    final ar = Settings.instance.isArabic;
    final fs = context.s(18);
    return Padding(
      padding: EdgeInsets.only(bottom: context.s(6)),
      child: GoldPanel(
        padding: EdgeInsets.symmetric(horizontal: context.s(14), vertical: context.s(8)),
        child: Row(children: [
          Icon(r.kind == 'news' ? Icons.newspaper : Icons.analytics_outlined, color: AppColors.gold, size: context.s(26)),
          SizedBox(width: context.s(10)),
          Expanded(
            child: Text('${tr('rp_${r.kind}')} · ${r.lang == 'ar' ? tr('arabic') : tr('english')}',
                style: TextStyle(fontSize: fs, fontWeight: FontWeight.w700)),
          ),
          DimNote(Dates.stamp(r.created, ar), size: 15),
          SizedBox(width: context.s(14)),
          if (r.pdf != null)
            TextButton.icon(
              onPressed: () => SystemHelper.openPath(r.pdf!),
              icon: const Icon(Icons.picture_as_pdf),
              label: const Text('PDF'),
            ),
          if (r.docx != null)
            TextButton.icon(
              onPressed: () => SystemHelper.openPath(r.docx!),
              icon: const Icon(Icons.description),
              label: const Text('Word'),
            ),
        ]),
      ),
    );
  }
}
