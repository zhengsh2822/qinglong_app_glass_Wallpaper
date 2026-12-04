import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';



class StatusWidget extends ConsumerWidget {
  final String title;
  final Color color;

  const StatusWidget({
    super.key,
    required this.title,
    required this.color,
  });

  @override
  Widget build(BuildContext context, ref) {
    return Container(
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        // 胶囊圆角：徽章高度约 16~18，9 已足够呈胶囊形（原 2 近似直角）
        borderRadius: BorderRadius.circular(9),
        border: Border.all(
          color: color,
          width: 1,
        ),
      ),
      padding: const EdgeInsets.symmetric(
        horizontal: 3,
      ),
      child: Text(
        title,
        style: TextStyle(
          color: color,
          fontSize: 9,
        ),
      ),
    );
  }
}
