import 'package:flutter/material.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/accent_card.dart';
import '../../../core/widgets/async_error_view.dart';
import '../../../core/widgets/choice_list.dart';
import '../../../l10n/l10n.dart';
import '../../../l10n/safety_labels.dart';
import '../data/schedule_service.dart';
import '../domain/schedule_models.dart';

/// Every Foreman of a site with the size of their crew. The Site Manager
/// taps a Foreman and ticks the whole crew at once ([ForemanCrewScreen]).
class SiteCrewsScreen extends StatefulWidget {
  const SiteCrewsScreen({
    super.key,
    required this.organizationId,
    required this.siteId,
    required this.service,
  });

  final String organizationId;
  final String siteId;
  final ScheduleService service;

  @override
  State<SiteCrewsScreen> createState() => _SiteCrewsScreenState();
}

class _SiteCrewsScreenState extends State<SiteCrewsScreen> {
  late Future<SiteCrews> _crews = _fetch();

  Future<SiteCrews> _fetch() =>
      widget.service.siteCrews(widget.organizationId, widget.siteId);

  Future<void> _open(String foremanUid) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ForemanCrewScreen(
          organizationId: widget.organizationId,
          siteId: widget.siteId,
          foremanUid: foremanUid,
          service: widget.service,
        ),
      ),
    );
    if (mounted) {
      setState(() {
        _crews = _fetch();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.wpCrewsTitle)),
      body: FutureBuilder<SiteCrews>(
        future: _crews,
        builder: (context, snap) {
          if (snap.hasError) return AsyncErrorView(error: snap.error);
          final crews = snap.data;
          if (crews == null) return const LinearProgressIndicator();
          final without = crews.workers
              .where((w) => w.primaryForemanUid == null)
              .length;
          return ListView(
            padding: const EdgeInsets.all(AppSpacing.md),
            children: [
              Text(l10n.pwCrewsHint, style: AppTextStyles.bodyMedium),
              const SizedBox(height: AppSpacing.md),
              if (crews.foremen.isEmpty)
                Text(l10n.wpNoForemen, style: AppTextStyles.bodyMedium),
              if (crews.workers.isEmpty)
                Text(l10n.wpNoWorkers, style: AppTextStyles.bodyMedium)
              else if (without > 0)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: AccentCard(
                    color: AppColors.warning,
                    icon: Icons.person_search,
                    title: l10n.pwNoForemanWorkers(without),
                  ),
                ),
              for (final (index, f) in crews.foremen.indexed)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: AccentCard(
                    key: ValueKey('crew-${f.uid}'),
                    color: choicePaletteColor(index),
                    icon: Icons.engineering,
                    title: f.name,
                    body: l10n.wpCrewCount(crews.crewOf(f.uid).length),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _open(f.uid),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// One Foreman's crew: tick everyone who works with them and save once.
/// Used by the Site Manager for any Foreman and by a Foreman for their own
/// crew ([own]), who cannot take another Foreman's Worker.
class ForemanCrewScreen extends StatefulWidget {
  const ForemanCrewScreen({
    super.key,
    required this.organizationId,
    required this.siteId,
    required this.foremanUid,
    required this.service,
    this.own = false,
  });

  final String organizationId;
  final String siteId;
  final String foremanUid;
  final ScheduleService service;
  final bool own;

  @override
  State<ForemanCrewScreen> createState() => _ForemanCrewScreenState();
}

class _ForemanCrewScreenState extends State<ForemanCrewScreen> {
  late final Future<SiteCrews> _crews = widget.service.siteCrews(
    widget.organizationId,
    widget.siteId,
  );
  Set<String>? _selected;
  bool _busy = false;

  Future<void> _save(Set<String> selected) async {
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    setState(() => _busy = true);
    try {
      await widget.service.setForemanCrew(
        organizationId: widget.organizationId,
        siteId: widget.siteId,
        foremanUid: widget.foremanUid,
        workerUids: selected.toList()..sort(),
      );
      messenger.showSnackBar(SnackBar(content: Text(l10n.pwCrewSaved)));
      if (mounted) navigator.pop();
    } on AppException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(localizedError(l10n, e))));
      if (mounted) setState(() => _busy = false);
    }
  }

  /// This crew first, then people without a Foreman, then everyone else —
  /// whom a Foreman choosing their own crew is not offered.
  List<CrewWorker> _people(SiteCrews crews) {
    int rank(CrewWorker w) => w.primaryForemanUid == widget.foremanUid
        ? 0
        : w.primaryForemanUid == null
        ? 1
        : 2;
    return [
      for (final w in crews.workers)
        if (!widget.own || rank(w) < 2) w,
    ]..sort((a, b) {
      final byRank = rank(a).compareTo(rank(b));
      return byRank != 0 ? byRank : a.name.compareTo(b.name);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(title: Text(widget.own ? l10n.pwMyCrew : l10n.wpCrews)),
      body: FutureBuilder<SiteCrews>(
        future: _crews,
        builder: (context, snap) {
          if (snap.hasError) return AsyncErrorView(error: snap.error);
          final crews = snap.data;
          if (crews == null) return const LinearProgressIndicator();
          final me = widget.foremanUid;
          final selected = _selected ?? crews.crewOf(me).toSet();
          final people = _people(crews);
          return Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  children: [
                    if (widget.own)
                      Text(l10n.pwMyCrewHint, style: AppTextStyles.bodyMedium)
                    else
                      Text(
                        l10n.pwCrewOf(crews.nameOf(me)),
                        style: AppTextStyles.titleLarge,
                      ),
                    const SizedBox(height: AppSpacing.md),
                    if (people.isEmpty)
                      Text(l10n.wpNoWorkers, style: AppTextStyles.bodyMedium)
                    else
                      MultiChoiceList<String>(
                        enabled: !_busy,
                        items: [
                          for (final w in people)
                            ChoiceItem(
                              value: w.uid,
                              title: w.name,
                              subtitle:
                                  w.primaryForemanUid == null ||
                                      w.primaryForemanUid == me
                                  ? null
                                  : l10n.wpPrimaryForemanIs(
                                      crews.nameOf(w.primaryForemanUid!),
                                    ),
                            ),
                        ],
                        selected: selected,
                        onChanged: (next) => setState(() => _selected = next),
                      ),
                  ],
                ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.sm + 4),
                  child: FilledButton(
                    key: const ValueKey('save-crew'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(52),
                    ),
                    onPressed: _busy ? null : () => _save(selected),
                    child: Text('${l10n.wpSaveCrew} (${selected.length})'),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
