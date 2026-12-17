import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../l10n/l10n.dart';
import '../domain/stop_work_event.dart';

extension StopWorkSeverityStyle on StopWorkSeverity {
  Color get color => switch (this) {
    StopWorkSeverity.low => AppColors.info,
    StopWorkSeverity.medium => AppColors.warning,
    StopWorkSeverity.high => AppColors.hazards,
    StopWorkSeverity.critical => AppColors.stop,
  };

  String label(AppLocalizations l10n) => switch (this) {
    StopWorkSeverity.low => l10n.stopWorkSeverityLow,
    StopWorkSeverity.medium => l10n.stopWorkSeverityMedium,
    StopWorkSeverity.high => l10n.stopWorkSeverityHigh,
    StopWorkSeverity.critical => l10n.stopWorkSeverityCritical,
  };
}

extension StopWorkCallerLabel on StopWorkCaller {
  String label(AppLocalizations l10n) => switch (this) {
    StopWorkCaller.worker => l10n.stopWorkCallerWorker,
    StopWorkCaller.foreman => l10n.stopWorkCallerForeman,
    StopWorkCaller.siteManager => l10n.stopWorkCallerSiteManager,
    StopWorkCaller.safetyOfficer => l10n.stopWorkCallerSafetyOfficer,
    StopWorkCaller.subcontractor => l10n.stopWorkCallerSubcontractor,
    StopWorkCaller.occupant => l10n.stopWorkCallerOccupant,
    StopWorkCaller.visitor => l10n.stopWorkCallerVisitor,
    StopWorkCaller.client => l10n.stopWorkCallerClient,
    StopWorkCaller.other => l10n.stopWorkCallerOther,
  };
}

extension EmergencyKindStyle on EmergencyKind {
  String label(AppLocalizations l10n) => switch (this) {
    EmergencyKind.fire => l10n.sosFire,
    EmergencyKind.collapse => l10n.sosCollapse,
    EmergencyKind.water => l10n.sosWater,
    EmergencyKind.storm => l10n.sosStorm,
    EmergencyKind.electrical => l10n.sosElectrical,
    EmergencyKind.other => l10n.sosOther,
  };

  IconData get icon => switch (this) {
    EmergencyKind.fire => Icons.local_fire_department,
    EmergencyKind.collapse => Icons.foundation,
    EmergencyKind.water => Icons.flood,
    EmergencyKind.storm => Icons.thunderstorm,
    EmergencyKind.electrical => Icons.electric_bolt,
    EmergencyKind.other => Icons.warning,
  };

  Color get color => switch (this) {
    EmergencyKind.fire => AppColors.stop,
    EmergencyKind.collapse => AppColors.hazards,
    EmergencyKind.water => AppColors.info,
    EmergencyKind.storm => AppColors.learning,
    EmergencyKind.electrical => AppColors.warning,
    EmergencyKind.other => AppColors.people,
  };
}

extension EmergencyActionLabel on EmergencyAction {
  String label(AppLocalizations l10n) => switch (this) {
    EmergencyAction.evacuated => l10n.stopWorkDidEvacuate,
    EmergencyAction.areaClosed => l10n.stopWorkDidClose,
    EmergencyAction.firstAid => l10n.stopWorkDidFirstAid,
    EmergencyAction.ambulance => l10n.stopWorkDidAmbulance,
    EmergencyAction.fireService => l10n.stopWorkDidFire,
    EmergencyAction.police => l10n.stopWorkDidPolice,
    EmergencyAction.powerOff => l10n.stopWorkDidPower,
  };

  IconData get icon => switch (this) {
    EmergencyAction.evacuated => Icons.directions_run,
    EmergencyAction.areaClosed => Icons.do_not_disturb_on,
    EmergencyAction.firstAid => Icons.medical_services,
    EmergencyAction.ambulance => Icons.emergency,
    EmergencyAction.fireService => Icons.local_fire_department,
    EmergencyAction.police => Icons.local_police,
    EmergencyAction.powerOff => Icons.power_off,
  };
}

String formatStopWorkTime(DateTime date) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${date.year}-${two(date.month)}-${two(date.day)} '
      '${two(date.hour)}:${two(date.minute)}';
}
