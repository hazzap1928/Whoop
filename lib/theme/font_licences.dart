// Licences for the bundled EmmaFit fonts (DM Sans, Space Grotesk).
//
// Both are SIL Open Font License 1.1. OFL.txt ships beside each family's .ttf
// files under assets/fonts/ and is declared as an asset in pubspec.yaml, so it
// can be read here and added to Flutter's LicenseRegistry, which is what any
// licence page in the app lists.

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const _fontLicences = <String, String>{
  'DM Sans': 'assets/fonts/DMSans/OFL.txt',
  'Space Grotesk': 'assets/fonts/SpaceGrotesk/OFL.txt',
};

/// Register the bundled fonts' OFL texts. Cheap: the registry calls the
/// collector lazily, only when a licence page asks for it.
void registerFontLicences() {
  LicenseRegistry.addLicense(() async* {
    for (final e in _fontLicences.entries) {
      final text = await rootBundle.loadString(e.value);
      yield LicenseEntryWithLineBreaks([e.key], text);
    }
  });
}
