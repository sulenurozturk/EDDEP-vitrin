/// Remembers whether the child has watched the opening film to its end.
///
/// Only then is a skip offered on later launches.
abstract interface class OpeningSeenRepository {
  /// Whether the opening was watched to the end before. `false` when unknown.
  Future<bool> hasSeenOpening();

  /// Records that the opening was watched to the end.
  Future<void> markOpeningSeen();
}

/// Keeps the flag for the current run only. Used in tests.
class InMemoryOpeningSeenRepository implements OpeningSeenRepository {
  InMemoryOpeningSeenRepository({bool seen = false}) : _seen = seen;

  bool _seen;

  @override
  Future<bool> hasSeenOpening() async => _seen;

  @override
  Future<void> markOpeningSeen() async => _seen = true;
}
