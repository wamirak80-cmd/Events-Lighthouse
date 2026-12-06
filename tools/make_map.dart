// Prepares the world map file from a Natural Earth "Admin 0 – Countries" GeoJSON
// (public domain, https://www.naturalearthdata.com).
//
//   dart run tools/make_map.dart <ne_10m_admin_0_countries_iso.geojson> [out] [ne_10m_admin_0_disputed_areas.geojson]
//
// Keeps only the ISO code of each shape and rounds coordinates to 0.02°, which is
// plenty for a wall display and keeps the file small. Output: map\world.geojson,
// copied by tools\build_release.ps1 to data\map\world.geojson in the portable folder.
import 'dart:convert';
import 'dart:io';

// Areas the ISO-view file leaves empty, added to the state that holds them under
// international law (Natural Earth "disputed areas" file, NOTE_BRK "Claimed by …").
const _assign = {
  'Golan Heights': 'SY',
  'UNDOF Zone': 'SY',
  'Shebaa Farms': 'LB',
  'East Jerusalem': 'PS',
  "No Man's Land (Fort Latrun)": 'PS',
  "No Man's Land (Jerusalem)": 'PS',
  'Mount Scopus': 'PS',
};

void main(List<String> args) {
  if (args.isEmpty) {
    stderr.writeln('usage: dart run tools/make_map.dart <ne_10m_admin_0_countries_iso.geojson> [out] [disputed_areas.geojson]');
    exit(2);
  }
  final out = args.length > 1 ? args[1] : 'map/world.geojson';
  final j = jsonDecode(File(args[0]).readAsStringSync()) as Map<String, dynamic>;
  final feats = <Map<String, dynamic>>[];
  final noIso = <String>[];

  List round(List ring) {
    final r = <List<double>>[];
    for (final p in ring) {
      final x = ((p[0] as num) * 50).round() / 50, y = ((p[1] as num) * 50).round() / 50;
      if (r.isEmpty || r.last[0] != x || r.last[1] != y) r.add([x, y]);
    }
    return r;
  }

  for (final f in (j['features'] as List).cast<Map<String, dynamic>>()) {
    final p = f['properties'] as Map<String, dynamic>;
    var iso = '${p['ISO_A2_EH'] ?? p['ISO_A2'] ?? ''}'.toUpperCase();
    if (iso == '-99' || iso.isEmpty) {
      noIso.add('${p['ADMIN'] ?? p['NAME'] ?? '?'}');
      iso = '';
    }
    final g = f['geometry'] as Map<String, dynamic>;
    final coords = switch (g['type']) {
      'Polygon' => [for (final ring in g['coordinates'] as List) round(ring as List)],
      'MultiPolygon' => [
          for (final poly in g['coordinates'] as List) [for (final ring in poly as List) round(ring as List)],
        ],
      _ => null,
    };
    if (coords == null) continue;
    feats.add({
      'type': 'Feature',
      'properties': {'iso': iso},
      'geometry': {'type': g['type'], 'coordinates': coords},
    });
  }
  if (args.length > 2) {
    final d = jsonDecode(File(args[2]).readAsStringSync()) as Map<String, dynamic>;
    for (final f in (d['features'] as List).cast<Map<String, dynamic>>()) {
      final iso = _assign['${f['properties']['NAME']}'];
      if (iso == null) continue;
      final g = f['geometry'] as Map<String, dynamic>;
      final coords = g['type'] == 'Polygon'
          ? [for (final ring in g['coordinates'] as List) round(ring as List)]
          : [for (final poly in g['coordinates'] as List) [for (final ring in poly as List) round(ring as List)]];
      feats.add({'type': 'Feature', 'properties': {'iso': iso}, 'geometry': {'type': g['type'], 'coordinates': coords}});
      stdout.writeln('added ${f['properties']['NAME']} → $iso');
    }
  }
  File(out).parent.createSync(recursive: true);
  File(out).writeAsStringSync(jsonEncode({'type': 'FeatureCollection', 'features': feats}));
  stdout.writeln('${feats.length} shapes → $out (${File(out).lengthSync() ~/ 1024} KB)');
  if (noIso.isNotEmpty) stdout.writeln('shapes without ISO code (drawn as neutral land): ${noIso.join(', ')}');
}
