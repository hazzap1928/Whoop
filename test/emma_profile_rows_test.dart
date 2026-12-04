// EmmaFit Profile rows: every value ends at the same right-hand line whether
// or not the row has a chevron, the chevron sits at the row's right edge, and
// the sleep need is written the way the rest of the app writes a duration.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:openstrap_edge/ui2/profile/profile.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

void main() {
  test('sleep need reads like the Sleep tab', () {
    expect(hoursMinutes(515), '8h 35m');
    expect(hoursMinutes(485), '8h 05m');
    expect(hoursMinutes(45), '45m');
  });

  testWidgets('values line up and chevrons sit at the right edge', (t) async {
    t.view.physicalSize = const Size(390, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.dark),
      home: Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(children: [
            ProfileRow('Daily steps', value: '10,000', onTap: () {}),
            const ProfileRow('Sleep need', value: '8h 35m'),
          ]),
        ),
      ),
    ));
    final withChevron = t.getRect(find.text('10,000'));
    final without = t.getRect(find.text('8h 35m'));
    expect(without.right, withChevron.right);
    final chevron = t.getRect(find.byIcon(LucideIcons.chevronRight));
    final row = t.getRect(find.byType(ProfileRow).first);
    expect(chevron.right, row.right);
    expect(withChevron.right, lessThan(chevron.left));
  });
}
