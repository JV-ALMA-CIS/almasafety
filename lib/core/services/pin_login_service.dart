import 'dart:convert';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../errors/app_exception.dart';

/// A person who may sign in with their PIN on this device. [deviceSecret]
/// makes the device recognisable to the server; the PIN itself is never
/// kept here.
class PinAccount {
  const PinAccount({
    required this.uid,
    required this.name,
    required this.deviceId,
    required this.deviceSecret,
  });

  final String uid;
  final String name;
  final String deviceId;
  final String deviceSecret;

  static PinAccount? tryFromJson(Object? json) {
    if (json is! Map) return null;
    final values = [
      for (final key in const ['uid', 'name', 'deviceId', 'deviceSecret'])
        json[key],
    ];
    if (values.any((value) => value is! String)) return null;
    final [uid, name, deviceId, deviceSecret] = values.cast<String>();
    return PinAccount(
      uid: uid,
      name: name,
      deviceId: deviceId,
      deviceSecret: deviceSecret,
    );
  }

  Map<String, String> toJson() => {
    'uid': uid,
    'name': name,
    'deviceId': deviceId,
    'deviceSecret': deviceSecret,
  };
}

/// Why a PIN sign-in did not work.
enum PinProblem { wrongPin, locked, passwordNeeded, offline, other }

class PinLoginException extends DataException {
  const PinLoginException(this.problem, {super.cause})
    : super('PIN sign-in did not work.');

  final PinProblem problem;
}

/// Four digits, and not one that anybody would try first.
bool isFourDigits(String pin) => RegExp(r'^\d{4}$').hasMatch(pin);
bool isObviousPin(String pin) =>
    RegExp(r'^(\d)\1{3}$').hasMatch(pin) ||
    '01234567890'.contains(pin) ||
    '09876543210'.contains(pin);

/// Signing in with a 4-digit PIN (`login_pin_callable.ts`). It works on a
/// device where the person has signed in once with their email and password;
/// this class remembers those people on the device.
class PinLoginService {
  PinLoginService({
    FirebaseFunctions? functions,
    Future<SharedPreferences> Function()? preferences,
  }) : _injected = functions,
       _preferences = preferences ?? SharedPreferences.getInstance;

  static const _key = 'pin_login_accounts';

  final FirebaseFunctions? _injected;
  final Future<SharedPreferences> Function() _preferences;

  /// Everyone who can use their PIN on this device, latest first.
  Future<List<PinAccount>> accounts() async {
    try {
      final stored = (await _preferences()).getString(_key);
      if (stored == null) return const [];
      return [
        for (final json in jsonDecode(stored) as List)
          ?PinAccount.tryFromJson(json),
      ];
    } on Object {
      // Unreadable: people sign in with their password as before.
      return const [];
    }
  }

  Future<bool> isSetUpFor(String uid) async =>
      (await accounts()).any((account) => account.uid == uid);

  /// Takes a person off this device's sign-in page.
  Future<void> forget(String uid) async {
    final others = (await accounts()).where((account) => account.uid != uid);
    await _store(others);
  }

  /// Chooses the signed-in person's PIN. The server accepts it only just
  /// after their password was entered.
  Future<void> setPin({
    required String uid,
    required String name,
    required String pin,
  }) async {
    final data = await _call('setLoginPin', {'pin': pin});
    await _remember(uid, name, data);
  }

  /// After a password sign-in: if the person already has a PIN, it works on
  /// this device from now on.
  Future<void> trustThisDevice({
    required String uid,
    required String name,
  }) async {
    final data = await _call('trustPinDevice', const {});
    if (data['hasPin'] == true) {
      await _remember(uid, name, data);
    } else {
      await forget(uid);
    }
  }

  /// Returns the token that signs [account] in.
  Future<String> signInToken(PinAccount account, String pin) async {
    final data = await _call('signInWithPin', {
      'uid': account.uid,
      'deviceId': account.deviceId,
      'deviceSecret': account.deviceSecret,
      'pin': pin,
    });
    return data['token'] as String;
  }

  Future<void> _remember(String uid, String name, Map<Object?, Object?> data) =>
      accounts().then(
        (all) => _store([
          PinAccount(
            uid: uid,
            name: name,
            deviceId: data['deviceId'] as String,
            deviceSecret: data['deviceSecret'] as String,
          ),
          ...all.where((account) => account.uid != uid),
        ]),
      );

  Future<void> _store(Iterable<PinAccount> accounts) async {
    await (await _preferences()).setString(
      _key,
      jsonEncode([for (final account in accounts) account.toJson()]),
    );
  }

  Future<Map<Object?, Object?>> _call(
    String name,
    Map<String, Object?> data,
  ) async {
    final functions =
        _injected ??
        (Firebase.apps.isEmpty ? null : FirebaseFunctions.instance);
    if (functions == null) throw const PinLoginException(PinProblem.other);
    try {
      final result = await functions
          .httpsCallable(name)
          .call<Map<Object?, Object?>>(data);
      return result.data;
    } on FirebaseFunctionsException catch (e) {
      throw PinLoginException(problemFor(e.code), cause: e);
    }
  }

  /// The PIN problem in a callable that takes somebody's PIN besides doing
  /// its own work (`confirmWorkerPin`); null when it failed for another
  /// reason.
  static PinLoginException? confirmationProblem(
    FirebaseFunctionsException error,
  ) {
    final details = error.details;
    final problem = switch (details is Map ? details['reason'] : null) {
      'wrong-pin' => PinProblem.wrongPin,
      'locked' => PinProblem.locked,
      'no-pin' => PinProblem.passwordNeeded,
      _ => null,
    };
    return problem == null ? null : PinLoginException(problem, cause: error);
  }

  static PinProblem problemFor(String code) => switch (code) {
    'permission-denied' => PinProblem.wrongPin,
    'resource-exhausted' => PinProblem.locked,
    'failed-precondition' => PinProblem.passwordNeeded,
    'unavailable' || 'deadline-exceeded' => PinProblem.offline,
    _ => PinProblem.other,
  };
}
