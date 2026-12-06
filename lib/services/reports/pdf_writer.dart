import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:path/path.dart' as p;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'report_model.dart';

/// One A4 page. If the content is longer than the page it is scaled down to fit,
/// so the report always stays on a single page.
class PdfWriter {
  static pw.Font? _regular, _bold;
  static Uint8List? _moi, _dept;

  static Future<void> _load() async {
    _regular ??= pw.Font.ttf(await rootBundle.load('assets/fonts/Cairo-Regular.ttf'));
    _bold ??= pw.Font.ttf(await rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    _moi ??= (await rootBundle.load('assets/logos/moi_logo.png')).buffer.asUint8List();
    _dept ??= (await rootBundle.load('assets/logos/dept_logo.jpg')).buffer.asUint8List();
    if (_fallback == null) {
      // Characters Cairo lacks (other scripts, symbols): Windows' own fonts, when present.
      _fallback = [];
      for (final name in const ['arial.ttf', 'segoeui.ttf', 'seguisym.ttf']) {
        final f = File(p.join(Platform.environment['WINDIR'] ?? r'C:\Windows', 'Fonts', name));
        try {
          if (f.existsSync()) _fallback!.add(pw.Font.ttf(ByteData.sublistView(f.readAsBytesSync())));
        } catch (_) {}
      }
    }
  }

  static List<pw.Font>? _fallback;

  // Letters that connect to the following letter (dual-joining), incl. tatweel.
  static final _dual = RegExp('[ئبت-خس-غـ-هيىپچڤگی]');
  static final _arabicLetter = RegExp('[ء-يٱ-ۓ]');
  static final _harakat = RegExp('[ً-ْٰ]');

  /// Works around two gaps of the PDF library with the Cairo font:
  /// - Cairo has no isolated-yeh presentation glyph (U+FEF1); U+FEEF maps to the same
  ///   dotted-yeh glyph in Cairo, so an isolated ي is written as U+FEEF.
  /// - Diacritics would need presentation forms Cairo lacks; they are left out.
  static String _fix(String s, bool rtl) {
    var t = s.replaceAll(_harakat, '');
    if (t.contains('ي')) {
      final b = StringBuffer();
      for (var i = 0; i < t.length; i++) {
        final c = t[i];
        if (c == 'ي') {
          final prevJoins = i > 0 && _dual.hasMatch(t[i - 1]);
          final nextJoins = i + 1 < t.length && _arabicLetter.hasMatch(t[i + 1]);
          if (!prevJoins && !nextJoins) {
            b.write('ﻯ');
            continue;
          }
        }
        b.write(c);
      }
      t = b.toString();
    }
    return t;
  }

  static const _navy = PdfColor.fromInt(0xFF0B1F44);
  static const _gold = PdfColor.fromInt(0xFFB08A2E);
  static const _dim = PdfColor.fromInt(0xFF555555);
  static const _link = PdfColor.fromInt(0xFF1F4E9A);

  static Future<Uint8List> build(ReportDoc d, {required String issuer, required String ministry, required String generated}) async {
    await _load();
    final dir = d.rtl ? pw.TextDirection.rtl : pw.TextDirection.ltr;
    final theme = pw.ThemeData.withFont(base: _regular!, bold: _bold!, fontFallback: _fallback!);
    final doc = pw.Document(title: d.title, author: issuer, creator: 'Events Lighthouse');
    const margin = 28.0;
    final contentWidth = PdfPageFormat.a4.width - margin * 2;

    String f(String s) => _fix(s, d.rtl);

    pw.TextSpan span(RSpan s, double size) => pw.TextSpan(
          text: f(s.text),
          style: pw.TextStyle(
            fontSize: s.dim ? size - 1.5 : size,
            fontWeight: s.bold ? pw.FontWeight.bold : pw.FontWeight.normal,
            color: s.url != null ? _link : (s.dim ? _dim : PdfColors.black),
          ),
          annotation: s.url == null ? null : pw.AnnotationUrl(s.url!),
        );

    pw.Widget block(RBlock b) => switch (b) {
          RHeading h => pw.Container(
              margin: const pw.EdgeInsets.only(top: 8, bottom: 3),
              padding: const pw.EdgeInsets.only(bottom: 2),
              decoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _gold, width: 1.2))),
              child: pw.Text(f(h.text), style: pw.TextStyle(fontSize: 12.5, fontWeight: pw.FontWeight.bold, color: _navy)),
            ),
          RPara p => pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
              child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                if (p.bullet)
                  pw.Padding(
                    padding: const pw.EdgeInsetsDirectional.only(end: 4, top: 5),
                    child: pw.Container(width: 3.5, height: 3.5, color: _gold),
                  ),
                pw.Expanded(
                  child: pw.RichText(
                    textAlign: d.rtl ? pw.TextAlign.justify : pw.TextAlign.left,
                    text: pw.TextSpan(children: [for (final s in p.spans) span(s, 10)]),
                  ),
                ),
              ]),
            ),
          RTable t => pw.Table(
              border: pw.TableBorder.all(color: PdfColors.grey500, width: 0.5),
              columnWidths: {for (var i = 0; i < t.widths.length; i++) i: pw.FlexColumnWidth(t.widths[i])},
              children: [
                pw.TableRow(
                  decoration: const pw.BoxDecoration(color: _navy),
                  children: [
                    for (final h in t.header)
                      pw.Padding(
                        padding: const pw.EdgeInsets.all(3),
                        child: pw.Text(f(h), style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold, color: PdfColors.white)),
                      ),
                  ],
                ),
                for (final r in t.rows)
                  pw.TableRow(children: [
                    for (final c in r)
                      pw.Padding(
                        padding: const pw.EdgeInsets.all(3),
                        child: pw.RichText(text: pw.TextSpan(children: [for (final s in c) span(s, 9)])),
                      ),
                  ]),
              ],
            ),
        };

    final header = pw.Container(
      padding: const pw.EdgeInsets.only(bottom: 6),
      decoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _gold, width: 2))),
      child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.center, children: [
        pw.Image(pw.MemoryImage(_moi!), width: 58, height: 58),
        pw.Expanded(
          child: pw.Column(children: [
            pw.Text(f(ministry), style: pw.TextStyle(fontSize: 10, color: _dim)),
            pw.Text(f(issuer), style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: _navy)),
            pw.SizedBox(height: 2),
            pw.Text(f(d.title), style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold, color: _navy)),
            pw.Text(f(d.dateLines.join('   |   ')), style: const pw.TextStyle(fontSize: 9.5, color: _dim)),
          ]),
        ),
        pw.Image(pw.MemoryImage(_dept!), width: 58, height: 58),
      ]),
    );

    doc.addPage(pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(margin),
      textDirection: dir,
      theme: theme,
      build: (_) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
        header,
        pw.SizedBox(height: 4),
        pw.Expanded(
          child: pw.FittedBox(
            fit: pw.BoxFit.scaleDown,
            alignment: pw.Alignment.topCenter,
            child: pw.SizedBox(
              width: contentWidth,
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                children: d.blocks.isEmpty
                    ? [pw.Text(f(d.rtl ? 'لا توجد مادة لهذا اليوم.' : 'No material for this day.'))]
                    : [for (final b in d.blocks) block(b)],
              ),
            ),
          ),
        ),
        pw.Container(
          padding: const pw.EdgeInsets.only(top: 3),
          decoration: const pw.BoxDecoration(border: pw.Border(top: pw.BorderSide(color: _gold, width: 0.8))),
          child: pw.Text(f(generated), style: const pw.TextStyle(fontSize: 7.5, color: _dim)),
        ),
      ]),
    ));
    return doc.save();
  }
}
