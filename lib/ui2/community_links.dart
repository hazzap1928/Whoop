// The project's public links — one place, shared by the profile screen's
// Community rows and the Home nudge (nudges.dart) that points at two of
// these.

import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:url_launcher/url_launcher.dart';

/// EmmaFit hides the Me tab's OpenStrap community rows (GitHub, Reddit,
/// Discord, Sponsor). The rows and their strings stay; flip this to bring
/// them back.
///
/// Not const so the tests of the links themselves can switch them on. The
/// app never writes it.
bool kShowCommunityLinks = false;

/// EmmaFit's own source (the AGPL fork of OpenStrap this build is made from).
/// Settings > About > "Open source" opens it.
const kEmmaSourceUrl = 'https://github.com/hazzap1928/Whoop';

/// EmmaFit keeps Settings short: one iPhone, one WHOOP 4.0. True moves the
/// rarely-needed and not-yet-used options behind Settings > Advanced (or
/// hides them, where noted at the call site). Nothing is deleted and no
/// stored setting changes; false draws every row where OpenStrap had it.
///
/// Not const so the tests of the moved features (language sheet, coach
/// rows, HR broadcast row) can run against the full layout. The app never
/// writes it.
bool kEmmaSimpleSettings = true;

const kGithubUrl = 'https://github.com/OpenStrap/edge';
const kRedditUrl = 'https://www.reddit.com/r/OpenStrap/';
const kDiscordUrl = 'https://discord.gg/dUXds5MWkd';
const kSponsorUrl = 'https://github.com/sponsors/abdulsaheel';

/// Every link here is external — the browser/app the platform already picks
/// for that URL scheme, never a WebView inside this app. Reports whether it
/// actually opened, so callers that gate a permanent flag on it (nudges.dart)
/// don't fire that flag when there was nowhere for the link to go.
Future<bool> open3rdPartyLink(String url) async {
  try {
    return await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  } catch (_) {
    return false;
  }
}

/// A brand mark (assets/icons/*.svg — official, single-fill-path logos),
/// tinted to match whatever accent its row is drawn in, same 16×16 as the
/// Lucide glyph it sits beside everywhere else in that list.
Widget Function(Color) brandGlyph(String asset) => (tint) => SvgPicture.asset(
      asset,
      width: 16,
      height: 16,
      colorFilter: ColorFilter.mode(tint, BlendMode.srcIn),
    );
