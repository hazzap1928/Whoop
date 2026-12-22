// backup_consent_screen.dart — the one-time "Back up to the real Harry?"
// question. ("Harry" alone is the AI coach now, so the person who runs the
// backup is always "the real Harry". Wording only: who is asked, and when,
// is unchanged.)
//
// Shown once the main app is reached with a band paired, never before.
// Nothing is sent until she taps "Yes, back up". "Not now" is asked again
// once, three days later, then never; the switch in Settings stays available
// either way. The rule itself is [shouldAskBackupConsent].

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import '../ui2/ui2.dart';
import 'backup_service.dart';

class BackupConsentCopy {
  static const title = 'Back up to the real Harry?';
  static const body =
      "EmmaFit can send a copy of your band data to the real Harry's "
      'private database, so nothing is lost if your phone is, and he can '
      'spot problems with the app.';
  static const sentHead = "What's sent";
  static const sent =
      'Heart rate (one reading a minute), your daily scores, sleep and '
      'workout summaries, and app info like version and battery.';
  static const neverHead = 'Never sent';
  static const never =
      'Your name, location, journal, food, medication or cycle tracking.';
  static const foot =
      'Only the real Harry can see it. You can turn this off any time in '
      'Settings.';
  static const yes = 'Yes, back up';
  static const notNow = 'Not now';
}

bool _asking = false;

/// Shows the question if it is due. Safe to call often; returns at once when
/// it is not.
Future<void> maybeAskBackupConsent(BuildContext c) async {
  final svc = BackupService.instance;
  if (_asking ||
      !svc.shouldAskConsent(paired: c.read<AppState>().isPaired) ||
      !(ModalRoute.of(c)?.isCurrent ?? true)) {
    return;
  }
  _asking = true;
  try {
    final yes = await Navigator.of(c).push<bool>(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => const BackupConsentScreen(),
    ));
    // Swiping the screen away is "Not now".
    svc.answerConsent(yes ?? false);
  } finally {
    _asking = false;
  }
}

class BackupConsentScreen extends StatelessWidget {
  const BackupConsentScreen({super.key});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    Widget block(String head, String text) => Container(
          width: double.infinity,
          padding: const EdgeInsets.all(S.x4),
          decoration: BoxDecoration(color: p.card, borderRadius: R.rLg),
          foregroundDecoration: p.cardEdge(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(head, style: F.head.copyWith(color: p.ink)),
              const SizedBox(height: S.x1),
              Text(text, style: F.body.copyWith(color: p.ink2)),
            ],
          ),
        );
    return Scaffold(
      backgroundColor: p.page,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(S.x4, S.x8, S.x4, S.x4),
                children: [
                  Text(BackupConsentCopy.title,
                      style: F.t1.copyWith(color: p.ink)),
                  const SizedBox(height: S.x3),
                  Text(BackupConsentCopy.body,
                      style: F.body.copyWith(color: p.ink2)),
                  const SizedBox(height: S.x6),
                  block(BackupConsentCopy.sentHead, BackupConsentCopy.sent),
                  const SizedBox(height: S.x3),
                  block(BackupConsentCopy.neverHead, BackupConsentCopy.never),
                  const SizedBox(height: S.x4),
                  Text(BackupConsentCopy.foot,
                      style: F.cap.copyWith(color: p.ink3)),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(S.x4, S.x2, S.x4, S.x4),
              child: Column(
                children: [
                  BigButton(BackupConsentCopy.yes,
                      color: C.accent,
                      onTap: () => Navigator.of(c).pop(true)),
                  const SizedBox(height: S.x2),
                  BigButton(BackupConsentCopy.notNow,
                      color: C.accent,
                      soft: true,
                      onTap: () => Navigator.of(c).pop(false)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
