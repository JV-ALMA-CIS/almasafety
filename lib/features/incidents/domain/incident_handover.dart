import 'package:cloud_firestore/cloud_firestore.dart';

import '../../authentication/domain/officer_title.dart';

DateTime? _time(Object? raw) => raw is Timestamp ? raw.toDate() : null;

/// What the Foreman did about an incident. Two people can share a Foreman
/// account, so it names the Foreman and their own Safety Officer.
class IncidentActionTaken {
  const IncidentActionTaken({
    required this.text,
    required this.byName,
    this.safetyOfficerName,
    this.at,
  });

  final String text;
  final String byName;
  final String? safetyOfficerName;
  final DateTime? at;

  static IncidentActionTaken? tryFromMap(Object? raw) {
    if (raw is! Map || raw['text'] is! String) return null;
    return IncidentActionTaken(
      text: raw['text'] as String,
      byName: raw['byName'] as String? ?? '',
      safetyOfficerName: raw['safetyOfficerName'] as String?,
      at: _time(raw['at']),
    );
  }
}

/// The company Safety Officer's report for the Site Manager, kept beside
/// what the reporter wrote.
class IncidentOfficerReport {
  const IncidentOfficerReport({
    required this.text,
    required this.byName,
    this.title,
    this.at,
  });

  final String text;
  final String byName;
  final OfficerTitle? title;
  final DateTime? at;

  static IncidentOfficerReport? tryFromMap(Object? raw) {
    if (raw is! Map || raw['text'] is! String) return null;
    return IncidentOfficerReport(
      text: raw['text'] as String,
      byName: raw['byName'] as String? ?? '',
      title: OfficerTitle.tryFromId(raw['officerTitle']),
      at: _time(raw['at']),
    );
  }
}

/// A document, photo or recording added to an incident.
class IncidentAttachment {
  const IncidentAttachment({
    required this.id,
    required this.name,
    required this.downloadUrl,
    required this.fileType,
    required this.uploadedBy,
  });

  final String id;
  final String name;
  final String downloadUrl;
  final String fileType;
  final String uploadedBy;

  static IncidentAttachment? tryFromMap(Object? raw) {
    if (raw is! Map || raw['id'] is! String) return null;
    return IncidentAttachment(
      id: raw['id'] as String,
      name: raw['name'] as String? ?? '',
      downloadUrl: raw['downloadUrl'] as String? ?? '',
      fileType: raw['fileType'] as String? ?? '',
      uploadedBy: raw['uploadedBy'] as String? ?? '',
    );
  }
}

/// The entries of a stored list that can be read.
List<T> handoverList<T extends Object>(
  Object? raw,
  T? Function(Object?) read,
) => [
  if (raw is List)
    for (final entry in raw) ?read(entry),
];
