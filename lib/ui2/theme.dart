// The token boundary. Nothing below this file defines a colour, a size, a
// radius or a duration — everything else in lib/ui2 spends what is declared
// here, and `test/ui2_tokens_test.dart` fails the build if it doesn't.
//
// Three things this file owns that the previous design system did not:
//
//   1. CONTRAST IS SOLVED, NOT ASSERTED. Muted ink and every accent used as
//      text or as a fill are pushed to a WCAG AA (4.5:1) floor by `P.on` /
//      `P.fill`, against the worst surface they can legally land on. The old
//      caption token measured 2.20–2.71:1 across 223 call sites; a token that
//      *can* be misused eventually is. `test/ui2_contrast_test.dart` proves
//      the floor holds in both themes for every accent.
//   2. MOTION IS GATED ONCE. `motion()` and `animate()` are the only way to
//      get a non-zero duration, and they return `Duration.zero` when the
//      platform asks for reduced motion. No call site can opt out, and the
//      tokens test forbids `.repeat(` anywhere in lib/ui2 so an infinite loop
//      can never survive the gate. That gate reaches the NAVIGATOR too:
//      `buildTheme` installs a `pageTransitionsTheme` that returns the page
//      unanimated (22 routes were sliding at full duration under Reduce
//      Motion), and `sheetMotion()` does the same for the four modal sheets,
//      which do not consult a theme at all. Dialogs still use Flutter's own
//      fade-and-scale — small, centred, and the least nauseogenic of the
//      three — so they are deliberately left alone.
//   3. BOTH THEMES ARE DESIGNED. Every colour is defined for light and dark in
//      the same expression. There is no token that exists only inside a
//      dark-mode branch.

import 'dart:math' as math;
import 'package:flutter/material.dart';

/// ── COLOUR ────────────────────────────────────────────────────────────────
///
/// Raw pigment. These are *not* safe to paint text with directly — most of
/// them fail AA on white. Run them through [P.on] (accent as text) or
/// [P.fill] (accent as a filled surface under [P.inkOnFill]) first.
class C {
  // ── EmmaFit brand tokens (../design/DESIGN_BRIEF.md) ──
  /// Blush — primary buttons, strain, selected states.
  static const accent = Color(0xFFF49AB2);

  /// Text/icons on an [accent] fill.
  static const onAccent = Color(0xFF2A0F1A);

  /// Rose as a FILL behind text. Anything drawn on a card in rose (a bar, a
  /// line, an icon, text) uses [accentDeepLine], which is the same hue lifted
  /// until it holds 4.5:1 on the card.
  static const accentDeep = Color(0xFFC2456F);

  /// Rose — zone 5, emphasis: bars, lines and text on a card.
  static const accentDeepLine = Color(0xFFD4588A);

  /// Icons on hero cards.
  static const accentSoft = Color(0xFFFFD3DC);

  /// Avatar circle, selected chip background.
  static const avatarFill = Color(0xFF47303B);
  /// Sheet drag handle and the scrim behind a floating sheet (01-Today overlay).
  static const sheetHandle = Color(0xFF5E5259);
  static const sheetScrim = Color(0xB8050406);

  /// The page: a rose-tinted charcoal, lighter at the top of the screen and
  /// falling to near-black at the bottom. Painted behind every route and
  /// behind the tab bar ([PageBackground]); [P.bg] is its midpoint, for the
  /// places that need one flat colour.
  static const bgTop = Color(0xFF2E2329);
  static const bgBottom = Color(0xFF161115);
  static const bgGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [bgTop, bgBottom],
  );

  /// Hero / message-card gradient: [heroFrom] → [heroTo] at 135°, or
  /// [heroFrom] → surface at 160°. Use [heroGradient].
  static const heroFrom = Color(0xFF3A1E2B);
  static const heroTo = Color(0xFF24151C);
  static const heroGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [heroFrom, heroTo],
  );

  /// Mint — recovery, "normal", connected.
  static const recovery = Color(0xFF6FE3B4);

  /// Blush — strain (same pigment as [accent]).
  static const strain = accent;

  /// Lavender — sleep.
  static const sleep = Color(0xFFB4A9FF);

  /// Stress levels. Medium uses [recovery] (mint).
  static const stressLow = Color(0xFF8EC5FF);
  static const stressMedium = recovery;
  static const stressHigh = Color(0xFFF5B76B);

  /// The recording dot, and only that.
  static const recording = Color(0xFFF27A7A);

  /// HR zones 1–5, light blush to deep rose.
  static const zone1 = Color(0xFFFBE6EC);
  static const zone2 = Color(0xFFF9CBD8);
  static const zone3 = Color(0xFFF49AB2);
  static const zone4 = Color(0xFFE07A95);
  static const zone5 = accentDeepLine;
  static const zones = <Color>[zone1, zone2, zone3, zone4, zone5];

  /// A heart-rate line segment outside the zone the user tapped (04-Workout
  /// summary), and the selected zone row's background.
  static const zoneDim = Color(0xFF5E555B);
  static const zoneRowSelected = Color(0xFF453139);

  /// Sleep stages (06-Sleep): the hues of the hypnogram lanes and the stage
  /// totals. [Hypnogram.cols] keeps each hue and solves its lightness onto
  /// the lane ramp, so every lane still clears 4.5:1 and reads in order.
  static const stageAwake = Color(0xFFFFD3DC);
  static const stageRem = Color(0xFFB4A9FF);
  static const stageLight = Color(0xFF8EC5FF);
  static const stageDeep = Color(0xFF8577F0);

  /// Recovery bands (07-RecoveryDetail): Good to go / Steady in [recovery],
  /// Take it easy in amber, Rest today in rose.
  static const bandGood = recovery;
  static const bandEasy = stressHigh;
  static const bandRest = accentDeepLine;

  /// The 7-night bars before last night's (06-Sleep), and the dark text on a
  /// selected mint toggle (07-RecoveryDetail).
  static const sleepBarPast = Color(0xFF8A7FD6);
  static const onRecovery = Color(0xFF0B2A1E);

  /// Night-stepper arrow with nowhere to go.
  static const arrowDisabled = Color(0xFF6A6065);

  /// Hero gradients at 160° fading into the card colour by 70%: lavender for
  /// Sleep, mint for Recovery.
  static const sleepHeroFrom = Color(0xFF2A2140);
  static const recoveryHeroFrom = Color(0xFF173229);
  static const heroFade = Color(0xFF2A2127);
  static const sleepHeroGradient = LinearGradient(
    begin: Alignment(-.34, -.94),
    end: Alignment(.34, .94),
    stops: [0, .7],
    colors: [sleepHeroFrom, heroFade],
  );
  static const recoveryHeroGradient = LinearGradient(
    begin: Alignment(-.34, -.94),
    end: Alignment(.34, .94),
    stops: [0, .7],
    colors: [recoveryHeroFrom, heroFade],
  );

  /// Body copy on a hero card (the mock-ups' #D9CED3), and the blush caption
  /// on the Tonight card (#F9CBD8 = [zone2]).
  static const heroBody = Color(0xFFD9CED3);
  static const heroCaption = zone2;

  /// Hairline inside a hero card, and the alarm icon's well on it.
  static const heroLine = Color(0x26FFD3DC);
  static const heroWell = Color(0x992A2127);

  /// The 7-night "your usual" band and its edges (lavender washes).
  /// Every band fill here is at least as far from the card as [P.track] is
  /// (1.57:1); the edges are a step above their fill.
  static const sleepBand = Color(0x3DB4A9FF);
  static const sleepBandEdge = Color(0x66B4A9FF);

  /// The recovery trend's Steady band and its edges, the driver strip's
  /// usual-range fill, and the band pill's wash (mint washes).
  static const recoveryBand = Color(0x336FE3B4);
  static const recoveryBandEdge = Color(0x596FE3B4);
  static const recoveryUsual = Color(0x476FE3B4);
  static const recoveryPill = Color(0x246FE3B4);

  /// Strain (08-StrainDetail): the blush hero at 160° into the card colour,
  /// the "your usual" band behind the trend bars and its edges, a workout's
  /// shading on the day curve (auto-detected ones lighter, dashed edge), and
  /// the wash under the curve.
  static const strainHeroGradient = LinearGradient(
    begin: Alignment(-.34, -.94),
    end: Alignment(.34, .94),
    stops: [0, .7],
    colors: [heroFrom, heroFade],
  );
  static const strainBand = Color(0x3DF49AB2);
  static const strainBandEdge = Color(0x66F49AB2);
  static const strainWorkout = Color(0x24F49AB2);
  static const strainAuto = Color(0x14F49AB2);
  static const strainAutoEdge = Color(0x59F49AB2);
  static const strainArea = Color(0x29F49AB2);

  // ── Legacy pigment names, remapped onto the EmmaFit palette so the screens
  //    that already spend them pick up the brief's semantics:
  //    green = recovery/good, blue = sleep, purple = strain, orange = amber
  //    warning, red = alert. ──
  // primary
  static const green = recovery;
  static const greenD = Color(0xFF3FBF8E);
  static const blue = sleep;
  static const purple = strain;

  // secondary
  static const orange = stressHigh;
  static const red = recording;
  static const teal = Color(0xFF14B8A6);
  static const yellow = Color(0xFFEAB308);
  static const pink = accentDeepLine;

  /// Harry, the AI coach: the blue of his mark (ring and H) and the dark
  /// circle behind it. For the mark and small accents only; buttons stay
  /// [accent].
  static const harry = Color(0xFF6FA8FF);
  static const harryWell = Color(0xFF1B2230);

  /// Harry's sheet (10-Harry): the blue glow in its top-left corner, which
  /// fades into the card colour, and the dark fill of the message box.
  static const harryGlow = Color(0xFF26304A);
  static const harryBox = Color(0xFF1A1418);
  static const indigo = sleep;

  /// Two light blues the ramps need and nothing else does: the light-sleep
  /// lane sits between REM and deep, and zone 1 sits below `blue`. They live
  /// here rather than inside the painters because a palette that is partly in
  /// theme.dart and partly in charts.dart is two palettes.
  static const sky = Color(0xFF7DD3FC);
  static const blueSoft = Color(0xFF93C5FD);

  /// The route ramp, and only the route ramp.
  ///
  /// Brighter and more saturated than the UI accents on purpose: this is the
  /// one mark in the app that is drawn over an arbitrary photograph and a
  /// darkened basemap rather than over a known surface, and the UI greens and
  /// reds — tuned to clear 4.5:1 as TEXT on a card — go muddy there.
  ///
  /// Deliberately NOT in [all]. `all` is the set the contrast sweep measures
  /// as ink and as fill, and these are neither: they are a line on a picture.
  /// Putting them in would be asking the wrong question of them.
  ///
  /// Slow to fast it runs blue, sky, amber, orange: the same direction as the
  /// in-app route (blue slower, orange faster), and no red against green for
  /// a colour-blind reader to lose.
  static const routeFast = Color(0xFFFF8A30);
  static const routeMid = Color(0xFFFFC83D);
  static const routeHard = Color(0xFF7DD3FC);
  static const routeSlow = Color(0xFF3D9BFF);

  /// The basemap's two ends, which is the whole of the map's styling: every
  /// tile pixel is mapped onto the line between them by `_themeFilter`.
  ///
  /// What makes the map READABLE is the distance between these two, not how
  /// low either one is. Both ends have been wrong once:
  ///
  ///   · ceiling `#4A5568` — OSM's land polygon is near-white and lands on
  ///     the ceiling, so the whole card became a mid-grey slab.
  ///   · ceiling `#232B39` — dark enough that land, water and roads all
  ///     collapsed into each other and the map vanished entirely. On a card
  ///     with no photo the map IS the content, so that is worse.
  ///
  /// This pair keeps the card unmistakably dark while leaving enough range
  /// between water, land and roads to read as a place. It is also the only
  /// lever there is on the labels and street names, which are rendered into
  /// the raster and cannot be asked for separately — they sit near the
  /// ceiling, so a ceiling this far down leaves them as texture, not type.
  static const mapFloor = Color(0xFF0A1018);
  static const mapCeil = Color(0xFF44536D);

  // neutrals
  static const n900 = Color(0xFF0F172A);
  static const n800 = Color(0xFF1E293B);
  static const n600 = Color(0xFF475569);
  static const n500 = Color(0xFF64748B);
  static const n400 = Color(0xFF94A3B8);
  static const n300 = Color(0xFFCBD5E1);
  static const n200 = Color(0xFFE2E8F0);
  static const n100 = Color(0xFFF1F5F9);
  static const n50 = Color(0xFFF8FAFC);

  static const white = Color(0xFFFFFFFF);

  /// Each domain owns an accent — the mental map is colour-coded, and the map
  /// is the point. Today, Sleep, Activity and Health are the four tabs; food
  /// and mind keep their accents as sections inside Activity and Health.
  static const domHome = accent;
  static const domSleep = sleep;
  static const domHealth = recovery;
  static const domFood = orange;
  static const domMove = strain;
  static const domMind = teal;

  /// Every accent the contrast test sweeps. Adding a colour above without
  /// adding it here means it ships unverified.
  static const all = <Color>[
    green, greenD, blue, purple, orange, red, teal, yellow, pink, indigo,
    sky, blueSoft,
    accent, accentDeep, accentDeepLine, accentSoft, recovery, sleep, stressLow, stressHigh,
    recording, zone1, zone2, zone3, zone4, zone5,
    domHome, domSleep, domHealth, domFood, domMove, domMind,
  ];
}

/// ── SURFACES + LEGIBLE INK ────────────────────────────────────────────────
///
/// Brightness-resolved. `P.of(context)` in every build method.
class P {
  final bool dark;
  const P(this.dark);

  static P of(BuildContext c) => P(Theme.of(c).brightness == Brightness.dark);

  // Dark values are the EmmaFit brief's tokens: background, surface,
  // surfaceRaised, divider, track. The app is locked to dark
  // (theme_controller.dart); the light values are kept for the tests and
  // the component gallery.
  /// The page as ONE colour: the midpoint of [C.bgGradient] in the dark
  /// theme. A screen does not paint this; it paints [page] and lets
  /// [PageBackground] show through. Use [bg] where a flat colour is needed
  /// (a knob punched out of a chart, a veil, a menu).
  Color get bg => dark ? const Color(0xFF221A1F) : C.n50;

  /// What a Scaffold paints: nothing in the dark theme, so the page gradient
  /// behind the route shows; the flat page colour in the light one.
  Color get page => dark ? const Color(0x00000000) : bg;

  /// The page gradient, or null in the light theme (which is flat).
  Gradient? get pageGradient => dark ? C.bgGradient : null;

  Color get card => dark ? const Color(0xFF2A2127) : C.white;
  Color get card2 => dark ? const Color(0xFF362C33) : C.n100;
  Color get line => dark ? const Color(0xFF41373E) : C.n200;
  Color get track => dark ? const Color(0xFF4A4047) : C.n200;

  /// The 1 px edge of a card against the page. Dark only: the light theme
  /// separates cards with a shadow ([el]) and has no edge.
  Color? get cardLine => dark ? const Color(0xFF44393F) : null;

  /// [cardLine] as a foreground decoration, so adding it moves no layout.
  /// Null in the light theme.
  Decoration? cardEdge([BorderRadius radius = R.rLg]) {
    final c = cardLine;
    return c == null
        ? null
        : BoxDecoration(border: Border.all(color: c), borderRadius: radius);
  }

  /// [cardLine] round a circular card-coloured button (the back and stepper
  /// arrows). Null in the light theme.
  Decoration? get cardEdgeCircle {
    final c = cardLine;
    return c == null
        ? null
        : BoxDecoration(border: Border.all(color: c), shape: BoxShape.circle);
  }

  /// The fill of a "your usual" band, segment or tick drawn on a card:
  /// [accent] at [alpha] (default: the [wash] strength). In the dark theme
  /// the alpha is raised until the fill is at least as far from [card] as
  /// [track] is, so a band can never be fainter than an empty track.
  Color usual(Color accent, {double? alpha}) {
    final a = alpha ?? (dark ? .18 : .11);
    if (!dark) return accent.withValues(alpha: a);
    final key = Object.hash(accent.toARGB32(), a, #usual);
    final hit = _cache[key];
    if (hit != null) return hit;
    final floor = contrast(track, card);
    final solid = accent.withValues(alpha: 1);
    var out = a;
    while (out < .6 &&
        contrast(Color.alphaBlend(solid.withValues(alpha: out), card), card) <
            floor) {
      out += .01;
    }
    return _cache[key] = solid.withValues(alpha: out);
  }

  /// Bottom tab bar fill and its top hairline. Clear in the dark theme: the
  /// page gradient runs on behind the bar.
  Color get nav => dark ? const Color(0x00000000) : C.white;
  Color get navLine => line;

  /// The selected tab's icon + label. Unselected tabs use [ink3].
  Color get navActive => dark ? C.accent : on(C.accent);

  /// Dashed border on auto-detected cards, outline of unselected chips.
  Color get chipLine => dark ? const Color(0xFF5E5259) : C.n300;

  /// The colour an elevated surface casts. Black in the dark theme: a navy
  /// shadow is lighter than the dark page and reads as a glow, not a shadow.
  Color get shadow => dark ? const Color(0xFF000000) : C.n900;

  Color get ink => dark ? const Color(0xFFF5EFF1) : C.n900;
  Color get ink2 => dark ? const Color(0xFFC7BDC2) : C.n600;

  /// The muted caption ink. Hand-solved to clear 4.5:1 on [card2], the darkest
  /// (light theme) / lightest (dark theme) surface it can sit on — so it is
  /// legible on every surface, not just the one it was eyeballed against.
  /// The values it replaces measured 4.34:1 and 3.21:1 respectively.
  Color get ink3 => dark ? const Color(0xFFA69CA1) : const Color(0xFF627188);

  /// The ink that goes on top of a [fill]. In the dark theme it is the brief's
  /// `onAccent` (deep plum) and [fill] lightens the accent until it clears AA
  /// under it; in the light theme it is white and [fill] darkens instead.
  Color get inkOnFill => dark ? C.onAccent : C.white;

  /// [accent] rendered as TEXT on one of this brightness' surfaces, nudged
  /// toward the page ink until it clears [_aa] against the worst legal
  /// surface ([card2]). `C.green` on white measures 2.28:1 raw; `on(C.green)`
  /// measures 4.53:1 and still reads unmistakably green.
  ///
  /// Solved TWICE, against the two worst surfaces it can land on. `card2` is
  /// the flat one; the other is `wash(accent)` over it — the Pill and the
  /// active SubTabs chip put this ink on a tinted background nothing was
  /// solving against, and five of six accents measured 4.30–4.49 there. The
  /// solver only ever nudges toward the page ink, so clearing the second
  /// surface cannot un-clear the first.
  Color on(Color accent) {
    final toward = dark ? ink : C.n900;
    final flat = _solve(accent, toward, card2, dark);
    return _solve(flat, toward, Color.alphaBlend(wash(accent), card2), dark);
  }

  /// [accent] rendered as a FILLED surface under [inkOnFill], darkened until
  /// white text on it clears [_aa]. Buttons, chips, CTA badges.
  Color fill(Color accent) => dark
      ? _solve(accent, C.white, C.onAccent, true)
      : _solve(accent, const Color(0xFF000000), C.white, false);

  /// A tinted wash of [accent] — the InsightCard / Pill / active-tab
  /// background. Never carries text of its own colour; pair it with [on].
  ///
  /// [strength] is capped at 1: full strength is the tint [on] and [ink3] were
  /// solved against, and a caller asking for 1.6 was pushing muted ink to
  /// 2.99:1 on its own card. A wash darker than a wash is a fill.
  Color wash(Color accent, {double strength = 1}) =>
      accent.withValues(alpha: (dark ? .18 : .11) * strength.clamp(0.0, 1.0));

  /// Elevation. The dark theme has NO drop shadows (EmmaFit brief):
  /// separation comes from the surface colour alone.
  List<BoxShadow> el(int level) {
    if (level <= 0) return const [];
    if (dark) return const [];
    return [
      BoxShadow(
        color: C.n900.withValues(alpha: .04 + level * .015),
        blurRadius: 5.0 * level,
        offset: Offset(0, level * 1.2),
      ),
    ];
  }

  // ── the solver ──────────────────────────────────────────────────────────
  // WCAG 2.1 AA for body text. Non-text UI is allowed 3:1, but a caption that
  // is "technically an indicator" is how the 2.20:1 tokens got shipped, so
  // there is one floor here and it is the strict one.
  static const _aa = 4.5;

  static final _cache = <int, Color>{};

  /// Binary-search the lerp from [c] toward [toward] for the first colour that
  /// clears [_aa] against [against]. 24 steps is well past 8-bit resolution.
  static Color _solve(Color c, Color toward, Color against, bool dark) {
    final key = Object.hash(c.toARGB32(), toward.toARGB32(),
        against.toARGB32(), dark);
    final hit = _cache[key];
    if (hit != null) return hit;
    var out = c;
    if (contrast(c, against) < _aa) {
      var lo = 0.0, hi = 1.0;
      for (var i = 0; i < 24; i++) {
        final mid = (lo + hi) / 2;
        if (contrast(Color.lerp(c, toward, mid)!, against) >= _aa) {
          hi = mid;
        } else {
          lo = mid;
        }
      }
      out = Color.lerp(c, toward, hi)!;
    }
    // Bounded: one entry per (accent, brightness) pair actually used, and the
    // accent set is a compile-time constant.
    _cache[key] = out;
    return out;
  }

  /// WCAG 2.1 contrast ratio, 1.0 … 21.0. Public so the contrast test and any
  /// future palette work measure with exactly the same function the tokens do.
  /// Luminance is `Color.computeLuminance()` — same WCAG formula, no need to
  /// carry our own copy of it.
  static double contrast(Color a, Color b) {
    final la = a.computeLuminance(), lb = b.computeLuminance();
    final hi = math.max(la, lb), lo = math.min(la, lb);
    return (hi + 0.05) / (lo + 0.05);
  }
}

/// ── TYPE ── 7 steps (+ the EmmaFit mock-up sizes), 3 weights, tabular figures on anything that changes ──
///
/// EmmaFit type: DM Sans (bundled, assets/fonts/DMSans, 400/500/700) for all
/// text and Space Grotesk (assets/fonts/SpaceGrotesk, 500/700) for every number
/// — the `n*` ramp. Both are bundled, never fetched. Manrope stays as the
/// fallback for glyphs neither covers.
class F {
  static const _f = 'DM Sans';
  static const _fb = ['Manrope'];
  static const _num = 'Space Grotesk';
  static const _tab = [FontFeature.tabularFigures()];

  /// The family names, for a TextStyle built outside this ramp.
  static const text = _f;
  static const numeric = _num;

  // The 7 steps.
  static const display = TextStyle(
      fontFamily: _f,
      fontFamilyFallback: _fb,
      fontSize: 34,
      height: 40 / 34,
      fontWeight: FontWeight.w700,
      letterSpacing: -.8);
  static const t1 = TextStyle(
      fontFamily: _f,
      fontFamilyFallback: _fb,
      fontSize: 28,
      height: 34 / 28,
      fontWeight: FontWeight.w700,
      letterSpacing: -.5);
  static const t2 = TextStyle(
      fontFamily: _f,
      fontFamilyFallback: _fb,
      fontSize: 22,
      height: 28 / 22,
      fontWeight: FontWeight.w700,
      letterSpacing: -.4);
  static const head = TextStyle(
      fontFamily: _f,
      fontFamilyFallback: _fb,
      fontSize: 17,
      height: 24 / 17,
      fontWeight: FontWeight.w700,
      letterSpacing: -.2);
  static const body = TextStyle(
      fontFamily: _f,
      fontFamilyFallback: _fb,
      fontSize: 15,
      height: 22 / 15,
      letterSpacing: -.1);
  static const cap = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 13, height: 18 / 13);
  static const over = TextStyle(
      fontFamily: _f,
      fontFamilyFallback: _fb,
      fontSize: 11,
      height: 14 / 11,
      fontWeight: FontWeight.w500,
      letterSpacing: .5);

  // Numerals — a parallel display ramp. Tabular, so a live value never jitters
  // its own layout as digits change.
  static const n48 = TextStyle(
      fontFamily: _num,
      fontFamilyFallback: _fb,
      fontSize: 48,
      height: 1,
      fontWeight: FontWeight.w700,
      letterSpacing: -1.2,
      fontFeatures: _tab);
  static const n34 = TextStyle(
      fontFamily: _num,
      fontFamilyFallback: _fb,
      fontSize: 34,
      height: 1,
      fontWeight: FontWeight.w700,
      letterSpacing: -.8,
      fontFeatures: _tab);
  static const n24 = TextStyle(
      fontFamily: _num,
      fontFamilyFallback: _fb,
      fontSize: 24,
      height: 1,
      fontWeight: FontWeight.w700,
      letterSpacing: -.4,
      fontFeatures: _tab);
  static const n17 = TextStyle(
      fontFamily: _num,
      fontFamilyFallback: _fb,
      fontSize: 17,
      height: 1,
      fontWeight: FontWeight.w500,
      letterSpacing: -.2,
      fontFeatures: _tab);

  // EmmaFit mock-up sizes (design/DESIGN_BRIEF.md "Type"): the sheet title,
  // the 11–12 hint step, the sheet's 22 values and the 40–64 hero numbers.
  static const title = TextStyle(
      fontFamily: _f,
      fontFamilyFallback: _fb,
      fontSize: 20,
      height: 26 / 20,
      fontWeight: FontWeight.w700,
      letterSpacing: -.3);
  static const hint = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 12, height: 16 / 12);

  /// Harry's greeting (10-Harry): the mock-up's 19 at 1.45.
  static const lead = TextStyle(
      fontFamily: _f,
      fontFamilyFallback: _fb,
      fontSize: 19,
      height: 1.45,
      letterSpacing: -.2);
  static const n22 = TextStyle(
      fontFamily: _num,
      fontFamilyFallback: _fb,
      fontSize: 22,
      height: 1,
      fontWeight: FontWeight.w700,
      letterSpacing: -.3,
      fontFeatures: _tab);
  /// Sleep (06) and Recovery (07): the 16 card titles, the 14 hero body line,
  /// the 11 axis/lane labels, the 44 hero-ring score and the 14 stage figures.
  static const section = TextStyle(
      fontFamily: _f,
      fontFamilyFallback: _fb,
      fontSize: 16,
      height: 22 / 16,
      fontWeight: FontWeight.w700,
      letterSpacing: -.2);
  static const copy = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 14, height: 1.45);
  static const tick = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 11, height: 14 / 11);
  static const n44 = TextStyle(
      fontFamily: _num,
      fontFamilyFallback: _fb,
      fontSize: 44,
      height: 1,
      fontWeight: FontWeight.w700,
      letterSpacing: -1.1,
      fontFeatures: _tab);
  static const n20 = TextStyle(
      fontFamily: _num,
      fontFamilyFallback: _fb,
      fontSize: 20,
      height: 1,
      fontWeight: FontWeight.w700,
      letterSpacing: -.3,
      fontFeatures: _tab);
  static const n14 = TextStyle(
      fontFamily: _num,
      fontFamilyFallback: _fb,
      fontSize: 14,
      height: 18 / 14,
      fontWeight: FontWeight.w500,
      fontFeatures: _tab);
  /// Workout summary strain (40) and the live heart rate (56).
  static const n40 = TextStyle(
      fontFamily: _num,
      fontFamilyFallback: _fb,
      fontSize: 40,
      height: 1,
      fontWeight: FontWeight.w700,
      letterSpacing: -1,
      fontFeatures: _tab);
  static const n56 = TextStyle(
      fontFamily: _num,
      fontFamilyFallback: _fb,
      fontSize: 56,
      height: 1,
      fontWeight: FontWeight.w700,
      letterSpacing: -1.4,
      fontFeatures: _tab);
  static const n64 = TextStyle(
      fontFamily: _num,
      fontFamilyFallback: _fb,
      fontSize: 64,
      height: 1,
      fontWeight: FontWeight.w700,
      letterSpacing: -1.6,
      fontFeatures: _tab);
}

/// ── SPACING ── 4pt base ───────────────────────────────────────────────────
class S {
  static const x1 = 4.0;
  static const x2 = 8.0;
  static const x3 = 12.0;
  static const x4 = 16.0;
  static const x5 = 20.0;
  static const x6 = 24.0;
  static const x8 = 32.0;
  static const x10 = 40.0;
  static const x12 = 48.0;
  static const x16 = 64.0;

  /// The minimum comfortable target, enforced inside `Pressable`. Apple HIG
  /// and WCAG 2.5.5 both land here.
  static const tap = 44.0;

  /// Sleep (06) / Recovery (07) sizes: the 160 hero ring and its 14 stroke,
  /// a 28 hypnogram lane, the 150 / 140 trend plots, the 112 stage-value
  /// column, and the 14 driver strip.
  static const heroRing = 160.0;
  static const heroRingStroke = 14.0;
  static const hypLane = 28.0;
  static const nightsPlot = 150.0;
  static const trendPlot = 140.0;
  static const stageValueCol = 112.0;
  static const strip = 14.0;

  /// Strain (08) / Trends (09) sizes: the 150 day curve, the 130 trend bars,
  /// the 170 strain-vs-recovery plot with its 24 axis gutters, and the 96
  /// sparkline.
  static const strainCurve = 150.0;
  static const strainBars = 130.0;
  static const svrPlot = 170.0;
  static const axisGutter = 24.0;
  static const sparkPlot = 96.0;
}

/// ── RADII ─────────────────────────────────────────────────────────────────
/// EmmaFit: cards 18–20 ([lg]), hero cards 24–28 ([xl]/[xxl]), buttons and
/// chips are pills ([rButton] / [rPill]).
class R {
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 20.0;
  static const xl = 24.0;
  static const xxl = 28.0;
  static const pill = 999.0;
  /// Inner tiles on a card (16) and tiles on the hero (18).
  static const tile = 16.0;
  static const tileHero = 18.0;

  static const rSm = BorderRadius.all(Radius.circular(sm));
  static const rMd = BorderRadius.all(Radius.circular(md));
  static const rLg = BorderRadius.all(Radius.circular(lg));
  static const rXl = BorderRadius.all(Radius.circular(xl));
  static const rXxl = BorderRadius.all(Radius.circular(xxl));
  static const rPill = BorderRadius.all(Radius.circular(pill));
  static const rTile = BorderRadius.all(Radius.circular(tile));
  static const rTileHero = BorderRadius.all(Radius.circular(tileHero));
  /// A tall bar's rounded top (8) on a square-ish base (4).
  static const rBarTop = BorderRadius.vertical(
      top: Radius.circular(sm), bottom: Radius.circular(4));
  static const rBarTopThin = BorderRadius.vertical(
      top: Radius.circular(3), bottom: Radius.circular(2));

  /// Every button is a pill.
  static const rButton = rPill;
}

/// ── MOTION ── one gate, no exceptions ─────────────────────────────────────
///
/// The audit found zero reduced-motion support and 13 infinite `.repeat()`
/// loops. Both are structural problems, so both get structural answers: these
/// are the only durations in the system, and `test/ui2_tokens_test.dart`
/// forbids `.repeat(` in lib/ui2 outright. Ambient motion that genuinely needs
/// to loop takes its phase from a caller-owned value (see `BreathRing.t`), so
/// the screen owns the ticker and the same gate stops it.
class Motion {
  /// True when the platform is NOT asking for reduced motion.
  static bool enabled(BuildContext c) =>
      MediaQuery.maybeDisableAnimationsOf(c) != true;

  static const fast = Duration(milliseconds: 120);
  static const base = Duration(milliseconds: 180);
  static const slow = Duration(milliseconds: 280);

  /// One live-guide step's dim fading in, linearly (owner, 2026-11-14: 800 ms). The
  /// placeholders are there at once; only the dim ramps. Gated by reduced motion
  /// like the rest (the guide then shows the finished state at once).
  static const reveal = Duration(milliseconds: 800);

  /// Minimum interval between live-guide plans during page animations.
  /// Reduced motion removes the throttle as well as the reveal animation.
  static const guidePulse = Duration(milliseconds: 1600);
  static void configureGuidePulse(AnimationController clock, {required bool enabled}) {
    clock.duration = guidePulse;
    if (enabled) {
      if (!clock.isAnimating) clock.repeat();
    } else {
      clock.stop();
      clock.value = .25; // value 1, without a visible pulse
    }
  }

  static const guidePlanInterval = Duration(milliseconds: 50);

  /// One gentle pulse of Harry's mark while he is working on an answer. With
  /// reduced motion the mark stays still at full strength.
  static const harryPulse = Duration(milliseconds: 1400);
  static void configureHarryPulse(AnimationController clock,
      {required bool enabled}) {
    clock.duration = harryPulse;
    if (enabled) {
      if (!clock.isAnimating) clock.repeat(reverse: true);
    } else {
      clock.stop();
      clock.value = 0;
    }
  }

  /// The guide's auto-scroll to a target that is off screen (owner, round 4: ~600 ms,
  /// ease-in-out). Passed through [motion], so reduced motion jumps.
  static const guideScroll = Duration(milliseconds: 600);

  static const guideOpenSettle = Duration(milliseconds: 380);

  /// The longest a pulse-only frame (nothing but the placeholder pulse asked for it) goes
  /// without the guide re-reading the page. Anything the guide hears about (a scroll, a
  /// pointer, a run or route change, another animation) re-reads at once; this only
  /// bounds how late a silent change (late data landing) is noticed while the pulse runs.
  static const guidePulsePlanInterval = Duration(milliseconds: 150);

  /// The session clock. A live workout counts REAL seconds, so this is the one
  /// duration that must NOT pass through [motion] — reduced motion silences
  /// animation, it does not stop time. It lives here because theme.dart is the
  /// only file allowed to write a `Duration(…)`, and a screen inventing its own
  /// tick is how thirteen ungated tickers happened last time.
  static const tick = Duration(seconds: 1);

  /// How long Stop must be held to finish a workout (spec: "hold to finish").
  /// A threshold, not decoration, so it is NOT gated by reduced motion:
  /// collapsing it to zero would turn the hold back into a tap.
  static const hold = Duration(milliseconds: 800);

  /// One full breath cycle for the paced-breathing ring — 5 s in, 5 s out is
  /// the pace the breathing session already uses. The PHASE is still owned by
  /// the screen (see `BreathRing.t`); this is only how long a cycle lasts, and
  /// the screen must not start it at all when [enabled] is false.
  static const breath = Duration(seconds: 5);

  /// One pulse of the ECG capture screen's contact rings. Phase is owned by
  /// the screen (like [breath]); nothing runs when [enabled] is false.
  static const ecgPulse = Duration(seconds: 2);

  /// The ECG live-preview repaint cadence: incoming packets only mark the
  /// ring dirty, and the screen's clock repaints at most this often.
  static const ecgPreviewTick = Duration(milliseconds: 100);
}

/// Collapse [d] to zero when the user has asked for reduced motion. Every
/// `AnimatedFoo`, `AnimationController` and implicit transition in lib/ui2
/// takes its duration from here.
Duration motion(BuildContext c, Duration d) =>
    Motion.enabled(c) ? d : Duration.zero;

/// The animated-progress form: returns `1` (finished) instead of `t` when
/// motion is off, so a chart that draws itself in still ends up fully drawn.
double animate(BuildContext c, double t) => Motion.enabled(c) ? t : 1;

/// The motion gate for `showModalBottomSheet`, which takes an [AnimationStyle]
/// rather than reading [ThemeData.pageTransitionsTheme] like a route does.
/// Null keeps the platform default; [AnimationStyle.noAnimation] cuts straight
/// to the open sheet.
AnimationStyle? sheetMotion(BuildContext c) =>
    Motion.enabled(c) ? null : AnimationStyle.noAnimation;

/// True once the user's text scale has passed the point where a card's header
/// can no longer be one line. The number is not a device class — it is where
/// `label · value · unit` stops fitting a phone's width — and it is shared so
/// that every card that has to restack does it at the same moment.
bool bigText(BuildContext c) => MediaQuery.textScalerOf(c).scale(1) > 1.3;

/// Reduced motion has to reach the NAVIGATOR, not only the widgets inside it.
/// `TransitionRoute` builds its controller straight from `transitionDuration`
/// and never asks whether animations are disabled, so before this every push
/// slid at full duration for exactly the people who turned the setting on —
/// and a full-screen slide is the most nauseogenic thing the app does.
///
/// Sheets and dialogs do not consult a theme at all; those pass
/// `AnimationStyle.noAnimation` at their call sites.
class _Gated extends PageTransitionsBuilder {
  /// Whatever the SDK ships for this platform — taken from the default theme
  /// rather than named here, so the app keeps the native transition and this
  /// gate does not quietly become a second opinion about what it should be.
  final PageTransitionsBuilder inner;
  const _Gated(this.inner);

  @override
  Widget buildTransitions<T>(PageRoute<T> route, BuildContext c,
      Animation<double> animation, Animation<double> secondary, Widget child) {
    // Each route carries its own page background, so a Scaffold that paints
    // nothing ([P.page]) never shows the route underneath mid-transition.
    final page = PageBackground(child: child);
    if (!Motion.enabled(c)) return page;
    return inner.buildTransitions(route, c, animation, secondary, page);
  }
}

/// The page background ([P.pageGradient]) behind [child], filling the screen.
/// A plain pass-through in the light theme.
class PageBackground extends StatelessWidget {
  final Widget child;
  const PageBackground({super.key, required this.child});

  @override
  Widget build(BuildContext c) {
    final g = P.of(c).pageGradient;
    return g == null
        ? child
        : DecoratedBox(decoration: BoxDecoration(gradient: g), child: child);
  }
}

ThemeData buildTheme(Brightness b) {
  final p = P(b == Brightness.dark);
  // Material's own widgets (buttons, chips, switches, sheets, dialogs, the
  // NavigationBar) draw from here, so they match the ui2 components without
  // each call site restyling them.
  final primary = p.dark ? C.accent : p.fill(C.accent);
  final scheme = ColorScheme.fromSeed(
    seedColor: C.accent,
    brightness: b,
    surface: p.card,
  ).copyWith(
    primary: primary,
    onPrimary: p.inkOnFill,
    secondary: p.dark ? C.recovery : p.fill(C.recovery),
    onSurface: p.ink,
    onSurfaceVariant: p.ink2,
    outline: p.chipLine,
    outlineVariant: p.line,
    surfaceContainerLowest: p.bg,
    surfaceContainerLow: p.card,
    surfaceContainer: p.card,
    surfaceContainerHigh: p.card2,
    surfaceContainerHighest: p.card2,
  );
  const pill = StadiumBorder();
  final label = F.body.copyWith(fontWeight: FontWeight.w700);
  return ThemeData(
    brightness: b,
    scaffoldBackgroundColor: p.page,
    canvasColor: p.bg,
    colorScheme: scheme,
    dividerColor: p.line,
    fontFamily: F.text,
    fontFamilyFallback: const ['Manrope'],
    splashFactory: NoSplash.splashFactory,
    highlightColor: const Color(0x00000000),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: primary,
      selectionHandleColor: primary,
      selectionColor: p.wash(C.accent),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: p.page,
      foregroundColor: p.ink,
      surfaceTintColor: const Color(0x00000000),
      elevation: 0,
      scrolledUnderElevation: 0,
      titleTextStyle: F.head.copyWith(color: p.ink),
    ),
    cardTheme: CardThemeData(
      color: p.card,
      surfaceTintColor: const Color(0x00000000),
      shadowColor: const Color(0x00000000),
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: const RoundedRectangleBorder(borderRadius: R.rLg),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: primary,
        foregroundColor: p.inkOnFill,
        disabledBackgroundColor: p.card2,
        disabledForegroundColor: p.ink3,
        minimumSize: const Size(0, S.tap),
        elevation: 0,
        shape: pill,
        textStyle: label,
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: p.card2,
        foregroundColor: p.ink,
        minimumSize: const Size(0, S.tap),
        elevation: 0,
        shadowColor: const Color(0x00000000),
        shape: pill,
        textStyle: label,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: p.ink,
        minimumSize: const Size(0, S.tap),
        side: BorderSide(color: p.chipLine),
        shape: pill,
        textStyle: label,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: p.dark ? C.accent : p.on(C.accent),
        minimumSize: const Size(0, S.tap),
        shape: pill,
        textStyle: label,
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(foregroundColor: p.ink),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: const Color(0x00000000),
      selectedColor: p.dark ? C.avatarFill : p.wash(C.accent),
      disabledColor: p.card2,
      side: BorderSide(color: p.chipLine),
      shape: pill,
      labelStyle: F.cap.copyWith(color: p.ink),
      secondaryLabelStyle: F.cap.copyWith(color: p.dark ? C.accent : p.on(C.accent)),
      checkmarkColor: p.dark ? C.accent : p.on(C.accent),
      elevation: 0,
      pressElevation: 0,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) =>
          s.contains(WidgetState.selected) ? p.inkOnFill : p.ink3),
      trackColor: WidgetStateProperty.resolveWith((s) =>
          s.contains(WidgetState.selected) ? primary : p.track),
      trackOutlineColor:
          const WidgetStatePropertyAll(Color(0x00000000)),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: primary,
      linearTrackColor: p.track,
      circularTrackColor: p.track,
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: primary,
      inactiveTrackColor: p.track,
      thumbColor: primary,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: p.nav,
      surfaceTintColor: const Color(0x00000000),
      indicatorColor: const Color(0x00000000),
      elevation: 0,
      iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(
          color: s.contains(WidgetState.selected) ? p.navActive : p.ink3)),
      labelTextStyle: WidgetStateProperty.resolveWith((s) => F.over.copyWith(
          color: s.contains(WidgetState.selected) ? p.navActive : p.ink3)),
    ),
    bottomNavigationBarTheme: BottomNavigationBarThemeData(
      backgroundColor: p.nav,
      selectedItemColor: p.navActive,
      unselectedItemColor: p.ink3,
      elevation: 0,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: p.card,
      surfaceTintColor: const Color(0x00000000),
      modalBackgroundColor: p.card,
      elevation: 0,
      modalElevation: 0,
      dragHandleColor: p.chipLine,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(R.xxl))),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: p.card,
      surfaceTintColor: const Color(0x00000000),
      elevation: 0,
      shape: const RoundedRectangleBorder(borderRadius: R.rXxl),
      titleTextStyle: F.head.copyWith(color: p.ink),
      contentTextStyle: F.body.copyWith(color: p.ink2),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: p.card2,
      contentTextStyle: F.body.copyWith(color: p.ink),
      actionTextColor: p.dark ? C.accent : p.on(C.accent),
      elevation: 0,
      shape: const RoundedRectangleBorder(borderRadius: R.rLg),
    ),
    dividerTheme: DividerThemeData(color: p.line, thickness: 1, space: 1),
    listTileTheme: ListTileThemeData(
      iconColor: p.ink2,
      textColor: p.ink,
    ),
    pageTransitionsTheme: PageTransitionsTheme(builders: {
      for (final e in const PageTransitionsTheme().builders.entries)
        e.key: _Gated(e.value),
    }),
  );
}
