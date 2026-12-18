import 'adult_gate_state.dart';

/// Keeps the adult check's mistakes and rests on the device, so closing the
/// app does not clear them.
abstract interface class AdultGateRepository {
  AdultGateState load();

  Future<void> save(AdultGateState state);
}
