// harry_prefs.dart — Harry's two settings.
//
// `harry.enabled` is her on/off switch: on by default, and it travels in an
// export like any other setting. `harry.note_seen` is the one-time "Harry is
// an AI" note and belongs to this phone (see kPrefsNotBackedUp).
//
// Neither touches the private backup's switch, and nothing here reads it.

import 'package:flutter/foundation.dart' show ValueNotifier;

import '../state/prefs.dart';

class HarryPrefs {
  HarryPrefs._();

  static const String kEnabled = 'harry.enabled';
  static const String kNoteSeen = 'harry.note_seen';

  /// Whether Harry may send anything. On unless she turned him off — but if
  /// the settings cannot be read at all, the answer is off: an on-by-default
  /// switch read through missing storage would send for somebody who had
  /// switched it off.
  static bool get enabled => Prefs.loaded && Prefs.getBool(kEnabled, true);

  /// Her Settings switch. True only if the choice was really saved.
  static Future<bool> setEnabled(bool on) async {
    final saved = await Prefs.setBoolAcked(kEnabled, on);
    if (saved) changes.value++;
    return saved;
  }

  /// Ticks when the switch is changed, for a screen whose wording depends
  /// on it.
  static final ValueNotifier<int> changes = ValueNotifier(0);

  static bool get noteSeen => Prefs.getBool(kNoteSeen, false);
  static void markNoteSeen() => Prefs.setBool(kNoteSeen, true);
}
