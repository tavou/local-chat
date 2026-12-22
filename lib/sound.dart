import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

/// Reproduce el zumbido con lo que cada sistema ya trae.
Future<void> playBuzz(File custom) async {
  try {
    if (Platform.isAndroid) {
      await const MethodChannel('red_chat/net')
          .invokeMethod('buzz', await custom.exists() ? custom.path : null);
      return;
    }
    if (Platform.isIOS) {
      await HapticFeedback.vibrate();
      return;
    }
    var file = custom;
    if (!await file.exists()) {
      file = File('${(await getTemporaryDirectory()).path}/lc_buzz.wav');
      final data = await rootBundle.load('assets/buzz.wav');
      await file.writeAsBytes(data.buffer.asUint8List());
    }
    if (Platform.isMacOS) {
      await Process.run('afplay', [file.path]);
    } else if (Platform.isWindows) {
      // La ruta va por variable para no armar un comando con ella.
      await Process.run(
        'powershell',
        [
          '-NoProfile',
          '-Command',
          r'(New-Object Media.SoundPlayer $env:LC_SOUND).PlaySync()',
        ],
        environment: {'LC_SOUND': file.path},
      );
    } else {
      for (final player in ['paplay', 'pw-play', 'aplay']) {
        try {
          if ((await Process.run(player, [file.path])).exitCode == 0) return;
        } on ProcessException {
          // No está instalado: se prueba el siguiente.
        }
      }
    }
  } catch (e) {
    debugPrint('Sin sonido: $e');
  }
}
