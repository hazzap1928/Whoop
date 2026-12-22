// harry_settings.dart — Settings > Harry (AI coach).
//
// His on/off switch, what he can see, and "Delete Harry's chats". There is no
// consent screen: Harry is on from the start, and this page is where she
// reads what that means and turns him off.
//
//   * Off stops all sending at once: the switch is read by the client right
//     before every request (harry_client.dart), so this page only has to
//     save it. Her chats stay on the phone until she deletes them.
//   * Delete goes through the store, which also deletes today's greeting and
//     refuses to save an answer that was still on its way.
//
// [HarrySettingsView] is the pure half: no storage, no engine.

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../backup/backup_config.dart';
import '../../harry/harry_copy.dart';
import '../../harry/harry_prefs.dart';
import '../../harry/harry_store.dart';
import '../ui2.dart';
import 'profile.dart' show SetRow, goto;

/// The row in Settings. Nothing in a build that has no server for Harry.
class HarrySettingsRow extends StatelessWidget {
  /// Whether this build can reach Harry at all. Null reads the build.
  final bool? configured;
  const HarrySettingsRow({super.key, this.configured});

  /// Whether Settings has a Harry row in this build.
  static bool get shown => BackupConfig.fromBuild.isSet;

  @override
  Widget build(BuildContext c) {
    if (!(configured ?? shown)) return const SizedBox.shrink();
    return ValueListenableBuilder<int>(
      valueListenable: HarryPrefs.changes,
      builder: (c, _, _) => SetRow.brand(
        (_) => const HarryMark(size: 32),
        C.harry,
        HarrySettingsCopy.title,
        sub: HarrySettingsCopy.rowSub,
        value: HarryPrefs.enabled
            ? HarrySettingsCopy.on
            : HarrySettingsCopy.off,
        onTap: () => goto(c, const HarrySettingsScreen()),
      ),
    );
  }
}

/// "Delete Harry's chats?" The one confirmation, used by this page and by
/// the chat sheet's own "Delete chats". True when she chose Delete.
Future<bool> confirmDeleteHarryChats(BuildContext context) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      // Scrolls, so at large text the second paragraph is still readable.
      scrollable: true,
      title: const Text(HarrySettingsCopy.deleteTitle),
      content: const Text(HarrySettingsCopy.deleteBody),
      actions: [
        TextButton(
            onPressed: () => Navigator.of(d).pop(false),
            child: const Text(HarrySettingsCopy.deleteKeep)),
        TextButton(
            onPressed: () => Navigator.of(d).pop(true),
            child: const Text(HarrySettingsCopy.deleteConfirm)),
      ],
    ),
  );
  return ok == true;
}

class HarrySettingsScreen extends StatefulWidget {
  const HarrySettingsScreen({super.key});

  @override
  State<HarrySettingsScreen> createState() => _HarrySettingsScreenState();
}

class _HarrySettingsScreenState extends State<HarrySettingsScreen> {
  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _toggle(bool on) async {
    final saved = await HarryPrefs.setEnabled(on);
    if (!mounted) return;
    // The switch shows what is stored, so an unsaved change springs back.
    setState(() {});
    if (!saved) _say(HarrySettingsCopy.notSaved);
  }

  Future<void> _delete() async {
    if (!await confirmDeleteHarryChats(context)) return;
    var left = 1;
    try {
      left = await HarryStore.deleteEverything();
    } catch (_) {/* reported below */}
    _say(left == 0
        ? HarrySettingsCopy.deleted
        : HarrySettingsCopy.deleteFailed);
  }

  @override
  Widget build(BuildContext c) => HarrySettingsView(
        enabled: HarryPrefs.enabled,
        onToggle: _toggle,
        onDelete: _delete,
      );
}

class HarrySettingsView extends StatelessWidget {
  final bool enabled;
  final ValueChanged<bool> onToggle;
  final VoidCallback onDelete;
  const HarrySettingsView({
    super.key,
    required this.enabled,
    required this.onToggle,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    Widget fact(String head, String text) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(head,
                style: F.body
                    .copyWith(color: p.ink, fontWeight: FontWeight.w700)),
            const SizedBox(height: S.x1),
            Text(text, style: F.body.copyWith(color: p.ink2)),
          ],
        );
    return Scaffold(
      backgroundColor: p.page,
      body: SafeArea(
        child: Column(children: [
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: S.x4),
            child: NavBar(HarrySettingsCopy.title),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(S.x4, 0, S.x4, S.x10),
              children: [
                Surface(
                  child: Row(children: [
                    const HarryMark(size: 56),
                    const SizedBox(width: S.x4),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: S.x2,
                            runSpacing: S.x1,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(HarrySettingsCopy.name,
                                  style: F.head.copyWith(color: p.ink)),
                              const Pill(HarrySettingsCopy.aiPill, C.harry),
                            ],
                          ),
                          const SizedBox(height: S.x1),
                          Text(HarrySettingsCopy.intro,
                              style: F.cap.copyWith(color: p.ink2)),
                        ],
                      ),
                    ),
                  ]),
                ),
                const SizedBox(height: S.x4),
                Surface(
                  pad: const EdgeInsets.symmetric(horizontal: S.x4),
                  child: SetRow(
                    LucideIcons.power,
                    C.harry,
                    HarrySettingsCopy.switchTitle,
                    sub: enabled
                        ? HarrySettingsCopy.switchOn
                        : HarrySettingsCopy.switchOff,
                    trailing: Switch(value: enabled, onChanged: onToggle),
                    chevron: false,
                    onTap: () => onToggle(!enabled),
                  ),
                ),
                Section(
                  HarrySettingsCopy.seeHead,
                  Surface(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        fact(HarrySettingsCopy.sentHead,
                            HarrySettingsCopy.sent),
                        const SizedBox(height: S.x4),
                        fact(HarrySettingsCopy.neverHead,
                            HarrySettingsCopy.never),
                        const SizedBox(height: S.x4),
                        fact(HarrySettingsCopy.whoHead, HarrySettingsCopy.who),
                        const SizedBox(height: S.x4),
                        Text(HarrySettingsCopy.foot,
                            style: F.body.copyWith(color: p.ink2)),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: S.x6),
                Surface(
                  pad: const EdgeInsets.symmetric(horizontal: S.x4),
                  child: SetRow(
                    LucideIcons.trash2,
                    C.red,
                    HarrySettingsCopy.delete,
                    sub: HarrySettingsCopy.deleteSub,
                    danger: true,
                    chevron: false,
                    onTap: onDelete,
                  ),
                ),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}
