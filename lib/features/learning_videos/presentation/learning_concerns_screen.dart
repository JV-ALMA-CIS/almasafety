import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/services/session_controller.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/accent_card.dart';
import '../../../core/widgets/feature_header.dart';
import '../../authentication/domain/app_role.dart';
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
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(AppSpacing.lg),
          child: Text(
            'Learning concerns are operational records about workers, '
            'reviewed by the Safety Officer. They are not part of the system '
            'administration role.',
            style: AppTextStyles.bodyMedium,
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    if (role == AppRole.worker) {
      return const Center(
        child: Text(
          'Your own questions and concerns are on the Briefings screen.',
          style: AppTextStyles.bodyMedium,
        ),
      );
    }
    _data ??= _service.concerns(org);
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        const FeatureHeader(
          title: 'Learning Concerns',
          subtitle: 'About safety videos and in-person briefings',
          icon: Icons.forum,
          color: AppColors.videos,
        ),
        const SizedBox(height: AppSpacing.md),
        FutureBuilder(
          future: _data,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              final e = snapshot.error;
              return Text(
                e is AppException ? e.message : 'Could not load concerns.',
              );
            }
            final data = snapshot.data;
            if (data == null) return const LinearProgressIndicator();
            if (data.concerns.isEmpty) {
              return const Text(
                'No questions or concerns.',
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
        label: c.open ? 'Open' : 'Answered',
        color: c.open ? AppColors.warning : AppColors.success,
      ),
      if (c.requestedLanguage != null)
        AccentBadge(
          label: 'Needs ${videoLanguageNames[c.requestedLanguage]}',
          color: AppColors.videos,
        ),
    ],
    details: [
      AccentDetail(
        icon: Icons.person,
        text: 'From ${data.names[c.raisedBy] ?? c.raisedBy}',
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
              title: 'Answer',
              label: 'Your answer',
              action: 'Send',
            );
            if (text == null) return;
            try {
              await _service.respondToConcern(org, c.concernId, text);
              if (!mounted) return;
              setState(() => _data = _service.concerns(org));
            } on AppException catch (e) {
              if (mounted) _toast(e.message);
            }
          },
          child: const Text('Answer'),
        ),
    ],
  );
}
