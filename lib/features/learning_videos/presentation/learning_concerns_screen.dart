import '../../../l10n/safety_labels.dart';
import '../../../l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/services/session_controller.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/accent_card.dart';
import '../../../core/widgets/feature_header.dart';
import '../../authentication/domain/app_role.dart';
import '../../../routing/app_routes.dart';
import '../../safety_plans/presentation/safety_plan_dialogs.dart';
import '../data/video_service.dart';
import '../domain/video_models.dart';

/// R4 — questions and concerns about safety videos and in-person
/// briefings. These are OPERATIONAL records about workers: the Safety
/// Officer reviews and answers them; Site Managers see them read-only;
/// Foremen see their sites'. Workers see their own on the Briefings screen.
/// The system-only Admin has no access (the route refuses it, and so does
/// the server). A concern never satisfies a briefing.
class LearningConcernsScreen extends StatefulWidget {
  const LearningConcernsScreen({super.key, this.service});

  final VideoService? service;

  @override
  State<LearningConcernsScreen> createState() => _LearningConcernsScreenState();
}

class _LearningConcernsScreenState extends State<LearningConcernsScreen> {
  late final VideoService _service = widget.service ?? VideoService();
  Future<
    ({
      List<LearningConcern> concerns,
      bool canRespond,
      Map<String, String> names,
    })
  >?
  _data;

  void _toast(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) {
    final session = context.watch<SessionController>();
    final org = session.activeOrganizationId;
    final role = session.activeMembership?.role;
    if (session.profile?.isPlatformAdministrator == true || org == null) {
      return Center(
        child: Padding(
          padding: EdgeInsets.all(AppSpacing.lg),
          child: Text(
            context.l10n.lcAdminOnly,
            style: AppTextStyles.bodyMedium,
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    if (role == AppRole.worker) {
      return Center(
        child: Text(context.l10n.lcWorker, style: AppTextStyles.bodyMedium),
      );
    }
    _data ??= _service.concerns(org);
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        FeatureHeader(
          title: context.l10n.navLearningConcerns,
          subtitle: context.l10n.lcSubtitle,
          icon: Icons.forum,
          color: AppColors.videos,
          leading: IconButton(
            tooltip: context.l10n.lcBack,
            onPressed: () => context.go(AppRoutes.briefings),
            icon: const Icon(Icons.arrow_back, color: Colors.white),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        FutureBuilder(
          future: _data,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              final e = snapshot.error;
              return Text(
                e is AppException
                    ? localizedError(context.l10n, e)
                    : context.l10n.lcLoadFailed,
              );
            }
            final data = snapshot.data;
            if (data == null) return const LinearProgressIndicator();
            if (data.concerns.isEmpty) {
              return Text(
                context.l10n.lcEmpty,
                style: AppTextStyles.bodyMedium,
              );
            }
            return Column(
              children: [
                for (final c in data.concerns)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                    child: _card(org, data, c),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _card(
    String org,
    ({
      List<LearningConcern> concerns,
      bool canRespond,
      Map<String, String> names,
    })
    data,
    LearningConcern c,
  ) => AccentCard(
    color: c.open ? AppColors.warning : AppColors.success,
    icon: c.kind == 'question'
        ? Icons.help_outline
        : c.kind == 'languageUnavailable'
        ? Icons.translate
        : Icons.report_problem_outlined,
    title: c.subjectLabel,
    dimmed: !c.open,
    body: c.text,
    badges: [
      AccentBadge(
        label: c.open ? context.l10n.srOpen : context.l10n.lcAnswered,
        color: c.open ? AppColors.warning : AppColors.success,
      ),
      if (c.requestedLanguage != null)
        AccentBadge(
          label: context.l10n.lcNeeds(
            localizedVideoLanguage(context.l10n, c.requestedLanguage),
          ),
          color: AppColors.videos,
        ),
    ],
    details: [
      AccentDetail(
        icon: Icons.person,
        text: context.l10n.lcFrom(data.names[c.raisedBy] ?? c.raisedBy),
      ),
      if (c.response != null)
        AccentDetail(
          icon: Icons.reply,
          text: '${data.names[c.respondedBy] ?? c.respondedBy}: ${c.response}',
        ),
    ],
    actions: [
      if (data.canRespond && c.open)
        TextButton(
          onPressed: () async {
            final text = await promptForText(
              context,
              title: context.l10n.lcAnswer,
              label: context.l10n.lcYourAnswer,
              action: context.l10n.srSend,
            );
            if (text == null) return;
            try {
              await _service.respondToConcern(org, c.concernId, text);
              if (!mounted) return;
              setState(() => _data = _service.concerns(org));
            } on AppException catch (e) {
              if (mounted) _toast(localizedError(context.l10n, e));
            }
          },
          child: Text(context.l10n.lcAnswer),
        ),
    ],
  );
}
