// The EmmaFit notification wording (design stage 7). Producers write these
// titles and bodies in English and localizedNotificationText maps each one to
// its own notif* key, so a typo on either side would put English on a
// translated lock screen. Every string here must come back translated.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:openstrap_edge/l10n/app_localizations.dart';
import 'package:openstrap_edge/l10n/display_text.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const copy = [
    'Your recovery is in',
    'Well done, Emma 👏',
    'Good morning, Emma ☀️',
    "Your briefing's ready: last night's sleep, recovery and what it means for today.",
    'Nearly bedtime. Log your day?',
    'A minute of notes helps EmmaFit learn what really moves your recovery.',
    'Time to wind down 🌙',
    'Your band has no wake alarm for tonight. Tap to set one.',
    'Rise and shine ⏰',
    'Your band alarm just went off.',
    'Your alarm may not go off',
    "The band didn't confirm it. Check your band.",
    'Medication reminder',
    "It's time for a dose.",
    'How was today, Emma?',
    'Mood, energy, stress. It only takes a minute.',
    'Water 💧',
    'Had a glass? Tap to log it.',
    'Time for a little walk?',
    "You've been typing for over 90 minutes without a walk.",
    'Still going?',
    'Spotted a possible workout. Tap to review it.',
    'Spotted a possible nap. Tap to review it.',
    'Band battery low 🔋',
    'Your band is charging 🔌',
    'Charge your band before bed',
    "Your band hasn't synced for a while",
    '3 things worth a look',
  ];

  for (final code in const ['de', 'es', 'fr', 'hi', 'ru', 'th', 'zh']) {
    test('$code translates every notification title and body', () {
      final l = lookupAppLocalizations(Locale(code));
      for (final text in copy) {
        final out = localizedNotificationText(l, text);
        expect(out, isNot(text), reason: '$code left "$text" in English');
        expect(out, isNotEmpty);
      }
    });
  }

  test('English passes through unchanged', () {
    final en = lookupAppLocalizations(const Locale('en'));
    for (final text in copy) {
      expect(localizedNotificationText(en, text), text);
    }
  });
}
