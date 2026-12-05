// backup_config.dart — where the private backup goes, if anywhere.
//
// The two values arrive at BUILD time, from the git-ignored
// `supabase.local.json`:
//
//   flutter run --release --dart-define-from-file=supabase.local.json
//
// They are never written in this repository. A build made without the file
// has both empty, and then the backup is simply off: nothing is initialised,
// nothing is contacted, and Settings says so.

class BackupConfig {
  final String url;
  final String key;
  const BackupConfig({required this.url, required this.key});

  /// The values this build was given.
  static const fromBuild = BackupConfig(
    url: String.fromEnvironment('EMMAFIT_SUPABASE_URL'),
    key: String.fromEnvironment('EMMAFIT_SUPABASE_KEY'),
  );

  bool get isSet => url.trim().isNotEmpty && key.trim().isNotEmpty;
}
