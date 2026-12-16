import 'package:flutter/material.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../l10n/l10n.dart';

/// Sub-activities as chips (tap on or off) with a field to add more, for
/// work such as scaffolding whose steps the Safety Plan does not list. Both
/// lists are changed in place.
class SubActivitiesEditor extends StatefulWidget {
  const SubActivitiesEditor({
    super.key,
    required this.suggestions,
    required this.selected,
  });

  final List<String> suggestions;
  final List<String> selected;

  @override
  State<SubActivitiesEditor> createState() => _SubActivitiesEditorState();
}

class _SubActivitiesEditorState extends State<SubActivitiesEditor> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _add() {
    final typed = _text.text.trim();
    if (typed.isEmpty) return;
    setState(() {
      final known = widget.suggestions
          .where((s) => s.toLowerCase() == typed.toLowerCase())
          .firstOrNull;
      final name = known ?? typed;
      if (known == null) widget.suggestions.add(name);
      if (!widget.selected.contains(name)) widget.selected.add(name);
      _text.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.suggestions.isNotEmpty) ...[
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              for (final name in widget.suggestions)
                FilterChip(
                  label: Text(name),
                  selected: widget.selected.contains(name),
                  onSelected: (on) => setState(
                    () => on
                        ? widget.selected.add(name)
                        : widget.selected.remove(name),
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        AddField(
          controller: _text,
          label: l10n.pwSubLabel,
          hint: l10n.pwSubHint,
          onAdd: _add,
          maxLength: 120,
        ),
      ],
    );
  }
}

/// A text field with its own Add button; the keyboard's Done adds too.
class AddField extends StatelessWidget {
  const AddField({
    super.key,
    required this.controller,
    required this.label,
    required this.onAdd,
    required this.maxLength,
    this.hint,
  });

  final TextEditingController controller;
  final String label;
  final String? hint;
  final VoidCallback onAdd;
  final int maxLength;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    maxLength: maxLength,
    textCapitalization: TextCapitalization.sentences,
    textInputAction: TextInputAction.done,
    // Keeps the keyboard open, to type the next one straight away.
    onEditingComplete: onAdd,
    decoration: InputDecoration(
      labelText: label,
      hintText: hint,
      counterText: '',
      border: const OutlineInputBorder(),
      isDense: true,
      suffixIcon: TextButton(onPressed: onAdd, child: Text(context.l10n.pwAdd)),
    ),
  );
}
