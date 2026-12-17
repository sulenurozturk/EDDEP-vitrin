import 'package:shared_preferences/shared_preferences.dart';

import '../domain/opening_seen_repository.dart';

/// Stores the "opening watched" flag in the platform's preference store.
///
/// Opens the store itself, so it works without any override in `main`.
class PreferencesOpeningSeenRepository implements OpeningSeenRepository {
  PreferencesOpeningSeenRepository([SharedPreferences? preferences])
    : _preferences = preferences;

  static const String _key = 'opening_film_seen_v1';

  SharedPreferences? _preferences;

  Future<SharedPreferences> _store() async =>
      _preferences ??= await SharedPreferences.getInstance();

  @override
  Future<bool> hasSeenOpening() async {
    try {
      return (await _store()).getBool(_key) ?? false;
    } catch (_) {
      // An unreadable store counts as a first launch: no skip.
      return false;
    }
  }

  @override
  Future<void> markOpeningSeen() async {
    try {
      await (await _store()).setBool(_key, true);
    } catch (_) {
      // A full or unavailable store must not break the app.
    }
  }
}
