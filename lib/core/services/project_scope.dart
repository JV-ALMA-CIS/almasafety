import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The user's remembered PROJECT choice, per account and organization.
///
/// Project-first working: a Site Manager or Safety Officer covering
/// many projects picks a project once; every multi-project screen
/// (Weekly Planner, This Week on Site, inspections, meetings) then
/// works inside that project, and the choice survives an app restart.
/// Foremen and Workers never need it — their sites already scope them
/// to their own projects — but the same store works for them.
///
/// The value is only a UI default: every read is still authorized
/// server-side by membership and site assignment, and a stale id
/// (project deleted, access removed) is simply ignored by pickers.
class ProjectScope extends ChangeNotifier {
  ProjectScope({Future<SharedPreferences>? sharedPreferences})
    : _sharedPreferences = sharedPreferences ?? SharedPreferences.getInstance();

  final Future<SharedPreferences> _sharedPreferences;

  String? _projectId;
  String? _key;

  /// The remembered project id for the loaded account/organization.
  String? get projectId => _projectId;

  String _prefsKey(String uid, String organizationId) =>
      'projectScope:$uid:$organizationId';

  /// Loads the remembered choice for [uid] in [organizationId].
  Future<void> load(String uid, String organizationId) async {
    final key = _prefsKey(uid, organizationId);
    _key = key;
    final prefs = await _sharedPreferences;
    _projectId = prefs.getString(key);
    notifyListeners();
  }

  /// Remembers [id] (null clears) for the loaded account/organization.
  Future<void> select(String? id) async {
    _projectId = id;
    notifyListeners();
    final key = _key;
    if (key == null) return;
    final prefs = await _sharedPreferences;
    if (id == null) {
      await prefs.remove(key);
    } else {
      await prefs.setString(key, id);
    }
  }

  /// Forgets the loaded choice (on sign-out / account switch).
  void clear() {
    _projectId = null;
    _key = null;
    notifyListeners();
  }
}
