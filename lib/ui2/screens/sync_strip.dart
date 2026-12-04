import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../l10n/app_localizations.dart';
import '../ui2.dart';

/// Where a pull-to-sync stands, for [SyncStrip].
enum SyncStripState {
  /// The band is being asked for its data, or data is still arriving.
  syncing,

  /// The sync came back and nothing more is arriving.
  caughtUp,

  /// The pull ended without the band answering (out of range, Bluetooth off,
  /// or it timed out). The time on the right is then how far the data we
  /// already hold reaches, with no tick.
  notReached,
}

/// Today's one sync status: a slim single line that is only on screen while
/// the page has been pulled down to refresh (snag H1).
///
/// It replaces the "Crunching last night's numbers" card and the "Synced
/// through" line, both of which came and went on their own as the band
/// synced and pushed the rings up and down the page. This one is opened by
/// the wearer's own pull and by nothing else, so Today never moves by itself.
class SyncStrip extends StatelessWidget {
  static const stripKey = ValueKey('today-sync-strip');

  final SyncStripState state;

  /// "Synced to 21:33" (or "No band data yet"), already worded.
  final String syncedTo;

  /// Whether [syncedTo] names a real time. No tick without one.
  final bool hasData;

  const SyncStrip({
    super.key = stripKey,
    required this.state,
    required this.syncedTo,
    required this.hasData,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final label = switch (state) {
      SyncStripState.syncing => l?.homeSyncStripSyncing ?? 'Syncing…',
      SyncStripState.caughtUp => l?.homeSyncStripCaughtUp ?? 'Data caught up',
      SyncStripState.notReached =>
        l?.homeSyncStripNotReached ?? 'Band not reached',
    };
    final caughtUp = state == SyncStripState.caughtUp;
    return Surface(
      elevation: 0,
      color: p.card2,
      pad: const EdgeInsets.symmetric(horizontal: S.x4, vertical: S.x3),
      semanticLabel: '$label. $syncedTo',
      child: Row(
        children: [
          if (state == SyncStripState.syncing)
            SizedBox(
              width: 16,
              height: 16,
              child:
                  CircularProgressIndicator(strokeWidth: 2, color: p.ink3),
            )
          else
            Icon(
              state == SyncStripState.notReached
                  ? LucideIcons.cloudOff
                  : LucideIcons.cloud,
              size: 16,
              color: p.ink3,
            ),
          const SizedBox(width: S.x2),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: F.cap.copyWith(
                color: p.ink2,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: S.x2),
          Flexible(
            child: Text(
              syncedTo,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.end,
              style: F.cap.copyWith(color: p.ink3),
            ),
          ),
          if (caughtUp && hasData) ...[
            const SizedBox(width: S.x1),
            Icon(LucideIcons.check, size: 15, color: p.on(C.recovery)),
          ],
        ],
      ),
    );
  }
}
