// The top-inset floor (lib/app.dart): an impossible figure from the engine is
// replaced, a believable one passes through.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/app.dart';

void main() {
  const upright = Size(440, 956);
  MediaQueryData mq(double top, [Size size = upright]) => MediaQueryData(
        size: size,
        padding: EdgeInsets.only(top: top, bottom: 34),
        viewPadding: EdgeInsets.only(top: top, bottom: 34),
      );

  test('an iPhone reporting no top inset gets the island inset', () {
    final out = withSafeTopFloor(mq(0), TargetPlatform.iOS);
    expect(out.padding.top, kIslandTopInset);
    expect(out.viewPadding.top, kIslandTopInset);
    expect(out.padding.bottom, 34);
  });

  test('a believable inset is left alone', () {
    for (final top in [20.0, 47.0, 59.0, 62.0]) {
      final m = mq(top);
      expect(identical(withSafeTopFloor(m, TargetPlatform.iOS), m), isTrue);
    }
  });

  test('landscape, Android and an unsized view are left alone', () {
    final wide = mq(0, const Size(956, 440));
    expect(identical(withSafeTopFloor(wide, TargetPlatform.iOS), wide), isTrue);
    final droid = mq(0);
    expect(
        identical(withSafeTopFloor(droid, TargetPlatform.android), droid), isTrue);
    final empty = mq(0, Size.zero);
    expect(identical(withSafeTopFloor(empty, TargetPlatform.iOS), empty), isTrue);
  });
}
