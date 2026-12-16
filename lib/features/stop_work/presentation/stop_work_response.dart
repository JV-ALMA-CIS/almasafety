import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/accent_card.dart';
import '../../../core/widgets/choice_list.dart';
import '../../../l10n/l10n.dart';
import '../domain/stop_work_event.dart';
import 'stop_work_style.dart';

/// What happened during a stop: whether anyone was in danger, what was
/// done, how many were hurt, and whether everyone is accounted for.
///
/// Read by everyone who can read the stop. [onRecord] and [onCount] are
/// null for people who cannot add to it.
class StopWorkResponseSection extends StatelessWidget {
  const StopWorkResponseSection({
    super.key,
    required this.event,
    this.onRecord,
    this.onCount,
    this.countLabel = '',
  });

  final StopWorkEvent event;
  final VoidCallback? onRecord;
  final VoidCallback? onCount;

  /// "Count my crew" for a Foreman, "Count the whole site" otherwise.
  final String countLabel;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final emergency = event.emergency;
    final counts = event.headcounts;
    const gap = SizedBox(height: AppSpacing.sm);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (emergency == null)
          AccentCard(
            color: AppColors.warning,
            icon: Icons.help_outline,
            title: l10n.stopWorkNotRecordedYet,
            body: event.isStopped ? l10n.stopWorkNotRecordedBody : null,
          )
        else
          AccentCard(
            color: emergency.danger ? AppColors.stop : AppColors.go,
            icon: emergency.danger ? Icons.emergency : Icons.check_circle,
            title: emergency.danger
                ? l10n.stopWorkDangerYes
                : l10n.stopWorkDangerNo,
            body: emergency.note,
            details: [
              for (final action in emergency.actions)
                AccentDetail(icon: action.icon, text: action.label(l10n)),
              if (emergency.danger)
                AccentDetail(
                  icon: Icons.personal_injury,
                  text: l10n.stopWorkHurt(emergency.hurtCount),
                ),
              if (emergency.hospitalCount > 0)
                AccentDetail(
                  icon: Icons.local_hospital,
                  text: [
                    l10n.stopWorkHospital(emergency.hospitalCount),
                    ?emergency.hospital,
                  ].join(' · '),
                ),
              if (emergency.recordedByName != null)
                AccentDetail(
                  icon: Icons.person,
                  text: [
                    l10n.stopWorkRecordedBy(emergency.recordedByName!),
                    if (emergency.recordedAt != null)
                      formatStopWorkTime(emergency.recordedAt!),
                  ].join(' · '),
                ),
            ],
          ),
        if (onRecord != null) ...[
          gap,
          if (emergency == null)
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.stop,
                minimumSize: const Size.fromHeight(52),
              ),
              onPressed: onRecord,
              icon: const Icon(Icons.emergency),
              label: Text(l10n.stopWorkRecordResponse),
            )
          else
            OutlinedButton.icon(
              onPressed: onRecord,
              icon: const Icon(Icons.edit),
              label: Text(l10n.stopWorkUpdateResponse),
            ),
        ],
        if (emergency?.danger != false) ...[
          for (final count in counts) ...[
            gap,
            AccentCard(
              color: count.complete ? AppColors.go : AppColors.stop,
              icon: count.complete ? Icons.how_to_reg : Icons.person_search,
              title: count.wholeSite
                  ? l10n.stopWorkCountSite(count.name ?? '')
                  : l10n.stopWorkCountCrew(count.name ?? ''),
              body: l10n.stopWorkCounted(count.accounted, count.expected),
              details: [
                if (count.note != null)
                  AccentDetail(icon: Icons.notes, text: count.note!),
                if (count.at != null)
                  AccentDetail(
                    icon: Icons.schedule,
                    text: formatStopWorkTime(count.at!),
                  ),
              ],
            ),
          ],
          if (onCount != null) ...[
            gap,
            OutlinedButton.icon(
              onPressed: onCount,
              icon: const Icon(Icons.groups),
              label: Text(countLabel),
            ),
          ],
        ],
      ],
    );
  }
}

/// Asks what happened. Pops with the [StopWorkEmergency] to record. Numbers
/// only: nobody who was hurt is named here.
class StopWorkResponseForm extends StatefulWidget {
  const StopWorkResponseForm({super.key, this.current});

  final StopWorkEmergency? current;

  @override
  State<StopWorkResponseForm> createState() => _StopWorkResponseFormState();
}

class _StopWorkResponseFormState extends State<StopWorkResponseForm> {
  late bool? _danger = widget.current?.danger;
  late Set<EmergencyAction> _actions = {...?widget.current?.actions};
  late int _hurt = widget.current?.hurtCount ?? 0;
  late int _taken = widget.current?.hospitalCount ?? 0;
  late final _hospital = TextEditingController(text: widget.current?.hospital);
  late final _note = TextEditingController(text: widget.current?.note);

  @override
  void dispose() {
    _hospital.dispose();
    _note.dispose();
    super.dispose();
  }

  void _save() {
    final danger = _danger;
    if (danger == null) return;
    String? text(TextEditingController controller) {
      final value = controller.text.trim();
      return value.isEmpty ? null : value;
    }

    Navigator.of(context).pop(
      StopWorkEmergency(
        danger: danger,
        actions: danger ? _actions.toList() : const [],
        hurtCount: danger ? _hurt : 0,
        hospitalCount: danger ? _taken : 0,
        hospital: danger && _taken > 0 ? text(_hospital) : null,
        note: text(_note),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    const gap = SizedBox(height: AppSpacing.md);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.stopWorkWhatHappened)),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ChoiceList<bool>(
              label: l10n.stopWorkDangerQuestion,
              allowDeselect: false,
              items: [
                ChoiceItem(
                  value: true,
                  title: l10n.stopWorkYes,
                  icon: Icons.emergency,
                  color: AppColors.stop,
                ),
                ChoiceItem(
                  value: false,
                  title: l10n.stopWorkNo,
                  icon: Icons.check_circle,
                  color: AppColors.go,
                ),
              ],
              selected: _danger,
              onChanged: (value) => setState(() => _danger = value),
            ),
            if (_danger == true) ...[
              gap,
              MultiChoiceList<EmergencyAction>(
                label: l10n.stopWorkWhatWasDone,
                searchThreshold: 20,
                items: [
                  for (final action in EmergencyAction.values)
                    ChoiceItem(
                      value: action,
                      title: action.label(l10n),
                      icon: action.icon,
                    ),
                ],
                selected: _actions,
                onChanged: (next) => setState(() => _actions = next),
              ),
              gap,
              _Counter(
                key: const ValueKey('hurt'),
                label: l10n.stopWorkHowManyHurt,
                value: _hurt,
                onChanged: (value) => setState(() {
                  _hurt = value;
                  if (_taken > value) _taken = value;
                }),
              ),
              if (_hurt > 0)
                _Counter(
                  key: const ValueKey('hospital'),
                  label: l10n.stopWorkHowManyHospital,
                  value: _taken,
                  max: _hurt,
                  onChanged: (value) => setState(() => _taken = value),
                ),
              if (_taken > 0) ...[
                const SizedBox(height: AppSpacing.sm),
                TextField(
                  controller: _hospital,
                  maxLength: 200,
                  decoration: InputDecoration(
                    labelText: l10n.stopWorkHospitalName,
                    border: const OutlineInputBorder(),
                    counterText: '',
                  ),
                ),
              ],
            ],
            if (_danger != null) ...[
              gap,
              TextField(
                controller: _note,
                minLines: 2,
                maxLines: 5,
                maxLength: 2000,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  labelText: l10n.stopWorkResponseNote,
                  helperText: l10n.stopWorkNoNames,
                  helperMaxLines: 3,
                  border: const OutlineInputBorder(),
                  counterText: '',
                ),
              ),
            ],
            gap,
            FilledButton.icon(
              key: const ValueKey('save-response'),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(56),
              ),
              onPressed: _danger == null ? null : _save,
              icon: const Icon(Icons.check),
              label: Text(l10n.stopWorkSaveResponse),
            ),
          ],
        ),
      ),
    );
  }
}

/// A number changed with two large buttons.
class _Counter extends StatelessWidget {
  const _Counter({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.max = 999,
  });

  final String label;
  final int value;
  final int max;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
    child: Row(
      children: [
        Expanded(child: Text(label, style: AppTextStyles.bodyLarge)),
        IconButton.filledTonal(
          tooltip: '−1',
          onPressed: value > 0 ? () => onChanged(value - 1) : null,
          icon: const Icon(Icons.remove),
        ),
        SizedBox(
          width: 48,
          child: Text(
            '$value',
            textAlign: TextAlign.center,
            style: AppTextStyles.titleLarge,
          ),
        ),
        IconButton.filledTonal(
          tooltip: '+1',
          onPressed: value < max ? () => onChanged(value + 1) : null,
          icon: const Icon(Icons.add),
        ),
      ],
    ),
  );
}

/// How many people should be there and how many are.
typedef StopWorkCount = ({int expected, int accounted, String? note});

/// Asks for a headcount. [expected] is filled in when the crew is known.
class StopWorkHeadcountDialog extends StatefulWidget {
  const StopWorkHeadcountDialog({
    super.key,
    required this.title,
    this.expected,
  });

  final String title;
  final int? expected;

  @override
  State<StopWorkHeadcountDialog> createState() =>
      _StopWorkHeadcountDialogState();
}

class _StopWorkHeadcountDialogState extends State<StopWorkHeadcountDialog> {
  late final _expected = TextEditingController(
    text: (widget.expected ?? 0) > 0 ? '${widget.expected}' : '',
  );
  final _accounted = TextEditingController();
  final _note = TextEditingController();

  @override
  void dispose() {
    _expected.dispose();
    _accounted.dispose();
    _note.dispose();
    super.dispose();
  }

  Widget _number(String key, TextEditingController controller, String label) =>
      TextField(
        key: ValueKey(key),
        controller: controller,
        keyboardType: TextInputType.number,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(4),
        ],
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
        ),
        onChanged: (_) => setState(() {}),
      );

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final expected = int.tryParse(_expected.text) ?? 0;
    final accounted = int.tryParse(_accounted.text);
    final ready = expected > 0 && accounted != null && accounted <= expected;
    final missing = ready ? expected - accounted : 0;
    return AlertDialog(
      title: Text(widget.title),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _number('expected', _expected, l10n.stopWorkExpected),
          const SizedBox(height: AppSpacing.sm),
          _number('accounted', _accounted, l10n.stopWorkAccounted),
          if (accounted == null && expected > 0)
            TextButton.icon(
              onPressed: () => setState(() => _accounted.text = '$expected'),
              icon: const Icon(Icons.how_to_reg),
              label: Text(l10n.stopWorkEveryoneHere),
            ),
          if (accounted != null && accounted > expected)
            Text(
              l10n.stopWorkTooMany,
              style: AppTextStyles.bodyMedium.copyWith(color: AppColors.danger),
            ),
          if (missing > 0) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              l10n.stopWorkMissing(missing),
              style: AppTextStyles.bodyLarge.copyWith(color: AppColors.danger),
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
          TextField(
            controller: _note,
            maxLength: 1000,
            maxLines: 2,
            decoration: InputDecoration(
              labelText: l10n.stopWorkCountNote,
              border: const OutlineInputBorder(),
              counterText: '',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.commonCancel),
        ),
        FilledButton(
          onPressed: !ready
              ? null
              : () {
                  final note = _note.text.trim();
                  Navigator.of(context).pop((
                    expected: expected,
                    accounted: accounted,
                    note: note.isEmpty ? null : note,
                  ));
                },
          child: Text(l10n.stopWorkSaveCount),
        ),
      ],
    );
  }
}
