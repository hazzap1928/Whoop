// Registers the EmmaFit type (DM Sans for text, Space Grotesk for numbers)
// from the bundled .ttf files, so a test measures the glyphs the app ships
// instead of the harness's one-em block face. Call alongside the Manrope
// loader in setUpAll.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';

Future<void> loadEmmaFonts() async {
  for (final e in const {
    'DM Sans': 'assets/fonts/DMSans',
    'Space Grotesk': 'assets/fonts/SpaceGrotesk',
  }.entries) {
    final loader = FontLoader(e.key);
    for (final f in Directory(e.value)
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.ttf'))) {
      loader.addFont(f
          .readAsBytes()
          .then((b) => ByteData.sublistView(Uint8List.fromList(b))));
    }
    await loader.load();
  }
}
