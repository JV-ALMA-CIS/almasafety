import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../l10n/l10n.dart';
import '../services/project_scope.dart';
import '../theme/app_spacing.dart';
import '../../features/organizations/data/project_repository.dart';
import '../../features/organizations/domain/project.dart';
import '../../features/organizations/domain/site.dart';
import 'choice_list.dart';

/// PROJECT-FIRST site picker, used instead of a bare site list on
/// multi-project screens (Weekly Planner, This Week on Site,
/// inspections, meetings).
///
/// Behaviour:
///  - The user picks a PROJECT once ([ProjectScope] remembers it per
///    account/organization); the choice then applies everywhere this
///    picker is used.
///  - A project with ONE site (the usual case) selects that site
///    automatically and NO site list is shown — the word "site"
///    disappears from the workflow.
///  - A project with several sites shows a site list filtered to
///    that project only, so data from one project can never be
///    mixed into another's screens.
///  - With no project picked yet (or no projects/repository), it
///    behaves exactly like the plain site list it replaces.
///
/// [sites] is the parent's already-loaded, role-filtered list
/// (Foremen/Workers only ever pass their own assigned sites, so
/// other projects' data is never even fetched here). Selection is
/// reported through [onSiteChanged]; auto-selections are reported
/// once, after the frame, never during build.
class ProjectSitePicker extends StatefulWidget {
  const ProjectSitePicker({
    super.key,
    required this.organizationId,
    required this.uid,
    required this.sites,
    required this.selectedSiteId,
    required this.onSiteChanged,
    this.projectRepository,
    this.siteLabel,
  });

  final String organizationId;
  final String uid;

  /// Sites to choose from (already role-filtered by the caller).
  final List<Site> sites;
  final String? selectedSiteId;
  final ValueChanged<String?> onSiteChanged;

  /// When null, or when it yields no projects with sites, this is a
  /// plain site picker.
  final ProjectRepository? projectRepository;

  /// Site list label; defaults to the standard "Site".
  final String? siteLabel;

  @override
  State<ProjectSitePicker> createState() => _ProjectSitePickerState();
}

class _ProjectSitePickerState extends State<ProjectSitePicker> {
  ProjectScope? _scope;
  String? _projectId;
  String? _reportedSiteId;

  @override
  void initState() {
    super.initState();
    _reportedSiteId = widget.selectedSiteId;
    final scope = _readScope();
    _scope = scope;
    if (scope != null) {
      // Fire-and-forget load; the picker falls back gracefully
      // (single project auto-selected, otherwise unselected)
      // until the remembered choice arrives.
      scope.load(widget.uid, widget.organizationId).then((_) {
        if (mounted) setState(() => _projectId = scope.projectId);
      });
    }
  }

  ProjectScope? _readScope() {
    try {
      return context.read<ProjectScope>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  void _reportSite(String? siteId) {
    if (_reportedSiteId == siteId) return;
    _reportedSiteId = siteId;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onSiteChanged(siteId);
    });
  }

  Widget _siteList(List<Site> sites, BuildContext context) {
    // One site, nothing to choose: select it for the user (the old
    // ReportSitePicker behaviour), reported after the frame.
    if (sites.length == 1 && widget.selectedSiteId != sites.single.id) {
      _reportSite(sites.single.id);
    }
    final selected = sites.any((s) => s.id == widget.selectedSiteId)
        ? widget.selectedSiteId
        : null;
    return ChoiceList<String>(
      label: widget.siteLabel ?? context.l10n.wsSite,
      items: [
        for (final s in sites) ChoiceItem(value: s.id, title: s.name),
      ],
      selected: selected,
      onChanged: (v) => widget.onSiteChanged(v),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Keep the reported value in step with the parent's selection.
    _reportedSiteId = widget.selectedSiteId;
    final repository = widget.projectRepository;
    if (repository == null) {
      return _siteList(widget.sites, context);
    }
    return StreamBuilder<List<Project>>(
      stream: repository.watchAll(),
      builder: (context, snapshot) {
        final all = snapshot.data ?? const <Project>[];
        final projects =
            all
                .where(
                  (p) => widget.sites.any((s) => s.projectId == p.id),
                )
                .toList()
              ..sort((a, b) => a.name.compareTo(b.name));
        if (projects.isEmpty) {
          return _siteList(widget.sites, context);
        }
        final validIds = projects.map((p) => p.id).toSet();
        final effective =
            (_projectId != null && validIds.contains(_projectId))
                ? _projectId
                : (projects.length == 1 ? projects.single.id : null);
        final projectSites = effective == null
            ? widget.sites
            : widget.sites.where((s) => s.projectId == effective).toList();
        if (effective != null && projectSites.length == 1) {
          _reportSite(projectSites.single.id);
        } else if (effective != null &&
            !projectSites.any((s) => s.id == widget.selectedSiteId)) {
          _reportSite(null);
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ChoiceList<String>(
              label: context.l10n.navProjects,
              items: [
                for (final p in projects)
                  ChoiceItem(value: p.id, title: p.name),
              ],
              selected: effective,
              onChanged: (v) {
                setState(() {
                  _projectId = v;
                  _reportedSiteId = '\u0000unreported';
                });
                _scope?.select(v);
                if (v != null) {
                  final sitesOfProject = widget.sites
                      .where((s) => s.projectId == v)
                      .toList();
                  if (sitesOfProject.length == 1) {
                    _reportSite(sitesOfProject.single.id);
                  } else {
                    _reportSite(null);
                  }
                }
              },
            ),
            if (effective == null || projectSites.length > 1) ...[
              const SizedBox(height: AppSpacing.md),
              _siteList(projectSites, context),
            ],
          ],
        );
      },
    );
  }
}
