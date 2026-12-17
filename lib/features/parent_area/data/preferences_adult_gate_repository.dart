import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../domain/adult_gate_repository.dart';
import '../domain/adult_gate_state.dart';

/// Stores the adult check's state in the platform's preference store.
class PreferencesAdultGateRepository implements AdultGateRepository {
  PreferencesAdultGateRepository(this._preferences);

  static const String _key = 'adult_gate_state_v1';

  final SharedPreferences _preferences;

  @override
  AdultGateState load() {
    final String? raw = _preferences.getString(_key);
    if (raw == null) return const AdultGateState();
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is Map) {
        return AdultGateState.fromJson(decoded.cast<String, Object?>());
      }
    } catch (_) {
      // Damaged data starts fresh.
    }
    return const AdultGateState();
  }

  @override
  Future<void> save(AdultGateState state) async {
    try {
      await _preferences.setString(_key, jsonEncode(state.toJson()));
    } catch (_) {
      // A full or unavailable store must not break the app.
    }
  }
}

/// Keeps the state for the current run only.
class InMemoryAdultGateRepository implements AdultGateRepository {
  InMemoryAdultGateRepository([AdultGateState initial = const AdultGateState()])
    : _state = initial;

  AdultGateState _state;

  @override
  AdultGateState load() => _state;

  @override
  Future<void> save(AdultGateState state) async => _state = state;
}
