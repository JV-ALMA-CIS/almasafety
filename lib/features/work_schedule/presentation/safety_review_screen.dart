import '../../../l10n/safety_labels.dart';
import '../../../l10n/l10n.dart';
import 'package:flutter/material.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/accent_card.dart';
import '../../../core/widgets/choice_list.dart';
import '../../../core/widgets/feature_header.dart';
import '../../safety_plans/presentation/safety_plan_dialogs.dart';
import '../data/safety_review_service.dart';
import '../domain/safety_review_models.dart';

String _languageName(AppLocalizations l10n, String code) => switch (code) {
  'en' => l10n.languageEnglish,
  'sw' => l10n.languageKiswahili,
  _ => code,
};

/// P1 — one scheduled entry's weekly safety review.
///
///  - Safety Officer: records the review with the confirmation of the
///    applicable approved learning content (the current published video
///    and its languages, or the in-person route with a reason), raises
///    blocking or advisory findings, and closes findings.
///  - Site Manager: sees the review state and findings, and responds to
///    operational findings. Cannot review or close.
/// Everything is decided by the server (`safety_review_callable.ts`). The
/// status shown is a DISPLAYED clearance condition — nothing here stops
/// work in the field.
class SafetyReviewScreen extends StatefulWidget {
  const SafetyReviewScreen({
    super.key,
    required this.organizationId,
    required this.scheduleId,
    required this.entryId,
    this.service,
  });

  final String organizationId;
  final String scheduleId;
  final String entryId;
  final SafetyReviewService? service;

  @override
  State<SafetyReviewScreen> createState() => _SafetyReviewScreenState();
}

class _SafetyReviewScreenState extends State<SafetyReviewScreen> {
  late final SafetyReviewService _service =
      widget.service ?? SafetyReviewService();
  late Future<EntrySafetyReviewDetail> _detail = _load();
  bool _busy = false;

  Future<EntrySafetyReviewDetail> _load() =>
      _service.detail(widget.organizationId, widget.scheduleId, widget.entryId);

  void _toast(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _run(String done, Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
      if (mounted) _toast(done);
    } on AppException catch (e) {
      if (mounted) _toast(localizedError(context.l10n, e));
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _detail = _load();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.l10n.srTitle)),
    body: FutureBuilder<EntrySafetyReviewDetail>(
      future: _detail,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          final e = snapshot.error;
          return Center(
            child: Text(
              e is AppException
                  ? localizedError(context.l10n, e)
                  : context.l10n.srLoadError,
            ),
          );
        }
        final d = snapshot.data;
        if (d == null) return const LinearProgressIndicator();
        return ListView(
          padding: const EdgeInsets.all(AppSpacing.md),
          children: [
            FeatureHeader(
              title: d.activityName,
              subtitle: context.l10n.srWeekOf(d.weekStart),
              icon: Icons.fact_check,
              color: AppColors.riskAssessments,
            ),
            const SizedBox(height: AppSpacing.md),
            _statusCard(d),
            if (d.canReview) ...[
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  ElevatedButton.icon(
                    onPressed: _busy || !d.onCurrentBaseline
                        ? null
                        : () => _review(d),
                    icon: const Icon(Icons.verified),
                    label: Text(
                      d.status == 'reviewed'
                          ? context.l10n.srReviewAgain
                          : context.l10n.srRecordReview,
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: _busy ? null : () => _raise(d),
                    icon: const Icon(Icons.flag_outlined),
                    label: Text(context.l10n.srRaiseFinding),
                  ),
                ],
              ),
            ],
            const SizedBox(height: AppSpacing.lg),
            Text(context.l10n.srFindings, style: AppTextStyles.titleLarge),
            if (d.findings.isEmpty)
              Text(context.l10n.srNoFindings, style: AppTextStyles.bodyMedium),
            for (final f in d.findings) _findingCard(d, f),
          ],
        );
      },
    ),
  );

  Widget _statusCard(EntrySafetyReviewDetail d) {
    final l10n = context.l10n;
    return AccentCard(
      color: !d.applies
          ? AppColors.primaryBright
          : d.status == 'reviewed'
          ? AppColors.success
          : AppColors.warning,
      icon: d.status == 'reviewed' ? Icons.verified : Icons.pending_actions,
      title: d.applies
          ? localizedReviewStatus(l10n, d.status)
          : l10n.reviewNotApplicable,
      body: l10n.srClearanceBody,
      details: [
        if (!d.onCurrentBaseline)
          AccentDetail(icon: Icons.sync_problem, text: l10n.srSwitchOver),
        if (d.reopenSignals.isNotEmpty)
          AccentDetail(
            icon: Icons.history,
            text: l10n.srReopenedBy(
              d.reopenSignals
                  .map(
                    (s) => s == 'changedActivity'
                        ? l10n.srActivityChanged
                        : l10n.srContentChanged,
                  )
                  .join(', '),
            ),
          ),
        if (d.confirmationRoute == 'video')
          AccentDetail(
            icon: Icons.ondemand_video,
            text:
                '${l10n.srConfirmedVideo('${d.confirmedVersionNumber}', d.confirmedLanguages.map((l) => _languageName(l10n, l)).join(', '))}'
                '${d.confirmationStale ? l10n.srStale : ''}',
          ),
        if (d.confirmationRoute == 'inPersonBriefing')
          AccentDetail(
            icon: Icons.record_voice_over,
            text: l10n.srInPersonRoute(d.confirmationReason ?? ''),
          ),
        if (d.note != null)
          AccentDetail(icon: Icons.notes, text: l10n.srReviewNote(d.note!)),
      ],
    );
  }

  Widget _findingCard(EntrySafetyReviewDetail d, SafetyFinding f) {
    final canRespond = f.open && f.operational && d.canRespondOperational;
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: AccentCard(
        color: !f.open
            ? AppColors.success
            : f.blocking
            ? AppColors.stop
            : AppColors.warning,
        icon: f.operational ? Icons.engineering : Icons.ondemand_video,
        title: localizedFindingCategory(l10n, f.kind, f.category),
        dimmed: !f.open,
        body: f.text,
        badges: [
          AccentBadge(
            label: f.blocking ? l10n.srBlocking : l10n.srAdvisory,
            color: f.blocking ? AppColors.stop : AppColors.warning,
          ),
          AccentBadge(
            label: f.open ? l10n.srOpen : l10n.srClosed,
            color: f.open ? AppColors.warning : AppColors.success,
          ),
          AccentBadge(
            label: f.operational ? l10n.srSmResponds : l10n.srAdminResponds,
            color: AppColors.primaryBright,
          ),
        ],
        details: [
          for (final r in f.responses)
            AccentDetail(
              icon: Icons.reply,
              text:
                  '${r.role == 'admin' ? l10n.roleAdmin : l10n.roleSiteManager}: '
                  '${r.text}',
            ),
          if (f.closeNote != null)
            AccentDetail(
              icon: Icons.check,
              text: l10n.srClosedNote(f.closeNote!),
            ),
        ],
        actions: [
          if (canRespond)
            TextButton(
              onPressed: _busy
                  ? null
                  : () async {
                      final text = await promptForText(
                        context,
                        title: context.l10n.srRespondTitle,
                        label: context.l10n.srWhatDone,
                        action: context.l10n.srSend,
                      );
                      if (text == null || !mounted) return;
                      await _run(
                        context.l10n.srResponseSent,
                        () => _service.respond(
                          widget.organizationId,
                          widget.scheduleId,
                          f.findingId,
                          text,
                        ),
                      );
                    },
              child: Text(context.l10n.srRespond),
            ),
          if (f.open && d.canReview)
            TextButton(
              onPressed: _busy
                  ? null
                  : () async {
                      final note = await promptForText(
                        context,
                        title: context.l10n.srCloseTitle,
                        label: context.l10n.srClosingNote,
                        action: context.l10n.srClose,
                      );
                      if (note == null || !mounted) return;
                      await _run(
                        context.l10n.srFindingClosed,
                        () => _service.close(
                          widget.organizationId,
                          widget.scheduleId,
                          f.findingId,
                          note,
                        ),
                      );
                    },
              child: Text(context.l10n.srClose),
            ),
        ],
      ),
    );
  }

  Future<void> _review(EntrySafetyReviewDetail d) async {
    final form = await showDialog<_ReviewForm>(
      context: context,
      builder: (_) => _ReviewDialog(detail: d),
    );
    if (form == null || !mounted) return;
    await _run(
      context.l10n.srReviewRecorded,
      () => _service.recordReview(
        organizationId: widget.organizationId,
        scheduleId: widget.scheduleId,
        entryId: widget.entryId,
        videoId: form.useVideo ? d.coveringVideoId : null,
        versionId: form.useVideo ? d.coveringVersionId : null,
        languages: form.languages,
        reason: form.reason,
        note: form.note,
      ),
    );
  }

  Future<void> _raise(EntrySafetyReviewDetail d) async {
    final form = await showDialog<_FindingForm>(
      context: context,
      builder: (_) => const _FindingDialog(),
    );
    if (form == null || !mounted) return;
    await _run(
      context.l10n.srFindingRaised,
      () => _service.raiseFinding(
        organizationId: widget.organizationId,
        scheduleId: widget.scheduleId,
        entryId: widget.entryId,
        kind: form.kind,
        category: form.category,
        severity: form.severity,
        text: form.text,
        videoId: form.kind == 'learningContent' ? d.coveringVideoId : null,
      ),
    );
  }
}

class _ReviewForm {
  const _ReviewForm({
    required this.useVideo,
    required this.languages,
    this.reason,
    this.note,
  });
  final bool useVideo;
  final List<String> languages;
  final String? reason;
  final String? note;
}

class _ReviewDialog extends StatefulWidget {
  const _ReviewDialog({required this.detail});
  final EntrySafetyReviewDetail detail;

  @override
  State<_ReviewDialog> createState() => _ReviewDialogState();
}

class _ReviewDialogState extends State<_ReviewDialog> {
  late bool? _useVideo = widget.detail.hasCoveringVideo ? null : false;
  Set<String> _languages = {};
  final _reason = TextEditingController();
  final _note = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.detail;
    final l10n = context.l10n;
    final ready =
        _useVideo != null &&
        (_useVideo! ? _languages.isNotEmpty : _reason.text.trim().isNotEmpty);
    return AlertDialog(
      title: Text(l10n.srRecordTitle),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.srConfirmBody, style: AppTextStyles.bodyMedium),
              const SizedBox(height: AppSpacing.md),
              ChoiceList<bool>(
                label: l10n.srLearningContent,
                allowDeselect: false,
                items: [
                  if (d.hasCoveringVideo)
                    ChoiceItem(
                      value: true,
                      title: l10n.srApprovedVideo(
                        '${d.coveringTitle}',
                        '${d.coveringVersionNumber}',
                      ),
                    ),
                  ChoiceItem(
                    value: false,
                    title: l10n.srInPerson,
                    subtitle: l10n.srInPersonSub,
                  ),
                ],
                selected: _useVideo,
                onChanged: (v) => setState(() => _useVideo = v),
              ),
              if (_useVideo == true)
                MultiChoiceList<String>(
                  label: l10n.srLanguages,
                  items: [
                    for (final l in d.coveringLanguages)
                      ChoiceItem(value: l, title: _languageName(l10n, l)),
                  ],
                  selected: _languages,
                  onChanged: (v) => setState(() => _languages = v),
                ),
              if (_useVideo == false)
                TextField(
                  controller: _reason,
                  maxLines: 2,
                  decoration: InputDecoration(labelText: l10n.srWhyInPerson),
                  onChanged: (_) => setState(() {}),
                ),
              TextField(
                controller: _note,
                maxLines: 2,
                decoration: InputDecoration(labelText: l10n.srNoteLabel),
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
          onPressed: !ready
              ? null
              : () => Navigator.of(context).pop(
                  _ReviewForm(
                    useVideo: _useVideo!,
                    languages: _languages.toList(),
                    reason: _useVideo! ? null : _reason.text.trim(),
                    note: _note.text.trim().isEmpty ? null : _note.text.trim(),
                  ),
                ),
          child: Text(context.l10n.srRecordReview),
        ),
      ],
    );
  }
}

class _FindingForm {
  const _FindingForm({
    required this.kind,
    required this.category,
    required this.severity,
    required this.text,
  });
  final String kind;
  final String category;
  final String severity;
  final String text;
}

class _FindingDialog extends StatefulWidget {
  const _FindingDialog();

  @override
  State<_FindingDialog> createState() => _FindingDialogState();
}

class _FindingDialogState extends State<_FindingDialog> {
  String? _kind;
  String? _category;
  String? _severity;
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ready =
        _kind != null &&
        _category != null &&
        _severity != null &&
        _text.text.trim().isNotEmpty;
    return AlertDialog(
      title: Text(context.l10n.srRaiseFinding),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ChoiceList<String>(
                label: context.l10n.srAbout,
                items: [
                  ChoiceItem(
                    value: 'operational',
                    title: context.l10n.srAboutWork,
                    subtitle: context.l10n.srAboutWorkSub,
                  ),
                  ChoiceItem(
                    value: 'learningContent',
                    title: context.l10n.srAboutContent,
                    subtitle: context.l10n.srAboutContentSub,
                  ),
                ],
                selected: _kind,
                onChanged: (v) => setState(() {
                  _kind = v;
                  _category = null;
                }),
              ),
              if (_kind != null) ...[
                const SizedBox(height: AppSpacing.sm),
                ChoiceList<String>(
                  label: context.l10n.srCategory,
                  items: [
                    for (final e in localizedFindingCategories(
                      context.l10n,
                      _kind!,
                    ).entries)
                      ChoiceItem(value: e.key, title: e.value),
                  ],
                  selected: _category,
                  onChanged: (v) => setState(() => _category = v),
                ),
              ],
              const SizedBox(height: AppSpacing.sm),
              ChoiceList<String>(
                label: context.l10n.srSeverity,
                items: [
                  ChoiceItem(
                    value: 'blocking',
                    title: context.l10n.srBlocking,
                    subtitle: context.l10n.srBlockingSub,
                  ),
                  ChoiceItem(
                    value: 'advisory',
                    title: context.l10n.srAdvisory,
                    subtitle: context.l10n.srAdvisorySub,
                  ),
                ],
                selected: _severity,
                onChanged: (v) => setState(() => _severity = v),
              ),
              TextField(
                controller: _text,
                maxLines: 3,
                decoration: InputDecoration(labelText: context.l10n.srFinding),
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
          onPressed: !ready
              ? null
              : () => Navigator.of(context).pop(
                  _FindingForm(
                    kind: _kind!,
                    category: _category!,
                    severity: _severity!,
                    text: _text.text.trim(),
                  ),
                ),
          child: Text(context.l10n.srRaise),
        ),
      ],
    );
  }
}

/// The Safety Officer's review queue (current and future weeks, every
/// site). Tapping an item opens its review.
class SafetyReviewQueue extends StatefulWidget {
  const SafetyReviewQueue({
    super.key,
    required this.organizationId,
    this.service,
  });

  final String organizationId;
  final SafetyReviewService? service;

  @override
  State<SafetyReviewQueue> createState() => _SafetyReviewQueueState();
}

class _SafetyReviewQueueState extends State<SafetyReviewQueue> {
  late final SafetyReviewService _service =
      widget.service ?? SafetyReviewService();
  late Future<List<ReviewQueueItem>> _items = _service.queue(
    widget.organizationId,
  );

  @override
  Widget build(BuildContext context) => FutureBuilder<List<ReviewQueueItem>>(
    future: _items,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        final e = snapshot.error;
        return Text(
          e is AppException
              ? localizedError(context.l10n, e)
              : context.l10n.srQueueError,
        );
      }
      final items = snapshot.data;
      if (items == null) return const LinearProgressIndicator();
      if (items.isEmpty) {
        return Text(
          context.l10n.srNothingAwaits,
          style: AppTextStyles.bodyMedium,
        );
      }
      return Column(
        children: [
          for (final i in items)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: AccentCard(
                color: i.openBlocking > 0
                    ? AppColors.stop
                    : i.reviewStatus == 'reviewed'
                    ? AppColors.primaryBright
                    : AppColors.warning,
                icon: Icons.fact_check,
                title: i.activityName,
                onTap: () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => SafetyReviewScreen(
                        organizationId: widget.organizationId,
                        scheduleId: i.scheduleId,
                        entryId: i.entryId,
                        service: _service,
                      ),
                    ),
                  );
                  if (mounted) {
                    setState(
                      () => _items = _service.queue(widget.organizationId),
                    );
                  }
                },
                badges: [
                  AccentBadge(
                    label: localizedReviewStatus(context.l10n, i.reviewStatus),
                    color: AppColors.riskAssessments,
                  ),
                  if (i.confirmationStaleReason != null)
                    AccentBadge(
                      label: context.l10n.srVideoChanged,
                      color: AppColors.warning,
                    ),
                  if (i.openBlocking > 0)
                    AccentBadge(
                      label: context.l10n.srBlockingCount(i.openBlocking),
                      color: AppColors.stop,
                    ),
                  if (i.awaitingClosure > 0)
                    AccentBadge(
                      label: context.l10n.srResponded(i.awaitingClosure),
                      color: AppColors.success,
                    ),
                ],
                details: [
                  AccentDetail(
                    icon: Icons.location_city,
                    text: context.l10n.srSiteWeek(i.siteName, i.weekStart),
                  ),
                  AccentDetail(icon: Icons.event, text: i.days.join(', ')),
                ],
              ),
            ),
        ],
      );
    },
  );
}
