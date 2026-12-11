import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../features/authentication/domain/user_profile.dart';
import '../../l10n/l10n.dart';
import '../errors/app_exception.dart';
import 'session_controller.dart';

/// How a [LanguageController.save] ended.
enum LanguageSaveOutcome {
  /// The server accepted it; the app now shows the new language.
  saved,

  /// The server refused it (`permission-denied`).
  permissionDenied,

  /// No connection, or the server could not be reached.
  network,

  /// Nobody is signed in (or they signed out while it was saving).
  notSignedIn,

  /// Another save is still in progress; this one was not started.
  busy,

  /// Any other failure.
  failed,
}

/// A save in flight for [uid]: the app keeps showing [held] (the
/// confirmed language) until the server answers.
typedef _PendingSave = ({String uid, AppLanguage held, AppLanguage target});

/// PHASE 3b — which language the app shows.
///
/// The person's choice lives on their own profile (`preferredLanguage`), so
/// it follows them to every device and session; see [languageFor]. This
/// controller only remembers, on this device, the language last used here,
/// so the sign-in and loading screens (before any profile is known) appear
/// in it too. That device copy is never written back to a profile.
class LanguageController extends ChangeNotifier {
  LanguageController({Future<SharedPreferences>? sharedPreferences})
    : _sharedPreferences =
          sharedPreferences ?? SharedPreferences.getInstance() {
    _load();
  }

  static const _key = 'appLanguage';

  final Future<SharedPreferences> _sharedPreferences;
  AppLanguage? _deviceLanguage;
  _PendingSave? _pending;
  bool _disposed = false;

  /// The language being saved for [profile], while its save is in flight.
  AppLanguage? savingFor(UserProfile? profile) =>
      profile != null && _pending?.uid == profile.uid ? _pending!.target : null;

  /// The language last used on this device, or null if none yet.
  AppLanguage? get deviceLanguage => _deviceLanguage;

  /// The language to show for [profile] — the single rule:
  ///
  /// - signed in: the profile's own choice, or English if they never chose
  ///   (a new user starts in English; another person's choice on a shared
  ///   device never carries over);
  /// - not signed in yet: the language last used on this device, or
  ///   English.
  ///
  /// While this person's save is in flight, their previous (confirmed)
  /// language is kept: Firestore shows a write in its local cache before
  /// the server accepts it, and a refused write is rolled back — switching
  /// on the cached value would be a false success.
  AppLanguage languageFor(UserProfile? profile) {
    final pending = _pending;
    if (profile != null && pending != null && pending.uid == profile.uid) {
      return pending.held;
    }
    if (profile != null) return AppLanguage.fromCode(profile.preferredLanguage);
    return _deviceLanguage ?? AppLanguage.english;
  }

  /// Saves [language] as the signed-in person's own choice through
  /// [session] — one save at a time. The app switches only once the server
  /// has accepted it; on failure the previous language stays and the
  /// outcome says why.
  Future<LanguageSaveOutcome> save(
    SessionController session,
    AppLanguage language,
  ) async {
    final profile = session.profile;
    if (profile == null) return LanguageSaveOutcome.notSignedIn;
    if (_pending != null) return LanguageSaveOutcome.busy;
    final uid = profile.uid;
    _pending = (uid: uid, held: languageFor(profile), target: language);
    _safeNotify();
    LanguageSaveOutcome outcome;
    try {
      await session.setPreferredLanguage(language.code);
      outcome = LanguageSaveOutcome.saved;
    } on PermissionDeniedException catch (e) {
      debugPrint('Language: save refused (permission-denied): ${e.cause}');
      outcome = LanguageSaveOutcome.permissionDenied;
    } on NetworkException catch (e) {
      debugPrint('Language: save failed (network): ${e.cause}');
      outcome = LanguageSaveOutcome.network;
    } on AuthException {
      outcome = LanguageSaveOutcome.notSignedIn;
    } on AppException catch (e) {
      debugPrint('Language: save failed: ${e.message} ${e.cause}');
      outcome = LanguageSaveOutcome.failed;
    } finally {
      if (_pending?.uid == uid) _pending = null;
    }
    // Remember it on this device only if the same person is still here.
    if (outcome == LanguageSaveOutcome.saved) {
      if (session.profile?.uid == uid) {
        rememberOnDevice(language);
      } else {
        outcome = LanguageSaveOutcome.notSignedIn;
      }
    }
    _safeNotify();
    return outcome;
  }

  /// Remembers [language] on this device (for the next sign-in screen).
  void rememberOnDevice(AppLanguage language) {
    if (language == _deviceLanguage) return;
    _deviceLanguage = language;
    _safeNotify();
    // ignore: discarded_futures
    _sharedPreferences.then((prefs) => prefs.setString(_key, language.code));
  }

  Future<void> _load() async {
    final prefs = await _sharedPreferences;
    final stored = prefs.getString(_key);
    // A choice made while this was loading wins.
    if (stored == null || _disposed || _deviceLanguage != null) return;
    final language = AppLanguage.fromCode(stored);
    if (language == _deviceLanguage) return;
    _deviceLanguage = language;
    _safeNotify();
  }

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
