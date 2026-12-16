import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/accent_card.dart';
import '../../../core/widgets/choice_list.dart';
import '../../../core/widgets/feature_header.dart';
import '../../../core/widgets/mobile_title.dart';
import '../../../l10n/l10n.dart';
import '../../../l10n/safety_labels.dart';
import '../data/schedule_service.dart';
import '../domain/schedule_models.dart';
import 'schedule_dialogs.dart';
import 'site_crews_screen.dart';
import 'sub_activities_editor.dart';
import 'work_days.dart';

/// The Site Manager plans work on ONE page: what, which days, which Foremen,
/// and whether it is urgent. Nothing is hidden behind a further step.
///
/// Only Foremen are chosen; the server adds each Foreman's own crew. It also
/// decides what may be scheduled (`scheduleWork`), saves everything it can
/// and names what it could not.
///
/// Pops with the Monday of the first week that has new work, or null.
class ScheduleWorkScreen extends StatefulWidget {
  const ScheduleWorkScreen({
    super.key,
    required this.organizationId,
    required this.siteId,
    required this.siteName,
    required this.today,
    required this.catalogue,
    required this.crews,
    required this.service,
  });

  final String organizationId;
  final String siteId;
  final String siteName;

  /// Today at the site, from the server.
  final String today;
  final ScheduleCatalogue catalogue;
  final SiteCrews crews;
  final ScheduleService service;

  @override
  State<ScheduleWorkScreen> createState() => _ScheduleWorkScreenState();
}

/// One chosen piece of work while the form is being filled in.
class _Chosen {
  _Chosen.fromPlan(CatalogueActivity this.activity) : name = activity.name;
  _Chosen.own(this.name) : activity = null;

  /// Null for work that is not in the Safety Plan.
  final CatalogueActivity? activity;
  final String name;
  final List<String> subActivities = [];

  /// Sub-activities offered as chips: used before, or added now.
  late final List<String> suggestions = [...?activity?.subActivities];
  Set<String> foremen = {};

  String get key => activity?.activityItemId ?? 'own:$name';
}

class _ScheduleWorkScreenState extends State<ScheduleWorkScreen> {
  late SiteCrews _crews = widget.crews;
  final List<_Chosen> _work = [];
  Set<String> _days = {};
  Set<String> _foremen = {};
  bool _foremenPerActivity = false;
  bool _urgent = false;
  bool _busy = false;

  String _query = '';
  final Set<String> _openGroups = {};
  final _own = TextEditingController();

  /// The last submission, so a retry after a lost connection adds nothing
  /// twice while a changed form is a new submission.
  String? _sentForm;
  String _submissionId = '';

  @override
  void dispose() {
    _own.dispose();
    super.dispose();
  }

  bool get _separate => _foremenPerActivity && _work.length > 1;

  Set<String> get _allForemen =>
      _separate ? {for (final w in _work) ...w.foremen} : _foremen;

  void _toggle(CatalogueActivity activity) => setState(() {
    final before = _work.length;
    _work.removeWhere((w) => w.key == activity.activityItemId);
    if (_work.length == before) _work.add(_Chosen.fromPlan(activity));
  });

  void _addOwn() {
    final name = _own.text.trim();
    if (name.isEmpty) return;
    setState(() {
      // The plan's own activity carries its AHA: prefer it to a typed copy.
      final listed = widget.catalogue.activities
          .where(
            (a) => !a.blocked && a.name.toLowerCase() == name.toLowerCase(),
          )
          .firstOrNull;
      final chosen = listed == null
          ? _Chosen.own(name)
          : _Chosen.fromPlan(listed);
      if (!_work.any((w) => w.key == chosen.key)) _work.add(chosen);
      _own.clear();
    });
  }

  void _say(String message) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(message)));

  Future<void> _makeSafe(CatalogueActivity activity) async {
    final form = await showMakeSafeForm(
      context,
      activity: activity,
      foremen: _crews.foremen,
      today: widget.today,
    );
    if (form == null || !mounted) return;
    final l10n = context.l10n;
    final week = mondayOfDay(form.day);
    setState(() => _busy = true);
    try {
      try {
        await widget.service.openWeek(
          widget.organizationId,
          widget.siteId,
          week,
        );
      } on AppException {
        // Already open; any other trouble is reported by the next call.
      }
      await widget.service.scheduleActivity(
        organizationId: widget.organizationId,
        scheduleId: '${widget.siteId}_$week',
        activityItemId: activity.activityItemId,
        days: [form.day],
        foremanUid: form.foremanUid,
        makeSafe: true,
        reason: form.reason,
      );
      if (mounted) _say(l10n.wsMakeSafeRecorded);
    } on AppException catch (e) {
      if (mounted) _say(localizedError(l10n, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openCrews() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SiteCrewsScreen(
          organizationId: widget.organizationId,
          siteId: widget.siteId,
          service: widget.service,
        ),
      ),
    );
    try {
      final crews = await widget.service.siteCrews(
        widget.organizationId,
        widget.siteId,
      );
      if (mounted) setState(() => _crews = crews);
    } on AppException {
      // The crews shown before stay; the server uses the current ones.
    }
  }

  Future<void> _save() async {
    final l10n = context.l10n;
    final work = [
      for (final w in _work)
        PlannedWork(
          activityItemId: w.activity?.activityItemId,
          name: w.activity == null ? w.name : null,
          subActivities: w.subActivities,
          foremanUids: (_separate ? w.foremen : _foremen).toList()..sort(),
        ),
    ];
    final days = _days.toList()..sort();
    final form = jsonEncode([for (final w in work) w.toMap(), days, _urgent]);
    if (form != _sentForm) {
      final random = Random.secure();
      _submissionId = [
        for (var i = 0; i < 24; i++) random.nextInt(16).toRadixString(16),
      ].join();
      _sentForm = form;
    }
    setState(() => _busy = true);
    try {
      final result = await widget.service.scheduleWork(
        organizationId: widget.organizationId,
        siteId: widget.siteId,
        submissionId: _submissionId,
        work: work,
        days: days,
        urgent: _urgent,
      );
      if (!mounted) return;
      setState(() => _busy = false);
      await _showResult(
        result,
        missingForeman: work.any((w) => w.foremanUids.isEmpty),
      );
    } on AppException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _say(localizedError(l10n, e));
    }
  }

  Future<void> _showResult(
    PlannedWorkResult result, {
    required bool missingForeman,
  }) async {
    final nothing = result.weeks.isEmpty;
    final canPublish = result.unpublished.isNotEmpty && !missingForeman;
    final publish = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) => _ResultSheet(result: result, canPublish: canPublish),
    );
    if (!mounted) return;
    if (publish == true) {
      final l10n = context.l10n;
      setState(() => _busy = true);
      var message = l10n.wpPublishedDone;
      for (final week in result.unpublished) {
        try {
          await widget.service.issueWeek(
            widget.organizationId,
            '${widget.siteId}_$week',
          );
        } on AppException catch (e) {
          // The work is saved; the planner shows the week and why.
          message = localizedError(l10n, e);
        }
      }
      if (!mounted) return;
      setState(() => _busy = false);
      _say(message);
    }
    // Nothing was saved: stay, so the choices can be corrected.
    if (nothing) return;
    Navigator.of(context).pop(result.weeks.first);
  }

  Future<void> _confirmLeave() async {
    final l10n = context.l10n;
    final leave = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(l10n.pwDiscardTitle),
        content: Text(l10n.pwDiscardBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(true),
            child: Text(l10n.pwDiscardLeave),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: Text(l10n.pwDiscardStay),
          ),
        ],
      ),
    );
    if (leave == true && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final ready = _work.isNotEmpty && _days.isNotEmpty && !_busy;
    return PopScope<Object?>(
      canPop: _work.isEmpty && !_busy,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_busy) _confirmLeave();
      },
      child: Scaffold(
        appBar: AppBar(title: MobileTitle(l10n.pwTitle)),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 900),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FeatureHeader(
                    title: l10n.pwTitle,
                    subtitle: widget.siteName,
                    icon: Icons.event_available,
                    color: AppColors.projects,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  ..._what(l10n),
                  const Divider(height: AppSpacing.xl),
                  _title(l10n.pwWhen, l10n.pwWhenHint),
                  WorkDaysPicker(
                    today: widget.today,
                    selected: _days,
                    onChanged: (days) => setState(() => _days = days),
                  ),
                  const Divider(height: AppSpacing.xl),
                  ..._who(l10n),
                  const Divider(height: AppSpacing.xl),
                  ChoiceTile(
                    key: const ValueKey('urgent'),
                    title: l10n.pwUrgent,
                    subtitle: l10n.pwUrgentHint,
                    icon: Icons.priority_high,
                    color: AppColors.stop,
                    selected: _urgent,
                    multi: true,
                    onTap: () => setState(() => _urgent = !_urgent),
                  ),
                ],
              ),
            ),
          ),
        ),
        bottomNavigationBar: _saveBar(l10n, ready),
      ),
    );
  }

  Widget _saveBar(AppLocalizations l10n, bool ready) => Material(
    elevation: 8,
    color: Theme.of(context).colorScheme.surface,
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.sm + 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _work.isEmpty
                  ? l10n.pwNeedWork
                  : _days.isEmpty
                  ? l10n.pwNeedDays
                  : l10n.pwSummary(
                      _work.length,
                      _days.length,
                      _allForemen.length,
                    ),
              style: AppTextStyles.bodyMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppSpacing.xs),
            FilledButton.icon(
              key: const ValueKey('save-work'),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
              ),
              onPressed: ready ? _save : null,
              icon: _busy
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.check),
              label: Text(l10n.pwSave),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _title(String title, String hint) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(title, style: AppTextStyles.titleLarge),
        ),
        Text(hint, style: AppTextStyles.bodyMedium),
      ],
    ),
  );

  // ---------------------------------------------------------------- what

  List<Widget> _what(AppLocalizations l10n) {
    final activities = widget.catalogue.activities;
    final query = _query.trim().toLowerCase();
    final groups = <String, List<CatalogueActivity>>{};
    for (final a in activities) {
      final group = a.requirements.workPackageName ?? l10n.pwOtherWork;
      if (query.isNotEmpty &&
          !a.name.toLowerCase().contains(query) &&
          !group.toLowerCase().contains(query) &&
          !(a.requirements.trade ?? '').toLowerCase().contains(query)) {
        continue;
      }
      (groups[group] ??= []).add(a);
    }
    // A short list is simply shown; a long one opens group by group.
    final long = activities.length > 12 && groups.length > 1 && query.isEmpty;
    return [
      _title(l10n.pwWhat, l10n.pwWhatHint),
      if (activities.length > 6) ...[
        TextField(
          key: const ValueKey('search-work'),
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search),
            hintText: l10n.pwSearch,
            border: const OutlineInputBorder(),
            isDense: true,
          ),
          onChanged: (value) => setState(() => _query = value),
        ),
        const SizedBox(height: AppSpacing.sm),
      ],
      if (groups.isEmpty && query.isNotEmpty)
        Text(l10n.choiceNoMatch, style: AppTextStyles.bodyMedium),
      for (final (index, MapEntry(key: name, value: list))
          in groups.entries.indexed) ...[
        _groupHeader(name, list, choicePaletteColor(index), long),
        if (!long || _openGroups.contains(name))
          for (final a in list)
            _activityRow(l10n, a, choicePaletteColor(index)),
      ],
      const SizedBox(height: AppSpacing.sm),
      Text(l10n.pwAddOwnTitle, style: AppTextStyles.label),
      const SizedBox(height: AppSpacing.xs),
      AddField(
        key: const ValueKey('own-work'),
        controller: _own,
        label: l10n.pwAddOwnLabel,
        onAdd: _addOwn,
        maxLength: 200,
      ),
      if (_work.isNotEmpty) ...[
        const SizedBox(height: AppSpacing.md),
        Text(l10n.pwChosen(_work.length), style: AppTextStyles.titleLarge),
        const SizedBox(height: AppSpacing.xs),
        for (final w in _work) _chosenCard(l10n, w),
      ],
    ];
  }

  Widget _groupHeader(
    String name,
    List<CatalogueActivity> list,
    Color color,
    bool long,
  ) {
    final chosen = list
        .where((a) => _work.any((w) => w.key == a.activityItemId))
        .length;
    final open = _openGroups.contains(name);
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Row(
        children: [
          Icon(Icons.folder, color: color),
          const SizedBox(width: AppSpacing.sm),
          Expanded(child: Text(name, style: AppTextStyles.label)),
          if (long) ...[
            Text(
              chosen > 0 ? '$chosen / ${list.length}' : '${list.length}',
              style: AppTextStyles.label,
            ),
            Icon(open ? Icons.expand_less : Icons.expand_more),
          ],
        ],
      ),
    );
    if (!long) return row;
    return Semantics(
      button: true,
      expanded: open,
      child: InkWell(
        onTap: () => setState(() {
          if (!_openGroups.remove(name)) _openGroups.add(name);
        }),
        child: row,
      ),
    );
  }

  Widget _activityRow(
    AppLocalizations l10n,
    CatalogueActivity activity,
    Color color,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.xs + 2),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ChoiceTile(
          key: ValueKey('work-${activity.activityItemId}'),
          title: activity.name,
          subtitle: activity.blocked
              ? activity.blockMessages.join(' ')
              : activity.requirements.trade,
          icon: activity.blocked ? Icons.block : Icons.construction,
          color: activity.blocked ? AppColors.warning : color,
          selected: _work.any((w) => w.key == activity.activityItemId),
          multi: true,
          onTap: activity.blocked ? null : () => _toggle(activity),
        ),
        if (activity.blocked)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: _busy ? null : () => _makeSafe(activity),
              icon: const Icon(Icons.health_and_safety_outlined),
              label: Text(l10n.wpUrgentMakeSafeWork),
            ),
          ),
      ],
    ),
  );

  /// One chosen piece of work: its sub-activities, and a way to drop it.
  Widget _chosenCard(AppLocalizations l10n, _Chosen work) {
    final own = work.activity == null;
    final color = own ? AppColors.warning : AppColors.projects;
    return Padding(
      key: ValueKey('chosen-${work.key}'),
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Material(
        color: color.withValues(alpha: 0.08),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: color.withValues(alpha: 0.45)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.sm + 2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      work.name,
                      style: AppTextStyles.bodyLarge.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: l10n.pwRemove,
                    icon: const Icon(Icons.close),
                    onPressed: () => setState(() => _work.remove(work)),
                  ),
                ],
              ),
              if (own) ...[
                Text(l10n.pwAddOwnNote, style: AppTextStyles.bodyMedium),
                const SizedBox(height: AppSpacing.sm),
              ],
              SubActivitiesEditor(
                suggestions: work.suggestions,
                selected: work.subActivities,
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ----------------------------------------------------------------- who

  Widget _foremanList(
    AppLocalizations l10n,
    String key,
    String? label,
    Set<String> selected,
    ValueChanged<Set<String>> onChanged,
  ) => MultiChoiceList<String>(
    key: ValueKey('foremen-$key'),
    label: label,
    items: [
      for (final f in _crews.foremen)
        ChoiceItem(
          value: f.uid,
          title: f.name,
          subtitle: l10n.wpCrewCount(_crews.crewOf(f.uid).length),
          icon: Icons.engineering,
        ),
    ],
    selected: selected,
    onChanged: (next) => setState(() => onChanged(next)),
  );

  List<Widget> _who(AppLocalizations l10n) => [
    _title(l10n.pwWho, l10n.pwWhoHint),
    if (_crews.foremen.isEmpty)
      Text(l10n.wpNoForemen, style: AppTextStyles.bodyMedium)
    else ...[
      if (_work.length > 1 && _crews.foremen.length > 1) ...[
        ChoiceTile(
          key: const ValueKey('each-own'),
          title: l10n.pwEachOwn,
          subtitle: l10n.pwEachOwnHint,
          icon: Icons.call_split,
          color: AppColors.people,
          selected: _foremenPerActivity,
          multi: true,
          onTap: () =>
              setState(() => _foremenPerActivity = !_foremenPerActivity),
        ),
        const SizedBox(height: AppSpacing.md),
      ],
      if (_separate)
        for (final w in _work) ...[
          _foremanList(l10n, w.key, w.name, w.foremen, (v) => w.foremen = v),
          const SizedBox(height: AppSpacing.sm),
        ]
      else
        _foremanList(l10n, 'all', null, _foremen, (v) => _foremen = v),
    ],
    if (_allForemen.isEmpty)
      Text(l10n.pwWhoLater, style: AppTextStyles.bodyMedium),
    Align(
      alignment: AlignmentDirectional.centerStart,
      child: TextButton.icon(
        onPressed: _busy ? null : _openCrews,
        icon: const Icon(Icons.groups_outlined),
        label: Text(l10n.wpCrews),
      ),
    ),
  ];
}

/// What was saved, what was not and why, and — when the crews cannot see it
/// yet — one tap to publish. Pops with true to publish.
class _ResultSheet extends StatelessWidget {
  const _ResultSheet({required this.result, required this.canPublish});

  final PlannedWorkResult result;
  final bool canPublish;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final nothing = result.weeks.isEmpty;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AccentCard(
              color: nothing ? AppColors.warning : AppColors.success,
              icon: nothing ? Icons.info_outline : Icons.event_available,
              title: l10n.pwSavedTitle(result.created),
              body: nothing
                  ? null
                  : result.unpublished.isEmpty
                  ? l10n.pwSavedVisible
                  : l10n.pwSavedDraft,
            ),
            if (result.skipped.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.sm),
              AccentCard(
                color: AppColors.warning,
                icon: Icons.report_gmailerrorred,
                title: l10n.pwSkipped,
                details: [
                  for (final s in result.skipped)
                    AccentDetail(
                      icon: Icons.chevron_right,
                      text:
                          '${[s.activity, ?s.foreman].join(' · ')}: '
                          '${s.reason}',
                    ),
                ],
              ),
            ],
            if (result.leftOut.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(
                l10n.pwLeftOut(result.leftOut.join(', ')),
                style: AppTextStyles.bodyMedium,
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
              ),
              onPressed: () => Navigator.of(context).pop(canPublish),
              icon: Icon(canPublish ? Icons.send : Icons.check),
              label: Text(canPublish ? l10n.pwPublishNow : l10n.commonDone),
            ),
            if (canPublish)
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: Text(l10n.pwPublishLater),
              ),
          ],
        ),
      ),
    );
  }
}
