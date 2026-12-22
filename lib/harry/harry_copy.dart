// harry_copy.dart — every line Harry's engine can put in front of Emma.
//
// One place, so the wording is a test and no screen invents its own.
// Plain UK English, shown as written: like the private backup's wording,
// none of it goes through the translation files.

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

/// The greeting when the app has no band data for today or any day before it:
/// a new band, or one that has not synced for a while. Written by the app,
/// so it holds no numbers and nothing is sent. It follows "Hey Emma, ", like
/// a greeting from the server.
const String kHarryNoData =
    "I don't have any recent band data to look at. Once your band has "
    'synced, ask me about your sleep, recovery or strain.';

/// The greeting when the server has written all of today's greetings (it
/// allows a few a day, counted apart from questions). Questions still work,
/// so this is no error: the app says hello itself, with no numbers, above
/// the usual suggestions. It follows "Hey Emma, ".
const String kHarryPlainGreeting = 'what would you like to know?';

/// The button on Today, and the sheet it opens.
class HarrySheetCopy {
  /// What a screen reader says for the round button on Today.
  static const buttonLabel = 'Ask Harry, your AI coach';

  static const name = 'Harry';
  static const aiPill = 'AI';
  static const menuLabel = 'More';
  static const close = 'Close Harry';

  /// The one-time note above the first greeting. It blocks nothing.
  static const note =
      'Harry is an AI, not the real Harry. To answer you, he sends your '
      'messages and band data to Anthropic, the company that makes the AI. '
      'More in Settings.';
  static const noteGotIt = 'Got it';

  /// "Hey Emma, " in front of the greeting; "Hey, " when she has no name set.
  static String hey(String name) => name.isEmpty ? 'Hey, ' : 'Hey $name, ';

  static const suggestions = [
    'How was my sleep this week?',
    'Why is my recovery what it is?',
    'What should I do today?',
  ];

  static const boxHint = 'Ask Harry anything';
  static const send = 'Send';
  static const thumbUp = 'Good answer';
  static const thumbDown = 'Not a good answer';

  static const waiting = "Harry's looking at your data";
  static const waitingGreeting = 'Harry is having a look at your day';
  static const busyElsewhere = "Harry's still answering in your other chat.";
  static const footer = 'Harry is an AI and can be wrong. Not medical advice.';

  /// The quiet count, shown once she is down to five.
  static String questionsLeft(int n) => switch (n) {
        <= 0 => 'No questions left today',
        1 => '1 question left today',
        _ => '$n questions left today',
      };

  static const menuNew = 'New chat';
  static const menuPast = 'Past chats';
  static const menuDelete = 'Delete chats';
  static const menuAbout = 'About Harry';

  static const pastTitle = 'Past chats';
  static const pastBack = 'Back to the chat';
  static const pastEmpty = 'No past chats yet.';
  static const pastUntitled = 'Untitled chat';
  static const pastAnswering = 'Harry is answering';
  static const pastGone = "That chat couldn't be opened.";
}

/// Settings > Harry (AI coach).
class HarrySettingsCopy {
  static const title = 'Harry (AI coach)';
  static const rowSub = 'An AI, not the real Harry';
  static const on = 'On';
  static const off = 'Off';

  static const name = 'Harry';
  static const aiPill = 'AI';
  static const intro =
      'Harry is an AI coach that answers questions about your band data. '
      'He is not the real Harry.';

  static const switchTitle = 'Use Harry';
  static const switchOn =
      'On. Nothing is sent until you open Harry or send a message.';
  static const switchOff =
      'Off. Nothing is sent. Your chats stay on this phone until you delete '
      'them.';
  static const notSaved = "That didn't save. Try again.";

  static const seeHead = 'What Harry can see';
  static const sentHead = "What's sent";
  static const sent =
      'When you open Harry or send a message: your messages, and the band '
      'data needed to answer them, such as sleep, heart rate, recovery, '
      "steps and workouts. They go through the real Harry's private server "
      'to Anthropic, the company that makes the AI. Anthropic normally '
      "deletes them within 30 days, unless they're flagged for safety or "
      'the law requires keeping them.';
  static const neverHead = 'Never sent';
  static const never =
      'Your name, location, food, medication, journal, cycle tracking or '
      'the details of workouts you mark private, unless you type it '
      'yourself. Day totals, such as strain and calories, still include '
      'private workouts.';
  static const whoHead = 'Who can read your chats';
  static const who =
      'Not the real Harry. He only sees how many questions you ask, what '
      'they cost, and your thumbs up or down.';
  static const foot =
      "Harry can be wrong and isn't a doctor. You can turn him off here any "
      'time.';

  static const delete = "Delete Harry's chats";
  static const deleteSub = "Every chat and today's greeting, from this phone";
  static const deleteTitle = "Delete Harry's chats?";
  static const deleteBody =
      "This deletes every chat with Harry, and today's greeting, from this "
      "phone. It can't be undone.\n\n"
      'It does not reach messages already sent to Anthropic, which normally '
      'deletes them within 30 days.';
  static const deleteKeep = 'Keep them';
  static const deleteConfirm = 'Delete';
  static const deleted = "Harry's chats are deleted.";
  static const deleteFailed =
      "Some of Harry's chats couldn't be deleted. Try again.";
}
