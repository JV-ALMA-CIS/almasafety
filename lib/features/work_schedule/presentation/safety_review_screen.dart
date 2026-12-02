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

const _languageNames = {'en': 'English', 'sw': 'Kiswahili'};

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
      if (mounted) _toast(e.message);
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
    appBar: AppBar(title: const Text('Safety review')),
    body: FutureBuilder<EntrySafetyReviewDetail>(
      future: _detail,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          final e = snapshot.error;
          return Center(
            child: Text(
              e is AppException ? e.message : 'Could not load the review.',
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
              subtitle: 'Week of ${d.weekStart}',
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
                      d.status == 'reviewed' ? 'Review again' : 'Record review',
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: _busy ? null : () => _raise(d),
                    icon: const Icon(Icons.flag_outlined),
                    label: const Text('Raise a finding'),
                  ),
                ],
              ),
            ],
            const SizedBox(height: AppSpacing.lg),
            const Text('Findings', style: AppTextStyles.titleLarge),
            if (d.findings.isEmpty)
              const Text('No findings.', style: AppTextStyles.bodyMedium),
            for (final f in d.findings) _findingCard(d, f),
          ],
        );
      },
    ),
  );

  Widget _statusCard(EntrySafetyReviewDetail d) => AccentCard(
    color: !d.applies
        ? AppColors.primaryBright
        : d.status == 'reviewed'
        ? AppColors.success
        : AppColors.warning,
    icon: d.status == 'reviewed' ? Icons.verified : Icons.pending_actions,
    title: d.applies ? reviewStatusLabel(d.status) : reviewNotApplicableLabel,
    body:
        'A displayed clearance condition: a normal entry is shown as not '
        'cleared until reviewed with no open blocking finding. It does not '
        'stop work in the field.',
    details: [
      if (!d.onCurrentBaseline)
        const AccentDetail(
          icon: Icons.sync_problem,
          text:
              'The schedule switch-over to the current baseline must '
              'complete before review.',
        ),
      if (d.reopenSignals.isNotEmpty)
        AccentDetail(
          icon: Icons.history,
          text:
              'Reopened by: ${d.reopenSignals.map((s) => s == 'changedActivity' ? 'activity changed (plan)' : 'safety content changed').join(', ')}',
        ),
      if (d.confirmationRoute == 'video')
        AccentDetail(
          icon: Icons.ondemand_video,
          text:
              'Confirmed video v${d.confirmedVersionNumber} '
              '(${d.confirmedLanguages.map((l) => _languageNames[l] ?? l).join(', ')})'
              '${d.confirmationStale ? ' — STALE: the video changed; confirm again' : ''}',
        ),
      if (d.confirmationRoute == 'inPersonBriefing')
        AccentDetail(
          icon: Icons.record_voice_over,
          text: 'In-person briefing route: ${d.confirmationReason ?? ''}',
        ),
      if (d.note != null)
        AccentDetail(icon: Icons.notes, text: 'Review note: ${d.note}'),
    ],
  );

  Widget _findingCard(EntrySafetyReviewDetail d, SafetyFinding f) {
    final canRespond = f.open && f.operational && d.canRespondOperational;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: AccentCard(
        color: !f.open
            ? AppColors.success
            : f.blocking
            ? AppColors.stop
            : AppColors.warning,
        icon: f.operational ? Icons.engineering : Icons.ondemand_video,
        title: findingCategoryLabel(f.kind, f.category),
        dimmed: !f.open,
        body: f.text,
        badges: [
          AccentBadge(
            label: f.blocking ? 'Blocking' : 'Advisory',
            color: f.blocking ? AppColors.stop : AppColors.warning,
          ),
          AccentBadge(
            label: f.open ? 'Open' : 'Closed',
            color: f.open ? AppColors.warning : AppColors.success,
          ),
          AccentBadge(
            label: f.operational
                ? 'Site Manager responds'
                : 'Admin responds (content)',
            color: AppColors.primaryBright,
          ),
        ],
        details: [
          for (final r in f.responses)
            AccentDetail(
              icon: Icons.reply,
              text:
                  '${r.role == 'admin' ? 'Admin' : 'Site Manager'}: ${r.text}',
            ),
          if (f.closeNote != null)
            AccentDetail(icon: Icons.check, text: 'Closed: ${f.closeNote}'),
        ],
        actions: [
          if (canRespond)
            TextButton(
              onPressed: _busy
                  ? null
                  : () async {
                      final text = await promptForText(
                        context,
                        title: 'Respond to the finding',
                        label: 'What was done',
                        action: 'Send',
                      );
                      if (text == null) return;
                      await _run(
                        'Response sent. The Safety Officer closes it.',
                        () => _service.respond(
                          widget.organizationId,
                          widget.scheduleId,
                          f.findingId,
                          text,
                        ),
                      );
                    },
              child: const Text('Respond'),
            ),
          if (f.open && d.canReview)
            TextButton(
              onPressed: _busy
                  ? null
                  : () async {
                      final note = await promptForText(
                        context,
                        title: 'Close the finding',
                        label: 'Closing note',
                        action: 'Close',
                      );
                      if (note == null) return;
                      await _run(
                        'Finding closed.',
                        () => _service.close(
                          widget.organizationId,
                          widget.scheduleId,
                          f.findingId,
                          note,
                        ),
                      );
                    },
              child: const Text('Close'),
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
    if (form == null) return;
    await _run(
      'Review recorded.',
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
    if (form == null) return;
    await _run(
      'Finding raised.',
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
    final ready =
        _useVideo != null &&
        (_useVideo! ? _languages.isNotEmpty : _reason.text.trim().isNotEmpty);
    return AlertDialog(
      title: const Text('Record the safety review'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Confirm which APPROVED learning content applies. This never '
                'approves or changes a video.',
                style: AppTextStyles.bodyMedium,
              ),
              const SizedBox(height: AppSpacing.md),
              ChoiceList<bool>(
                label: 'Learning content',
                allowDeselect: false,
                items: [
                  if (d.hasCoveringVideo)
                    ChoiceItem(
                      value: true,
                      title:
                          'Approved video: ${d.coveringTitle} '
                          '(v${d.coveringVersionNumber})',
                    ),
                  const ChoiceItem(
                    value: false,
                    title: 'In-person briefing route',
                    subtitle: 'No suitable approved video — give the reason',
                  ),
                ],
                selected: _useVideo,
                onChanged: (v) => setState(() => _useVideo = v),
              ),
              if (_useVideo == true)
                MultiChoiceList<String>(
                  label: 'Languages it applies in',
                  items: [
                    for (final l in d.coveringLanguages)
                      ChoiceItem(value: l, title: _languageNames[l] ?? l),
                  ],
                  selected: _languages,
                  onChanged: (v) => setState(() => _languages = v),
                ),
              if (_useVideo == false)
                TextField(
                  controller: _reason,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Why the in-person route',
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              TextField(
                controller: _note,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Review note (Safety Officer only, optional)',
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
          child: const Text('Record review'),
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
      title: const Text('Raise a finding'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ChoiceList<String>(
                label: 'About',
                items: const [
                  ChoiceItem(
                    value: 'operational',
                    title: 'The work or its plan coverage',
                    subtitle: 'The Site Manager responds',
                  ),
                  ChoiceItem(
                    value: 'learningContent',
                    title: 'The learning content',
                    subtitle: 'The Admin responds (content only)',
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
                  label: 'Category',
                  items: [
                    for (final e in findingCategories[_kind]!.entries)
                      ChoiceItem(value: e.key, title: e.value),
                  ],
                  selected: _category,
                  onChanged: (v) => setState(() => _category = v),
                ),
              ],
              const SizedBox(height: AppSpacing.sm),
              ChoiceList<String>(
                label: 'Severity',
                items: const [
                  ChoiceItem(
                    value: 'blocking',
                    title: 'Blocking',
                    subtitle: 'Shown as not cleared until you close it',
                  ),
                  ChoiceItem(
                    value: 'advisory',
                    title: 'Advisory',
                    subtitle: 'Never affects clearance',
                  ),
                ],
                selected: _severity,
                onChanged: (v) => setState(() => _severity = v),
              ),
              TextField(
                controller: _text,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'Finding'),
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
          child: const Text('Raise'),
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
          e is AppException ? e.message : 'Could not load the queue.',
        );
      }
      final items = snapshot.data;
      if (items == null) return const LinearProgressIndicator();
      if (items.isEmpty) {
        return const Text(
          'Nothing awaits your review.',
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
                    label: reviewStatusLabel(i.reviewStatus),
                    color: AppColors.riskAssessments,
                  ),
                  if (i.confirmationStaleReason != null)
                    const AccentBadge(
                      label: 'Confirmed video changed — confirm again',
                      color: AppColors.warning,
                    ),
                  if (i.openBlocking > 0)
                    AccentBadge(
                      label: '${i.openBlocking} blocking',
                      color: AppColors.stop,
                    ),
                  if (i.awaitingClosure > 0)
                    AccentBadge(
                      label: '${i.awaitingClosure} responded — close?',
                      color: AppColors.success,
                    ),
                ],
                details: [
                  AccentDetail(
                    icon: Icons.location_city,
                    text: '${i.siteName} · week of ${i.weekStart}',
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
