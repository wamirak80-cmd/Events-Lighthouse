import 'package:material_ui/material_ui.dart';

import '../../core/i18n.dart';
import '../theme.dart';

/// Shown for pages that later phases build.
class PlaceholderPage extends StatelessWidget {
  const PlaceholderPage({super.key, required this.titleKey, required this.phase, required this.icon});

  final String titleKey;
  final int phase;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: context.s(96), color: AppColors.gold.withValues(alpha: 0.6)),
          SizedBox(height: context.s(16)),
          Text(tr(titleKey), style: TextStyle(fontSize: context.s(40), fontWeight: FontWeight.w800, color: AppColors.goldLight)),
          SizedBox(height: context.s(8)),
          Text('${tr('coming_phase')} $phase', style: TextStyle(fontSize: context.s(22), color: AppColors.textDim)),
        ],
      ),
    );
  }
}
