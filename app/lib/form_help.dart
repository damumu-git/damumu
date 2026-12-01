import 'package:flutter/material.dart';

class FormFieldLabel extends StatelessWidget {
  const FormFieldLabel(this.label, {this.help, super.key});

  final String label;
  final String? help;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
        if (help case final message? when message.trim().isNotEmpty) ...[
          const SizedBox(width: 2),
          FormHelpButton(message: message),
        ],
      ],
    ),
  );
}

class FormHelpButton extends StatelessWidget {
  const FormHelpButton({required this.message, super.key});

  final String message;

  @override
  Widget build(BuildContext context) => IconButton(
    visualDensity: VisualDensity.compact,
    constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
    padding: const EdgeInsets.all(4),
    tooltip: message,
    icon: const Icon(Icons.help_outline, size: 18),
    onPressed: () => showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(MaterialLocalizations.of(dialogContext).okButtonLabel),
          ),
        ],
      ),
    ),
  );
}
