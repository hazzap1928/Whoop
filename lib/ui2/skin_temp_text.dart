// skin_temp_text.dart — every word and number the app prints about skin
// temperature, in one place, so Health vitals, the Today Health monitor, the
// recovery breakdown and the Sleep screen cannot disagree.
//
// PURE: no widgets, no repository. The values arrive already in °C (the
// pipeline divides the stored counts by the device's scale, see
// data/v24_skin_temp.dart); this file only converts to the user's unit and
// chooses the wording.

import '../compute/onehz_pipeline.dart'
    show kGen4SkinTempDevMinNights, kSkinTempDevSettledNights;
import '../l10n/decimal_text.dart';
import '../state/units_controller.dart';
import 'trend.dart' show Side, UsualRange;

/// Nights the usual range looks back over (the pipeline's baseline window).
const int kSkinTempUsualWindow = 28;

/// The narrowest the usual range is drawn, as °C either side of her usual
/// night. Three or four nights that happen to agree to a tenth of a degree
/// would otherwise make the next ordinary night read "Above usual".
const double kSkinTempUsualMinHalfC = 0.3;

/// A night's skin temperature as the read seam serves it (`skin_temp` block,
/// WHOOP 4). Null when the block carries no °C reading.
class SkinTempNight {
  /// The night in °C: the mean of its settled part.
  final double tempC;

  /// °C above (+) or below (−) her usual, or null before there are
  /// [kGen4SkinTempDevMinNights] prior good nights.
  final double? devC;

  /// Prior good nights the comparison had to go on.
  final int priorN;

  const SkinTempNight(this.tempC, {this.devC, this.priorN = 0});

  static SkinTempNight? of(Object? block) {
    if (block is! Map) return null;
    final t = (block['temp_c'] as num?)?.toDouble();
    if (t == null) return null;
    return SkinTempNight(
      t,
      devC: (block['dev_c'] as num?)?.toDouble(),
      priorN: (block['prior_n'] as num?)?.toInt() ?? 0,
    );
  }

  /// Compared with fewer than [kSkinTempDevSettledNights] nights.
  bool get early => devC != null && priorN < kSkinTempDevSettledNights;

  /// Nights still needed before there is a usual to compare with (0 = none).
  int get nightsNeeded =>
      devC != null || priorN >= kGen4SkinTempDevMinNights
          ? 0
          : kGen4SkinTempDevMinNights - priorN;
}

/// "°C" or "°F".
String skinTempUnit(UnitsController? u) => u?.tempUnit ?? '°C';

/// A temperature in the user's unit, one decimal, no unit: "34.1".
String skinTempNumber(double celsius, UnitsController? u) =>
    displayFixed(u?.tempValue(celsius) ?? celsius, 1);

/// "34.1 °C".
String skinTempText(double celsius, UnitsController? u) =>
    '${skinTempNumber(celsius, u)} ${skinTempUnit(u)}';

/// A DIFFERENCE in the user's unit, signed, one decimal, no unit: "+0.3".
/// A difference that rounds to nothing prints "+0.0", never "−0.0".
String skinTempDeltaNumber(double celsiusDelta, UnitsController? u) {
  final d = u?.tempDeltaValue(celsiusDelta) ?? celsiusDelta;
  final zero = (d.abs() * 10).round() == 0;
  return '${d < 0 && !zero ? '−' : '+'}${displayFixed(d.abs(), 1)}';
}

/// "+0.3 °C".
String skinTempDeltaText(double celsiusDelta, UnitsController? u) =>
    '${skinTempDeltaNumber(celsiusDelta, u)} ${skinTempUnit(u)}';

/// "33.8–34.4 °C".
String skinTempRangeText(double loC, double hiC, UnitsController? u) =>
    '${skinTempNumber(loC, u)}–${skinTempNumber(hiC, u)} ${skinTempUnit(u)}';

/// "3 more nights to compare with your usual" / "1 more night …".
String skinTempNightsNeededText(int n) =>
    '$n more night${n == 1 ? '' : 's'} to compare with your usual';

const String kSkinTempEarly = 'Early estimate';

/// The line under a night's temperature: how it compares with her usual.
///
///   0-2 prior nights   "3 more nights to compare with your usual" (2, 1)
///   3-13 prior nights  "+0.3 °C vs your usual · early estimate"
///   14 or more         "+0.3 °C vs your usual"
///
/// Empty when there are enough nights but no comparison could be made.
String skinTempCompareText(SkinTempNight n, UnitsController? u) {
  final d = n.devC;
  if (d == null) {
    final need = n.nightsNeeded;
    return need > 0 ? skinTempNightsNeededText(need) : '';
  }
  return '${skinTempDeltaText(d, u)} vs your usual'
      '${n.early ? ' · early estimate' : ''}';
}

/// Her usual range in °C from the stored nightly values, oldest first, the
/// newest being the night under judgement: the median of up to
/// [kSkinTempUsualWindow] nights before it, ± 1.253 × their mean absolute
/// deviation (the convention every other usual range in the app uses), never
/// narrower than ± [kSkinTempUsualMinHalfC]. Null under
/// [kGen4SkinTempDevMinNights] prior nights.
UsualRange? skinTempUsualRange(List<double> nightsC) {
  if (nightsC.length < 2) return null;
  final end = nightsC.length - 1;
  final start = end - kSkinTempUsualWindow < 0 ? 0 : end - kSkinTempUsualWindow;
  final v = [
    for (final x in nightsC.sublist(start, end))
      if (x.isFinite) x,
  ]..sort();
  if (v.length < kGen4SkinTempDevMinNights) return null;
  final med = v.length.isOdd
      ? v[v.length ~/ 2]
      : (v[v.length ~/ 2 - 1] + v[v.length ~/ 2]) / 2;
  final mad = v.fold<double>(0, (a, x) => a + (x - med).abs()) / v.length;
  final half =
      1.253 * mad < kSkinTempUsualMinHalfC ? kSkinTempUsualMinHalfC : 1.253 * mad;
  return UsualRange(med - half, med + half, centre: med);
}

/// Skin temperature in plain words, judged against the usual range the dot
/// uses: inside it is "Normal"; outside it, "Slightly above/below usual"
/// within half a range-width of the edge, else "Above/Below usual".
String skinTempWords(double x, UsualRange b) {
  final side = b.side(x);
  if (side == Side.inside) return 'Normal';
  final half = (b.hi - b.lo) / 2;
  final past = side == Side.above ? x - b.hi : b.lo - x;
  final dir = side == Side.above ? 'above' : 'below';
  return past <= half
      ? 'Slightly $dir usual'
      : '${dir[0].toUpperCase()}${dir.substring(1)} usual';
}

/// The plain-English explanation shown wherever the figure is explained.
const String kSkinTempExplainer =
    'Measured at your wrist while you sleep. Wrist skin is usually cooler '
    'than your core temperature, so this isn\'t a fever reading. The change '
    'from your usual matters more than the exact number.';
