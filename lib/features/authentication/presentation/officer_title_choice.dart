import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/choice_list.dart';
import '../../../l10n/l10n.dart';
import '../domain/app_role.dart';
import '../domain/officer_title.dart';

/// Chooses a Safety Officer's title: SSHO or Site Engineer.
class OfficerTitleChoice extends StatelessWidget {
  const OfficerTitleChoice({
    super.key,
    required this.selected,
    required this.onChanged,
  });

  final OfficerTitle? selected;
  final ValueChanged<OfficerTitle?> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ChoiceList<OfficerTitle>(
      label: l10n.officerTitleLabel,
      items: [
        for (final title in OfficerTitle.values)
          ChoiceItem(
            value: title,
            title: localizedRole(l10n, AppRole.safetyOfficer, title),
            icon: title == OfficerTitle.ssho
                ? Icons.health_and_safety
                : Icons.architecture,
            color: title == OfficerTitle.ssho
                ? AppColors.correctiveActions
                : AppColors.projects,
          ),
      ],
      selected: selected,
      allowDeselect: false,
      onChanged: onChanged,
      validator: (value) => value == null ? l10n.officerTitleRequired : null,
    );
  }
}

/// Asks the Admin for [userName]'s title. Null when cancelled.
Future<OfficerTitle?> askOfficerTitle(
  BuildContext context, {
  required String userName,
  OfficerTitle? current,
}) => showDialog<OfficerTitle>(
  context: context,
  builder: (context) {
    var selected = current;
    return StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: Text(userName),
        content: SingleChildScrollView(
          child: OfficerTitleChoice(
            selected: selected,
            onChanged: (value) => setState(() => selected = value),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(context.l10n.commonCancel),
          ),
          ElevatedButton(
            onPressed: selected == null
                ? null
                : () => Navigator.of(context).pop(selected),
            child: Text(context.l10n.actionSave),
          ),
        ],
      ),
    );
  },
);
