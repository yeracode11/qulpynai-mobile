import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';

/// Look of a form field: soft filled box, teal outline in focus.
InputDecoration qFieldDecoration(String label, {String? helper, String? error}) => InputDecoration(
  labelText: label,
  helperText: helper,
  errorText: error,
  helperMaxLines: 2,
  errorMaxLines: 2,
  filled: true,
  fillColor: AppColors.bg,
  border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
  focusedBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(16),
    borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
  ),
);
