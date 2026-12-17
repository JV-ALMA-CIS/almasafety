import 'package:flutter/material.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/accent_card.dart';
import '../../../core/widgets/feature_header.dart';
import '../../../core/widgets/mobile_title.dart';
import '../../../l10n/l10n.dart';
import '../../../l10n/safety_labels.dart';
import '../../organizations/data/site_repository.dart';
import '../../organizations/presentation/report_site_picker.dart';
import '../../pre_start_checks/presentation/pre_start_outcome_style.dart';
import '../data/crew_device_service.dart';
import 'crew_member_screen.dart';
import 'crew_pin_dialogs.dart';

/// Opens [CrewTodayScreen] on top of everything, menu included: the worker
/// only sees their own page.
void openCrewToday(
  BuildContext context, {
  required String organizationId,
  required List<String> siteIds,
}) => Navigator.of(context, rootNavigator: true).push(
  MaterialPageRoute<void>(
    builder: (_) =>
        CrewTodayScreen(organizationId: organizationId, siteIds: siteIds),
  ),
);

/// For sites where workers have no phone: the Foreman's crew today. Each
/// worker taps their name, enters their own PIN and gets their own page
/// ([CrewMemberScreen]). The Foreman cannot confirm for anyone.
class CrewTodayScreen extends StatefulWidget {
  const CrewTodayScreen({
    super.key,
    required this.organizationId,
    required this.siteIds,
    this.service,
    this.siteRepository,
    this.memberScreen,
  });

  final String organizationId;

  /// The Foreman's sites.
  final List<String> siteIds;

  /// Injected in tests.
  final CrewDeviceService? service;
  final SiteRepository? siteRepository;
  final Widget Function(CrewSession session)? memberScreen;

  @override
  State<CrewTodayScreen> createState() => _CrewTodayScreenState();
}

class _CrewTodayScreenState extends State<CrewTodayScreen> {
  late final CrewDeviceService _service = widget.service ?? CrewDeviceService();
  late String? _siteId = widget.siteIds.length == 1
      ? widget.siteIds.single
      : null;
  late Future<List<CrewMember>>? _crew = _load();

  Future<List<CrewMember>>? _load() {
    final siteId = _siteId;
    if (siteId == null) return null;
    return _service.today(widget.organizationId, siteId);
  }

  void _reload() => setState(() {
    _crew = _load();
  });

  Future<void> _open(CrewMember member) async {
    final siteId = _siteId!;
    var hasPin = member.hasPin;
    CrewSession? session;
    while (session == null) {
      if (!hasPin) {
        final pin = await chooseCrewPin(
          context,
          _service,
          uid: member.uid,
          name: member.name,
        );
        if (pin == null || !mounted) return;
      }
      if (!mounted) return;
      final entered = await enterCrewPin(
        context,
        _service,
        organizationId: widget.organizationId,
        siteId: siteId,
        member: member,
      );
      if (entered == null || !mounted) return;
      session = entered.session;
      // The PIN no longer works here: choose a new one, then go on.
      hasPin = false;
    }
    final opened = session;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            widget.memberScreen?.call(opened) ??
            CrewMemberScreen(
              organizationId: widget.organizationId,
              siteId: siteId,
              session: opened,
            ),
      ),
    );
    await _service.close(widget.organizationId, opened);
    if (mounted) _reload();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(title: MobileTitle(l10n.crewDeviceTitle)),
      body: RefreshIndicator(
        onRefresh: () async {
          _reload();
          await _crew?.then((_) {}, onError: (_) {});
        },
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.md),
          children: [
            FeatureHeader(
              title: l10n.crewDeviceTitle,
              subtitle: l10n.crewDeviceSubtitle,
              icon: Icons.groups,
              color: AppColors.people,
            ),
            const SizedBox(height: AppSpacing.md),
            if (widget.siteIds.length > 1) ...[
              ReportSitePicker(
                organizationId: widget.organizationId,
                siteIds: widget.siteIds,
                selectedSiteId: _siteId,
                siteRepository: widget.siteRepository,
                onChanged: (id) => setState(() {
                  _siteId = id;
                  _crew = _load();
                }),
              ),
              const SizedBox(height: AppSpacing.md),
            ],
            if (_crew != null) _list(),
          ],
        ),
      ),
    );
  }

  Widget _list() => FutureBuilder<List<CrewMember>>(
    future: _crew,
    builder: (context, snapshot) {
      final l10n = context.l10n;
      if (snapshot.connectionState == ConnectionState.waiting) {
        return const Center(child: CircularProgressIndicator());
      }
      final error = snapshot.error;
      if (error != null) {
        return Column(
          children: [
            Text(
              error is AppException
                  ? localizedError(l10n, error)
                  : l10n.authSomethingWrong,
            ),
            TextButton(onPressed: _reload, child: Text(l10n.commonRetry)),
          ],
        );
      }
      final crew = snapshot.data ?? const <CrewMember>[];
      if (crew.isEmpty) {
        return Text(l10n.crewDeviceEmpty, style: AppTextStyles.bodyMedium);
      }
      final done = crew.where((m) => m.isDone).length;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.crewDeviceDone(done, crew.length),
            style: AppTextStyles.titleLarge,
          ),
          // Whoever still has something to do comes first.
          for (final member in [
            ...crew.where((m) => !m.isDone),
            ...crew.where((m) => m.isDone),
          ]) ...[const SizedBox(height: AppSpacing.sm), _row(member)],
        ],
      );
    },
  );

  Widget _row(CrewMember member) {
    final l10n = context.l10n;
    final outcome = member.preStartOutcome;
    return AccentCard(
      key: ValueKey('crew-${member.uid}'),
      color: member.isDone
          ? AppColors.success
          : AppColors.forLabel(member.name),
      icon: member.isDone ? Icons.check : Icons.person,
      title: member.name,
      trailing: const Icon(Icons.chevron_right),
      badges: [
        AccentBadge(
          label: member.briefingsToConfirm == 0
              ? l10n.crewBriefed
              : l10n.crewBriefingToConfirm,
          color: member.briefingsToConfirm == 0
              ? AppColors.success
              : AppColors.warning,
        ),
        AccentBadge(
          label: outcome == null
              ? l10n.crewPreStartToDo
              : localizedOutcomeLabel(l10n, outcome),
          color: outcome?.color ?? AppColors.warning,
        ),
      ],
      body: member.hasPin ? null : l10n.crewNoPinYet,
      onTap: () => _open(member),
    );
  }
}

/// The Foreman's way to [CrewTodayScreen].
class CrewDeviceButton extends StatelessWidget {
  const CrewDeviceButton({
    super.key,
    required this.organizationId,
    required this.siteIds,
    this.title,
    this.subtitle,
  });

  final String organizationId;
  final List<String> siteIds;

  /// Other words where a worker wants to report something.
  final String? title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) => AccentCard(
    key: const ValueKey('crew-device'),
    color: AppColors.people,
    icon: Icons.groups,
    title: title ?? context.l10n.crewDeviceTitle,
    body: subtitle ?? context.l10n.crewDeviceSubtitle,
    trailing: const Icon(Icons.chevron_right),
    onTap: () => openCrewToday(
      context,
      organizationId: organizationId,
      siteIds: siteIds,
    ),
  );
}
