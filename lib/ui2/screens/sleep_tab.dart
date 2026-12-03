// The Sleep tab.
//
// The Sleep screen itself (06-Sleep): the night stepper, time asleep against
// her need, the hypnogram, quality, Tonight (bedtime and the band alarm) and
// the last seven nights, then corrections, naps and the overnight signals.
// Under the night: her sleep plan (newest night only), the alarm and Body
// clock doors (the alarm guide walks this one), and help.

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';

import '../../l10n/app_localizations.dart';
import '../../state/app_state.dart';
import '../profile/alarm.dart';
import '../ui2.dart';
import '../guides/help_entry.dart';
import 'circadian_detail.dart';
import 'metric_detail.dart' show detailLinkRow;
import 'sleep_detail.dart';
import 'wellness_screen.dart';

class SleepTab extends StatelessWidget {
  const SleepTab({super.key});

  @override
  Widget build(BuildContext c) {
    final l = AppLocalizations.of(c);
    return SleepDetail(
      embedded: true,
      todayFooter: [
        Section(
          l?.sleepTabPlanTitle ?? 'Your sleep plan',
          const WellnessScreen(sleepPlanOnly: true),
        ),
      ],
      footer: [
        Section(
          l?.sleepTabMoreTitle ?? 'Alarm and body clock',
          Column(children: [
            // The alarm buzzes the band; without one it has nothing to arm.
            if (_hasBand(c)) ...[
            detailLinkRow(
                c,
                LucideIcons.alarmClock,
                l?.settingsAlarmRowTitle ?? 'Alarm',
                l?.settingsAlarmRowSub ??
                    'Buzzes on your wrist, on the band’s own clock',
                () => Navigator.of(c).push(MaterialPageRoute<void>(
                    builder: (_) => const AlarmScreen()))),
            const SizedBox(height: S.x3),
            ],
            detailLinkRow(
                c,
                LucideIcons.sunMoon,
                l?.healthBodyClockTitle ?? 'Body clock',
                l?.healthChronotypeJetlagRegularity ??
                    'Natural bedtime, weekend shift and schedule consistency',
                () => Navigator.of(c).push(MaterialPageRoute<void>(
                    builder: (_) => const CircadianDetail()))),
          ]),
        ),
        const HelpEntry(topic: GuideTopic.sleep),
      ],
    );
  }
}

/// A band is paired, or there is no AppState above (gallery, goldens: as
/// before). Selected, so pairing or forgetting a band redraws the tab.
bool _hasBand(BuildContext c) {
  try {
    return c.select<AppState, bool>((a) => a.isPaired);
  } catch (_) {
    return true;
  }
}
