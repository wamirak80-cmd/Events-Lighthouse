import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart' show rootBundle;

import 'report_model.dart';

/// A plain Word document (Office Open XML) written by hand: A4, narrow margins,
/// right-to-left for Arabic, links to every source, the two logos in the header row.
class DocxWriter {
  static Uint8List? _moi, _dept;

  static Future<void> _load() async {
    _moi ??= (await rootBundle.load('assets/logos/moi_logo.png')).buffer.asUint8List();
    _dept ??= (await rootBundle.load('assets/logos/dept_logo.jpg')).buffer.asUint8List();
  }

  static String _x(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'), '');

  /// Pixel size of a PNG or JPEG, for the aspect ratio.
  static (int, int) _size(Uint8List b) {
    if (b.length > 24 && b[0] == 0x89 && b[1] == 0x50) {
      final d = ByteData.sublistView(b);
      return (d.getUint32(16), d.getUint32(20));
    }
    var i = 2;
    while (i + 9 < b.length) {
      if (b[i] != 0xFF) {
        i++;
        continue;
      }
      final m = b[i + 1];
      final len = (b[i + 2] << 8) | b[i + 3];
      if (m >= 0xC0 && m <= 0xCF && m != 0xC4 && m != 0xC8 && m != 0xCC) {
        return ((b[i + 7] << 8) | b[i + 8], (b[i + 5] << 8) | b[i + 6]);
      }
      i += 2 + len;
    }
    return (1, 1);
  }

  static Future<Uint8List> build(ReportDoc d, {required String issuer, required String ministry, required String generated}) async {
    await _load();
    final rtl = d.rtl;
    final links = <String>[]; // relationship targets, rId = 'rL<index>'

    String rPr({bool bold = false, double size = 10, String? color, bool link = false}) {
      final hs = (size * 2).round();
      return '<w:rPr><w:rFonts w:ascii="Arial" w:hAnsi="Arial" w:cs="Arial"/>'
          '${bold ? '<w:b/><w:bCs/>' : ''}'
          '${color != null ? '<w:color w:val="$color"/>' : ''}'
          '<w:sz w:val="$hs"/><w:szCs w:val="$hs"/>'
          '${link ? '<w:u w:val="single"/>' : ''}'
          '${rtl ? '<w:rtl/>' : ''}</w:rPr>';
    }

    String run(String text, {bool bold = false, double size = 10, String? color, bool link = false}) =>
        '<w:r>${rPr(bold: bold, size: size, color: color, link: link)}<w:t xml:space="preserve">${_x(text)}</w:t></w:r>';

    String spans(List<RSpan> list, double size) {
      final sb = StringBuffer();
      for (final s in list) {
        final sz = s.dim ? size - 1.5 : size;
        if (s.url != null && s.url!.startsWith('http')) {
          links.add(s.url!);
          sb.write('<w:hyperlink r:id="rL${links.length}" w:history="1">'
              '${run(s.text, bold: s.bold, size: sz, color: '1F4E9A', link: true)}</w:hyperlink>');
        } else {
          sb.write(run(s.text, bold: s.bold, size: sz, color: s.dim ? '555555' : null));
        }
      }
      return sb.toString();
    }

    String pPr({String jc = 'both', int before = 0, int after = 40, String? border, String? shade, bool bullet = false}) =>
        '<w:pPr>${border ?? ''}${shade != null ? '<w:shd w:val="clear" w:color="auto" w:fill="$shade"/>' : ''}'
        '${rtl ? '<w:bidi/>' : ''}<w:spacing w:before="$before" w:after="$after" w:line="252" w:lineRule="auto"/>'
        '${jc == 'start' ? '' : '<w:jc w:val="$jc"/>'}</w:pPr>';

    const goldLine = '<w:pBdr><w:bottom w:val="single" w:sz="8" w:space="1" w:color="B08A2E"/></w:pBdr>';

    String para(String inner, {String jc = 'both', int before = 0, int after = 40, String? border, bool bullet = false}) =>
        '<w:p>${pPr(jc: jc, before: before, after: after, border: border, bullet: bullet)}$inner</w:p>';

    // Images: 0.85 inch tall, width by aspect ratio.
    String image(String rid, int id, Uint8List bytes) {
      final (w, h) = _size(bytes);
      const cy = 777240; // EMU
      final cx = (cy * w / (h == 0 ? 1 : h)).round();
      return '<w:r><w:drawing><wp:inline distT="0" distB="0" distL="0" distR="0">'
          '<wp:extent cx="$cx" cy="$cy"/><wp:docPr id="$id" name="logo$id"/>'
          '<a:graphic xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main">'
          '<a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/picture">'
          '<pic:pic xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture">'
          '<pic:nvPicPr><pic:cNvPr id="$id" name="logo$id"/><pic:cNvPicPr/></pic:nvPicPr>'
          '<pic:blipFill><a:blip r:embed="$rid"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill>'
          '<pic:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="$cx" cy="$cy"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr>'
          '</pic:pic></a:graphicData></a:graphic></wp:inline></w:drawing></w:r>';
    }

    String cell(String content, int width, {String? fill, String vAlign = 'top'}) =>
        '<w:tc><w:tcPr><w:tcW w:w="$width" w:type="dxa"/>'
        '${fill != null ? '<w:shd w:val="clear" w:color="auto" w:fill="$fill"/>' : ''}'
        '<w:vAlign w:val="$vAlign"/></w:tcPr>$content</w:tc>';

    const pageW = 11906 - 2 * 851; // A4 width minus 1.5 cm margins, in twips

    // Header row: logo | names and title | logo, no borders.
    final header = StringBuffer()
      ..write('<w:tbl><w:tblPr>${rtl ? '<w:bidiVisual/>' : ''}<w:tblW w:w="$pageW" w:type="dxa"/>'
          '<w:tblBorders><w:bottom w:val="single" w:sz="12" w:color="B08A2E"/></w:tblBorders>'
          '<w:tblLayout w:type="fixed"/></w:tblPr>'
          '<w:tblGrid><w:gridCol w:w="1500"/><w:gridCol w:w="${pageW - 3000}"/><w:gridCol w:w="1500"/></w:tblGrid><w:tr>')
      ..write(cell(para(image('rImg1', 1, _moi!), jc: 'center', after: 0), 1500, vAlign: 'center'))
      ..write(cell(
          para(run(ministry, size: 10, color: '555555'), jc: 'center', after: 0) +
              para(run(issuer, bold: true, size: 11, color: '0B1F44'), jc: 'center', after: 20) +
              para(run(d.title, bold: true, size: 16, color: '0B1F44'), jc: 'center', after: 0) +
              para(run(d.dateLines.join('   |   '), size: 9.5, color: '555555'), jc: 'center', after: 40),
          pageW - 3000,
          vAlign: 'center'))
      ..write(cell(para(image('rImg2', 2, _dept!), jc: 'center', after: 0), 1500, vAlign: 'center'))
      ..write('</w:tr></w:tbl>');

    final body = StringBuffer()..write(header)..write(para('', after: 60));
    if (d.blocks.isEmpty) body.write(para(run(rtl ? 'لا توجد مادة لهذا اليوم.' : 'No material for this day.')));
    for (final b in d.blocks) {
      switch (b) {
        case RHeading h:
          body.write(para(run(h.text, bold: true, size: 12.5, color: '0B1F44'), before: 120, after: 40, border: goldLine, jc: 'start'));
        case RPara p:
          final mark = p.bullet ? run('▪ ', size: 9, color: 'B08A2E') : '';
          body.write(para(mark + spans(p.spans, 10), bullet: p.bullet));
        case RTable t:
          final total = t.widths.fold<double>(0, (a, w) => a + w);
          final cols = [for (final w in t.widths) (pageW * w / total).floor()];
          body.write('<w:tbl><w:tblPr>${rtl ? '<w:bidiVisual/>' : ''}<w:tblW w:w="$pageW" w:type="dxa"/>'
              '<w:tblBorders>'
              '${['top', 'left', 'bottom', 'right', 'insideH', 'insideV'].map((e) => '<w:$e w:val="single" w:sz="4" w:color="999999"/>').join()}'
              '</w:tblBorders><w:tblLayout w:type="fixed"/>'
              '<w:tblCellMar><w:left w:w="60" w:type="dxa"/><w:right w:w="60" w:type="dxa"/></w:tblCellMar></w:tblPr>'
              '<w:tblGrid>${cols.map((c) => '<w:gridCol w:w="$c"/>').join()}</w:tblGrid>');
          body.write('<w:tr><w:trPr><w:tblHeader/></w:trPr>');
          for (var i = 0; i < t.header.length; i++) {
            body.write(cell(para(run(t.header[i], bold: true, size: 9.5, color: 'FFFFFF'), jc: 'start', after: 0), cols[i], fill: '0B1F44'));
          }
          body.write('</w:tr>');
          for (final r in t.rows) {
            body.write('<w:tr><w:trPr><w:cantSplit/></w:trPr>');
            for (var i = 0; i < r.length; i++) {
              body.write(cell(para(spans(r[i], 9), jc: 'start', after: 0), cols[i]));
            }
            body.write('</w:tr>');
          }
          body.write('</w:tbl>');
      }
    }
    body.write(para(run(generated, size: 7.5, color: '555555'), before: 120, after: 0, jc: 'start'));

    final document = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" '
        'xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing">'
        '<w:body>$body'
        '<w:sectPr><w:pgSz w:w="11906" w:h="16838"/>'
        '<w:pgMar w:top="737" w:right="851" w:bottom="737" w:left="851" w:header="397" w:footer="397" w:gutter="0"/>'
        '${rtl ? '<w:bidi/>' : ''}</w:sectPr></w:body></w:document>';

    final docRels = StringBuffer('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rStyles" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
        '<Relationship Id="rImg1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" Target="media/moi_logo.png"/>'
        '<Relationship Id="rImg2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" Target="media/dept_logo.jpg"/>');
    for (var i = 0; i < links.length; i++) {
      docRels.write('<Relationship Id="rL${i + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/hyperlink" '
          'Target="${_x(links[i])}" TargetMode="External"/>');
    }
    docRels.write('</Relationships>');

    final styles = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
        '<w:docDefaults><w:rPrDefault><w:rPr><w:rFonts w:ascii="Arial" w:hAnsi="Arial" w:cs="Arial" w:eastAsia="Arial"/>'
        '<w:sz w:val="20"/><w:szCs w:val="20"/><w:lang w:val="${rtl ? 'ar-IQ' : 'en-GB'}" w:bidi="ar-IQ"/></w:rPr></w:rPrDefault>'
        '<w:pPrDefault><w:pPr><w:spacing w:after="0"/></w:pPr></w:pPrDefault></w:docDefaults>'
        '<w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/></w:style>'
        '</w:styles>';

    const contentTypes = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Default Extension="png" ContentType="image/png"/>'
        '<Default Extension="jpg" ContentType="image/jpeg"/>'
        '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
        '<Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>'
        '<Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/>'
        '</Types>';

    const rootRels = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>'
        '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/>'
        '</Relationships>';

    final core = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" '
        'xmlns:dc="http://purl.org/dc/elements/1.1/">'
        '<dc:title>${_x(d.title)}</dc:title><dc:creator>${_x(issuer)}</dc:creator></cp:coreProperties>';

    final a = Archive();
    void add(String name, List<int> bytes) => a.addFile(ArchiveFile(name, bytes.length, bytes));
    add('[Content_Types].xml', utf8.encode(contentTypes));
    add('_rels/.rels', utf8.encode(rootRels));
    add('docProps/core.xml', utf8.encode(core));
    add('word/document.xml', utf8.encode(document));
    add('word/styles.xml', utf8.encode(styles));
    add('word/_rels/document.xml.rels', utf8.encode(docRels.toString()));
    add('word/media/moi_logo.png', _moi!);
    add('word/media/dept_logo.jpg', _dept!);
    return Uint8List.fromList(ZipEncoder().encode(a));
  }
}
