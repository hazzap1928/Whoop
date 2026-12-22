// privacy_copy.dart — what the app says about where her data goes.
//
// Two things can send band data off the phone in an EmmaFit build, each with
// its own switch: the private backup, and Harry, the AI coach. The app's
// older wording ("On your phone", "Everything stays on this phone") is only
// true with both off. Any line that makes that promise asks [PrivacyAware]
// for the two real settings and shows the line from here for the case it is
// in. There are four cases and every line is written for each.
//
// "Harry" on its own is the AI coach; the person is "the real Harry".
//
// Wording only: nothing in this file changes what is sent.

import 'package:flutter/widgets.dart';

import '../harry/harry_prefs.dart';
import 'backup_config.dart';
import 'backup_service.dart';

class PrivacyCopy {
  /// The welcome pill, with only the backup on.
  static const pillBackupOn = 'On your phone · private backup';

  /// The welcome pill. Null with both off: the app's own "On your phone"
  /// is true then.
  static String? pill({required bool backup, required bool harry}) =>
      switch ((backup, harry)) {
        (false, false) => null,
        (true, false) => pillBackupOn,
        (false, true) => 'On your phone · AI coach when you open him',
        (true, true) => 'On your phone · private backup · AI coach when you open him',
      };

  static const _backupGoes =
      "A copy of your health data also goes to the real Harry's private "
      'backup.';
  static const _harryGoes =
      'When you open Harry, the AI coach, or send him a message, your '
      'messages and the band data needed to answer go through the real '
      "Harry's private server to Anthropic, the company that makes the AI.";

  /// The pairing screen's footer, with only the backup on.
  static const noteBackupOn =
      'Everything is worked out on this phone. $_backupGoes Nothing goes to '
      'OpenStrap, WHOOP or anyone else.';

  /// The pairing screen's footer. Null with both off: the app's own
  /// "Everything stays on this phone" is true then.
  static String? note({required bool backup, required bool harry}) =>
      switch ((backup, harry)) {
        (false, false) => null,
        (true, false) => noteBackupOn,
        (false, true) =>
          'Your numbers are worked out on this phone. $_harryGoes Nothing '
              'goes to OpenStrap or WHOOP.',
        (true, true) =>
          'Your numbers are worked out on this phone. $_backupGoes '
              '$_harryGoes Nothing goes to OpenStrap or WHOOP.',
      };

  /// Added to the "Reset all data" warning: what a reset on this phone
  /// cannot reach. Here [backup] and [harry] mean "could ever have sent",
  /// not the switches as they stand, because switching one off does not
  /// un-send anything. Empty with neither.
  static String resetNote({required bool backup, required bool harry}) => [
        if (harry)
          "Harry's chats on this phone are deleted too. Messages already "
              'sent to Anthropic are not on this phone; Anthropic normally '
              'deletes them within 30 days.',
        if (backup)
          "A copy already in the real Harry's private backup is not deleted "
              'by this. Ask him to delete it.',
      ].join('\n\n');
}

/// Builds with whether the private backup and Harry are on, and again when
/// she changes either switch. [backup] and [harry] fix an answer, for a
/// preview or a test.
class PrivacyAware extends StatelessWidget {
  final bool? backup;
  final bool? harry;
  final Widget Function(BuildContext context, bool backupOn, bool harryOn)
      builder;
  const PrivacyAware({super.key, this.backup, this.harry, required this.builder});

  /// Whether Harry can send anything: her switch is on, in a build that has
  /// his server's address.
  static bool get harryOn =>
      HarryPrefs.enabled && BackupConfig.fromBuild.isSet;

  @override
  Widget build(BuildContext context) {
    final backup = this.backup, harry = this.harry;
    if (backup != null && harry != null) return builder(context, backup, harry);
    return ListenableBuilder(
      listenable: Listenable.merge([
        if (backup == null) BackupService.instance.status,
        if (harry == null) HarryPrefs.changes,
      ]),
      builder: (c, _) => builder(c, backup ?? BackupService.instance.enabled,
          harry ?? harryOn),
    );
  }
}
