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

/// Asks for a required free-text reason. Null when cancelled.
Future<String?> promptForText(
  BuildContext context, {
  required String title,
  required String label,
  String action = 'Save',
}) => showDialog<String>(
  context: context,
  builder: (_) => _TextPromptDialog(title: title, label: label, action: action),
);

class _TextPromptDialog extends StatefulWidget {
  const _TextPromptDialog({
    required this.title,
    required this.label,
    required this.action,
  });

  final String title;
  final String label;
  final String action;

  @override
  State<_TextPromptDialog> createState() => _TextPromptDialogState();
}

class _TextPromptDialogState extends State<_TextPromptDialog> {
  final _controller = TextEditingController();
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
        child: const Text('Cancel'),
      ),
      ElevatedButton(
        onPressed: () {
          final value = _controller.text.trim();
          if (value.isEmpty) {
            setState(() => _validationError = 'Enter a reason to continue.');
            return;
          }
          Navigator.of(context).pop(value);
        },
        child: Text(widget.action),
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
};

const _documentRoles = {
  'safetyPlan': 'Safety Plan',
  'appendix': 'Appendix',
  'aha': 'Activity Hazard Analysis',
  'drawing': 'Drawing',
  'approvalEvidence': 'Signed approval (evidence)',
  'other': 'Other',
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
      title: const Text('Add a document to this plan'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'This adds a document to the open version of this Safety Plan; '
                'it does not create another plan. When adding only an AHA, '
                'choose Activity Hazard Analysis.',
                style: AppTextStyles.bodyMedium,
              ),
              const SizedBox(height: AppSpacing.md),
              OutlinedButton.icon(
                onPressed: _pick,
                icon: const Icon(Icons.attach_file),
                label: Text(file?.name ?? 'Choose a PDF, Word, JPEG or PNG'),
              ),
              const SizedBox(height: AppSpacing.md),
              if (documents.isNotEmpty)
                ChoiceList<String>(
                  label: 'New revision of an existing document (optional)',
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
                  decoration: const InputDecoration(
                    labelText: 'Document title',
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: AppSpacing.md),
                ChoiceList<String>(
                  label: 'Document type',
                  allowDeselect: false,
                  items: [
                    for (final e in _documentRoles.entries)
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
          child: const Text('Cancel'),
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
          child: const Text('Upload'),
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

const _fieldLabels = {
  'name': 'Name',
  'code': 'Code',
  'location': 'Location',
  'projectName': 'Project name (as in the documents)',
  'projectCode': 'Project code / number',
  'client': 'Client',
  'scopeOfWork': 'Scope of work',
  'sequence': 'Sequence (only if the documents state one)',
  'dependencies': 'Depends on (only if the documents state it)',
  'equipment': 'Equipment',
  'description': 'Description',
  'trade': 'Trade',
  'workTypes': 'Work types / specialties (one per line)',
  'title': 'Title (feature of work)',
  'riskRating': 'Risk rating (only if the source states one)',
  'controlType':
      'Control type (ppe, procedure, training, inspection, permit, '
      'engineering, other)',
  'clinicName': 'Clinic / hospital',
  'clinicAddress': 'Clinic address',
  'clinicPhones': 'Clinic phones (one per line)',
  'ambulancePhone': 'Ambulance phone',
  'otherNumbers': 'Other numbers (one per line, "Label: number")',
  'assemblyPoint': 'Assembly point',
  'firstAidKitLocation': 'First-aid kit location',
  'firstAiders': 'First aiders (one per line)',
  'notes': 'Notes',
};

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
                  'Citation ${index + 1}',
                  style: AppTextStyles.label,
                ),
              ),
              if (_citations.length > 1)
                IconButton(
                  tooltip: 'Remove citation ${index + 1}',
                  icon: const Icon(Icons.remove_circle_outline),
                  onPressed: () => setState(() {
                    _citations.removeAt(index).dispose();
                  }),
                ),
            ],
          ),
          ChoiceList<String>(
            label: 'Source document',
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
              labelText: 'Page (citation ${index + 1})',
            ),
          ),
          TextField(
            controller: row.section,
            decoration: InputDecoration(
              labelText: 'Section (citation ${index + 1}, optional)',
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final parentType = _type.parentType;
    final parents = [
      for (final item in widget.items)
        if (item.isActive && item.type == parentType) item,
    ];
    return AlertDialog(
      title: Text(
        _correcting ? 'Correct ${_type.label}' : 'Transcribe an item',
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
                  label: 'Item type',
                  allowDeselect: false,
                  items: [
                    for (final t in PlanItemType.values)
                      ChoiceItem(value: t, title: t.label),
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
                    label: 'Under which ${parentType.label.toLowerCase()}',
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
                const Text('Verbatim source text (cannot change):'),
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
                    labelText: _fieldLabels[name] ?? name,
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              Text(
                'Source citations (${_citations.length} of '
                '$maxItemCitations)',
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
                    label: const Text('Add another citation'),
                  ),
                ),
              if (!_correcting)
                TextField(
                  controller: _sourceText,
                  maxLines: 4,
                  decoration: const InputDecoration(
                    labelText: 'Verbatim source text (copied exactly)',
                  ),
                ),
              if (_correcting)
                TextField(
                  controller: _reason,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Reason for the correction',
                  ),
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
          child: Text(_correcting ? 'Save correction' : 'Add item'),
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
    title: const Text('Raise an issue'),
    content: SizedBox(
      width: 520,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ChoiceList<String>(
              label: 'Type',
              allowDeselect: false,
              items: const [
                ChoiceItem(value: 'gap', title: 'Gap — something is missing'),
                ChoiceItem(value: 'ambiguity', title: 'Ambiguity'),
                ChoiceItem(value: 'conflict', title: 'Conflict'),
              ],
              selected: _type,
              onChanged: (v) => setState(() => _type = v ?? _type),
            ),
            TextField(
              controller: _description,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'Description'),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: AppSpacing.md),
            MultiChoiceList<String>(
              label: 'Items it affects (needed to defer a gap)',
              items: [
                for (final i in widget.items)
                  if (i.isActive)
                    ChoiceItem(
                      value: i.id,
                      title: '${i.type.label}: ${i.title}',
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
        child: const Text('Cancel'),
      ),
      ElevatedButton(
        onPressed: _description.text.trim().isEmpty
            ? null
            : () => Navigator.of(context).pop((
                type: _type,
                description: _description.text.trim(),
                itemIds: _itemIds.toList(),
              )),
        child: const Text('Raise'),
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
    title: const Text('Resolve the issue'),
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
              label: 'Resolution',
              allowDeselect: false,
              items: [
                const ChoiceItem(
                  value: 'clarifiedFromSource',
                  title: 'Clarified from the source',
                ),
                const ChoiceItem(
                  value: 'correctedFromSource',
                  title: 'Corrected from the source',
                ),
                if (widget.issue.type == 'gap')
                  const ChoiceItem(
                    value: 'deferredToAmendment',
                    title: 'Awaiting a future amendment (stays outstanding)',
                  ),
                const ChoiceItem(
                  value: 'notApplicable',
                  title: 'Not applicable to this site',
                ),
              ],
              selected: _resolution,
              onChanged: (v) => setState(() => _resolution = v ?? _resolution),
            ),
            TextField(
              controller: _note,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'Reasons'),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: AppSpacing.md),
            ChoiceList<String>(
              label: 'Source citation (required when resolved from source)',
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
              decoration: const InputDecoration(labelText: 'Page'),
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
        onPressed: _note.text.trim().isEmpty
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
        child: const Text('Resolve'),
      ),
    ],
  );
}

/// Records the external joint CEO/Project Manager + Quality Analyst
/// approval evidence. Returns the evidence map the server validates.
Future<Map<String, Object?>?> showApprovalEvidenceForm(
  BuildContext context, {
  required bool amendment,
}) => showDialog(
  context: context,
  builder: (_) => _EvidenceDialog(amendment: amendment),
);

class _EvidenceDialog extends StatefulWidget {
  const _EvidenceDialog({required this.amendment});
  final bool amendment;

  @override
  State<_EvidenceDialog> createState() => _EvidenceDialogState();
}

class _EvidenceDialogState extends State<_EvidenceDialog> {
  final _pmName = TextEditingController();
  final _pmDate = TextEditingController();
  final _qaName = TextEditingController();
  final _qaDate = TextEditingController();
  final _reference = TextEditingController();
  final _note = TextEditingController();

  @override
  void dispose() {
    for (final c in [_pmName, _pmDate, _qaName, _qaDate, _reference, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('External joint approval'),
    content: SizedBox(
      width: 520,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.amendment
                  ? 'Evidence that the CEO/Project Manager and the Quality '
                        'Analyst jointly approved THIS substantive amendment '
                        'outside the platform.'
                  : 'Evidence that the CEO/Project Manager and the Quality '
                        'Analyst jointly approved the original plan outside '
                        'the platform.',
              style: AppTextStyles.bodyMedium,
            ),
            TextField(
              controller: _pmName,
              decoration: const InputDecoration(
                labelText: 'CEO/Project Manager — name',
              ),
            ),
            TextField(
              controller: _pmDate,
              decoration: const InputDecoration(
                labelText: 'CEO/Project Manager — approval date (yyyy-MM-dd)',
              ),
            ),
            TextField(
              controller: _qaName,
              decoration: const InputDecoration(
                labelText: 'Quality Analyst — name',
              ),
            ),
            TextField(
              controller: _qaDate,
              decoration: const InputDecoration(
                labelText: 'Quality Analyst — approval date (yyyy-MM-dd)',
              ),
            ),
            TextField(
              controller: _reference,
              decoration: const InputDecoration(
                labelText: 'Reference to the signed approval',
              ),
            ),
            TextField(
              controller: _note,
              decoration: const InputDecoration(labelText: 'Note (optional)'),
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
        onPressed: () => Navigator.of(context).pop({
          'kind': widget.amendment ? 'substantiveAmendment' : 'original',
          'approvers': [
            {
              'name': _pmName.text.trim(),
              'capacity': 'ceoOrProjectManager',
              'approvedOn': _pmDate.text.trim(),
            },
            {
              'name': _qaName.text.trim(),
              'capacity': 'qualityAnalyst',
              'approvedOn': _qaDate.text.trim(),
            },
          ],
          'reference': _reference.text.trim(),
          if (_note.text.trim().isNotEmpty) 'note': _note.text.trim(),
        }),
        child: const Text('Record'),
      ),
    ],
  );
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
    title: const Text('Amendment impact'),
    content: SizedBox(
      width: 520,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ChoiceList<bool>(
              label: 'Does it materially affect safety?',
              items: const [
                ChoiceItem(value: true, title: 'Yes — material'),
                ChoiceItem(value: false, title: 'No — not material'),
              ],
              selected: _material,
              onChanged: (v) => setState(() => _material = v),
            ),
            if (_material == true)
              MultiChoiceList<String>(
                label: 'Affected areas',
                items: const [
                  ChoiceItem(
                    value: 'safetyRequirements',
                    title: 'Safety requirements',
                  ),
                  ChoiceItem(value: 'activities', title: 'Activities'),
                  ChoiceItem(value: 'hazards', title: 'Hazards'),
                  ChoiceItem(value: 'controls', title: 'Controls'),
                  ChoiceItem(
                    value: 'requiredLearning',
                    title: 'Required learning',
                  ),
                ],
                selected: _areas,
                onChanged: (v) => setState(() => _areas = v),
              ),
            TextField(
              controller: _note,
              decoration: const InputDecoration(labelText: 'Note (optional)'),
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
        onPressed: _material == null
            ? null
            : () => Navigator.of(context).pop((
                material: _material!,
                areas: _material! ? _areas.toList() : <String>[],
                note: _note.text.trim().isEmpty ? null : _note.text.trim(),
              )),
        child: const Text('Record determination'),
      ),
    ],
  );
}
