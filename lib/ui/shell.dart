import 'package:material_ui/material_ui.dart';

import '../core/i18n.dart';
import 'header.dart';
import 'pages/analysts_page.dart';
import 'pages/archive_page.dart';
import 'pages/calendar_page.dart';
import 'pages/countries_page.dart';
import 'pages/home_page.dart';
import 'pages/iraq_page.dart';
import 'pages/map_page.dart';
import 'pages/neighbors_page.dart';
import 'pages/reports_page.dart';
import 'pages/scenarios_page.dart';
import 'pages/settings_page.dart';
import 'pages/threats_page.dart';
import 'presenter.dart';
import 'theme.dart';
import 'ticker.dart';
import 'widgets.dart';

class _PageDef {
  const _PageDef(this.key, this.icon, this.phase);
  final String key;
  final IconData icon;
  final int phase; // 1 = ready now
}

const _pages = [
  _PageDef('p_home', Icons.home_outlined, 1),
  _PageDef('p_map', Icons.public, 1),
  _PageDef('p_country', Icons.flag_outlined, 1),
  _PageDef('p_neighbors', Icons.grid_view, 1),
  _PageDef('p_threats', Icons.shield_outlined, 1),
  _PageDef('p_analysts', Icons.record_voice_over_outlined, 1),
  _PageDef('p_scenarios', Icons.insights, 1),
  _PageDef('p_calendar', Icons.event_note, 1),
  _PageDef('p_reports', Icons.description_outlined, 1),
  _PageDef('p_archive', Icons.inventory_2_outlined, 1),
  _PageDef('p_settings', Icons.settings_outlined, 1),
];

/// Header on top, navigation on the side, the page, and the ticker at the bottom.
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int get _index {
    // Iraq's page is opened from the map and keeps the map selected.
    final key = AppNav.page.value == 'p_iraq' ? 'p_map' : AppNav.page.value;
    final i = _pages.indexWhere((p) => p.key == key);
    return i < 0 ? 0 : i;
  }

  Widget _page(int i) {
    final d = _pages[i];
    return switch (d.key) {
      'p_home' => const HomePage(),
      'p_map' => const MapPage(),
      'p_country' => const CountriesPage(),
      'p_neighbors' => const NeighborsPage(),
      'p_threats' => const ThreatsPage(),
      'p_analysts' => const AnalystsPage(),
      'p_scenarios' => const ScenariosPage(),
      'p_calendar' => const CalendarPage(),
      'p_reports' => const ReportsPage(),
      'p_archive' => const ArchivePage(),
      _ => const SettingsPage(),
    };
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([AppNav.page, Presenter.active]),
      builder: (context, _) => _build(context),
    );
  }

  Widget _build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          const AppHeader(),
          Expanded(
            child: Row(
              children: [
                if (!Presenter.active.value) _NavRail(index: _index, onSelect: (i) => AppNav.page.value = _pages[i].key),
                Expanded(
                  child: Container(
                    decoration: const BoxDecoration(
                      gradient: RadialGradient(
                        center: Alignment(0, -0.3),
                        radius: 1.2,
                        colors: [AppColors.navyLight, AppColors.navyDeep],
                      ),
                    ),
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 450),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      transitionBuilder: (child, a) => FadeTransition(
                        opacity: a,
                        child: SlideTransition(
                          position: Tween(begin: const Offset(0, 0.02), end: Offset.zero).animate(a),
                          child: child,
                        ),
                      ),
                      child: AppNav.page.value == 'p_iraq'
                          ? const KeyedSubtree(key: ValueKey('p_iraq'), child: IraqPage())
                          : KeyedSubtree(key: ValueKey(_index), child: _page(_index)),
                    ),
                  ),
                ),
                if (Presenter.active.value)
                  Padding(
                    padding: EdgeInsets.all(context.s(4)),
                    child: Align(
                      alignment: AlignmentDirectional.bottomEnd,
                      child: Opacity(
                        opacity: 0.35,
                        child: IconButton(
                          tooltip: tr('present_exit'),
                          onPressed: Presenter.stop,
                          icon: Icon(Icons.close_fullscreen, color: AppColors.goldLight, size: context.s(22)),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const NewsTicker(),
        ],
      ),
    );
  }
}

class _NavRail extends StatelessWidget {
  const _NavRail({required this.index, required this.onSelect});

  final int index;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: context.s(250),
      decoration: BoxDecoration(
        color: AppColors.navy,
        border: BorderDirectional(end: BorderSide(color: AppColors.gold.withValues(alpha: 0.5), width: context.s(1.5))),
      ),
      child: Column(children: [
        Expanded(
          child: ListView(
            padding: EdgeInsets.symmetric(vertical: context.s(10)),
            children: [
              for (var i = 0; i < _pages.length; i++)
                _NavItem(def: _pages[i], selected: i == index, onTap: () => onSelect(i)),
            ],
          ),
        ),
        Padding(
          padding: EdgeInsets.all(context.s(10)),
          child: Tooltip(
            message: tr('present_hint'),
            child: OutlinedButton.icon(
              onPressed: Presenter.start,
              icon: Icon(Icons.slideshow, color: AppColors.gold, size: context.s(22)),
              label: Text(tr('present'), style: TextStyle(fontSize: context.s(17), color: AppColors.goldLight)),
              style: OutlinedButton.styleFrom(
                minimumSize: Size.fromHeight(context.s(46)),
                side: const BorderSide(color: AppColors.gold),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({required this.def, required this.selected, required this.onTap});

  final _PageDef def;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? AppColors.navyDeep : (def.phase == 1 ? AppColors.text : AppColors.textDim);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: context.s(10), vertical: context.s(3)),
      child: Material(
        color: selected ? AppColors.gold : Colors.transparent,
        borderRadius: BorderRadius.circular(context.s(8)),
        child: InkWell(
          borderRadius: BorderRadius.circular(context.s(8)),
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: context.s(14), vertical: context.s(11)),
            child: Row(
              children: [
                Icon(def.icon, size: context.s(24), color: selected ? AppColors.navyDeep : AppColors.gold),
                SizedBox(width: context.s(12)),
                Expanded(
                  child: Text(tr(def.key),
                      style: TextStyle(fontSize: context.s(19), fontWeight: FontWeight.w700, color: color)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
