import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/choice_list.dart';
import '../data/safety_plan_service.dart';
import '../domain/safety_plan_models.dart';

/// One chosen PDF.
class IntakeFile {
  const IntakeFile({required this.name, required this.bytes});
  final String name;
  final Uint8List bytes;
}

/// What the Admin chose: the externally approved Safety Plan PDF and,
/// strongly recommended, its AHA PDF. Nothing else — the project, site,
/// activities, hazards and controls come from the documents.
class IntakeChoice {
  const IntakeChoice({required this.safetyPlan, this.aha, required this.title});
  final IntakeFile safetyPlan;
  final IntakeFile? aha;
  final String title;
}

/// A title from a file name: "Lonetree_Safety-Plan_v2.pdf" →
/// "Lonetree Safety Plan v2".
String titleFromFileName(String fileName) {
  final base = fileName.replaceAll(RegExp(r'\.[A-Za-z0-9]+$'), '');
  final words = base.replaceAll(RegExp(r'[_\-]+'), ' ').trim();
  return words.isEmpty ? 'Safety Plan' : words;
}

/// Asks for the Safety Plan PDF and its AHA PDF.
Future<IntakeChoice?> pickPlanDocuments(
  BuildContext context, {
  Future<FilePickerResult?> Function()? picker,
}) => showDialog<IntakeChoice>(
  context: context,
  builder: (_) => _IntakeDialog(picker: picker),
);

class _IntakeDialog extends StatefulWidget {
  const _IntakeDialog({this.picker});
  final Future<FilePickerResult?> Function()? picker;

  @override
  State<_IntakeDialog> createState() => _IntakeDialogState();
}

class _IntakeDialogState extends State<_IntakeDialog> {
  IntakeFile? _plan;
  IntakeFile? _aha;
  final _title = TextEditingController();

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<IntakeFile?> _pick() async {
    final result =
        await (widget.picker?.call() ??
            FilePicker.platform.pickFiles(
              type: FileType.custom,
              allowedExtensions: const ['pdf'],
              withData: true,
            ));
    final file = result?.files.single;
    if (file == null || file.bytes == null) return null;
    return IntakeFile(name: file.name, bytes: file.bytes!);
  }

  @override
  Widget build(BuildContext context) {
    final plan = _plan;
    return AlertDialog(
      title: const Text('Create a new Safety Plan from documents'),
      content: SizedBox(
        width: 500,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'This creates a separate Safety Plan record. If the plan '
                'already exists, cancel and open it from its project folder '
                'to add only the AHA to its draft or amendment. For a new '
                'plan, upload the approved documents here. Project, site, '
                'activities, hazards and controls are proposed for review; '
                'uploading does not approve anything.',
                style: AppTextStyles.bodyMedium,
              ),
              const SizedBox(height: AppSpacing.md),
              OutlinedButton.icon(
                key: const ValueKey('pick-safety-plan'),
                onPressed: () async {
                  final f = await _pick();
                  if (f == null) return;
                  setState(() {
                    _plan = f;
                    if (_title.text.trim().isEmpty) {
                      _title.text = titleFromFileName(f.name);
                    }
                  });
                },
                icon: const Icon(Icons.picture_as_pdf),
                label: Text(_plan?.name ?? 'Choose the Safety Plan PDF'),
              ),
              const SizedBox(height: AppSpacing.sm),
              OutlinedButton.icon(
                key: const ValueKey('pick-aha'),
                onPressed: () async {
                  final f = await _pick();
                  if (f != null) setState(() => _aha = f);
                },
                icon: const Icon(Icons.health_and_safety),
                label: Text(_aha?.name ?? 'Choose its AHA PDF'),
              ),
              if (plan != null && _aha == null)
                const Padding(
                  padding: EdgeInsets.only(top: AppSpacing.xs),
                  child: Text(
                    'Without the AHA, hazards and controls may be missing. '
                    'You can add it later.',
                    key: ValueKey('no-aha-warning'),
                    style: TextStyle(color: AppColors.warning),
                  ),
                ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: _title,
                decoration: const InputDecoration(labelText: 'Plan title'),
                onChanged: (_) => setState(() {}),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          key: const ValueKey('start-intake'),
          onPressed: plan == null || _title.text.trim().isEmpty
              ? null
              : () => Navigator.of(context).pop(
                  IntakeChoice(
                    safetyPlan: plan,
                    aha: _aha,
                    title: _title.text.trim(),
                  ),
                ),
          child: const Text('Upload'),
        ),
      ],
    );
  }
}

/// Where an intake got to: the plan and draft version (once created) and
/// a message for the person.
class IntakeOutcome {
  const IntakeOutcome({this.planId, this.versionId, this.error});
  final String? planId;
  final String? versionId;

  /// Null when both documents are stored.
  final String? error;
}

/// Creates the plan (no project needed), its original draft version, and
/// stores both documents with their roles. Each step can fail on its own;
/// what was done is kept and reported, so the Admin continues from the
/// plan page instead of starting again.
Future<IntakeOutcome> runPlanIntake({
  required SafetyPlanService service,
  required String organizationId,
  required IntakeChoice choice,
  void Function(String step, double? fraction)? onProgress,
}) async {
  String? planId;
  String? versionId;
  try {
    onProgress?.call('Creating the plan', null);
    planId = await service.createPlan(
      organizationId: organizationId,
      title: choice.title,
    );
    versionId = await service.startVersion(
      organizationId: organizationId,
      planId: planId,
      amendment: false,
    );
    final docs = [
      (choice.safetyPlan, 'safetyPlan', 'Safety Plan'),
      if (choice.aha != null) (choice.aha!, 'aha', 'Activity Hazard Analysis'),
    ];
    for (final (file, role, title) in docs) {
      onProgress?.call('Uploading ${file.name}', 0);
      await service.uploadDocument(
        organizationId: organizationId,
        planId: planId,
        versionId: versionId,
        bytes: file.bytes,
        fileName: file.name,
        contentType: 'application/pdf',
        title: title,
        role: role,
        onProgress: (f) => onProgress?.call('Uploading ${file.name}', f),
      );
    }
    return IntakeOutcome(planId: planId, versionId: versionId);
  } on AppException catch (e) {
    return IntakeOutcome(
      planId: planId,
      versionId: versionId,
      error: planId == null
          ? e.message
          : '${e.message} The plan was created; open it to retry the '
                'upload.',
    );
  }
}

/// Asks the Admin to confirm the project a first publication establishes
/// from the documents: create it as the documents name it, or link to an
/// existing project that looks the same (never a silent duplicate).
/// Returns the decision, or null when cancelled or impossible.
Future<Map<String, Object?>?> confirmPlanProject(
  BuildContext context,
  PlanProjectIdentity identity,
) => showDialog<Map<String, Object?>>(
  context: context,
  builder: (_) => _ProjectDialog(identity: identity),
);

class _ProjectDialog extends StatefulWidget {
  const _ProjectDialog({required this.identity});
  final PlanProjectIdentity identity;

  @override
  State<_ProjectDialog> createState() => _ProjectDialogState();
}

class _ProjectDialogState extends State<_ProjectDialog> {
  late String? _choice = widget.identity.duplicates.isEmpty
      ? 'create'
      : 'link:${widget.identity.duplicates.first.id}';

  @override
  Widget build(BuildContext context) {
    final i = widget.identity;
    final name = i.name;
    return AlertDialog(
      title: const Text('Confirm the project'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: name == null
              ? const Text(
                  'The documents\' project name has not been recorded on the '
                  'site item yet. Adopt or correct the site item (from the '
                  'Safety Plan) first.',
                  key: ValueKey('no-project-name'),
                  style: AppTextStyles.bodyMedium,
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'From the documents: $name'
                      '${i.code == null ? '' : ' (${i.code})'}'
                      '${i.client == null ? '' : ' — client ${i.client}'}',
                      style: AppTextStyles.bodyMedium,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    ChoiceList<String>(
                      label: 'Project',
                      allowDeselect: false,
                      items: [
                        if (i.duplicates.isEmpty)
                          ChoiceItem(
                            value: 'create',
                            title: 'Create "$name"',
                            subtitle: 'As named in the documents',
                          ),
                        for (final d in i.duplicates)
                          ChoiceItem(
                            value: 'link:${d.id}',
                            title: 'Use the existing "${d.name}"',
                            subtitle: d.code.isEmpty
                                ? 'Same name — no duplicate is created'
                                : 'Code ${d.code} — no duplicate is created',
                          ),
                      ],
                      selected: _choice,
                      onChanged: (v) => setState(() => _choice = v),
                    ),
                  ],
                ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        if (name != null)
          ElevatedButton(
            key: const ValueKey('confirm-project'),
            onPressed: _choice == null
                ? null
                : () => Navigator.of(context).pop(
                    _choice == 'create'
                        ? {'kind': 'create'}
                        : {
                            'kind': 'link',
                            'projectId': _choice!.substring('link:'.length),
                          },
                  ),
            child: const Text('Confirm and publish'),
          ),
      ],
    );
  }
}
