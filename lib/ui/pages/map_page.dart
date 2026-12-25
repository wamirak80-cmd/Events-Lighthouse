import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../core/i18n.dart';
import '../../core/log.dart';
import '../../core/paths.dart';
import '../../data/analysis_repo.dart';
import '../../services/ai/analysis_service.dart';
import '../../services/ai/iraq_status_service.dart';
import '../theme.dart';
import '../widgets.dart';
import 'iraq_page.dart';

/// Country outline: rings of (lon, lat).
class _Shape {
  _Shape(this.iso, this.polys) {
    var minX = 999.0, minY = 999.0, maxX = -999.0, maxY = -999.0;
    for (final poly in polys) {
      for (final p in poly.first) {
        if (p.dx < minX) minX = p.dx;
        if (p.dx > maxX) maxX = p.dx;
        if (p.dy < minY) minY = p.dy;
        if (p.dy > maxY) maxY = p.dy;
      }
    }
    bounds = Rect.fromLTRB(minX, minY, maxX, maxY);
  }

  final String iso;
  final List<List<List<Offset>>> polys; // polygon → rings → points
  late final Rect bounds;

  bool contains(Offset ll) {
    if (!bounds.contains(ll)) return false;
    for (final poly in polys) {
      var inside = false;
      for (final ring in poly) {
        for (var i = 0, j = ring.length - 1; i < ring.length; j = i++) {
          final a = ring[i], b = ring[j];
          if ((a.dy > ll.dy) != (b.dy > ll.dy) && ll.dx < (b.dx - a.dx) * (ll.dy - a.dy) / (b.dy - a.dy) + a.dx) {
            inside = !inside;
          }
        }
      }
      if (inside) return true;
    }
    return false;
  }
}

/// Loads the shapes once. Missing file → empty list (the page says so; nothing is drawn in its place).
class _World {
  static List<_Shape>? _cache;

  static List<_Shape> load() {
    if (_cache != null) return _cache!;
    final out = <_Shape>[];
    try {
      final f = File(AppPaths.mapFile);
      if (f.existsSync()) {
        final j = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
        for (final feat in (j['features'] as List).cast<Map<String, dynamic>>()) {
          final props = (feat['properties'] as Map?) ?? const {};
          final iso = '${props['iso'] ?? props['ISO_A2_EH'] ?? props['ISO_A2'] ?? ''}'.toUpperCase();
          if (iso == 'AQ') continue; // Antarctica
          final g = feat['geometry'] as Map<String, dynamic>?;
          if (g == null) continue;
          List<List<Offset>> poly(List rings) => [
                for (final r in rings) [for (final p in (r as List)) Offset((p[0] as num).toDouble(), (p[1] as num).toDouble())],
              ];
          final polys = switch (g['type']) {
            'Polygon' => [poly(g['coordinates'] as List)],
            'MultiPolygon' => [for (final pg in (g['coordinates'] as List)) poly(pg as List)],
            _ => <List<List<Offset>>>[],
          };
          if (polys.isNotEmpty) out.add(_Shape(iso, polys));
        }
      }
    } catch (e, s) {
      Log.error('map: cannot read ${AppPaths.mapFile}', e, s);
    }
    return _cache = out;
  }
}

// Equirectangular, cropped to inhabited latitudes.
const _top = 84.0, _bottom = -58.0;
const _aspect = 360 / (_top - _bottom);

Offset _project(Offset ll, Size s) => Offset((ll.dx + 180) / 360 * s.width, (_top - ll.dy) / (_top - _bottom) * s.height);
Offset _unproject(Offset p, Size s) => Offset(p.dx / s.width * 360 - 180, _top - p.dy / s.height * (_top - _bottom));

/// The world map coloured by each monitored country's latest tension.
/// Iraq is filled by the effect of events on it, with a gold border. A territory not in the country list (including Israel, by rule)
/// is drawn as neutral land, unnamed, and does not react to the mouse.
class MapPage extends StatefulWidget {
  const MapPage({super.key});

  @override
  State<MapPage> createState() => _MapPageState();
}

class _MapPageState extends State<MapPage> {
  final _hover = ValueNotifier<String?>(null);

  @override
  Widget build(BuildContext context) {
    final shapes = _World.load();
    return ValueListenableBuilder<int>(
      valueListenable: AnalysisService.instance.revision,
      builder: (context, _, _) {
        final byIso = {for (final c in AnalysisRepo.countries()) c.iso2: c};
        final tension = AnalysisRepo.tensionByIso();
        final iraq = IraqStatusService.current().level;
        return Padding(
          padding: EdgeInsets.all(context.s(20)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(
              child: GoldPanel(
                padding: EdgeInsets.all(context.s(8)),
                child: shapes.isEmpty
                    ? Center(child: DimNote(tr('map_missing'), size: 20))
                    : LayoutBuilder(builder: (context, box) {
                        var w = box.maxWidth, h = w / _aspect;
                        if (h > box.maxHeight) {
                          h = box.maxHeight;
                          w = h * _aspect;
                        }
                        final size = Size(w, h);
                        String? hit(Offset local) {
                          final ll = _unproject(local, size);
                          for (final s in shapes) {
                            if ((s.iso == 'IQ' || byIso.containsKey(s.iso)) && s.contains(ll)) return s.iso;
                          }
                          return null;
                        }

                        return Center(
                          child: ClipRect(
                            child: InteractiveViewer(
                              maxScale: 8,
                              child: SizedBox.fromSize(
                                size: size,
                                child: MouseRegion(
                                  onHover: (e) => _hover.value = hit(e.localPosition),
                                  onExit: (_) => _hover.value = null,
                                  child: GestureDetector(
                                    onTapUp: (e) {
                                      final iso = hit(e.localPosition);
                                      if (iso == 'IQ') {
                                        AppNav.page.value = 'p_iraq';
                                      } else if (iso != null) {
                                        AppNav.openCountry(byIso[iso]!.id);
                                      }
                                    },
                                    child: RepaintBoundary(
                                      child: CustomPaint(
                                        size: size,
                                        painter: _MapPainter(shapes, byIso.keys.toSet(), tension, iraq),
                                        foregroundPainter: _HoverPainter(shapes, _hover),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      }),
              ),
            ),
            SizedBox(width: context.s(18)),
            SizedBox(
              width: context.s(380),
              child: GoldPanel(
                child: ValueListenableBuilder<String?>(
                  valueListenable: _hover,
                  builder: (context, iso, _) => _SidePanel(country: iso == null ? null : byIso[iso]),
                ),
              ),
            ),
          ]),
        );
      },
    );
  }
}

class _MapPainter extends CustomPainter {
  _MapPainter(this.shapes, this.monitored, this.tension, this.iraqLevel);
  final int? iraqLevel;
  final List<_Shape> shapes;
  final Set<String> monitored;
  final Map<String, int> tension;

  static const _land = Color(0xFF1B3157);
  static const _monitoredNoData = Color(0xFF2A4470);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF081A36));
    final border = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.6
      ..color = const Color(0xFF07142B);
    for (final s in shapes) {
      final Color fill;
      if (s.iso == 'IQ') {
        fill = iraqLevel == null ? AppColors.gold : tensionColor(iraqLevel);
      } else if (monitored.contains(s.iso)) {
        fill = tension.containsKey(s.iso) ? tensionColor(tension[s.iso]) : _monitoredNoData;
      } else {
        fill = _land;
      }
      final path = _path(s, size);
      canvas.drawPath(path, Paint()..color = fill);
      canvas.drawPath(path, border);
    }
    // Drawn last so neighbours do not cover it.
    final gold = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = AppColors.goldLight;
    for (final s in shapes.where((s) => s.iso == 'IQ')) {
      canvas.drawPath(_path(s, size), gold);
    }
  }

  @override
  bool shouldRepaint(_MapPainter old) => old.tension != tension || old.monitored != monitored || old.iraqLevel != iraqLevel;
}

final _pathCache = <String, Path>{};
Size? _pathCacheSize;

Path _path(_Shape s, Size size) {
  if (_pathCacheSize != size) {
    _pathCache.clear();
    _pathCacheSize = size;
  }
  return _pathCache.putIfAbsent('${s.iso}#${identityHashCode(s)}', () {
    final p = Path()..fillType = PathFillType.evenOdd;
    for (final poly in s.polys) {
      for (final ring in poly) {
        if (ring.isEmpty) continue;
        p.addPolygon([for (final pt in ring) _project(pt, size)], true);
      }
    }
    return p;
  });
}

class _HoverPainter extends CustomPainter {
  _HoverPainter(this.shapes, this.hover) : super(repaint: hover);
  final List<_Shape> shapes;
  final ValueNotifier<String?> hover;

  @override
  void paint(Canvas canvas, Size size) {
    final iso = hover.value;
    if (iso == null) return;
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = AppColors.goldLight;
    for (final s in shapes.where((s) => s.iso == iso)) {
      canvas.drawPath(_path(s, size), line);
    }
  }

  @override
  bool shouldRepaint(_HoverPainter old) => false;
}

class _SidePanel extends StatelessWidget {
  const _SidePanel({this.country});
  final CountryRow? country;

  @override
  Widget build(BuildContext context) {
    final legend = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const IraqStatusBox(),
      SectionTitle(tr('legend')),
      for (var t = 5; t >= 1; t--)
        Padding(
          padding: EdgeInsets.symmetric(vertical: context.s(3)),
          child: Row(children: [
            Container(width: context.s(26), height: context.s(16), color: tensionColor(t)),
            SizedBox(width: context.s(10)),
            Text('$t · ${tr('tension_$t')}', style: TextStyle(fontSize: context.s(17))),
          ]),
        ),
      Padding(
        padding: EdgeInsets.symmetric(vertical: context.s(3)),
        child: Row(children: [
          Container(width: context.s(26), height: context.s(16), color: const Color(0xFF2A4470)),
          SizedBox(width: context.s(10)),
          Text(tr('t_none'), style: TextStyle(fontSize: context.s(17))),
        ]),
      ),
      Padding(
        padding: EdgeInsets.symmetric(vertical: context.s(3)),
        child: Row(children: [
          Container(
              width: context.s(26),
              height: context.s(16),
              decoration: BoxDecoration(border: Border.all(color: AppColors.goldLight, width: 2))),
          SizedBox(width: context.s(10)),
          Text(tr('iraq'), style: TextStyle(fontSize: context.s(17))),
        ]),
      ),
      SizedBox(height: context.s(8)),
      DimNote(tr('map_hint'), size: 15),
    ]);
    final c = country;
    if (c == null) return SingleChildScrollView(child: legend);
    final a = AnalysisRepo.latest(c.id);
    return SingleChildScrollView(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(c.name, style: TextStyle(fontSize: context.s(30), fontWeight: FontWeight.w900, color: AppColors.goldLight)),
        SizedBox(height: context.s(6)),
        Row(children: [TensionBadge(a?.tension, size: 16), SizedBox(width: context.s(10)), TrendChip(a?.trend, size: 15)]),
        if (a != null) ...[
          if (a.topics.isNotEmpty) ...[
            SectionTitle(tr('top_topic')),
            Text(a.topics.first.title, style: TextStyle(fontSize: context.s(18), fontWeight: FontWeight.w700)),
          ],
          SectionTitle(tr('situation')),
          Text(a.summary ?? '—', style: TextStyle(fontSize: context.s(17), height: 1.5)),
          DimNote('${tr('assessment_of')} ${a.day}', size: 14),
        ] else
          Padding(padding: EdgeInsets.only(top: context.s(10)), child: DimNote(tr('no_assessment_yet'), size: 16)),
        Divider(height: context.s(30)),
        legend,
      ]),
    );
  }
}
