// privacy_copy.dart — what the app says about where her data goes once the
// private backup is on.
//
// The app's older wording ("Local · no cloud", "Everything stays on this
// phone") is only true while the backup is off. Any line that makes that
// promise asks [PrivateBackupAware] for the real setting and shows the line
// here instead when the backup is on.
//
// Wording only: nothing in this file changes what is sent.

import 'package:flutter/widgets.dart';

import 'backup_service.dart';

class PrivacyCopy {
  /// The welcome pill, with the backup on.
  static const pillBackupOn = 'On your phone · private backup';

  /// The pairing screen's footer, with the backup on.
  static const noteBackupOn =
      'Everything is worked out on this phone. A copy of your health data '
      "also goes to Harry's private backup. Nothing goes to OpenStrap, "
      'WHOOP or anyone else.';
}

/// Builds with whether the private backup is on, and again when she changes
/// the switch. [pinned] fixes the answer, for a preview or a test.
class PrivateBackupAware extends StatelessWidget {
  final bool? pinned;
  final Widget Function(BuildContext context, bool backupOn) builder;
  const PrivateBackupAware({super.key, this.pinned, required this.builder});

  @override
  Widget build(BuildContext context) {
    final pinned = this.pinned;
    if (pinned != null) return builder(context, pinned);
    final svc = BackupService.instance;
    return ValueListenableBuilder<BackupStatus>(
      valueListenable: svc.status,
      builder: (c, _, _) => builder(c, svc.enabled),
    );
  }
}
