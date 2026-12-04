// Snag H1: Today's one sync status is a slim strip opened by the wearer's own
// pull to refresh. The "Crunching last night's numbers" card and the "Synced
// through" line came and went on their own and pushed the rings around.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:openstrap_edge/ui2/screens/screens.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

Widget _host(Widget child) => MaterialApp(
      theme: buildTheme(Brightness.light),
      home: Scaffold(body: child),
    );

void main() {
  testWidgets('caught up: cloud, wording, time and a tick', (t) async {
    await t.pumpWidget(_host(const SyncStrip(
      state: SyncStripState.caughtUp,
      syncedTo: 'Synced to 21:33',
      hasData: true,
    )));
    expect(find.text('Data caught up'), findsOneWidget);
    expect(find.text('Synced to 21:33'), findsOneWidget);
    expect(find.byIcon(LucideIcons.cloud), findsOneWidget);
    expect(find.byIcon(LucideIcons.check), findsOneWidget);
  });

  testWidgets('syncing: a spinner and no tick', (t) async {
    await t.pumpWidget(_host(const SyncStrip(
      state: SyncStripState.syncing,
      syncedTo: 'Synced to 21:33',
      hasData: true,
    )));
    expect(find.text('Syncing…'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byIcon(LucideIcons.check), findsNothing);
  });

  testWidgets('band not reached: says so, keeps the old time, no tick',
      (t) async {
    await t.pumpWidget(_host(const SyncStrip(
      state: SyncStripState.notReached,
      syncedTo: 'Synced to 21:33',
      hasData: true,
    )));
    expect(find.text('Band not reached'), findsOneWidget);
    expect(find.text('Synced to 21:33'), findsOneWidget);
    expect(find.byIcon(LucideIcons.cloudOff), findsOneWidget);
    expect(find.byIcon(LucideIcons.check), findsNothing);
  });

  testWidgets('no data yet: no tick even when the sync came back', (t) async {
    await t.pumpWidget(_host(const SyncStrip(
      state: SyncStripState.caughtUp,
      syncedTo: 'No band data yet',
      hasData: false,
    )));
    expect(find.byIcon(LucideIcons.check), findsNothing);
  });

  test('Today with scores on it draws no sync or derive card', () {
    // The scored page is the ListView padded with `_todayPad`. Nothing in it
    // may depend on the sync/derive phase, or the page moves on its own.
    final src = File('lib/ui2/screens/home_screen.dart').readAsStringSync();
    final start = src.indexOf('ListView(padding: _todayPad');
    final end = src.indexOf('Widget _refreshable(');
    expect(start, greaterThan(0));
    expect(end, greaterThan(start));
    final scored = src.substring(start, end);
    expect(scored.contains('_phaseStatusCard('), isFalse);
    expect(src.contains('syncedThroughLine'), isFalse);
  });
}
