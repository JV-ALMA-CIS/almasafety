import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jva_safety/core/services/push_notification_service.dart';

/// Hands out the same token until it is deleted, as browsers do.
class _Messaging implements FirebaseMessaging {
  var generation = 1;

  @override
  Future<String?> getToken({String? vapidKey}) async => 'token-$generation';

  @override
  Future<void> deleteToken() async => generation++;

  @override
  Stream<String> get onTokenRefresh => const Stream.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Result<T> implements HttpsCallableResult<T> {
  _Result(this.data);

  @override
  final T data;
}

class _Functions implements FirebaseFunctions {
  final registered = <Object?>[];

  @override
  HttpsCallable httpsCallable(String name, {HttpsCallableOptions? options}) =>
      _Register(registered);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Register implements HttpsCallable {
  _Register(this.registered);

  final List<Object?> registered;

  @override
  Future<HttpsCallableResult<T>> call<T>([dynamic parameters]) async {
    final token = (parameters as Map)['token'];
    registered.add(token);
    return _Result(
      (token == 'token-1'
              ? {'registered': false, 'renew': true}
              : {'registered': true})
          as T,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('a token that stopped working is replaced at once', () async {
    final functions = _Functions();
    final service = PushNotificationService(
      messaging: _Messaging(),
      functions: functions,
    );
    await service.registerIfAllowed(alreadyAllowed: true);
    expect(functions.registered, ['token-1', 'token-2']);
    // Registered: not asked again straight away.
    await service.registerIfAllowed(alreadyAllowed: true);
    expect(functions.registered, hasLength(2));
  });
}
