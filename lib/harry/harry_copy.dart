// harry_copy.dart — every line Harry's engine can put in front of Emma.
//
// One place, so the wording is a test and no screen invents its own. The
// first-open note and the Settings page are written in stage 3.

/// Why a request did not produce an answer.
enum HarryFailure {
  /// Her own switch is off (or its setting cannot be read). Nothing was sent.
  switchedOff,
  signedOut,
  notAllowed,
  resting, // server reasons `off` and `not_set_up`
  dayLimit,
  monthLimit,
  noAnswer, // busy, slow, claude, server, bad_request, anything unknown
  tooLong,
  noInternet,
}

/// Maps a server `{"error": reason}` to what Emma is told. An unknown reason
/// reads as a server fault, never as something more specific.
HarryFailure harryFailureOf(String? reason) => switch (reason) {
      'signed_out' => HarryFailure.signedOut,
      'not_allowed' => HarryFailure.notAllowed,
      'off' || 'not_set_up' => HarryFailure.resting,
      'day_limit' => HarryFailure.dayLimit,
      'month_limit' => HarryFailure.monthLimit,
      'too_long' => HarryFailure.tooLong,
      _ => HarryFailure.noAnswer,
    };

String harryFailureText(HarryFailure f) => switch (f) {
      HarryFailure.switchedOff =>
        "Harry's switched off. You can turn him back on in Settings.",
      HarryFailure.signedOut => "Harry couldn't sign in. Try again in a bit.",
      HarryFailure.notAllowed =>
        "Harry isn't switched on for this phone yet. Ask the real Harry.",
      HarryFailure.resting => "Harry's having a rest right now.",
      HarryFailure.dayLimit =>
        "That's all of today's questions. Harry's back tomorrow.",
      HarryFailure.monthLimit =>
        "Harry's used up this month's allowance. He'll be back next month.",
      HarryFailure.noAnswer => "Harry didn't answer. Try again in a minute.",
      HarryFailure.tooLong => "This chat's got long. Start a new one.",
      HarryFailure.noInternet =>
        'Harry needs the internet. Your stats still work without it.',
    };

/// Added under an answer that ran out of room (`max_tokens`), or that was
/// still looking things up when the round limit stopped it.
const String kHarryCutOff = 'Harry got cut off. Ask him to carry on.';

/// Shown in place of an answer the AI declined to give (`refusal`).
const String kHarryRefused = "Harry can't help with that one.";
