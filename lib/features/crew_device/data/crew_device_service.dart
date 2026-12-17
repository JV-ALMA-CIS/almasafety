import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_core/firebase_core.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/services/pin_login_service.dart';
import '../../learning_videos/data/video_service.dart';
import '../../organizations/data/organization_admin_service.dart';
import '../../pre_start_checks/domain/pre_start_outcome.dart';

/// A worker in the Foreman's crew today, and what they still have to do.
class CrewMember {
  const CrewMember({
    required this.uid,
    required this.name,
    required this.hasPin,
    required this.briefingsToConfirm,
    this.preStartOutcome,
  });

  final String uid;
  final String name;

  /// Without one, the worker first chooses a PIN with their own password.
  final bool hasPin;
  final int briefingsToConfirm;

  /// Today's Pre-Start result; null when it is not done yet.
  final PreStartOutcome? preStartOutcome;

  bool get isDone => briefingsToConfirm == 0 && preStartOutcome != null;

  static CrewMember? tryFromMap(Object? raw) {
    if (raw is! Map) return null;
    final uid = raw['uid'];
    if (uid is! String) return null;
    return CrewMember(
      uid: uid,
      name: raw['name'] as String? ?? uid,
      hasPin: raw['hasPin'] == true,
      briefingsToConfirm: (raw['briefingsToConfirm'] as num?)?.toInt() ?? 0,
      preStartOutcome: PreStartOutcome.tryFromId(raw['preStartOutcome']),
    );
  }
}

/// One worker using their Foreman's device, opened with their PIN
/// (`crew_session.ts`). It closes when they press Done, or by itself after
/// 20 minutes.
class CrewSession {
  const CrewSession({
    required this.id,
    required this.secret,
    required this.workerUid,
    required this.name,
  });

  final String id;
  final String secret;
  final String workerUid;
  final String name;

  /// Added to a callable's data, so the server treats it as the worker's.
  Map<String, Object?> get payload => {
    'crewSession': {'id': id, 'secret': secret},
  };
}

/// Workers without a phone, on their Foreman's device.
class CrewDeviceService {
  CrewDeviceService({
    this._functions,
    this._confirmer = const WorkerCredentialConfirmer(),
  });

  final FirebaseFunctions? _functions;
  final WorkerCredentialConfirmer _confirmer;

  Future<List<CrewMember>> today(String organizationId, String siteId) async {
    try {
      final result = await _call('getCrewToday', {
        'organizationId': organizationId,
        'siteId': siteId,
      });
      final workers = result['workers'];
      return [
        if (workers is List)
          for (final worker in workers) ?CrewMember.tryFromMap(worker),
      ];
    } on FirebaseFunctionsException catch (e) {
      throw OrganizationAdminService.mapCallableError(e);
    }
  }

  /// Throws a [PinLoginException]; [PinProblem.passwordNeeded] means the
  /// worker has to choose a (new) PIN first.
  Future<CrewSession> open({
    required String organizationId,
    required String siteId,
    required String workerUid,
    required String pin,
  }) async {
    try {
      final result = await _call('startCrewSession', {
        'organizationId': organizationId,
        'siteId': siteId,
        'workerUid': workerUid,
        'pin': pin,
      });
      return CrewSession(
        id: result['id'] as String,
        secret: result['secret'] as String,
        workerUid: workerUid,
        name: result['name'] as String? ?? '',
      );
    } on FirebaseFunctionsException catch (e) {
      throw PinLoginException(PinLoginService.problemFor(e.code), cause: e);
    }
  }

  /// Best effort: a session also closes by itself.
  Future<void> close(String organizationId, CrewSession session) async {
    try {
      await _call('endCrewSession', {
        'organizationId': organizationId,
        ...session.payload,
      });
    } on Object {
      // Nothing to tell anyone.
    }
  }

  /// The worker chooses their own PIN, proving who they are with their own
  /// email and password. The Foreman stays signed in.
  Future<void> choosePin({
    required String workerUid,
    required String email,
    required String password,
    required String pin,
  }) => _confirmer.choosePin(
    workerUid: workerUid,
    email: email,
    password: password,
    pin: pin,
  );

  Future<Map<Object?, Object?>> _call(
    String name,
    Map<String, Object?> data,
  ) async {
    final functions =
        _functions ??
        (Firebase.apps.isEmpty ? null : FirebaseFunctions.instance);
    if (functions == null) {
      throw const DataException(
        'Cannot reach the safety service right now. Please try again.',
      );
    }
    final result = await functions
        .httpsCallable(name)
        .call<Map<Object?, Object?>>(data);
    return result.data;
  }
}
