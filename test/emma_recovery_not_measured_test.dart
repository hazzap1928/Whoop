// EmmaFit Recovery detail: a reading the band could not take says "Not
// measured" once, as the row's value, and not again as its verdict.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/screens/emma_detail.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

void main() {
  testWidgets('Not measured appears once in a driver row', (t) async {
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.dark),
      home: const Scaffold(
        body: RecoveryDriverRow(
          first: true,
          name: 'Skin temperature',
          value: 'Not measured',
          unit: null,
          strip: null,
          usual: 'Compared with your usual nights',
          effect: '',
          effectColor: Color(0xFF888888),
          dotColor: Color(0xFF888888),
        ),
      ),
    ));
    expect(find.text('Not measured'), findsOneWidget);
    expect(find.text('Compared with your usual nights'), findsOneWidget);
  });
}
