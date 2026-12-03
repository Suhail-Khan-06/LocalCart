import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/tokens.dart';

/// A dialog with one text field that owns its [TextEditingController].
///
/// Disposing a controller right after `await showDialog(...)` returns is a bug: the dialog's
/// exit animation still rebuilds the TextField, which then uses the disposed controller. Keeping
/// the controller in this widget's State means it is disposed only once the route is gone.
class TextInputDialog extends StatefulWidget {
  const TextInputDialog({
    super.key,
    required this.title,
    required this.confirmLabel,
    this.message,
    this.initialValue = '',
    this.hintText,
    this.helperText,
    this.suffixText,
    this.suggestions = const [],
    this.keyboardType,
    this.inputFormatters,
    this.maxLength,
    this.cancelLabel = 'Cancel',
    this.destructive = false,
    this.validate,
  });

  final String title;
  final String? message;
  final String initialValue;
  final String? hintText;
  final String? helperText;
  final String? suffixText;

  /// Quick-fill chips shown above the field.
  final List<String> suggestions;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final int? maxLength;
  final String confirmLabel;
  final String cancelLabel;
  final bool destructive;

  /// Returns an error message, or null when the value can be submitted.
  final String? Function(String value)? validate;

  @override
  State<TextInputDialog> createState() => _TextInputDialogState();
}

class _TextInputDialogState extends State<TextInputDialog> {
  late final _controller = TextEditingController(text: widget.initialValue);
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final value = _controller.text.trim();
    final error = widget.validate?.call(value);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.pop(context, value);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.message != null) ...[Text(widget.message!), const SizedBox(height: Space.sm)],
          if (widget.suggestions.isNotEmpty) ...[
            Wrap(
              spacing: Space.xs,
              runSpacing: Space.xs,
              children: [
                for (final s in widget.suggestions) ActionChip(label: Text(s), onPressed: () => _controller.text = s),
              ],
            ),
            const SizedBox(height: Space.sm),
          ],
          TextField(
            controller: _controller,
            autofocus: widget.suggestions.isEmpty,
            keyboardType: widget.keyboardType,
            inputFormatters: widget.inputFormatters,
            maxLength: widget.maxLength,
            onSubmitted: (_) => _submit(),
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            decoration: InputDecoration(
              hintText: widget.hintText,
              helperText: widget.helperText,
              suffixText: widget.suffixText,
              errorText: _error,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(widget.cancelLabel)),
        TextButton(
          onPressed: _submit,
          style: widget.destructive ? TextButton.styleFrom(foregroundColor: AppColors.danger) : null,
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}
