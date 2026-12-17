import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

/// Runs before every test file (Flutter picks this file up by its name).
///
/// The repository ships without the game's pictures, sounds and films, so a
/// test that draws a picture would otherwise fail with "Unable to load asset".
/// Here every missing picture is answered with a tiny transparent image, so the
/// tests run the same with or without the real art. Sounds and films are not
/// replaced: the code already treats them as optional, and the tests use fakes.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  _answerMissingPictures();
  // Installed again before each test, in case a test replaced the handler.
  setUp(_answerMissingPictures);
  await testMain();
}

/// A 1×1 transparent PNG.
final Uint8List _placeholderPicture = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAAC0lEQVR4nGP4DwQACfsD/fteaysAAAAASUVORK5CYII=',
);

const List<String> _pictureEndings = <String>[
  '.png',
  '.jpg',
  '.jpeg',
  '.webp',
  '.gif',
];

/// Serves assets like `flutter test` does (from the folder it names in
/// `UNIT_TEST_ASSETS`), and a placeholder for a picture that is not there.
void _answerMissingPictures() {
  final String? folder = Platform.environment['UNIT_TEST_ASSETS'];
  final String? appName = Platform.environment['APP_NAME'];
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMessageHandler('flutter/assets', (ByteData? message) {
        final String key = utf8.decode(message!.buffer.asUint8List());
        final File? asset = _bundled(folder, appName, key);
        if (asset != null) {
          final Uint8List bytes = asset.readAsBytesSync();
          return SynchronousFuture<ByteData?>(bytes.buffer.asByteData());
        }
        final String lower = key.toLowerCase();
        if (_pictureEndings.any(lower.endsWith)) {
          return SynchronousFuture<ByteData?>(
            _placeholderPicture.buffer.asByteData(),
          );
        }
        return null;
      });
}

File? _bundled(String? folder, String? appName, String key) {
  if (folder == null) return null;
  final File direct = File('$folder/$key');
  if (direct.existsSync()) return direct;
  final String prefix = 'packages/$appName/';
  if (appName != null && key.startsWith(prefix)) {
    final File unprefixed = File('$folder/${key.substring(prefix.length)}');
    if (unprefixed.existsSync()) return unprefixed;
  }
  return null;
}
