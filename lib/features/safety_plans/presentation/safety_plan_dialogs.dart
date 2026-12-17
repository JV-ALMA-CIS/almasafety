import '../../../l10n/safety_labels.dart';
import '../../../l10n/l10n.dart';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/choice_list.dart';
import '../domain/safety_plan_models.dart';

/// Dialogs for the Safety Plan workspace. They only COLLECT input; every
/// rule (required fields, citations, allowed values, states) is checked by
/// the R2 callables, whose refusal messages the workspace shows.

/// Asks for a required free text, starting from [initial]. Null when
/// cancelled.
Future<String?> promptForText(
  BuildContext context, {
  required String title,
  required String label,
  String? action,
  String initial = '',
  int? maxLength,
}) => showDialog<String>(
  context: context,
  builder: (_) => _TextPromptDialog(
    title: title,
    label: label,
    action: action,
    initial: initial,
    maxLength: maxLength,
  ),
);

class _TextPromptDialog extends StatefulWidget {
  const _TextPromptDialog({
    required this.title,
    required this.label,
    required this.action,
    required this.initial,
    required this.maxLength,
  });

  final String title;
  final String label;
  final String? action;
  final String initial;
  final int? maxLength;

  @override
  State<_TextPromptDialog> createState() => _TextPromptDialogState();
}

class _TextPromptDialogState extends State<_TextPromptDialog> {
  late final _controller = TextEditingController(text: widget.initial);
  String? _validationError;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: SizedBox(
      width: 480,
      child: TextField(
        controller: _controller,
        autofocus: true,
        maxLines: 4,
        maxLength: widget.maxLength,
        decoration: InputDecoration(
          labelText: widget.label,
          errorText: _validationError,
        ),
        onChanged: (_) => setState(() => _validationError = null),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: Text(context.l10n.commonCancel),
      ),
      ElevatedButton(
        onPressed: () {
          final value = _controller.text.trim();
          if (value.isEmpty) {
            setState(
              () => _validationError = context.l10n.promptReasonRequired,
            );
            return;
          }
          Navigator.of(context).pop(value);
        },
        child: Text(widget.action ?? context.l10n.actionSave),
      ),
    ],
  );
}

/// A picked source file and how to record it.
class PickedDocument {
  const PickedDocument({
    required this.bytes,
    required this.fileName,
    required this.contentType,
    this.documentId,
    this.title,
    this.role,
  });

  final Uint8List bytes;
  final String fileName;
  final String contentType;
  final String? documentId;
  final String? title;
  final String? role;
}

const _contentTypes = {
  'pdf': 'application/pdf',
  'docx':
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
  'png': 'image/png',
  'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
};

/// Picks a source file and says whether it is a new document or a new
/// revision of [existing].
Future<PickedDocument?> pickSourceDocument(
  BuildContext context, {
  required List<PlanDocumentRevision> existing,
  Future<FilePickerResult?> Function()? picker,
}) => showDialog<PickedDocument>(
  context: context,
  builder: (_) => _UploadDialog(existing: existing, picker: picker),
);

class _UploadDialog extends StatefulWidget {
  const _UploadDialog({required this.existing, this.picker});

  final List<PlanDocumentRevision> existing;
  final Future<FilePickerResult?> Function()? picker;

  @override
  State<_UploadDialog> createState() => _UploadDialogState();
}

class _UploadDialogState extends State<_UploadDialog> {
  final _title = TextEditingController();
  PlatformFile? _file;
  String? _documentId;
  String _role = 'safetyPlan';

  @override
  void initState() {
    super.initState();
    final hasSafetyPlan = widget.existing.any((r) => r.role == 'safetyPlan');
    final hasAha = widget.existing.any((r) => r.role == 'aha');
    if (hasSafetyPlan && !hasAha) _role = 'aha';
  }

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final result =
        await (widget.picker?.call() ??
            FilePicker.platform.pickFiles(
              type: FileType.custom,
              allowedExtensions: _contentTypes.keys.toList(),
              withData: true,
            ));
    final file = result?.files.single;
    if (file != null && file.bytes != null) setState(() => _file = file);
  }

  @override
  Widget build(BuildContext context) {
    final file = _file;
    final extension = file?.extension?.toLowerCase();
    final documents = {for (final r in widget.existing) r.documentId: r.title};
    final ready =
        file != null &&
        _contentTypes[extension] != null &&
        (_documentId != null || _title.text.trim().isNotEmpty);
    return AlertDialog(
      title: Text(context.l10n.pdUploadTitle),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(context.l10n.pdUploadHelp, style: AppTextStyles.bodyMedium),
              const SizedBox(height: AppSpacing.md),
              OutlinedButton.icon(
                onPressed: _pick,
                icon: const Icon(Icons.attach_file),
                label: Text(file?.name ?? context.l10n.pdChooseFile),
              ),
              const SizedBox(height: AppSpacing.md),
              if (documents.isNotEmpty)
                ChoiceList<String>(
                  label: context.l10n.pdNewRevision,
                  items: [
                    for (final e in documents.entries)
                      ChoiceItem(value: e.key, title: e.value),
                  ],
                  selected: _documentId,
                  onChanged: (v) => setState(() => _documentId = v),
                ),
              if (_documentId == null) ...[
                const SizedBox(height: AppSpacing.md),
                TextField(
                  controller: _title,
                  decoration: InputDecoration(
                    labelText: context.l10n.pdDocTitle,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: AppSpacing.md),
                ChoiceList<String>(
                  label: context.l10n.pdDocType,
                  allowDeselect: false,
                  items: [
                    for (final e in localizedUploadDocumentRoles(
                      context.l10n,
                    ).entries)
                      ChoiceItem(value: e.key, title: e.value),
                  ],
                  selected: _role,
                  onChanged: (v) => setState(() => _role = v ?? _role),
                ),
              ],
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
          onPressed: !ready
              ? null
              : () => Navigator.of(context).pop(
                  PickedDocument(
                    bytes: file.bytes!,
                    fileName: file.name,
                    contentType: _contentTypes[extension]!,
                    documentId: _documentId,
                    title: _documentId == null ? _title.text.trim() : null,
                    role: _documentId == null ? _role : null,
                  ),
                ),
          child: Text(context.l10n.piUpload),
        ),
      ],
    );
  }
}

/// What the item form returns.
class ItemFormResult {
  const ItemFormResult({
    required this.type,
    required this.fields,
    required this.citations,
    this.parentItemId,
    this.sourceText,
    this.reason,
  });

  final PlanItemType type;
  final String? parentItemId;
  final Map<String, String> fields;

  /// One to [maxItemCitations] source citations, in the order entered.
  final List<PlanCitation> citations;
  final String? sourceText;
  final String? reason;
}

/// The most citations one item may carry — the server's limit
/// (`validateCitations` in `safety_plan_model.ts`), mirrored only to stop
/// the form offering an eleventh row. The server still enforces it.
const maxItemCitations = 10;

/// One editable citation row of the item form.
class _CitationRow {
  _CitationRow({this.revisionId, int? page, String? section})
    : page = TextEditingController(text: page == null ? '' : '$page'),
      section = TextEditingController(text: section ?? '');

  String? revisionId;
  final TextEditingController page;
  final TextEditingController section;

  void dispose() {
    page.dispose();
    section.dispose();
  }
}

/// Transcribes a new item ([existing] null) or corrects [existing]. A
/// correction never offers the verbatim source text, which cannot change.
Future<ItemFormResult?> showItemForm(
  BuildContext context, {
  required List<PlanItem> items,
  required List<PlanDocumentRevision> revisions,
  PlanItem? existing,
}) => showDialog<ItemFormResult>(
  context: context,
  builder: (_) =>
      _ItemFormDialog(items: items, revisions: revisions, existing: existing),
);

class _ItemFormDialog extends StatefulWidget {
  const _ItemFormDialog({
    required this.items,
    required this.revisions,
    this.existing,
  });

  final List<PlanItem> items;
  final List<PlanDocumentRevision> revisions;
  final PlanItem? existing;

  @override
  State<_ItemFormDialog> createState() => _ItemFormDialogState();
}

class _ItemFormDialogState extends State<_ItemFormDialog> {
  late PlanItemType _type = widget.existing?.type ?? PlanItemType.site;
  late String? _parentId = widget.existing?.parentItemId;
  final Map<String, TextEditingController> _fields = {};
  late final List<_CitationRow> _citations = [
    for (final c in widget.existing?.citations ?? const <PlanCitation>[])
      _CitationRow(
        revisionId: c.documentRevisionId,
        page: c.page,
        section: c.section,
      ),
    if (widget.existing == null || widget.existing!.citations.isEmpty)
      _CitationRow(),
  ];
  final _sourceText = TextEditingController();
  final _reason = TextEditingController();

  bool get _correcting => widget.existing != null;

  TextEditingController _field(String name) => _fields.putIfAbsent(
    name,
    () => TextEditingController(text: widget.existing?.fields[name] ?? ''),
  );

  @override
  void dispose() {
    for (final c in [..._fields.values, _sourceText, _reason]) {
      c.dispose();
    }
    for (final row in _citations) {
      row.dispose();
    }
    super.dispose();
  }

  /// One citation: which document revision, page and optional section,
  /// removable while more than one remains.
  Widget _citationRow(int index) {
    final row = _citations[index];
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  context.l10n.pdCitation(index + 1),
                  style: AppTextStyles.label,
                ),
              ),
              if (_citations.length > 1)
                IconButton(
                  tooltip: context.l10n.pdRemoveCitation(index + 1),
                  icon: const Icon(Icons.remove_circle_outline),
                  onPressed: () => setState(() {
                    _citations.removeAt(index).dispose();
                  }),
                ),
            ],
          ),
          ChoiceList<String>(
            label: context.l10n.pdSourceDocument,
            items: [
              for (final r in widget.revisions)
                ChoiceItem(value: r.revisionId, title: r.label),
            ],
            selected: row.revisionId,
            onChanged: (v) => setState(() => row.revisionId = v),
          ),
          TextField(
            controller: row.page,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: context.l10n.pdCitationPage(index + 1),
            ),
          ),
          TextField(
            controller: row.section,
            decoration: InputDecoration(
              labelText: context.l10n.pdCitationSection(index + 1),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final parentType = _type.parentType;
    final l10n = context.l10n;
    final parents = [
      for (final item in widget.items)
        if (item.isActive && item.type == parentType) item,
    ];
    return AlertDialog(
      title: Text(
        _correcting
            ? l10n.pdCorrectItem(localizedPlanItemType(l10n, _type))
            : l10n.pdTranscribe,
      ),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!_correcting) ...[
                ChoiceList<PlanItemType>(
                  label: l10n.pdItemType,
                  allowDeselect: false,
                  items: [
                    for (final t in PlanItemType.values)
                      ChoiceItem(
                        value: t,
                        title: localizedPlanItemType(l10n, t),
                      ),
                  ],
                  selected: _type,
                  onChanged: (v) => setState(() {
                    _type = v ?? _type;
                    _parentId = null;
                  }),
                ),
                if (parentType != null) ...[
                  const SizedBox(height: AppSpacing.md),
                  ChoiceList<String>(
                    label: l10n.pdUnderWhich(
                      localizedPlanItemType(l10n, parentType).toLowerCase(),
                    ),
                    items: [
                      for (final p in parents)
                        ChoiceItem(value: p.id, title: p.title),
                    ],
                    selected: _parentId,
                    onChanged: (v) => setState(() => _parentId = v),
                  ),
                ],
              ],
              if (_correcting) ...[
                Text(l10n.pdVerbatimFixed),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  widget.existing!.sourceText,
                  style: AppTextStyles.bodyMedium.copyWith(
                    fontStyle: FontStyle.italic,
                  ),
                ),
              ],
              for (final name in _type.fieldNames) ...[
                const SizedBox(height: AppSpacing.sm),
                TextField(
                  controller: _field(name),
                  maxLines:
                      name == 'description' ||
                          name == 'notes' ||
                          name == 'workTypes'
                      ? 3
                      : 1,
                  decoration: InputDecoration(
                    labelText: localizedPlanFieldLabel(l10n, name),
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              Text(
                l10n.pdCitationsCount(_citations.length, maxItemCitations),
                style: AppTextStyles.label,
              ),
              for (var i = 0; i < _citations.length; i++) _citationRow(i),
              if (_citations.length < maxItemCitations)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () =>
                        setState(() => _citations.add(_CitationRow())),
                    icon: const Icon(Icons.add),
                    label: Text(l10n.pdAddCitation),
                  ),
                ),
              if (!_correcting)
                TextField(
                  controller: _sourceText,
                  maxLines: 4,
                  decoration: InputDecoration(labelText: l10n.pdVerbatimInput),
                ),
              if (_correcting)
                TextField(
                  controller: _reason,
                  maxLines: 2,
                  decoration: InputDecoration(
                    labelText: l10n.pdCorrectionReason,
                  ),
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
          onPressed: _citations.any((row) => row.revisionId == null)
              ? null
              : () => Navigator.of(context).pop(
                  ItemFormResult(
                    type: _type,
                    parentItemId: _parentId,
                    fields: {
                      for (final name in _type.fieldNames)
                        if (_field(name).text.trim().isNotEmpty)
                          name: _field(name).text.trim(),
                    },
                    citations: [
                      for (final row in _citations)
                        PlanCitation(
                          documentRevisionId: row.revisionId!,
                          page: int.tryParse(row.page.text.trim()) ?? 0,
                          section: row.section.text.trim(),
                        ),
                    ],
                    sourceText: _correcting ? null : _sourceText.text,
                    reason: _correcting ? _reason.text.trim() : null,
                  ),
                ),
          child: Text(_correcting ? l10n.pdSaveCorrection : l10n.pdAddItem),
        ),
      ],
    );
  }
}

/// Raises an issue; returns its type, description and related items.
Future<({String type, String description, List<String> itemIds})?>
showRaiseIssue(BuildContext context, {required List<PlanItem> items}) =>
    showDialog(
      context: context,
      builder: (_) => _RaiseIssueDialog(items: items),
    );

class _RaiseIssueDialog extends StatefulWidget {
  const _RaiseIssueDialog({required this.items});
  final List<PlanItem> items;

  @override
  State<_RaiseIssueDialog> createState() => _RaiseIssueDialogState();
}

class _RaiseIssueDialogState extends State<_RaiseIssueDialog> {
  String _type = 'gap';
  Set<String> _itemIds = {};
  final _description = TextEditingController();

  @override
  void dispose() {
    _description.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.l10n.pdRaiseTitle),
    content: SizedBox(
      width: 520,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ChoiceList<String>(
              label: context.l10n.pdType,
              allowDeselect: false,
              items: [
                ChoiceItem(value: 'gap', title: context.l10n.pdIssueGap),
                ChoiceItem(
                  value: 'ambiguity',
                  title: context.l10n.pdIssueAmbiguity,
                ),
                ChoiceItem(
                  value: 'conflict',
                  title: context.l10n.pdIssueConflict,
                ),
              ],
              selected: _type,
              onChanged: (v) => setState(() => _type = v ?? _type),
            ),
            TextField(
              controller: _description,
              maxLines: 3,
              decoration: InputDecoration(
                labelText: context.l10n.pdDescription,
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: AppSpacing.md),
            MultiChoiceList<String>(
              label: context.l10n.pdAffectedItems,
              items: [
                for (final i in widget.items)
                  if (i.isActive)
                    ChoiceItem(
                      value: i.id,
                      title:
                          '${localizedPlanItemType(context.l10n, i.type)}: '
                          '${i.title}',
                    ),
              ],
              selected: _itemIds,
              onChanged: (v) => setState(() => _itemIds = v),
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
        onPressed: _description.text.trim().isEmpty
            ? null
            : () => Navigator.of(context).pop((
                type: _type,
                description: _description.text.trim(),
                itemIds: _itemIds.toList(),
              )),
        child: Text(context.l10n.pdRaise),
      ),
    ],
  );
}

/// Resolves an issue: resolution, note and an optional citation.
Future<({String resolution, String note, PlanCitation? citation})?>
showResolveIssue(
  BuildContext context, {
  required PlanIssue issue,
  required List<PlanDocumentRevision> revisions,
}) => showDialog(
  context: context,
  builder: (_) => _ResolveIssueDialog(issue: issue, revisions: revisions),
);

class _ResolveIssueDialog extends StatefulWidget {
  const _ResolveIssueDialog({required this.issue, required this.revisions});
  final PlanIssue issue;
  final List<PlanDocumentRevision> revisions;

  @override
  State<_ResolveIssueDialog> createState() => _ResolveIssueDialogState();
}

class _ResolveIssueDialogState extends State<_ResolveIssueDialog> {
  String _resolution = 'clarifiedFromSource';
  String? _revisionId;
  final _note = TextEditingController();
  final _page = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    _page.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.l10n.pdResolveTitle),
    content: SizedBox(
      width: 520,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.issue.description, style: AppTextStyles.bodyMedium),
            const SizedBox(height: AppSpacing.md),
            ChoiceList<String>(
              label: context.l10n.pdResolution,
              allowDeselect: false,
              items: [
                ChoiceItem(
                  value: 'clarifiedFromSource',
                  title: context.l10n.pdClarified,
                ),
                ChoiceItem(
                  value: 'correctedFromSource',
                  title: context.l10n.pdCorrected,
                ),
                if (widget.issue.type == 'gap')
                  ChoiceItem(
                    value: 'deferredToAmendment',
                    title: context.l10n.pdDeferred,
                  ),
                ChoiceItem(
                  value: 'notApplicable',
                  title: context.l10n.pdNotApplicable,
                ),
              ],
              selected: _resolution,
              onChanged: (v) => setState(() => _resolution = v ?? _resolution),
            ),
            TextField(
              controller: _note,
              maxLines: 3,
              decoration: InputDecoration(labelText: context.l10n.pdReasons),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: AppSpacing.md),
            ChoiceList<String>(
              label: _needsSource
                  ? context.l10n.pdSourceRequired
                  : context.l10n.pdSourceOptional,
              items: [
                for (final r in widget.revisions)
                  ChoiceItem(value: r.revisionId, title: r.label),
              ],
              selected: _revisionId,
              onChanged: (v) => setState(() => _revisionId = v),
            ),
            TextField(
              controller: _page,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: _needsSource
                    ? context.l10n.pdPageRequired
                    : context.l10n.pdPage,
                helperText: _needsSource ? context.l10n.pdPageExample : null,
              ),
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
        onPressed: _note.text.trim().isEmpty || !_citationIsValid
            ? null
            : () => Navigator.of(context).pop((
                resolution: _resolution,
                note: _note.text.trim(),
                citation: _revisionId == null
                    ? null
                    : PlanCitation(
                        documentRevisionId: _revisionId!,
                        page: int.tryParse(_page.text.trim()) ?? 0,
                      ),
              )),
        child: Text(context.l10n.pdResolve),
      ),
    ],
  );

  bool get _needsSource =>
      _resolution == 'correctedFromSource' ||
      _resolution == 'clarifiedFromSource';

  bool get _citationIsValid {
    if (!_needsSource && _revisionId == null && _page.text.trim().isEmpty) {
      return true;
    }
    final page = int.tryParse(_page.text.trim());
    return _revisionId != null && page != null && page > 0;
  }
}

/// The Safety Officer's materiality determination for an amendment.
Future<({bool material, List<String> areas, String? note})?>
showImpactDetermination(BuildContext context) =>
    showDialog(context: context, builder: (_) => const _ImpactDialog());

class _ImpactDialog extends StatefulWidget {
  const _ImpactDialog();

  @override
  State<_ImpactDialog> createState() => _ImpactDialogState();
}

class _ImpactDialogState extends State<_ImpactDialog> {
  bool? _material;
  Set<String> _areas = {};
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.l10n.pdImpactTitle),
    content: SizedBox(
      width: 520,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ChoiceList<bool>(
              label: context.l10n.pdMaterialQuestion,
              items: [
                ChoiceItem(value: true, title: context.l10n.pdMaterialYes),
                ChoiceItem(value: false, title: context.l10n.pdMaterialNo),
              ],
              selected: _material,
              onChanged: (v) => setState(() => _material = v),
            ),
            if (_material == true)
              MultiChoiceList<String>(
                label: context.l10n.pdAffectedAreas,
                items: [
                  ChoiceItem(
                    value: 'safetyRequirements',
                    title: context.l10n.pdAreaRequirements,
                  ),
                  ChoiceItem(
                    value: 'activities',
                    title: context.l10n.pdAreaActivities,
                  ),
                  ChoiceItem(
                    value: 'hazards',
                    title: context.l10n.pdAreaHazards,
                  ),
                  ChoiceItem(
                    value: 'controls',
                    title: context.l10n.pdAreaControls,
                  ),
                  ChoiceItem(
                    value: 'requiredLearning',
                    title: context.l10n.pdAreaLearning,
                  ),
                ],
                selected: _areas,
                onChanged: (v) => setState(() => _areas = v),
              ),
            TextField(
              controller: _note,
              decoration: InputDecoration(
                labelText: context.l10n.pdNoteOptional,
              ),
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
        onPressed: _material == null
            ? null
            : () => Navigator.of(context).pop((
                material: _material!,
                areas: _material! ? _areas.toList() : <String>[],
                note: _note.text.trim().isEmpty ? null : _note.text.trim(),
              )),
        child: Text(context.l10n.pdRecordDetermination),
      ),
    ],
  );
}
