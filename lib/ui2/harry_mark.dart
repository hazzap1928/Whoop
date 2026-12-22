// harry_mark.dart — Harry's mark: a blue H in a blue ring on a dark circle.
//
// Drawn, not an image file, so it is sharp at any size. The same mark is the
// Settings row's icon and (stage 4) the round button on Today. Blue is for
// this mark and small accents only; buttons stay EmmaFit pink.

import 'package:flutter/widgets.dart';

import 'skeleton/guide_plot.dart';
import 'theme.dart';

class HarryMark extends StatelessWidget {
  /// Width and height, in points.
  final double size;
  const HarryMark({super.key, this.size = 40});

  @override
  Widget build(BuildContext c) => ExcludeSemantics(
        child: CustomPaint(size: Size.square(size), painter: _HarryPainter()),
      );
}

// The mock-up's drawing, on its 40-unit square. A logo with none of her data
// in it, so a guide's placeholder leaves it as it is.
class _HarryPainter extends CustomPainter implements GuideDecoration {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.shortestSide / 40);
    const centre = Offset(20, 20);
    canvas.drawCircle(centre, 18.5, Paint()..color = C.harryWell);
    final line = Paint()
      ..color = C.harry
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(centre, 17.5, line..strokeWidth = 2);
    line.strokeWidth = 3.6;
    canvas
      ..drawLine(const Offset(14.5, 12), const Offset(14.5, 28), line)
      ..drawLine(const Offset(25.5, 12), const Offset(25.5, 28), line)
      ..drawLine(const Offset(14.5, 20), const Offset(25.5, 20), line);
  }

  @override
  bool shouldRepaint(_HarryPainter old) => false;
}
