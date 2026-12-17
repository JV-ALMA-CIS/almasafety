import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/services/session_controller.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/accent_card.dart';
import '../../../core/widgets/choice_list.dart';
import '../../../core/widgets/color_choice_chips.dart';
import '../../../core/widgets/feature_header.dart';
import '../../../core/widgets/mobile_title.dart';
import '../../../l10n/l10n.dart';
import '../../../l10n/safety_labels.dart';
import '../../organizations/data/site_repository.dart';
import '../../organizations/presentation/report_site_picker.dart';
import '../../organizations/presentation/site_emergency_contacts.dart';
import '../data/stop_work_service.dart';
import '../domain/stop_work_event.dart';
import 'stop_work_style.dart';

/// Alerts everyone on the site to a fire, a collapse, burst water, a storm
/// or another danger, at any hour. Two taps for someone with one site: what
/// is happening, then the big button. Nothing has to be typed.
///
/// With no signal nobody can be alerted, so it says so plainly and tells the
/// person to shout or sound the siren.
class RaiseEmergencyScreen extends StatefulWidget {
  const RaiseEmergencyScreen({super.key, this.service, this.siteRepository});

  /// Injected in tests.
  final StopWorkService? service;
  final SiteRepository? siteRepository;

  @override
  State<RaiseEmergencyScreen> createState() => _RaiseEmergencyScreenState();
}

enum _Outcome { sent, waiting }

class _RaiseEmergencyScreenState extends State<RaiseEmergencyScreen> {
  late final StopWorkService _service = widget.service ?? StopWorkService();

  /// Kept for this screen's life: pressing again never raises it twice.
  final String _submissionId = StopWorkService.newSubmissionId();
  final _details = TextEditingController();
  EmergencyKind? _kind;
  String? _siteId;
  bool _busy = false;
  _Outcome? _outcome;
  String? _error;

  @override
  void dispose() {
    _details.dispose();
    super.dispose();
  }

  Future<void> _raise(String organizationId) async {
    final l10n = context.l10n;
    final kind = _kind;
    final siteId = _siteId;
    if (kind == null || siteId == null) {
      setState(() => _error = l10n.sosChoose);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final details = _details.text.trim();
    _Outcome? outcome;
    String? error;
    try {
      await _service.raiseEmergency(
        organizationId: organizationId,
        siteId: siteId,
        submissionId: _submissionId,
        kind: kind,
        raisedAt: DateTime.now(),
        details: details.isEmpty ? null : details,
      );
      outcome = _Outcome.sent;
    } on SavedOfflineException {
      outcome = _Outcome.waiting;
    } on AppException catch (e) {
      error = '${l10n.sosNotSent}\n${localizedError(l10n, e)}';
    } on Object {
      error = l10n.sosNotSent;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _outcome = outcome;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final session = context.watch<SessionController>();
    final organizationId = session.activeOrganizationId;
    final siteIds = reportableSiteIds(
      isPlatformAdministrator: false,
      role: session.activeMembership?.role,
      assignedSiteIds: session.activeMembership?.siteIds ?? const [],
    );
    final noSite = organizationId == null || (siteIds?.isEmpty ?? false);
    return Scaffold(
      appBar: AppBar(title: MobileTitle(l10n.sosTitle)),
      body: noSite
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Text(
                  l10n.siteNoneToReport,
                  style: AppTextStyles.bodyLarge,
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : _outcome != null
          ? _buildDone(organizationId)
          : _buildForm(organizationId, siteIds),
      // Always in view, whatever the size of the phone.
      bottomNavigationBar: noSite || _outcome != null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_error != null) ...[
                      Text(
                        _error!,
                        style: AppTextStyles.bodyLarge.copyWith(
                          color: AppColors.danger,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                    ],
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.stop,
                        foregroundColor: AppColors.onColor(AppColors.stop),
                        minimumSize: const Size.fromHeight(64),
                      ),
                      onPressed: _busy ? null : () => _raise(organizationId),
                      icon: _busy
                          ? const SizedBox(
                              width: 24,
                              height: 24,
                              child: CircularProgressIndicator(),
                            )
                          : const Icon(Icons.campaign, size: 30),
                      label: Text(
                        l10n.sosSend,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _buildForm(String organizationId, List<String>? siteIds) {
    final l10n = context.l10n;
    const gap = SizedBox(height: AppSpacing.md);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FeatureHeader(
            title: l10n.sosTitle,
            subtitle: l10n.sosHeaderSubtitle,
            icon: Icons.campaign,
            color: AppColors.stop,
          ),
          gap,
          FormSection(
            title: l10n.sosWhat,
            icon: Icons.warning,
            color: AppColors.stop,
            child: ChoiceList<EmergencyKind>(
              items: [
                for (final kind in EmergencyKind.values)
                  ChoiceItem(
                    value: kind,
                    title: kind.label(l10n),
                    icon: kind.icon,
                    color: kind.color,
                  ),
              ],
              selected: _kind,
              onChanged: (kind) => setState(() => _kind = kind),
            ),
          ),
          gap,
          FormSection(
            title: l10n.commonSite,
            icon: Icons.location_city,
            color: AppColors.projects,
            child: ReportSitePicker(
              organizationId: organizationId,
              siteIds: siteIds,
              selectedSiteId: _siteId,
              onChanged: (id) => setState(() => _siteId = id),
              siteRepository: widget.siteRepository,
            ),
          ),
          gap,
          FormSection(
            title: l10n.sosDetails,
            icon: Icons.edit_note,
            color: AppColors.people,
            child: TextField(
              controller: _details,
              minLines: 2,
              maxLines: 4,
              maxLength: 500,
              decoration: InputDecoration(
                hintText: l10n.sosDetailsHint,
                border: const OutlineInputBorder(),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDone(String organizationId) {
    final l10n = context.l10n;
    final sent = _outcome == _Outcome.sent;
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        AccentCard(
          color: AppColors.stop,
          icon: sent ? Icons.campaign : Icons.signal_wifi_off,
          title: sent ? l10n.sosSent : l10n.sosTitle,
          body: sent ? l10n.sosSentBody : l10n.sosOffline,
        ),
        const SizedBox(height: AppSpacing.md),
        // Who to call now.
        SiteEmergencyContacts(
          organizationId: organizationId,
          siteId: _siteId!,
          siteRepository: widget.siteRepository,
        ),
        const SizedBox(height: AppSpacing.lg),
        FilledButton(
          onPressed: () => Navigator.of(context).maybePop(),
          child: Text(l10n.commonDone),
        ),
      ],
    );
  }
}

/// The red EMERGENCY button at the top of every site dashboard.
class EmergencyButton extends StatelessWidget {
  const EmergencyButton({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    const color = AppColors.stop;
    final onColor = AppColors.onColor(color);
    return Material(
      color: color,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => Navigator.of(context, rootNavigator: true).push(
          MaterialPageRoute<void>(builder: (_) => const RaiseEmergencyScreen()),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Row(
            children: [
              Icon(Icons.campaign, color: onColor, size: 40),
              const SizedBox(width: AppSpacing.sm + 2),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.sosTitle,
                      style: AppTextStyles.titleLarge.copyWith(
                        color: onColor,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    Text(
                      l10n.sosButtonSubtitle,
                      style: AppTextStyles.bodyMedium.copyWith(color: onColor),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: onColor),
            ],
          ),
        ),
      ),
    );
  }
}
