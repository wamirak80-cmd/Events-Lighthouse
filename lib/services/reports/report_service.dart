import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../../core/dates.dart';
import '../../core/log.dart';
import '../../core/paths.dart';
import '../../data/database.dart';
import 'docx_writer.dart';
import 'pdf_writer.dart';
import 'report_model.dart';

class ReportFile {
  ReportFile(this.id, this.day, this.kind, this.lang, this.pdf, this.docx, this.created);
  final int id;
  final String day, kind, lang;
  final String? pdf, docx;
  final DateTime created; // UTC
}

/// Writes the two daily reports (news and analysis), in Arabic and English, as PDF and Word,
/// to storage\reports\<day>\. Files are never overwritten or removed: each run adds new ones.
class ReportService {
  static bool _busy = false;
  static final ValueNotifier<int> revision = ValueNotifier(0);

  static const _issuer = {'ar': 'مديرية التعاون الدولي', 'en': 'International Cooperation Directorate'};
  static const _ministry = {'ar': 'جمهورية العراق — وزارة الداخلية', 'en': 'Republic of Iraq — Ministry of Interior'};

  static String _generated(String lang) {
    final b = Dates.baghdadNow();
    final at = '${b.year}-${Dates.two(b.month)}-${Dates.two(b.day)} ${Dates.two(b.hour)}:${Dates.two(b.minute)}';
    return lang == 'ar'
        ? 'أُعدّ بواسطة «فنار الأحداث» من مصادر مفتوحة، $at بتوقيت بغداد. كل بند مرتبط بمصدره وتاريخه.'
        : 'Prepared by Events Lighthouse from open sources, $at Baghdad time. Every item links to its source and date.';
  }

  /// [force] = staff pressed "Create now". Otherwise a run within the last hour is enough.
  static Future<List<String>> generate(String day, {bool force = false}) async {
    if (_busy) return const [];
    final db = AppDatabase.instance.db;
    if (!force) {
      final recent = db.select(
          "SELECT 1 FROM reports WHERE day = ? AND created_at >= datetime('now', '-60 minutes') LIMIT 1", [day]);
      if (recent.isNotEmpty) return const [];
    }
    _busy = true;
    final written = <String>[];
    try {
      final dir = Directory(p.join(AppPaths.reports, day))..createSync(recursive: true);
      final b = Dates.baghdadNow();
      var stamp = '${Dates.two(b.hour)}${Dates.two(b.minute)}';
      if (dir.listSync().any((f) => p.basename(f.path).contains('_$stamp.'))) stamp += Dates.two(b.second);

      for (final lang in const ['ar', 'en']) {
        final builder = ReportBuilder(day, lang);
        for (final doc in [builder.news(), builder.analysis()]) {
          if (doc.kind == 'analysis' && doc.isEmpty) continue; // no analysis yet for this day
          final base = p.join(dir.path, '${doc.kind}_${lang}_$stamp');
          String? pdfPath, docxPath;
          try {
            final bytes = await PdfWriter.build(doc, issuer: _issuer[lang]!, ministry: _ministry[lang]!, generated: _generated(lang));
            pdfPath = '$base.pdf';
            File(pdfPath).writeAsBytesSync(bytes);
            written.add(pdfPath);
          } catch (e, s) {
            Log.error('report pdf ${doc.kind} $lang', e, s);
          }
          try {
            final bytes = await DocxWriter.build(doc, issuer: _issuer[lang]!, ministry: _ministry[lang]!, generated: _generated(lang));
            docxPath = '$base.docx';
            File(docxPath).writeAsBytesSync(bytes);
            written.add(docxPath);
          } catch (e, s) {
            Log.error('report docx ${doc.kind} $lang', e, s);
          }
          if (pdfPath != null || docxPath != null) {
            db.execute('INSERT INTO reports (day, kind, lang, pdf_path, docx_path) VALUES (?, ?, ?, ?, ?)',
                [day, doc.kind, lang, pdfPath, docxPath]);
          }
        }
      }
      Log.info('reports: $day → ${written.length} files');
    } finally {
      _busy = false;
      revision.value++;
    }
    return written;
  }

  static List<ReportFile> list({int limit = 400}) => [
        for (final r in AppDatabase.instance.db.select(
            'SELECT id, day, kind, lang, pdf_path, docx_path, created_at FROM reports ORDER BY created_at DESC, id DESC LIMIT ?', [limit]))
          ReportFile(r['id'] as int, r['day'] as String, r['kind'] as String, r['lang'] as String, r['pdf_path'] as String?,
              r['docx_path'] as String?, DateTime.parse('${r['created_at']}Z'.replaceFirst(' ', 'T'))),
      ];

  static String folderOf(String day) => p.join(AppPaths.reports, day);
}
