import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/clock.dart';
import '../../data/preferences_adult_gate_repository.dart';
import '../../domain/adult_challenge.dart';
import '../../domain/adult_gate_repository.dart';
import '../../domain/adult_gate_state.dart';
import '../theme/parent_theme.dart';

/// Where the adult check's mistakes and rests are stored. `main` overrides
/// this with the persistent store.
final adultGateRepositoryProvider = Provider<AdultGateRepository>(
  (Ref ref) => InMemoryAdultGateRepository(),
);

/// After three wrong answers the check rests for a while (one minute, then
/// five, then fifteen), so a child cannot simply keep guessing. The rest
/// survives closing the app; a correct answer clears everything.
final adultGateLockProvider = NotifierProvider<AdultGateLock, AdultGateState>(
  AdultGateLock.new,
);

class AdultGateLock extends Notifier<AdultGateState> {
  DateTime get _now => ref.read(clockProvider)();

  @override
  AdultGateState build() {
    final AdultGateState saved = ref.read(adultGateRepositoryProvider).load();
    final DateTime? until = saved.lockedUntil;
    final DateTime latest = _now.add(AdultGateState.lockSteps.last);
    // A clock that was set far ahead and back again must not lock for good.
    if (until != null && until.isAfter(latest)) {
      return AdultGateState(
        mistakes: saved.mistakes,
        locks: saved.locks,
        lockedUntil: latest,
      );
    }
    return saved;
  }

  /// How long the check still rests; zero when it is open.
  Duration get remaining {
    final DateTime? until = state.lockedUntil;
    if (until == null) return Duration.zero;
    final Duration left = until.difference(_now);
    return left.isNegative ? Duration.zero : left;
  }

  bool get isLocked => remaining > Duration.zero;

  void mistake() {
    if (isLocked) return;
    _set(state.afterMistake(_now));
  }

  void passed() => _set(const AdultGateState());

  void _set(AdultGateState next) {
    state = next;
    unawaited(ref.read(adultGateRepositoryProvider).save(next));
  }
}

/// Asks an adult to type the answer of a multiplication. Returns true when it
/// was solved.
Future<bool> showAdultGate(BuildContext context, {Random? random}) async {
  final bool? passed = await showDialog<bool>(
    context: context,
    builder: (BuildContext context) =>
        _AdultGateDialog(random: random ?? Random()),
  );
  return passed ?? false;
}

class _AdultGateDialog extends ConsumerStatefulWidget {
  const _AdultGateDialog({required this.random});

  final Random random;

  @override
  ConsumerState<_AdultGateDialog> createState() => _AdultGateDialogState();
}

class _AdultGateDialogState extends ConsumerState<_AdultGateDialog> {
  /// The answer has two digits, so two is all that can be typed.
  static const int _maxDigits = 2;

  late AdultChallenge _challenge = AdultChallenge.generate(widget.random);
  String _entry = '';
  bool _missed = false;
  Timer? _unlock;

  @override
  void initState() {
    super.initState();
    _scheduleUnlock();
  }

  @override
  void dispose() {
    _unlock?.cancel();
    super.dispose();
  }

  /// While resting, shows the question again by itself when the rest is over.
  void _scheduleUnlock() {
    _unlock?.cancel();
    final Duration remaining = ref.read(adultGateLockProvider.notifier).remaining;
    if (remaining <= Duration.zero) return;
    _unlock = Timer(remaining + const Duration(milliseconds: 200), () {
      if (mounted) setState(() {});
    });
  }

  void _digit(int digit) {
    if (_entry.length >= _maxDigits) return;
    setState(() {
      _entry += '$digit';
      _missed = false;
    });
  }

  void _delete() {
    if (_entry.isEmpty) return;
    setState(() {
      _entry = _entry.substring(0, _entry.length - 1);
      _missed = false;
    });
  }

  void _submit() {
    if (_entry.isEmpty) return;
    final AdultGateLock lock = ref.read(adultGateLockProvider.notifier);
    if (_challenge.isCorrect(int.parse(_entry))) {
      lock.passed();
      Navigator.of(context).pop(true);
      return;
    }
    lock.mistake();
    _scheduleUnlock();
    setState(() {
      _entry = '';
      _missed = true;
      _challenge = AdultChallenge.generate(widget.random);
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(adultGateLockProvider);
    final Duration remaining = ref
        .read(adultGateLockProvider.notifier)
        .remaining;
    final bool locked = remaining > Duration.zero;
    return ParentTheme(
      child: AlertDialog(
        scrollable: true,
        title: const Text('Yetişkin doğrulaması'),
        content: SizedBox(
          width: 280,
          child: locked ? _locked(remaining) : _question(context),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Vazgeç'),
          ),
        ],
      ),
    );
  }

  Widget _locked(Duration remaining) {
    final int minutes = max(1, (remaining.inSeconds / 60).ceil());
    return Text(
      'Biraz sonra tekrar deneyin. Doğrulama yaklaşık $minutes dakika '
      'dinlenecek.',
    );
  }

  Widget _question(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const Text(
          'Ebeveyn alanını açmak için çarpmanın sonucunu yazın:',
        ),
        const SizedBox(height: 12),
        Semantics(
          label: '${_challenge.left} çarpı ${_challenge.right} kaç eder?',
          child: ExcludeSemantics(
            child: Text(
              '${_challenge.left} × ${_challenge.right} = ?',
              textAlign: TextAlign.center,
              style: text.headlineMedium,
            ),
          ),
        ),
        const SizedBox(height: 12),
        Semantics(
          liveRegion: true,
          label: _entry.isEmpty
              ? 'Henüz bir cevap yazılmadı'
              : 'Yazılan cevap: $_entry',
          child: ExcludeSemantics(
            child: Container(
              height: 56,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                border: Border.all(color: colors.outline),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                _entry.isEmpty ? '–' : _entry,
                style: text.headlineMedium,
              ),
            ),
          ),
        ),
        SizedBox(
          height: 28,
          child: Center(
            child: Text(
              _missed ? 'Bu olmadı. Yeni bir soruyla yeniden deneyin.' : '',
              style: text.bodySmall,
            ),
          ),
        ),
        for (final List<int> row in const <List<int>>[
          <int>[1, 2, 3],
          <int>[4, 5, 6],
          <int>[7, 8, 9],
        ])
          _row(<Widget>[
            for (final int digit in row)
              _KeypadButton(
                key: ValueKey<String>('gate-key-$digit'),
                semanticLabel: 'Rakam $digit',
                onPressed: () => _digit(digit),
                child: Text('$digit'),
              ),
          ]),
        _row(<Widget>[
          _KeypadButton(
            key: const ValueKey<String>('gate-key-delete'),
            semanticLabel: 'Son rakamı sil',
            onPressed: _entry.isEmpty ? null : _delete,
            child: const Icon(Icons.backspace_outlined),
          ),
          _KeypadButton(
            key: const ValueKey<String>('gate-key-0'),
            semanticLabel: 'Rakam 0',
            onPressed: () => _digit(0),
            child: const Text('0'),
          ),
          _KeypadButton(
            key: const ValueKey<String>('gate-key-ok'),
            semanticLabel: 'Cevabı onayla',
            filled: true,
            onPressed: _entry.isEmpty ? null : _submit,
            child: const Text('Tamam'),
          ),
        ]),
      ],
    );
  }

  Widget _row(List<Widget> keys) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      children: <Widget>[
        for (int i = 0; i < keys.length; i++) ...<Widget>[
          if (i > 0) const SizedBox(width: 8),
          Expanded(child: keys[i]),
        ],
      ],
    ),
  );
}

/// One large key of the number pad: well above the 48-point minimum target.
class _KeypadButton extends StatelessWidget {
  const _KeypadButton({
    super.key,
    required this.semanticLabel,
    required this.onPressed,
    required this.child,
    this.filled = false,
  });

  final String semanticLabel;
  final VoidCallback? onPressed;
  final Widget child;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final ButtonStyle style = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll<Size>(Size(48, 56)),
      textStyle: WidgetStatePropertyAll<TextStyle?>(
        Theme.of(context).textTheme.titleLarge,
      ),
    );
    return Semantics(
      button: true,
      enabled: onPressed != null,
      label: semanticLabel,
      excludeSemantics: true,
      onTap: onPressed,
      child: SizedBox(
        height: 56,
        child: filled
            ? FilledButton(onPressed: onPressed, style: style, child: child)
            : FilledButton.tonal(
                onPressed: onPressed,
                style: style,
                child: child,
              ),
      ),
    );
  }
}
