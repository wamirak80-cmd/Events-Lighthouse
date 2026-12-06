import 'package:xml/xml.dart';

class FeedItem {
  FeedItem({
    required this.title,
    required this.link,
    this.summary,
    this.published,
    this.guid,
    this.author,
  });

  final String title;
  final String link;
  final String? summary;
  final DateTime? published; // UTC
  final String? guid;
  final String? author;
}

/// Reads RSS 2.0, RSS 1.0 (RDF) and Atom feeds.
class FeedParser {
  /// Some servers append text after the closing tag; cut it off before parsing.
  static String _trimTrailing(String body) {
    for (final end in ['</rss>', '</feed>', '</rdf:RDF>', '</RDF>']) {
      final i = body.lastIndexOf(end);
      if (i >= 0) return body.substring(0, i + end.length);
    }
    return body;
  }

  static List<FeedItem> parse(String body) {
    XmlDocument doc;
    try {
      doc = XmlDocument.parse(body);
    } on XmlException {
      doc = XmlDocument.parse(_trimTrailing(body));
    }
    final root = doc.rootElement;
    final items = <FeedItem>[];
    final isAtom = root.name.local == 'feed';
    final nodes = isAtom
        ? root.descendantElements.where((e) => e.name.local == 'entry')
        : root.descendantElements.where((e) => e.name.local == 'item');
    for (final n in nodes) {
      final title = cleanText(_child(n, 'title'));
      var link = isAtom ? _atomLink(n) : (_child(n, 'link') ?? '').trim();
      final guid = _child(n, 'guid') ?? _child(n, 'id');
      if (link.isEmpty && guid != null && guid.startsWith('http')) link = guid.trim();
      if (title.isEmpty || link.isEmpty) continue;
      final summary = cleanText(_child(n, 'description') ?? _child(n, 'summary') ?? _child(n, 'content'));
      final dateText = _child(n, 'pubDate') ?? _child(n, 'date') ?? _child(n, 'published') ?? _child(n, 'updated');
      final author = _author(n);
      items.add(FeedItem(
        title: title,
        link: link,
        summary: summary.isEmpty ? null : summary,
        published: dateText == null ? null : parseDate(dateText),
        guid: guid?.trim(),
        author: author,
      ));
    }
    return items;
  }

  static String? _child(XmlElement e, String local) {
    for (final c in e.childElements) {
      if (c.name.local == local) return c.innerText;
    }
    return null;
  }

  static String _atomLink(XmlElement e) {
    String? any;
    for (final c in e.childElements) {
      if (c.name.local != 'link') continue;
      final href = c.getAttribute('href');
      if (href == null) continue;
      final rel = c.getAttribute('rel');
      if (rel == null || rel == 'alternate') return href.trim();
      any ??= href.trim();
    }
    return any ?? '';
  }

  static String? _author(XmlElement e) {
    for (final c in e.childElements) {
      final l = c.name.local;
      if (l == 'creator' || l == 'author') {
        final name = c.childElements.where((x) => x.name.local == 'name').map((x) => x.innerText).firstOrNull;
        final t = cleanText(name ?? c.innerText);
        if (t.isNotEmpty && !t.contains('@')) return t;
      }
    }
    return null;
  }

  // ------------------------------------------------------------------ text
  static final _tags = RegExp(r'<[^>]*>', dotAll: true);
  static final _spaces = RegExp(r'\s+');
  static final _numEntity = RegExp(r'&#(x?)([0-9a-fA-F]+);');
  static const _named = {
    '&amp;': '&', '&lt;': '<', '&gt;': '>', '&quot;': '"', '&apos;': "'",
    '&nbsp;': ' ', '&ndash;': '–', '&mdash;': '—', '&hellip;': '…',
    '&lsquo;': '‘', '&rsquo;': '’', '&ldquo;': '“', '&rdquo;': '”',
  };

  static String cleanText(String? s) {
    if (s == null) return '';
    var t = s.replaceAll(_tags, ' ');
    t = t.replaceAllMapped(_numEntity, (m) {
      final code = int.tryParse(m[2]!, radix: m[1]!.isEmpty ? 10 : 16);
      return code == null ? '' : String.fromCharCode(code);
    });
    _named.forEach((k, v) => t = t.replaceAll(k, v));
    return t.replaceAll(_spaces, ' ').trim();
  }

  // ------------------------------------------------------------------ dates
  static const _months = {
    'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6,
    'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12,
  };
  static const _zones = {
    'GMT': 0, 'UT': 0, 'UTC': 0, 'Z': 0,
    'EST': -5, 'EDT': -4, 'CST': -6, 'CDT': -5, 'MST': -7, 'MDT': -6, 'PST': -8, 'PDT': -7,
    'BST': 1, 'CET': 1, 'CEST': 2,
  };
  static final _rfc = RegExp(
      r'(\d{1,2})\s+([A-Za-z]{3})[a-z]*\s+(\d{4})\s+(\d{1,2}):(\d{2})(?::(\d{2}))?\s*([+-]\d{4}|[A-Z]{1,4})?');

  /// RFC 822 (RSS) or ISO 8601 (Atom/RDF). Returns UTC, or null.
  static DateTime? parseDate(String text) {
    final s = text.trim();
    final iso = DateTime.tryParse(s);
    if (iso != null) return iso.toUtc();
    final m = _rfc.firstMatch(s);
    if (m == null) return null;
    final month = _months[m[2]!.toLowerCase()];
    if (month == null) return null;
    var dt = DateTime.utc(int.parse(m[3]!), month, int.parse(m[1]!), int.parse(m[4]!),
        int.parse(m[5]!), int.parse(m[6] ?? '0'));
    final z = m[7];
    if (z != null) {
      if (z.startsWith('+') || z.startsWith('-')) {
        final sign = z.startsWith('-') ? -1 : 1;
        final mins = int.parse(z.substring(1, 3)) * 60 + int.parse(z.substring(3, 5));
        dt = dt.subtract(Duration(minutes: sign * mins));
      } else {
        dt = dt.subtract(Duration(hours: _zones[z] ?? 0));
      }
    }
    return dt;
  }
}
