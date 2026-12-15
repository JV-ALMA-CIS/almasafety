import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../core/errors/app_exception.dart';

/// Which of the Safety Plan's regular meetings this is (Sections 4 and 6) —
/// matching `functions/src/safety_meeting_callable.ts`'s
/// `SAFETY_MEETING_KINDS`. The Foreman's daily toolbox talk is NOT one of
/// these: it is the separate Daily Safety Meeting.
enum SafetyMeetingKind {
  weeklyEmployee,
  monthlySupervisory;

  /// The value stored in Firestore.
  String get id => name;

  String get label => switch (this) {
    SafetyMeetingKind.weeklyEmployee => 'Weekly safety meeting',
    SafetyMeetingKind.monthlySupervisory => 'Monthly project safety meeting',
  };

  /// When the Safety Plan schedules it.
  String get schedule => switch (this) {
    SafetyMeetingKind.weeklyEmployee => 'Every Thursday, 08:00',
    SafetyMeetingKind.monthlySupervisory => 'One Thursday a month, 08:30',
  };

  /// Who it is for.
  String get audience => switch (this) {
    SafetyMeetingKind.weeklyEmployee =>
      'Site Manager, Safety Officer (SSHO) and Foreman',
    SafetyMeetingKind.monthlySupervisory =>
      'Project Manager, QA/QC, Site Manager and Safety Officer',
  };

  static SafetyMeetingKind? tryFromId(String? id) {
    for (final value in values) {
      if (value.id == id) return value;
    }
    return null;
  }
}

/// One subject covered in a meeting, as the Safety Officer entered it:
/// a title (for example "Housecleaning") with the sub-points discussed
/// underneath it. There is no predefined list — the recorder writes the
/// subjects for that week's or month's meeting themselves.
class SafetyMeetingSubject {
  const SafetyMeetingSubject({required this.title, this.points = const []});

  final String title;
  final List<String> points;

  Map<String, Object?> toMap() => {'title': title, 'points': points};
}

/// One agenda item of a MONTHLY meeting's structured minutes: what
/// was discussed and what was decided. The secretary's record.
class SafetyMeetingMinutesItem {
  const SafetyMeetingMinutesItem({
    required this.title,
    this.discussed,
    this.decision,
  });

  final String title;
  final String? discussed;
  final String? decision;

  Map<String, Object?> toMap() => {
    'title': title,
    'discussed': ?discussed,
    'decision': ?decision,
  };
}

/// One action raised in a monthly meeting: what must be done, by
/// whom (an attendee, by uid or by name) and by when.
class SafetyMeetingMinutesAction {
  const SafetyMeetingMinutesAction({
    required this.text,
    this.ownerUid,
    this.ownerName,
    this.dueDate,
  });

  final String text;
  final String? ownerUid;
  final String? ownerName;

  /// `yyyy-MM-dd`, or null for no due date.
  final String? dueDate;

  Map<String, Object?> toMap() => {
    'text': text,
    'ownerUid': ?ownerUid,
    'ownerName': ?ownerName,
    'dueDate': ?dueDate,
  };
}

/// The structured minutes of a monthly supervisory meeting, shared
/// with attendees after the meeting. Weekly meetings have none.
class SafetyMeetingMinutes {
  const SafetyMeetingMinutes({
    this.items = const [],
    this.actions = const [],
    this.mattersArising,
    this.nextMeetingDate,
  });

  final List<SafetyMeetingMinutesItem> items;
  final List<SafetyMeetingMinutesAction> actions;
  final String? mattersArising;

  /// `yyyy-MM-dd`, or null when not set.
  final String? nextMeetingDate;

  bool get isEmpty =>
      items.isEmpty && actions.isEmpty && mattersArising == null;

  Map<String, Object?> toMap() => {
    'items': [for (final i in items) i.toMap()],
    'actions': [for (final a in actions) a.toMap()],
    'mattersArising': ?mattersArising,
    'nextMeetingDate': ?nextMeetingDate,
  };

  factory SafetyMeetingMinutes.fromMap(Map<dynamic, dynamic> data) {
    String? s(Object? v) => v is String && v.isNotEmpty ? v : null;
    final items = <SafetyMeetingMinutesItem>[];
    for (final raw in (data['items'] as List<dynamic>?) ?? const []) {
      if (raw is Map) {
        items.add(
          SafetyMeetingMinutesItem(
            title: (raw['title'] as String?) ?? '',
            discussed: s(raw['discussed']),
            decision: s(raw['decision']),
          ),
        );
      }
    }
    final actions = <SafetyMeetingMinutesAction>[];
    for (final raw in (data['actions'] as List<dynamic>?) ?? const []) {
      if (raw is Map) {
        actions.add(
          SafetyMeetingMinutesAction(
            text: (raw['text'] as String?) ?? '',
            ownerUid: s(raw['ownerUid']),
            ownerName: s(raw['ownerName']),
            dueDate: s(raw['dueDate']),
          ),
        );
      }
    }
    return SafetyMeetingMinutes(
      items: items,
      actions: actions,
      mattersArising: s(data['mattersArising']),
      nextMeetingDate: s(data['nextMeetingDate']),
    );
  }
}

/// A file attached to a meeting record (a signed paper attendance form,
/// a photo, a supporting document) or an attendee's in-app signature,
/// stored under the meeting's own Storage folder and verified by
/// `recordSafetyMeeting` before recording.
class SafetyMeetingAttachment {
  const SafetyMeetingAttachment({
    required this.fileName,
    required this.path,
    required this.contentType,
    required this.sizeBytes,
    this.kind = 'document',
    this.attendeeName,
    this.attendeeUid,
  });

  final String fileName;
  final String path;
  final String contentType;
  final int sizeBytes;

  /// `document` or `signature`.
  final String kind;
  final String? attendeeName;
  final String? attendeeUid;

  bool get isSignature => kind == 'signature';

  Map<String, Object?> toMap() => {
    'fileName': fileName,
    'path': path,
    'contentType': contentType,
    'sizeBytes': sizeBytes,
    'kind': kind,
    if (attendeeName != null) 'attendeeName': attendeeName,
    if (attendeeUid != null) 'attendeeUid': attendeeUid,
  };

  factory SafetyMeetingAttachment.fromMap(Map<String, dynamic> data) =>
      SafetyMeetingAttachment(
        fileName: data['fileName'] as String? ?? '',
        path: data['path'] as String? ?? '',
        contentType: data['contentType'] as String? ?? '',
        sizeBytes: (data['sizeBytes'] as num?)?.toInt() ?? 0,
        kind: data['kind'] as String? ?? 'document',
        attendeeName: data['attendeeName'] as String?,
        attendeeUid: data['attendeeUid'] as String?,
      );
}

/// A weekly employee or monthly supervisory safety meeting, stored at
/// `organizations/{organizationId}/safety_meetings/{id}`. Recorded once,
/// after the meeting, by `recordSafetyMeeting` and never changed — the
/// Safety Plan's record of facilitator, attendees, date and subjects.
/// Read-only client-side.
class SafetyMeeting {
  const SafetyMeeting({
    required this.id,
    required this.organizationId,
    required this.kind,
    required this.date,
    required this.facilitatorUid,
    this.siteId,
    this.siteName,
    this.topics = const [],
    this.subjects = const [],
    this.attachments = const [],
    this.attendeeUids = const [],
    this.attendeeNames = const {},
    this.otherAttendees = const [],
    this.concerns = const [],
    this.notes,
    this.minutes,
    this.facilitatorName,
    this.createdAt,
  });

  final String id;
  final String organizationId;
  final SafetyMeetingKind kind;

  /// The day the meeting was held, `yyyy-MM-dd`.
  final String date;

  /// Null for a monthly supervisory meeting covering every site.
  final String? siteId;
  final String? siteName;
  final List<String> topics;

  /// The recorder's structured subjects (title + sub-points). Older
  /// records without them fall back to [topics] as point-free titles.
  final List<SafetyMeetingSubject> subjects;

  /// Verified attachments and in-app signatures (see
  /// [SafetyMeetingAttachment]).
  final List<SafetyMeetingAttachment> attachments;
  final List<String> attendeeUids;

  /// uid → name, stored when the meeting was recorded.
  final Map<String, String> attendeeNames;

  /// People without an account (visitors, subcontractors), by name.
  final List<String> otherAttendees;
  final List<String> concerns;
  final String? notes;

  /// Structured secretary's minutes (monthly meetings only).
  final SafetyMeetingMinutes? minutes;
  final String facilitatorUid;
  final String? facilitatorName;
  final DateTime? createdAt;

  int get attendeeCount => attendeeUids.length + otherAttendees.length;

  /// The in-app signatures captured for attendees of this meeting.
  List<SafetyMeetingAttachment> get signatures =>
      attachments.where((a) => a.isSignature).toList();

  /// [date] as a local calendar date, or null if it is malformed.
  DateTime? get day => DateTime.tryParse(date);

  factory SafetyMeeting.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data();
    if (data == null) {
      throw const DataException('That safety meeting could not be loaded.');
    }
    return SafetyMeeting.fromMap(doc.id, data);
  }

  factory SafetyMeeting.fromMap(String id, Map<String, dynamic> data) {
    final kind = SafetyMeetingKind.tryFromId(data['kind'] as String?);
    if (kind == null) {
      throw const DataException('That safety meeting has an unknown type.');
    }
    List<String> strings(Object? raw) =>
        (raw as List<dynamic>?)?.whereType<String>().toList() ?? const [];
    final names = data['attendeeNames'];
    final topics = strings(data['topics']);
    final rawSubjects = data['subjects'] as List<dynamic>?;
    final subjects = <SafetyMeetingSubject>[
      for (final raw in rawSubjects ?? const [])
        if (raw is Map && raw['title'] is String)
          SafetyMeetingSubject(
            title: raw['title'] as String,
            points:
                (raw['points'] as List<dynamic>? ?? const [])
                    .whereType<String>()
                    .toList(),
          ),
    ];
    final attachments = <SafetyMeetingAttachment>[
      for (final raw in data['attachments'] as List<dynamic>? ?? const [])
        if (raw is Map)
          SafetyMeetingAttachment.fromMap(
            raw.map((k, v) => MapEntry(k.toString(), v)),
          ),
    ];
    return SafetyMeeting(
      id: id,
      organizationId: data['organizationId'] as String? ?? '',
      kind: kind,
      date: data['date'] as String? ?? '',
      siteId: data['siteId'] as String?,
      siteName: data['siteName'] as String?,
      topics: topics,
      subjects: subjects.isNotEmpty
          ? subjects
          : [for (final t in topics) SafetyMeetingSubject(title: t)],
      attachments: attachments,
      attendeeUids: strings(data['attendeeUids']),
      attendeeNames: names is Map
          ? {
              for (final entry in names.entries)
                if (entry.key is String && entry.value is String)
                  entry.key as String: entry.value as String,
            }
          : const {},
      otherAttendees: strings(data['otherAttendees']),
      concerns: strings(data['concerns']),
      notes: data['notes'] as String?,
      minutes: data['minutes'] is Map
          ? SafetyMeetingMinutes.fromMap(data['minutes'] as Map)
          : null,
      facilitatorUid: data['facilitatorUid'] as String? ?? '',
      facilitatorName: data['facilitatorName'] as String?,
      createdAt: (data['createdAt'] as Timestamp?)?.toDate(),
    );
  }
}

/// `yyyy-MM-dd` for [date]'s calendar day.
String meetingDateId(DateTime date) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${date.year}-${two(date.month)}-${two(date.day)}';
}

/// Whether [meeting] took place in the same Monday–Sunday week as [now]
/// (weekly) or the same calendar month (monthly) — i.e. it counts for the
/// current period of its kind.
bool isInCurrentPeriod(SafetyMeeting meeting, DateTime now) {
  final day = meeting.day;
  if (day == null) return false;
  switch (meeting.kind) {
    case SafetyMeetingKind.weeklyEmployee:
      final today = DateTime(now.year, now.month, now.day);
      final monday = today.subtract(Duration(days: today.weekday - 1));
      final nextMonday = monday.add(const Duration(days: 7));
      return !day.isBefore(monday) && day.isBefore(nextMonday);
    case SafetyMeetingKind.monthlySupervisory:
      return day.year == now.year && day.month == now.month;
  }
}
