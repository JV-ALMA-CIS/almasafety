import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/utils/meeting_date.dart';
import '../../../core/widgets/accent_card.dart';
import '../../../core/widgets/choice_list.dart';
import '../../../l10n/l10n.dart';
import '../../authentication/domain/app_role.dart';
import '../data/induction_service.dart';
import '../domain/induction_models.dart';
import 'induction_labels.dart';

/// UPGRADE PHASE 3b — one project's induction CONTENT, moving through
/// Admin adopts → Safety Officer verifies → Site Manager publishes (P3-4,
/// B3, C2). Each role sees only its own actions; the server refuses
/// anything else.
///  - Admin: drafts both languages, records the AI language check, adopts.
///  - Safety Officer: edits the Kiswahili (it returns to the Admin), records
///    the AI check, verifies the safety meaning (never a version they
///    worked on) or returns it.
///  - Site Manager: publishes a verified version.
class InductionContentPanel extends StatefulWidget {
  const InductionContentPanel({
    super.key,
    required this.organizationId,
    required this.projectId,
    required this.role,
    required this.uid,
    required this.service,
  });

  final String organizationId;
  final String projectId;
  final AppRole role;
  final String uid;
  final InductionService service;

  @override
  State<InductionContentPanel> createState() => _InductionContentPanelState();
}

class _InductionContentPanelState extends State<InductionContentPanel> {
  late Future<InductionProgramme> _programme = _load();
  bool _busy = false;

  Future<InductionProgramme> _load() => widget.service.getProgramme(
    organizationId: widget.organizationId,
    projectId: widget.projectId,
  );

  void _reload() => setState(() => _programme = _load());

  bool get _isAdmin => widget.role == AppRole.admin;
  bool get _isOfficer => widget.role == AppRole.safetyOfficer;
  bool get _isManager => widget.role == AppRole.siteManager;

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    final l10n = context.l10n;
    try {
      await action();
      messenger.showSnackBar(SnackBar(content: Text(l10n.indDone)));
      _reload();
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text(localizedInductionError(l10n, e))),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editAll(
    InductionVersion? version,
    InductionContent? base,
  ) async {
    final content = await Navigator.of(context).push<InductionContent>(
      MaterialPageRoute(
        builder: (_) => InductionEditorScreen(
          initial: version?.content ?? base,
          kiswahiliOnly: false,
        ),
      ),
    );
    if (content == null) return;
    await _run(
      () => widget.service.saveDraft(
        organizationId: widget.organizationId,
        projectId: widget.projectId,
        versionId: version?.versionId,
        content: content,
      ),
    );
  }

  Future<void> _editKiswahili(InductionVersion version) async {
    final content = await Navigator.of(context).push<InductionContent>(
      MaterialPageRoute(
        builder: (_) => InductionEditorScreen(
          initial: version.content,
          kiswahiliOnly: true,
        ),
      ),
    );
    if (content == null) return;
    await _run(
      () => widget.service.editKiswahili(
        organizationId: widget.organizationId,
        projectId: widget.projectId,
        versionId: version.versionId,
        sw: content.sw,
      ),
    );
  }

  Future<void> _recordCheck(InductionVersion version) async {
    final findings = await Navigator.of(context)
        .push<List<LanguageCheckFinding>>(
          MaterialPageRoute(builder: (_) => const LanguageCheckScreen()),
        );
    if (findings == null) return;
    await _run(
      () => widget.service.recordLanguageCheck(
        organizationId: widget.organizationId,
        projectId: widget.projectId,
        versionId: version.versionId,
        contentHash: version.contentHash,
        checkedOn: meetingDate(),
        findings: findings,
      ),
    );
  }

  Future<void> _verify(InductionVersion version) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => const _VerifyDialog(),
    );
    if (ok != true) return;
    await _run(
      () => widget.service.verify(
        organizationId: widget.organizationId,
        projectId: widget.projectId,
        versionId: version.versionId,
      ),
    );
  }

  Future<void> _return(InductionVersion version) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => const _ReturnDialog(),
    );
    if (reason == null) return;
    await _run(
      () => widget.service.returnToAdmin(
        organizationId: widget.organizationId,
        projectId: widget.projectId,
        versionId: version.versionId,
        reason: reason,
      ),
    );
  }

  Future<void> _publish(InductionProgramme p, InductionVersion version) async {
    final l10n = context.l10n;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.indPublishTitle),
        content: Text(p.applies ? l10n.indPublishNext : l10n.indPublishFirst),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.actionCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.indPublish),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _run(
      () => widget.service.publish(
        organizationId: widget.organizationId,
        projectId: widget.projectId,
        versionId: version.versionId,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return FutureBuilder<InductionProgramme>(
      future: _programme,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return _Retry(
            message: localizedInductionError(l10n, snapshot.error!),
            onRetry: _reload,
          );
        }
        final p = snapshot.data;
        if (p == null) {
          return const Padding(
            padding: EdgeInsets.all(AppSpacing.lg),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        final inProgress = p.inProgress;
        final current = p.current;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (p.versions.isEmpty)
              Text(l10n.indNoVersions, style: AppTextStyles.bodyMedium),
            if ((_isAdmin || _isOfficer) && inProgress == null) ...[
              const SizedBox(height: AppSpacing.sm),
              Align(
                alignment: Alignment.centerLeft,
                child: AccentButton(
                  key: const ValueKey('induction-new-draft'),
                  label: l10n.indNewDraft,
                  icon: Icons.add,
                  color: AppColors.learning,
                  onPressed: _busy
                      ? null
                      : () => _editAll(null, current?.content),
                ),
              ),
            ],
            if (inProgress != null) ...[
              const SizedBox(height: AppSpacing.sm),
              _versionCard(p, inProgress),
            ],
            if (current != null) ...[
              const SizedBox(height: AppSpacing.sm),
              _versionCard(p, current),
            ],
            for (final v in p.versions.where(
              (v) => v.status == InductionVersionStatus.superseded,
            ))
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xs),
                child: Text(
                  '${l10n.indVersionTitle(v.versionNumber)} · '
                  '${inductionVersionStatusLabel(l10n, v.status)}',
                  style: AppTextStyles.bodyMedium,
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _versionCard(InductionProgramme p, InductionVersion v) {
    final l10n = context.l10n;
    final open =
        v.status == InductionVersionStatus.draft ||
        v.status == InductionVersionStatus.adopted;
    final barred = v.barredFromVerifying(widget.uid);
    final check = v.languageCheck;
    final actions = <Widget>[
      if ((_isAdmin || _isOfficer) && v.status == InductionVersionStatus.draft)
        AccentButton(
          key: const ValueKey('induction-edit-draft'),
          label: l10n.indEditDraft,
          icon: Icons.edit,
          color: AppColors.learning,
          outlined: true,
          onPressed: _busy ? null : () => _editAll(v, null),
        ),
      if (_isOfficer && open)
        AccentButton(
          key: const ValueKey('induction-edit-kiswahili'),
          label: l10n.indEditKiswahili,
          icon: Icons.translate,
          color: AppColors.learning,
          outlined: true,
          onPressed: _busy ? null : () => _editKiswahili(v),
        ),
      if ((_isAdmin || _isOfficer) && open && v.complete && !v.languageChecked)
        AccentButton(
          key: const ValueKey('induction-record-check'),
          label: l10n.indRecordCheck,
          icon: Icons.spellcheck,
          color: AppColors.analytics,
          onPressed: _busy ? null : () => _recordCheck(v),
        ),
      if (_isAdmin && v.status == InductionVersionStatus.draft)
        AccentButton(
          key: const ValueKey('induction-adopt'),
          label: l10n.indAdopt,
          icon: Icons.task_alt,
          color: AppColors.meetings,
          onPressed: _busy || !v.complete || !v.languageChecked
              ? null
              : () => _run(
                  () => widget.service.adopt(
                    organizationId: widget.organizationId,
                    projectId: widget.projectId,
                    versionId: v.versionId,
                  ),
                ),
        ),
      if (_isOfficer && v.status == InductionVersionStatus.adopted) ...[
        AccentButton(
          key: const ValueKey('induction-verify'),
          label: l10n.indVerify,
          icon: Icons.verified_user,
          color: AppColors.go,
          onPressed: _busy || barred || !v.languageChecked
              ? null
              : () => _verify(v),
        ),
        AccentButton(
          key: const ValueKey('induction-return'),
          label: l10n.indReturn,
          icon: Icons.undo,
          color: AppColors.hazards,
          outlined: true,
          onPressed: _busy ? null : () => _return(v),
        ),
      ],
      if (_isManager && v.status == InductionVersionStatus.verified)
        AccentButton(
          key: const ValueKey('induction-publish'),
          label: l10n.indPublish,
          icon: Icons.campaign,
          color: AppColors.go,
          onPressed: _busy ? null : () => _publish(p, v),
        ),
    ];
    return AccentCard(
      color: inductionVersionStatusColor(v.status),
      icon: Icons.school,
      title: l10n.indVersionTitle(v.versionNumber),
      badges: [
        AccentBadge(
          label: inductionVersionStatusLabel(l10n, v.status),
          color: inductionVersionStatusColor(v.status),
        ),
        if (open)
          AccentBadge(
            label: v.complete ? l10n.indComplete : l10n.indIncomplete,
            color: v.complete ? AppColors.go : AppColors.stop,
          ),
        if (open)
          AccentBadge(
            label: v.languageChecked ? l10n.indChecked : l10n.indNotChecked,
            color: v.languageChecked ? AppColors.go : AppColors.secondary,
          ),
      ],
      details: [
        if (v.returnReason != null && v.status == InductionVersionStatus.draft)
          AccentDetail(
            icon: Icons.undo,
            text: l10n.indReturnedReason(v.returnReason!),
          ),
        if (v.kiswahiliEditedBy.isNotEmpty &&
            v.status != InductionVersionStatus.published)
          AccentDetail(icon: Icons.translate, text: l10n.indEditedBySo),
        if (_isOfficer && v.status == InductionVersionStatus.adopted && barred)
          AccentDetail(icon: Icons.block, text: l10n.indYouCannotVerify),
        if (check != null && check.issuesFlagged)
          AccentDetail(
            icon: Icons.flag,
            text: l10n.indCheckFlagged(check.findings.length),
          ),
        if (check != null) ...[
          for (final f in check.findings)
            AccentDetail(
              icon: f.uncertain ? Icons.help_outline : Icons.flag_outlined,
              text:
                  '${languageCheckAreaLabel(l10n, f.area)}: ${f.concern}'
                  '${f.suggestion != null ? ' → ${f.suggestion}' : ''}',
            ),
          AccentDetail(icon: Icons.info_outline, text: l10n.indCheckNotice),
        ],
      ],
      actions: [
        ...actions,
        SizedBox(
          width: double.infinity,
          child: ExpansionTile(
            key: ValueKey('induction-content-${v.versionId}'),
            tilePadding: EdgeInsets.zero,
            title: Text(l10n.commonDetails),
            initiallyExpanded: open,
            children: [InductionContentView(content: v.content)],
          ),
        ),
      ],
    );
  }
}

class _Retry extends StatelessWidget {
  const _Retry({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        message,
        style: AppTextStyles.bodyMedium.copyWith(color: AppColors.danger),
      ),
      TextButton.icon(
        onPressed: onRetry,
        icon: const Icon(Icons.refresh),
        label: Text(context.l10n.commonRetry),
      ),
    ],
  );
}

/// Shows one version's content in the app's language, with a switch to
/// the other language. The text is shown exactly as written.
class InductionContentView extends StatefulWidget {
  const InductionContentView({super.key, required this.content});

  final InductionContent content;

  @override
  State<InductionContentView> createState() => _InductionContentViewState();
}

class _InductionContentViewState extends State<InductionContentView> {
  String? _language;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final language =
        _language ?? (l10n.localeName.startsWith('sw') ? 'sw' : 'en');
    final other = language == 'sw' ? 'en' : 'sw';
    final text = widget.content.of(language);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (text.title.isNotEmpty)
          Text(text.title, style: AppTextStyles.titleLarge),
        for (final s in text.sections) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(
            s.heading,
            style: AppTextStyles.bodyLarge.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          Text(s.body, style: AppTextStyles.bodyLarge),
        ],
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const ValueKey('induction-switch-language'),
            onPressed: () => setState(() => _language = other),
            icon: const Icon(Icons.translate),
            label: Text(
              l10n.indShowIn(
                other == 'sw' ? l10n.indKiswahili : l10n.indEnglish,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Edits a version's content. The Admin edits both languages, with the
/// same sections in each; a Safety Officer ([kiswahiliOnly]) edits only the
/// Kiswahili and sees the English for reference. Nothing is ever
/// translated by machine.
class InductionEditorScreen extends StatefulWidget {
  const InductionEditorScreen({
    super.key,
    required this.initial,
    required this.kiswahiliOnly,
  });

  final InductionContent? initial;
  final bool kiswahiliOnly;

  @override
  State<InductionEditorScreen> createState() => _InductionEditorScreenState();
}

class _SectionFields {
  _SectionFields(InductionSection? en, InductionSection? sw)
    : enHeading = TextEditingController(text: en?.heading ?? ''),
      enBody = TextEditingController(text: en?.body ?? ''),
      swHeading = TextEditingController(text: sw?.heading ?? ''),
      swBody = TextEditingController(text: sw?.body ?? '');

  final TextEditingController enHeading;
  final TextEditingController enBody;
  final TextEditingController swHeading;
  final TextEditingController swBody;

  void dispose() {
    enHeading.dispose();
    enBody.dispose();
    swHeading.dispose();
    swBody.dispose();
  }
}

class _InductionEditorScreenState extends State<InductionEditorScreen> {
  late final _enTitle = TextEditingController(
    text: widget.initial?.en.title ?? '',
  );
  late final _swTitle = TextEditingController(
    text: widget.initial?.sw.title ?? '',
  );
  late final List<_SectionFields> _sections = _initialSections();

  List<_SectionFields> _initialSections() {
    final en = widget.initial?.en.sections ?? const <InductionSection>[];
    final sw = widget.initial?.sw.sections ?? const <InductionSection>[];
    final count = en.length > sw.length ? en.length : sw.length;
    return [
      for (var i = 0; i < (count == 0 ? 1 : count); i++)
        _SectionFields(
          i < en.length ? en[i] : null,
          i < sw.length ? sw[i] : null,
        ),
    ];
  }

  @override
  void dispose() {
    _enTitle.dispose();
    _swTitle.dispose();
    for (final s in _sections) {
      s.dispose();
    }
    super.dispose();
  }

  InductionContent get _content => InductionContent(
    en: widget.kiswahiliOnly
        ? widget.initial!.en
        : InductionLanguageContent(
            title: _enTitle.text.trim(),
            sections: [
              for (final s in _sections)
                InductionSection(
                  heading: s.enHeading.text.trim(),
                  body: s.enBody.text.trim(),
                ),
            ],
          ),
    sw: InductionLanguageContent(
      title: _swTitle.text.trim(),
      sections: [
        for (final s in _sections)
          InductionSection(
            heading: s.swHeading.text.trim(),
            body: s.swBody.text.trim(),
          ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final swOnly = widget.kiswahiliOnly;
    return Scaffold(
      appBar: AppBar(
        title: Text(swOnly ? l10n.indEditKiswahili : l10n.indEditDraft),
      ),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.md),
        children: [
          AccentCard(
            color: AppColors.hazards,
            icon: Icons.translate,
            title: l10n.indNoMachineTranslation,
            body: swOnly ? l10n.indSoEditNote : null,
          ),
          const SizedBox(height: AppSpacing.md),
          if (!swOnly)
            _field(_enTitle, '${l10n.indEnglish} · ${l10n.indFieldTitle}'),
          if (swOnly) _reference(widget.initial!.en.title),
          _field(
            _swTitle,
            '${l10n.indKiswahili} · ${l10n.indFieldTitle}',
            key: const ValueKey('sw-title'),
          ),
          for (final (i, s) in _sections.indexed) ...[
            const SizedBox(height: AppSpacing.md),
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.indSectionNumber(i + 1),
                    style: AppTextStyles.titleLarge,
                  ),
                ),
                if (!swOnly && _sections.length > 1)
                  IconButton(
                    tooltip: l10n.indRemoveSection,
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => setState(() {
                      _sections.removeAt(i).dispose();
                    }),
                  ),
              ],
            ),
            if (!swOnly) ...[
              _field(
                s.enHeading,
                '${l10n.indEnglish} · ${l10n.indFieldHeading}',
              ),
              _field(
                s.enBody,
                '${l10n.indEnglish} · ${l10n.indFieldBody}',
                lines: 4,
              ),
            ] else if (i < widget.initial!.en.sections.length)
              _reference(
                '${widget.initial!.en.sections[i].heading}\n'
                '${widget.initial!.en.sections[i].body}',
              ),
            _field(
              s.swHeading,
              '${l10n.indKiswahili} · ${l10n.indFieldHeading}',
              key: ValueKey('sw-heading-$i'),
            ),
            _field(
              s.swBody,
              '${l10n.indKiswahili} · ${l10n.indFieldBody}',
              lines: 4,
              key: ValueKey('sw-body-$i'),
            ),
          ],
          if (!swOnly) ...[
            const SizedBox(height: AppSpacing.sm),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () =>
                    setState(() => _sections.add(_SectionFields(null, null))),
                icon: const Icon(Icons.add),
                label: Text(l10n.indAddSection),
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.lg),
          FilledButton.icon(
            key: const ValueKey('induction-editor-save'),
            onPressed: () => Navigator.of(context).pop(_content),
            icon: const Icon(Icons.save),
            label: Text(l10n.actionSave),
          ),
        ],
      ),
    );
  }

  Widget _reference(String text) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.xs),
    child: Text(
      '${context.l10n.indEnglishReference}: $text',
      style: AppTextStyles.bodyMedium,
    ),
  );

  Widget _field(
    TextEditingController controller,
    String label, {
    int lines = 1,
    Key? key,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
    child: TextField(
      key: key,
      controller: controller,
      minLines: lines,
      maxLines: lines == 1 ? 1 : 8,
      decoration: InputDecoration(labelText: label),
    ),
  );
}

/// Records what the AI language-quality check found for one version. The
/// person confirms the check covered all six areas and lists what it
/// flagged; the check itself approves nothing (C2).
class LanguageCheckScreen extends StatefulWidget {
  const LanguageCheckScreen({super.key});

  @override
  State<LanguageCheckScreen> createState() => _LanguageCheckScreenState();
}

class _FindingFields {
  String area = languageCheckAreas.first;
  bool uncertain = true;
  final concern = TextEditingController();
  final suggestion = TextEditingController();
}

class _LanguageCheckScreenState extends State<LanguageCheckScreen> {
  Set<String> _areas = {};
  bool? _flagged;
  final List<_FindingFields> _findings = [];

  @override
  void dispose() {
    for (final f in _findings) {
      f.concern.dispose();
      f.suggestion.dispose();
    }
    super.dispose();
  }

  bool get _valid =>
      _areas.length == languageCheckAreas.length &&
      _flagged != null &&
      (_flagged == false ||
          (_findings.isNotEmpty &&
              _findings.every((f) => f.concern.text.trim().isNotEmpty)));

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.indCheckTitle)),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.md),
        children: [
          AccentCard(
            color: AppColors.analytics,
            icon: Icons.info_outline,
            title: l10n.indCheckNotice,
            body: l10n.indCheckIntro,
          ),
          const SizedBox(height: AppSpacing.md),
          MultiChoiceList<String>(
            label: l10n.indCheckAreas,
            items: [
              for (final a in languageCheckAreas)
                ChoiceItem(value: a, title: languageCheckAreaLabel(l10n, a)),
            ],
            selected: _areas,
            onChanged: (v) => setState(() => _areas = v),
          ),
          const SizedBox(height: AppSpacing.md),
          ChoiceList<bool>(
            items: [
              ChoiceItem(
                value: false,
                title: l10n.indNoFindings,
                icon: Icons.check_circle,
                color: AppColors.go,
              ),
              ChoiceItem(
                value: true,
                title: l10n.indFindings,
                icon: Icons.flag,
                color: AppColors.hazards,
              ),
            ],
            selected: _flagged,
            onChanged: (v) => setState(() {
              _flagged = v;
              if (v == true && _findings.isEmpty) {
                _findings.add(_FindingFields());
              }
            }),
          ),
          if (_flagged == true) ...[
            for (final (i, f) in _findings.indexed) ...[
              const SizedBox(height: AppSpacing.md),
              ChoiceList<String>(
                label: '${l10n.indFindingArea} ${i + 1}',
                items: [
                  for (final a in languageCheckAreas)
                    ChoiceItem(
                      value: a,
                      title: languageCheckAreaLabel(l10n, a),
                    ),
                ],
                selected: f.area,
                allowDeselect: false,
                onChanged: (v) => setState(() => f.area = v ?? f.area),
              ),
              TextField(
                key: ValueKey('finding-concern-$i'),
                controller: f.concern,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(labelText: l10n.indFindingConcern),
              ),
              TextField(
                controller: f.suggestion,
                decoration: InputDecoration(
                  labelText: l10n.indFindingSuggestion,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              ChoiceList<bool>(
                items: [
                  ChoiceItem(
                    value: true,
                    title: l10n.indFindingUnsure,
                    icon: Icons.help_outline,
                  ),
                  ChoiceItem(
                    value: false,
                    title: l10n.indFindingSure,
                    icon: Icons.flag,
                  ),
                ],
                selected: f.uncertain,
                allowDeselect: false,
                onChanged: (v) => setState(() => f.uncertain = v ?? true),
              ),
            ],
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () =>
                    setState(() => _findings.add(_FindingFields())),
                icon: const Icon(Icons.add),
                label: Text(l10n.indAddFinding),
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.lg),
          FilledButton.icon(
            key: const ValueKey('language-check-save'),
            onPressed: _valid
                ? () => Navigator.of(context).pop([
                    if (_flagged == true)
                      for (final f in _findings)
                        LanguageCheckFinding(
                          area: f.area,
                          concern: f.concern.text.trim(),
                          suggestion: f.suggestion.text.trim().isEmpty
                              ? null
                              : f.suggestion.text.trim(),
                          uncertain: f.uncertain,
                        ),
                  ])
                : null,
            icon: const Icon(Icons.save),
            label: Text(l10n.actionSave),
          ),
        ],
      ),
    );
  }
}

class _VerifyDialog extends StatefulWidget {
  const _VerifyDialog();

  @override
  State<_VerifyDialog> createState() => _VerifyDialogState();
}

class _VerifyDialogState extends State<_VerifyDialog> {
  Set<bool> _confirmed = {};

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(l10n.indVerify),
      content: SingleChildScrollView(
        child: MultiChoiceList<bool>(
          items: [
            ChoiceItem(
              value: true,
              title: l10n.indVerifyStatement,
              color: AppColors.go,
            ),
          ],
          selected: _confirmed,
          onChanged: (v) => setState(() => _confirmed = v),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(l10n.actionCancel),
        ),
        FilledButton(
          key: const ValueKey('induction-verify-confirm'),
          onPressed: _confirmed.isEmpty
              ? null
              : () => Navigator.pop(context, true),
          child: Text(l10n.indVerify),
        ),
      ],
    );
  }
}

class _ReturnDialog extends StatefulWidget {
  const _ReturnDialog();

  @override
  State<_ReturnDialog> createState() => _ReturnDialogState();
}

class _ReturnDialogState extends State<_ReturnDialog> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(l10n.indReturn),
      content: TextField(
        controller: _reason,
        maxLines: 3,
        maxLength: 1000,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(labelText: l10n.indReturnReason),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.actionCancel),
        ),
        FilledButton(
          onPressed: _reason.text.trim().length < 3
              ? null
              : () => Navigator.pop(context, _reason.text.trim()),
          child: Text(l10n.indReturn),
        ),
      ],
    );
  }
}
