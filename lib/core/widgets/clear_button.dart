import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';
import '../utils/l10n.dart';

/// The «x» at the end of a text field that wipes what was typed. Shows only
/// while the field has text; a field's `onChanged` doesn't fire on a clear,
/// so screens that react to typing pass [onCleared].
class ClearButton extends StatelessWidget {
  const ClearButton({super.key, required this.controller, this.onCleared, this.size = 18});

  final TextEditingController controller;
  final VoidCallback? onCleared;
  final double size;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        if (controller.text.isEmpty) return const SizedBox.shrink();
        return IconButton(
          tooltip: context.l10n.clearSearch,
          visualDensity: VisualDensity.compact,
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          icon: Container(
            width: size + 4,
            height: size + 4,
            decoration: const BoxDecoration(color: AppColors.line, shape: BoxShape.circle),
            child: Icon(Icons.close_rounded, size: size - 4, color: AppColors.inkSoft),
          ),
          onPressed: () {
            controller.clear();
            onCleared?.call();
          },
        );
      },
    );
  }
}
