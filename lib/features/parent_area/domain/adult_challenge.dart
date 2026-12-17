import 'dart:math';

/// The question that keeps young children out of the parent area: a
/// multiplication a child of preschool age cannot read or solve. The answer
/// has to be typed, so guessing has almost no chance.
class AdultChallenge {
  const AdultChallenge({required this.left, required this.right});

  final int left;
  final int right;

  int get answer => left * right;

  bool isCorrect(int value) => value == answer;

  /// A fresh question. Factors are 6–9, so the answer always has two digits.
  factory AdultChallenge.generate(Random random) =>
      AdultChallenge(left: 6 + random.nextInt(4), right: 6 + random.nextInt(4));
}
