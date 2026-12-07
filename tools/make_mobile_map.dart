// Prepares the light world map for the mobile page from map\world.geojson
// (the desktop map file, made by tools\make_map.dart).
//
//   dart run tools/make_mobile_map.dart [map/world.geojson] [assets/mobile/world.json] [tolerance°]
//
// Same shapes and the same rules as the desktop map (international borders; the Golan,
// Shebaa Farms and East Jerusalem already assigned in world.geojson), simplified for a phone:
// Douglas-Peucker with the given tolerance (default 0.08°), tiny islands dropped,
// Antarctica left out, coordinates stored as whole tenths of a degree.
//
// Output: {"v":1,"s":10,"f":[[iso,[[ring],[ring]...],...],...]} where each ring is a flat list
// [x0,y0,dx1,dy1,dx2,dy2,...] of lon/lat × 10, the first point absolute, the rest relative.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

void main(List<String> args) {
  final src = args.isNotEmpty ? args[0] : 'map/world.geojson';
  final out = args.length > 1 ? args[1] : 'assets/mobile/world.json';
  final tol = args.length > 2 ? double.parse(args[2]) : 0.08;
  final j = jsonDecode(File(src).readAsStringSync()) as Map<String, dynamic>;

  final byIso = <String, List<List<List<int>>>>{}; // iso → polygons → rings (flat, delta)
  var pointsIn = 0, pointsOut = 0, dropped = 0;

  List<int>? ring(List pts, {required bool outer}) {
    final p = [for (final q in pts) math.Point<double>((q[0] as num).toDouble(), (q[1] as num).toDouble())];
    pointsIn += p.length;
    if (p.length < 4) return null;
    // Drop specks: tiny islands and slivers vanish at phone size anyway.
    if (outer && _area(p).abs() < 0.02) {
      dropped++;
      return null;
    }
    final s = _simplify(p, tol);
    final r = <int>[];
    int? lx, ly;
    for (final q in s) {
      final x = (q.x * 10).round(), y = (q.y * 10).round();
      if (lx == x && ly == y) continue;
      if (lx == null) {
        r.addAll([x, y]);
      } else {
        r.addAll([x - lx, y - ly!]);
      }
      lx = x;
      ly = y;
    }
    if (r.length < 8) return null; // fewer than 4 points
    pointsOut += r.length ~/ 2;
    return r;
  }

  for (final f in (j['features'] as List).cast<Map<String, dynamic>>()) {
    final iso = '${(f['properties'] as Map)['iso'] ?? ''}'.toUpperCase();
    if (iso == 'AQ') continue;
    final g = f['geometry'] as Map<String, dynamic>;
    final polys = g['type'] == 'Polygon' ? [g['coordinates'] as List] : (g['coordinates'] as List);
    for (final poly in polys) {
      final rings = <List<int>>[];
      var first = true;
      for (final rr in poly as List) {
        final r = ring(rr as List, outer: first);
        if (first && r == null) break; // no outer ring → skip the polygon and its holes
        first = false;
        if (r != null) rings.add(r);
      }
      if (rings.isNotEmpty) byIso.putIfAbsent(iso, () => []).add(rings);
    }
  }

  final feats = [for (final e in byIso.entries) [e.key, e.value]];
  File(out).parent.createSync(recursive: true);
  File(out).writeAsStringSync(jsonEncode({'v': 1, 's': 10, 'f': feats}));
  stdout.writeln('${feats.length} territories, $pointsIn → $pointsOut points, $dropped specks dropped → $out '
      '(${File(out).lengthSync() ~/ 1024} KB)');
}

double _area(List<math.Point<double>> p) {
  var a = 0.0;
  for (var i = 0, j = p.length - 1; i < p.length; j = i++) {
    a += (p[j].x - p[i].x) * (p[j].y + p[i].y);
  }
  return a / 2;
}

/// Douglas-Peucker on a closed ring (keeps the first/last point).
List<math.Point<double>> _simplify(List<math.Point<double>> p, double tol) {
  if (p.length < 5) return p;
  final keep = List<bool>.filled(p.length, false);
  keep[0] = keep[p.length - 1] = true;
  // Split the ring at the point farthest from the start so both halves are open lines.
  var far = 0;
  var best = -1.0;
  for (var i = 1; i < p.length - 1; i++) {
    final d = p[i].squaredDistanceTo(p[0]);
    if (d > best) {
      best = d;
      far = i;
    }
  }
  keep[far] = true;
  final stack = <List<int>>[
    [0, far],
    [far, p.length - 1],
  ];
  while (stack.isNotEmpty) {
    final s = stack.removeLast();
    final a = s[0], b = s[1];
    var idx = -1;
    var dmax = tol;
    for (var i = a + 1; i < b; i++) {
      final d = _segDist(p[i], p[a], p[b]);
      if (d > dmax) {
        dmax = d;
        idx = i;
      }
    }
    if (idx >= 0) {
      keep[idx] = true;
      stack.add([a, idx]);
      stack.add([idx, b]);
    }
  }
  return [for (var i = 0; i < p.length; i++) if (keep[i]) p[i]];
}

double _segDist(math.Point<double> p, math.Point<double> a, math.Point<double> b) {
  final dx = b.x - a.x, dy = b.y - a.y;
  final len = dx * dx + dy * dy;
  if (len == 0) return p.distanceTo(a);
  final t = (((p.x - a.x) * dx + (p.y - a.y) * dy) / len).clamp(0.0, 1.0);
  return p.distanceTo(math.Point(a.x + t * dx, a.y + t * dy));
}
