import '../../../l10n/safety_labels.dart';
import '../../../l10n/l10n.dart';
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
  const IntakeFile({
    required this.name,
    required this.bytes,
    required this.contentType,
  });
  final String name;
  final Uint8List bytes;
  final String contentType;
}

/// What the Admin chose: the externally approved Safety Plan PDF and,
/// strongly recommended, its AHA PDF. Nothing else — the project, site,
/// activities, hazards and controls come from the documents.
class IntakeChoice {
  const IntakeChoice({
    required this.safetyPlan,
    this.aha,
    this.gantt,
    required this.title,
  });
  final IntakeFile safetyPlan;
  final IntakeFile? aha;
  final IntakeFile? gantt;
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
  IntakeFile? _gantt;
  final _title = TextEditingController();

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<IntakeFile?> _pick({bool allowSpreadsheet = false}) async {
    final result =
        await (widget.picker?.call() ??
            FilePicker.platform.pickFiles(
              type: FileType.custom,
              allowedExtensions: [
                'pdf',
                'jpg',
                'jpeg',
                'png',
                if (allowSpreadsheet) 'xlsx',
              ],
              withData: true,
            ));
    final file = result?.files.single;
    if (file == null || file.bytes == null) return null;
    final extension = file.extension?.toLowerCase();
    final contentType = switch (extension) {
      'jpg' || 'jpeg' => 'image/jpeg',
      'png' => 'image/png',
      'xlsx' =>
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      _ => 'application/pdf',
    };
    return IntakeFile(
      name: file.name,
      bytes: file.bytes!,
      contentType: contentType,
    );
  }

  @override
  Widget build(BuildContext context) {
    final plan = _plan;
    return AlertDialog(
      title: Text(context.l10n.piTitle),
      content: SizedBox(
        width: 500,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(context.l10n.piBody, style: AppTextStyles.bodyMedium),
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
                label: Text(_plan?.name ?? context.l10n.piChoosePlan),
              ),
              const SizedBox(height: AppSpacing.sm),
              OutlinedButton.icon(
                key: const ValueKey('pick-aha'),
                onPressed: () async {
                  final f = await _pick();
                  if (f != null) setState(() => _aha = f);
                },
                icon: const Icon(Icons.health_and_safety),
                label: Text(_aha?.name ?? context.l10n.piChooseAha),
              ),
              const SizedBox(height: AppSpacing.sm),
              OutlinedButton.icon(
                key: const ValueKey('pick-gantt'),
                onPressed: () async {
                  final f = await _pick(allowSpreadsheet: true);
                  if (f != null) setState(() => _gantt = f);
                },
                icon: const Icon(Icons.timeline),
                label: Text(_gantt?.name ?? context.l10n.piChooseGantt),
              ),
              Padding(
                padding: EdgeInsets.only(top: AppSpacing.xs),
                child: Text(
                  context.l10n.piGanttHelp,
                  style: AppTextStyles.bodyMedium,
                ),
              ),
              if (plan != null && _aha == null)
                Padding(
                  padding: EdgeInsets.only(top: AppSpacing.xs),
                  child: Text(
                    context.l10n.piNoAha,
                    key: ValueKey('no-aha-warning'),
                    style: TextStyle(color: AppColors.warning),
                  ),
                ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: _title,
                decoration: InputDecoration(
                  labelText: context.l10n.piPlanTitle,
                ),
                onChanged: (_) => setState(() {}),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.l10n.commonCancel),
        ),
        ElevatedButton(
          key: const ValueKey('start-intake'),
          onPressed: plan == null || _title.text.trim().isEmpty
              ? null
              : () => Navigator.of(context).pop(
                  IntakeChoice(
                    safetyPlan: plan,
                    aha: _aha,
                    gantt: _gantt,
                    title: _title.text.trim(),
                  ),
                ),
          child: Text(context.l10n.piUpload),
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
  AppLocalizations? l10n,
}) async {
  final words = l10n ?? lookupAppLocalizations(const Locale('en'));
  String? planId;
  String? versionId;
  try {
    onProgress?.call(words.piCreating, null);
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
      if (choice.gantt != null)
        (choice.gantt!, 'gantt', 'Current project Gantt programme'),
    ];
    for (final (file, role, title) in docs) {
      onProgress?.call(words.piUploading(file.name), 0);
      await service.uploadDocument(
        organizationId: organizationId,
        planId: planId,
        versionId: versionId,
        bytes: file.bytes,
        fileName: file.name,
        contentType: file.contentType,
        title: title,
        role: role,
        onProgress: (f) => onProgress?.call(words.piUploading(file.name), f),
      );
    }
    return IntakeOutcome(planId: planId, versionId: versionId);
  } on AppException catch (e) {
    return IntakeOutcome(
      planId: planId,
      versionId: versionId,
      error: planId == null
          ? localizedError(words, e)
          : words.piCreatedRetry(localizedError(words, e)),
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
      title: Text(context.l10n.piConfirmProject),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: name == null
              ? Text(
                  context.l10n.piNoProjectName,
                  key: ValueKey('no-project-name'),
                  style: AppTextStyles.bodyMedium,
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${context.l10n.piFromDocuments(name)}'
                      '${i.code == null ? '' : ' (${i.code})'}'
                      '${i.client == null ? '' : context.l10n.piClient(i.client!)}',
                      style: AppTextStyles.bodyMedium,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    ChoiceList<String>(
                      label: context.l10n.dsmProject,
                      allowDeselect: false,
                      items: [
                        if (i.duplicates.isEmpty)
                          ChoiceItem(
                            value: 'create',
                            title: context.l10n.piCreate(name),
                            subtitle: context.l10n.piAsNamed,
                          ),
                        for (final d in i.duplicates)
                          ChoiceItem(
                            value: 'link:${d.id}',
                            title: context.l10n.piUseExisting(d.name),
                            subtitle: d.code.isEmpty
                                ? context.l10n.piSameName
                                : context.l10n.piSameCode(d.code),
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
          child: Text(context.l10n.commonCancel),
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
            child: Text(context.l10n.piConfirmPublish),
          ),
      ],
    );
  }
}
