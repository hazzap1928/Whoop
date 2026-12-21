// v144: going back to sleep after a morning wake keeps the night open, so a
// night can GROW after it was first saved and announced.
//
// A morning as the app sees it: Emma wakes at 05:00 and is up. The first
// passes cut the night there, bank it and announce it. She is asleep again
// from 07:00; half an hour later a pass sees the return, and the night runs
// on to her real get-up at 08:30. That longer night must replace the banked
// one, a later pass that sees less must not shrink it back, and the growth
// must not announce itself a second time.

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:openstrap_edge/compute/derivation_engine.dart';
import 'package:openstrap_edge/compute/derive_prepare.dart';
import 'package:openstrap_edge/data/day_label.dart';
import 'package:openstrap_edge/notify/notification_center.dart';
import 'package:openstrap_edge/notify/notification_event.dart';
import 'package:openstrap_edge/notify/notification_ids.dart';
import 'package:openstrap_edge/notify/tap_router.dart' show kRouteRecovery;

/// 23:00 the evening before, as an arbitrary epoch second.
const int _onset = 1800000000;
const int _fiveAm = _onset + 6 * 3600;
const int _halfEight = _onset + 9 * 3600 + 30 * 60;

/// The detected (untrimmed) end both passes chain to: still until 09:15.
const int _detectedEnd = _onset + 10 * 3600 + 15 * 60;

SleepSessionCandidate _night({
  required int offset,
  required int tstSec,
  int? resumed,
  int onset = _onset,
}) =>
    SleepSessionCandidate(
      dayId: todayLabel(),
      confidence: 0.8,
      flags: const [],
      sleepJson: {
        'tst_sec': tstSec,
        if (offset < _detectedEnd) 'morning_wake_trim_sec': _detectedEnd - offset,
        'morning_wake_resumed': ?resumed,
      },
      hypnoStages: const [],
      sleepOnsetSec: onset,
      sleepOffsetSec: offset,
    );

/// Cut at the 05:00 wake: 6 h in bed, 5 h 40 min asleep.
final _cutAtFive = _night(offset: _fiveAm, tstSec: 340 * 60);

/// Kept open by the return: ends 08:30, the 90 minutes from 07:00 added and
/// the two hours awake counted as wake.
final _wentBack = _night(offset: _halfEight, tstSec: 430 * 60, resumed: 1);

NotificationEvent _recoveryReady(String body) => NotificationEvent(
      dedupeKey: '${todayLabel()}:recovery_ready',
      category: NotifCategory.recovery,
      priority: NotifPriority.normal,
      title: 'Your recovery is in',
      body: body,
      date: todayLabel(),
      route: kRouteRecovery,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('a night that grows because she went back to sleep', () {
    test('replaces the shorter banked night', () {
      expect(DerivationEngine.isRicherSleep(_cutAtFive, _wentBack), isFalse);
      expect(DerivationEngine.keepsBankedNight(_cutAtFive, _wentBack), isFalse);
    });

    test('keeps growing while she sleeps on', () {
      // 07:30: the return has just been seen, the night ends at the data edge.
      final justSeen =
          _night(offset: _fiveAm + 150 * 60, tstSec: 370 * 60, resumed: 1);
      expect(DerivationEngine.keepsBankedNight(_cutAtFive, justSeen), isFalse);
      expect(DerivationEngine.keepsBankedNight(justSeen, _wentBack), isFalse);
    });

    test('is not shrunk back by a later pass that cuts at 05:00 again', () {
      // Same onset, a morning-wake trim that covers the banked end, and a
      // sleep loss no larger than the window removed: everything the v143
      // "corrected wake" exception asks for. It must not apply here.
      expect(DerivationEngine.isRicherSleep(_wentBack, _cutAtFive), isTrue);
      expect(DerivationEngine.keepsBankedNight(_wentBack, _cutAtFive), isTrue);
    });

    test('a corrected wake still replaces a night that was never kept open',
        () {
      // v143 behaviour, unchanged: the banked night ran to 08:30 on stillness
      // alone, and a later pass places the wake at 05:00.
      final chained = _night(offset: _halfEight, tstSec: 430 * 60);
      expect(DerivationEngine.isRicherSleep(chained, _cutAtFive), isFalse);
    });

    test('a later wake in the same kept-open night can still be corrected',
        () {
      // Both passes saw her go back to sleep; the fresh one ends the night at
      // a second wake at 08:00 that the banked one had not yet confirmed.
      final secondWake =
          _night(offset: _halfEight - 30 * 60, tstSec: 405 * 60, resumed: 1);
      expect(DerivationEngine.isRicherSleep(_wentBack, secondWake), isFalse);
    });
  });

  group('the morning notification', () {
    final original = NotificationCenter.instance.presentSink;
    tearDown(() => NotificationCenter.instance.presentSink = original);
    setUp(() => NotificationIds.instance.resetForTest());

    test('fires for the first cut and not again when the night grows',
        () async {
      SharedPreferences.setMockInitialValues({'notif_quiet_enabled': false});
      final shown = <String>[];
      NotificationCenter.instance.presentSink =
          (NotificationEvent e, {bool allowPermissionPrompt = true}) async {
        shown.add(e.body);
        return true;
      };
      const guard = 'last_recovery_notif_day';

      // The night cut at 05:00 has settled: announced once.
      expect(
        await NotificationCenter.instance.emitOncePerDay(
          prefsKey: guard,
          dayId: todayLabel(),
          e: _recoveryReady('Recovery 61 · you slept 5h 40m.'),
        ),
        isTrue,
      );

      // The night grew. It is the same day (the owning day is decided on the
      // untrimmed end, which did not move), so the derive pass that lands the
      // longer night asks again and is refused.
      expect(_wentBack.dayId, _cutAtFive.dayId);
      expect(
        await NotificationCenter.instance.emitOncePerDay(
          prefsKey: guard,
          dayId: todayLabel(),
          e: _recoveryReady('Recovery 68 · you slept 7h 10m.'),
        ),
        isFalse,
      );
      expect(shown, ['Recovery 61 · you slept 5h 40m.']);
    });
  });
}
