import 'package:flutter/material.dart';

/// Clean modal popup replacing bottom toast/SnackBar notifications app-wide.
/// Always presents Cancel + OK (or optional custom confirmLabel & action).
Future<bool> showAppPopup(
  BuildContext context, {
  required String title,
  required String message,
  bool isError = false,
  String okLabel = 'OK',
  String cancelLabel = 'Cancel',
  VoidCallback? onOk,
}) async {
  if (!context.mounted) return false;
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: const Color(0xFF0F172A),
      title: Row(
        children: [
          Icon(
            isError ? Icons.error_outline : Icons.check_circle_outline,
            color: isError ? Colors.redAccent : Colors.greenAccent,
            size: 24,
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(title, style: const TextStyle(fontSize: 17))),
        ],
      ),
      content: SelectableText(
        message,
        style: TextStyle(color: Colors.white.withOpacity(0.88), fontSize: 14, height: 1.45),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(cancelLabel),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          style: FilledButton.styleFrom(
            backgroundColor: isError ? const Color(0xFFE11D48) : const Color(0xFF16A34A),
          ),
          child: Text(okLabel),
        ),
      ],
    ),
  );
  if (result == true && onOk != null) {
    onOk();
  }
  return result == true;
}
