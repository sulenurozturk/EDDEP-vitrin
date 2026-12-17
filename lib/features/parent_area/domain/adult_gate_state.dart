import 'dart:math';

/// What the adult check remembers between attempts, and between runs of the
/// app: how many wrong answers were given in a row, how many times the check
/// has had to rest, and until when it is resting now.
class AdultGateState {
  const AdultGateState({this.mistakes = 0, this.locks = 0, this.lockedUntil});

  /// Wrong answers in a row, before the next rest.
  static const int maxMistakes = 3;

  /// How long each successive rest lasts. The last step repeats.
  static const List<Duration> lockSteps = <Duration>[
    Duration(minutes: 1),
    Duration(minutes: 5),
    Duration(minutes: 15),
  ];

  /// Wrong answers since the last rest or correct answer.
  final int mistakes;

  /// How many rests have happened since the last correct answer.
  final int locks;

  /// When the current rest ends, if there is one.
  final DateTime? lockedUntil;

  /// The length of the rest that follows the [locks]-th earlier rest.
  static Duration lockDuration(int locks) =>
      lockSteps[min(max(locks, 0), lockSteps.length - 1)];

  /// The state after a wrong answer given at [now].
  AdultGateState afterMistake(DateTime now) {
    final int next = mistakes + 1;
    if (next < maxMistakes) {
      return AdultGateState(
        mistakes: next,
        locks: locks,
        lockedUntil: lockedUntil,
      );
    }
    return AdultGateState(
      locks: locks + 1,
      lockedUntil: now.add(lockDuration(locks)),
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'mistakes': mistakes,
    'locks': locks,
    'lockedUntil': lockedUntil?.millisecondsSinceEpoch,
  };

  factory AdultGateState.fromJson(Map<String, Object?> json) {
    final Object? mistakes = json['mistakes'];
    final Object? locks = json['locks'];
    final Object? until = json['lockedUntil'];
    return AdultGateState(
      mistakes: mistakes is int ? min(max(mistakes, 0), maxMistakes - 1) : 0,
      locks: locks is int ? max(locks, 0) : 0,
      lockedUntil: until is int
          ? DateTime.fromMillisecondsSinceEpoch(until)
          : null,
    );
  }
}
