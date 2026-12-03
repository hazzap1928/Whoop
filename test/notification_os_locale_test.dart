import 'dart:ui' show Locale;

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/notify/notification_service.dart';
import 'package:openstrap_edge/state/locale_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  group('OS notification copy follows the app language', () {
    LocaleController? controller;

    setUp(() => SharedPreferences.setMockInitialValues({}));
    tearDown(() {
      controller?.dispose();
      controller = null;
      binding.platformDispatcher.clearLocalesTestValue();
    });

    test('russian UI gets russian titles and bodies', () async {
      controller = LocaleController.seed('ru')..useForPresentation();
      const t = NotificationService.osText;

      expect(await t('Your recovery is in'), 'Восстановление готово');
      expect(await t('Band battery low 🔋'), 'Браслет разряжается 🔋');
      expect(await t('Well done, Emma 👏'), 'Отлично, Эмма 👏');
      expect(await t('Your alarm may not go off'), 'Будильник может не сработать');
      expect(await t('2 things worth a look'), 'Стоит взглянуть: 2');

      // Bodies exactly as the producers interpolate them.
      expect(await t('Recovery 64 · you slept 7h 5m.'),
          'Восстановление 64 · вы спали 7 ч 5 мин.');
      expect(await t('Recovery 64.'), 'Восстановление 64.');
      expect(
          await t('About 10234 steps today, so your 10000 goal is done.'),
          'Сегодня около 10234 шагов — цель в 10000 выполнена.');
      expect(await t('Your band is at 12%. Pop it on charge soon.'),
          'Заряд браслета 12%. Поставьте его на зарядку в ближайшее время.');
    });

    test('english UI and unknown copy pass through unchanged', () async {
      controller = LocaleController.seed('en')..useForPresentation();
      expect(await NotificationService.osText('Recovery 64 · you slept 7h 5m.'),
          'Recovery 64 · you slept 7h 5m.');
      controller!.dispose();
      controller = LocaleController.seed('ru')..useForPresentation();
      expect(await NotificationService.osText('Some unmapped reminder'),
          'Some unmapped reminder');
    });

    // Headless entries (background sync, BGTask) never build the app root, so
    // no controller is bound there. The saved setting must still win over the
    // phone's language.
    test('background: explicit english beats a russian phone', () async {
      SharedPreferences.setMockInitialValues({'locale_override': 'en'});
      binding.platformDispatcher.localesTestValue = const [Locale('ru')];
      expect(await NotificationService.osText('Low battery'), 'Low battery');
    });

    test('background: explicit russian beats an english phone', () async {
      SharedPreferences.setMockInitialValues({'locale_override': 'ru'});
      binding.platformDispatcher.localesTestValue = const [Locale('en')];
      expect(await NotificationService.osText('Low battery'), 'Низкий заряд');
    });

    test('background: no saved setting follows the phone', () async {
      binding.platformDispatcher.localesTestValue = const [Locale('ru')];
      expect(await NotificationService.osText('Low battery'), 'Низкий заряд');
    });

    test('background: an unsupported saved code falls back to the phone',
        () async {
      SharedPreferences.setMockInitialValues({'locale_override': 'xx'});
      binding.platformDispatcher.localesTestValue = const [Locale('ru')];
      expect(await NotificationService.osText('Low battery'), 'Низкий заряд');
    });
  });
}
