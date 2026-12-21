// v24_skin_temp.dart — the skin-temperature field of a WHOOP 4 v24 record.
//
// PURE Dart, no imports beyond typed_data. The field map and the structural
// checks are OpenStrap protocol's (`parseV24Status`, lib/src/v24_status.dart,
// OpenStrap/protocol, AGPL-3.0, the same licence as this app). Only the one
// field this app reads is ported here, so the protocol pin does not have to
// move across dozens of unrelated commits for it.
//
// Offsets are INNER (packet type 0x2f at inner[0]).

import 'dart:typed_data';

/// The u16 (little-endian) at inner[72] of a WHOOP 4 v24 historical record:
/// the band's skin temperature, read as tenths of a degree Celsius (see
/// [kGen4SkinTempCountsPerC]). Nobody has checked it against a thermometer.
///
/// Null unless the record is exactly a v24 record with its tail intact:
/// 96 bytes, type 0x2f, version 24, and the three optical control words that
/// follow the field carrying their own slot index (0, 1, 2) in the low four
/// bits of inner[74], inner[76] and inner[78]. A v12 or v25 record, a short
/// one, or one whose tail is laid out differently has NO temperature. It is
/// never filled from the u16 at inner[68] (`R24.skinTempRaw`), which is not a
/// temperature.
int? v24SkinTempCand(Uint8List inner) {
  if (inner.length != 96 || inner[0] != 0x2f || inner[1] != 24) return null;
  for (var i = 0; i < 3; i++) {
    if ((inner[74 + 2 * i] & 0x0f) != i) return null;
  }
  return inner[72] | (inner[73] << 8);
}

/// WHOOP 4: stored counts per degree Celsius (`skin_temp_cand`, and the
/// nightly `skin_temp_adc` built from it). 340 is 34.0 °C.
const double kGen4SkinTempCountsPerC = 10;

/// WHOOP 5 and the rings store hundredths of a degree. 3400 is 34.0 °C.
const double kCentiCSkinTempCountsPerC = 100;

/// How many stored skin-temperature counts make one degree Celsius for a
/// day of [deviceFamily]. The ONE place the scale is named: every °C figure
/// divides by this, so nothing can be ten times out. Null for a day no
/// single device is stamped on: its scale is unknown, so it has no °C figure.
double? skinTempCountsPerC(String? deviceFamily) => switch (deviceFamily) {
      null => null,
      'gen4' => kGen4SkinTempCountsPerC,
      _ => kCentiCSkinTempCountsPerC,
    };

/// A nightly skin temperature outside this range (°C) is not a wrist asleep
/// (the band on a table, on a charger): the night is treated as not measured.
const double kSkinTempNightMinC = 25;
const double kSkinTempNightMaxC = 42;
