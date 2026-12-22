// harry_sheet.dart — the round Harry button on Today and the sheet it opens.
//
//   Today ── tap the blue H ──▶ sheet: greeting, thumbs, three suggestions,
//                                "Ask Harry anything" ──▶ the chat
//
// The sheet is only a view. Everything it shows lives in [HarrySession],
// which outlives it: closing the sheet mid-answer loses nothing, and the
// Settings page's switch and "Delete Harry's chats" reach an open sheet at
// once, because both of them tick the session this listens to.
//
// Opening the sheet is what asks for the day's greeting ([showHarrySheet]);
// building these widgets sends nothing.
//
// Answers are an AI's text, so they are drawn by harry_markup.dart: bold and
// lists only. Nothing here can load an image or open a link.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../data/day_label.dart';
import '../../harry/harry_copy.dart';
import '../../harry/harry_markup.dart';
import '../../harry/harry_prefs.dart';
import '../../harry/harry_store.dart';
import '../profile/harry_settings.dart'
    show HarrySettingsScreen, confirmDeleteHarryChats;
import '../profile/profile.dart' show goto;
import '../screens/coach_figures.dart' show CoachFigure;
import '../skeleton/guide_plot.dart';
import 'harry_session.dart';
import '../ui2.dart';

/// The button's width and height (brief: 56 pt).
const double kHarryButtonSize = 56;

/// The gap between the button and the screen's right and bottom edges.
const double kHarryButtonMargin = S.x4;

/// How far the sheet opens at first, how far it can be pulled, and the point
/// below which letting go closes it. Fractions of the room above the
/// keyboard.
const double _kOpen = .64;
const double _kFull = .94;
const double _kClose = .3;

/// The round Harry button on Today. Nothing at all while Harry is switched
/// off in Settings.
class HarryButton extends StatefulWidget {
  final HarrySession session;

  /// Her name as Today shows it, read at the moment of the tap.
  final String Function() name;
  const HarryButton({super.key, required this.session, required this.name});

  @override
  State<HarryButton> createState() => _HarryButtonState();
}

class _HarryButtonState extends State<HarryButton> {
  bool _showing = false;

  Future<void> _open() async {
    if (_showing) return; // a double tap opens one sheet
    _showing = true;
    try {
      await showHarrySheet(context, widget.session, name: widget.name());
    } finally {
      _showing = false;
    }
  }

  @override
  Widget build(BuildContext c) => ValueListenableBuilder<int>(
    valueListenable: HarryPrefs.changes,
    builder: (c, _, _) => HarryPrefs.enabled
        ? Pressable(
            semanticLabel: HarrySheetCopy.buttonLabel,
            onTap: _open,
            child: const HarryMark(size: kHarryButtonSize),
          )
        : const SizedBox.shrink(),
  );
}

/// Opens Harry over the current screen. This is "she opened Harry": it shows
/// today's saved greeting, or asks for one.
Future<void> showHarrySheet(
  BuildContext c,
  HarrySession session, {
  required String name,
}) {
  unawaited(session.opened());
  return showModalBottomSheet<void>(
    context: c,
    isScrollControlled: true,
    useSafeArea: true,
    // The sheet has its own pull (up to nearly full, down to close).
    enableDrag: false,
    backgroundColor: const Color(0x00000000),
    barrierColor: P.of(c).shadow.withValues(alpha: .53),
    sheetAnimationStyle: sheetMotion(c),
    builder: (_) => HarrySheet(session: session, name: name),
  );
}

enum _Menu { newChat, past, delete, about }

class HarrySheet extends StatefulWidget {
  final HarrySession session;

  /// Her name, already trimmed. Empty reads "Hey, ".
  final String name;
  const HarrySheet({super.key, required this.session, required this.name});

  @override
  State<HarrySheet> createState() => _HarrySheetState();
}

class _HarrySheetState extends State<HarrySheet>
    with SingleTickerProviderStateMixin {
  HarrySession get _s => widget.session;

  final _sheet = DraggableScrollableController();
  final _focus = FocusNode();
  final _question = GlobalKey();
  final _trouble = GlobalKey();
  late final _box = TextEditingController(text: _s.draft);
  late final _pulse = AnimationController(vsync: this);
  late int _draftSeen = _s.draftRevision;
  late int _itemsSeen = _s.transcript.length;
  late bool _waitingSeen = _s.waiting;
  late Object? _troubleSeen = _s.failure;

  /// The past-chats list, while it is the page on show.
  bool _past = false;
  List<HarryChatMeta>? _chats;

  /// A quiet line about the last menu action ("Harry's chats are deleted.").
  String? _notice;

  @override
  void initState() {
    super.initState();
    _s.addListener(_onSession);
    _box.addListener(_typed);
    _focus.addListener(_onFocus);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncPulse();
  }

  @override
  void dispose() {
    _s.removeListener(_onSession);
    _box.dispose();
    _focus.dispose();
    _pulse.dispose();
    _sheet.dispose();
    super.dispose();
  }

  void _typed() => _s.draft = _box.text;

  void _onFocus() {
    if (_focus.hasFocus) _pullUp();
  }

  void _onSession() {
    if (!mounted) return;
    if (_draftSeen != _s.draftRevision) {
      _draftSeen = _s.draftRevision;
      final text = _s.draft;
      if (_box.text != text) {
        _box.value = TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
        );
      }
    }
    final items = _s.transcript.length, waiting = _s.waiting;
    if (items != _itemsSeen || waiting != _waitingSeen) {
      _itemsSeen = items;
      _waitingSeen = waiting;
      _showQuestion();
    }
    // A new error is said where she can see it, however long the chat is.
    final trouble = _s.enabled ? _s.failure : HarryFailure.switchedOff;
    if (trouble != _troubleSeen) {
      _troubleSeen = trouble;
      if (trouble != null) _show(_trouble);
    }
    if (_past) unawaited(_loadPast());
    _syncPulse();
    setState(() {});
  }

  // The mark pulses only while Harry is working, and not at all with Reduce
  // Motion on.
  void _syncPulse() => Motion.configureHarryPulse(
    _pulse,
    enabled:
        Motion.enabled(context) &&
        _s.enabled &&
        (_s.waiting || _s.greetingLoading),
  );

  void _pullUp() {
    if (!_sheet.isAttached || _sheet.size >= _kFull - .01) return;
    final d = motion(context, Motion.slow);
    if (d == Duration.zero) {
      _sheet.jumpTo(_kFull);
    } else {
      unawaited(_sheet.animateTo(_kFull, duration: d, curve: Curves.easeOut));
    }
  }

  /// Brings her latest question to the top of the list, so the answer under
  /// it starts in view however long it is.
  void _showQuestion() => _show(_question);

  void _show(GlobalKey key) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final at = key.currentContext;
        if (!mounted || at == null) return;
        unawaited(
          Scrollable.ensureVisible(
            at,
            duration: motion(context, Motion.base),
            curve: Curves.easeOut,
            alignmentPolicy: identical(key, _trouble)
                ? ScrollPositionAlignmentPolicy.keepVisibleAtEnd
                : ScrollPositionAlignmentPolicy.explicit,
          ),
        );
      });

  void _send([String? suggestion]) {
    final typed = _box.text;
    if (!_s.send(suggestion ?? typed)) return;
    // A suggestion leaves what she was typing where it was, unless that is
    // the same question (handed back after a failure): it has just been sent.
    if (suggestion != null &&
        typed.isNotEmpty &&
        typed.trim() != suggestion.trim()) {
      _box.text = typed;
    }
    setState(() => _notice = null);
    _pullUp();
  }

  Future<void> _loadPast() async {
    final chats = await _s.pastChats();
    if (mounted && _past) setState(() => _chats = chats);
  }

  Future<void> _menu(_Menu choice) async {
    switch (choice) {
      case _Menu.newChat:
        _s.newChat();
        setState(() {
          _past = false;
          _notice = null;
        });
      case _Menu.past:
        setState(() {
          _past = true;
          _chats = null;
          _notice = null;
        });
        _focus.unfocus();
        await _loadPast();
      case _Menu.delete:
        if (!await confirmDeleteHarryChats(context)) return;
        var left = 1;
        try {
          left = await _s.deleteChats();
        } catch (_) {
          /* reported below */
        }
        if (!mounted) return;
        setState(() {
          _past = false;
          _notice = left == 0
              ? HarrySettingsCopy.deleted
              : HarrySettingsCopy.deleteFailed;
        });
      case _Menu.about:
        _focus.unfocus();
        await goto(context, const HarrySettingsScreen());
    }
  }

  Future<void> _openChat(String id) async {
    final ok = await _s.openChat(id);
    if (!mounted) return;
    setState(() {
      _past = false;
      _notice = ok ? null : HarrySheetCopy.pastGone;
    });
    if (ok) _showQuestion();
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final media = MediaQuery.of(c);
    final glow = media.size.width * 1.1;
    final asking = _s.enabled && !_past;
    return Padding(
      // Above the keyboard.
      padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
      child: DraggableScrollableSheet(
        controller: _sheet,
        expand: false,
        initialChildSize: _kOpen,
        minChildSize: _kClose,
        maxChildSize: _kFull,
        snap: true,
        snapSizes: const [_kOpen],
        builder: (c, scroll) => ClipRRect(
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(R.xxl),
          ),
          child: CustomPaint(
            painter: _GlowPainter(glow, p.card),
            foregroundPainter: _EdgePainter(p.cardLine),
            child: Column(
              children: [
                Expanded(
                  child: CustomScrollView(
                    controller: scroll,
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    slivers: [
                      PinnedHeaderSliver(
                        child: CustomPaint(
                          painter: _GlowPainter(glow, p.card),
                          child: _header(c, p),
                        ),
                      ),
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(18, S.x1, 18, S.x4),
                        // Built whole, not lazily: a chat is short, and the
                        // list has to be able to scroll to any line in it.
                        sliver: SliverToBoxAdapter(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: _past ? _pastPage(c, p) : _chatPage(c, p),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (asking) _composer(c, p, media),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ── header ─────────────────────────────────────────────────────────────────

  Widget _header(BuildContext c, P p) => Stack(
    children: [
      _headerRow(c, p),
      // The handle closes the sheet on a tap. Pulling it down only closes
      // a chat that is scrolled to its top, so a long one needs this.
      Positioned(
        top: 0,
        left: 0,
        right: 0,
        child: Center(
          child: Pressable(
            semanticLabel: HarrySheetCopy.close,
            onTap: () => Navigator.of(c).maybePop(),
            child: const SizedBox(width: 88, height: 44),
          ),
        ),
      ),
    ],
  );

  Widget _headerRow(BuildContext c, P p) => Padding(
    padding: const EdgeInsets.fromLTRB(18, S.x2, S.x2, S.x2),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 44,
          height: 4,
          decoration: BoxDecoration(color: p.chipLine, borderRadius: R.rPill),
        ),
        const SizedBox(height: S.x2),
        Row(
          children: [
            const HarryMark(size: 34),
            const SizedBox(width: S.x3),
            // The name and pill share what the menu leaves, so the menu
            // sits at the right edge.
            Expanded(
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      HarrySheetCopy.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: F.head.copyWith(color: p.ink),
                    ),
                  ),
                  const SizedBox(width: S.x2),
                  const _AiPill(),
                ],
              ),
            ),
            PopupMenuButton<_Menu>(
              tooltip: HarrySheetCopy.menuLabel,
              icon: Icon(LucideIcons.ellipsis, color: p.ink2),
              color: p.card2,
              onSelected: _menu,
              itemBuilder: (_) => [
                for (final (choice, label) in const [
                  (_Menu.newChat, HarrySheetCopy.menuNew),
                  (_Menu.past, HarrySheetCopy.menuPast),
                  (_Menu.delete, HarrySheetCopy.menuDelete),
                  (_Menu.about, HarrySheetCopy.menuAbout),
                ])
                  PopupMenuItem(
                    value: choice,
                    child: Text(label, style: F.body.copyWith(color: p.ink)),
                  ),
              ],
            ),
          ],
        ),
      ],
    ),
  );

  // ── the chat ───────────────────────────────────────────────────────────────

  String get _hey => HarrySheetCopy.hey(widget.name);

  List<Widget> _chatPage(BuildContext c, P p) {
    final items = _s.transcript;
    final on = _s.enabled;
    final out = <Widget>[];
    void gap([double h = S.x3]) => out.add(SizedBox(height: h));

    if (on && !HarryPrefs.noteSeen) {
      out.add(_note(p));
      gap(S.x4);
    }

    if (items.isEmpty) {
      if (on) out.addAll(_welcome(c, p));
    } else {
      final lastUser = items.lastIndexWhere(
        (i) => i.kind == HarryItemKind.user,
      );
      for (var i = 0; i < items.length; i++) {
        out.add(
          KeyedSubtree(
            key: i == lastUser ? _question : null,
            child: _item(c, p, items[i]),
          ),
        );
        gap();
      }
      if (_s.waiting && on) {
        out.add(_working(p, HarrySheetCopy.waiting));
      } else if (on) {
        final last = items.last.kind;
        if (last == HarryItemKind.harry || last == HarryItemKind.chart) {
          out.add(
            _Thumbs(vote: _s.answerThumb, onVote: (up) => _s.thumbAnswer(up)),
          );
        }
        out.add(
          Text(
            HarrySheetCopy.footer,
            textAlign: TextAlign.center,
            style: F.hint.copyWith(color: p.ink3),
          ),
        );
      }
    }

    // What went wrong, said once, under whatever is on screen.
    final String? trouble = !on
        ? harryFailureText(HarryFailure.switchedOff)
        : _s.failure != null
        ? harryFailureText(_s.failure!)
        : _s.busyElsewhere
        ? HarrySheetCopy.busyElsewhere
        : null;
    if (trouble != null) {
      gap();
      out.add(_Line(trouble, key: _trouble));
    }
    if (_notice != null) {
      gap();
      out.add(_Line(_notice!));
    }
    final left = _s.questionsLeft;
    if (on && left != null && left <= 5) {
      gap();
      out.add(
        Text(
          HarrySheetCopy.questionsLeft(left),
          textAlign: TextAlign.center,
          style: F.hint.copyWith(color: p.ink3),
        ),
      );
    }
    return out;
  }

  /// The empty chat: today's greeting, thumbs and three things to ask.
  List<Widget> _welcome(BuildContext c, P p) {
    final greeting = _s.greeting;
    final busy = _s.waiting || _s.busyElsewhere;
    return [
      if (_s.greetingLoading && greeting == null)
        _working(p, HarrySheetCopy.waitingGreeting)
      else if (greeting != null) ...[
        Text('$_hey$greeting', style: F.lead.copyWith(color: p.ink)),
        if (!_s.greetingLocal) ...[
          const SizedBox(height: S.x1),
          _Thumbs(vote: _s.greetingThumb, onVote: (up) => _s.thumbGreeting(up)),
        ],
      ] else if (_s.greetingFailure != null)
        _Line(harryFailureText(_s.greetingFailure!)),
      const SizedBox(height: S.x3),
      Wrap(
        spacing: S.x2,
        runSpacing: S.x2,
        children: [
          for (final q in HarrySheetCopy.suggestions)
            _Chip(q, onTap: busy ? null : () => _send(q)),
        ],
      ),
    ];
  }

  Widget _note(P p) => Container(
    width: double.infinity,
    padding: const EdgeInsets.fromLTRB(S.x4, S.x3, S.x4, S.x1),
    decoration: BoxDecoration(color: p.card, borderRadius: R.rLg),
    foregroundDecoration: p.cardEdge(),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(HarrySheetCopy.note, style: F.copy.copyWith(color: p.ink2)),
        Pressable(
          onTap: () {
            HarryPrefs.markNoteSeen();
            setState(() {});
          },
          child: Text(
            HarrySheetCopy.noteGotIt,
            style: F.copy.copyWith(
              color: p.on(C.accent),
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _item(BuildContext c, P p, HarryItem item) {
    final text = item.text ?? '';
    switch (item.kind) {
      case HarryItemKind.user:
        return Align(
          alignment: Alignment.centerRight,
          child: Container(
            margin: const EdgeInsets.only(left: S.x10),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: const BoxDecoration(
              color: C.avatarFill,
              borderRadius: BorderRadius.only(
                topLeft: Radius.circular(R.tileHero),
                topRight: Radius.circular(R.tileHero),
                bottomLeft: Radius.circular(R.tileHero),
                bottomRight: Radius.circular(S.x1),
              ),
            ),
            child: Text(text, style: F.body.copyWith(color: p.ink)),
          ),
        );
      case HarryItemKind.greeting:
        return _Answer('$_hey$text');
      case HarryItemKind.harry:
        return _Answer(text);
      case HarryItemKind.chart:
        return CoachFigure(spec: item.chart!.toJson());
      case HarryItemKind.note:
        return Text(text, style: F.cap.copyWith(color: p.ink3));
    }
  }

  Widget _working(P p, String words) => Semantics(
    liveRegion: true,
    child: Row(
      children: [
        FadeTransition(
          opacity: Tween<double>(begin: 1, end: .35).animate(_pulse),
          child: const HarryMark(size: 28),
        ),
        const SizedBox(width: S.x3),
        Expanded(
          child: Text(words, style: F.cap.copyWith(color: p.ink2)),
        ),
      ],
    ),
  );

  // ── past chats ─────────────────────────────────────────────────────────────

  List<Widget> _pastPage(BuildContext c, P p) {
    final chats = _chats;
    final today = todayLabel();
    String when(HarryChatMeta m) {
      if (m.id == _s.runningId) return HarrySheetCopy.pastAnswering;
      final at = DateTime.fromMillisecondsSinceEpoch(m.updatedAt);
      return dayLabelOf(at) == today
          ? DateFormat.Hm().format(at)
          : DateFormat('d MMM').format(at);
    }

    return [
      Pressable(
        semanticLabel: HarrySheetCopy.pastBack,
        onTap: () => setState(() => _past = false),
        child: Row(
          children: [
            Icon(LucideIcons.chevronLeft, size: 20, color: p.ink2),
            const SizedBox(width: S.x1),
            Expanded(
              child: Text(
                HarrySheetCopy.pastTitle,
                style: F.section.copyWith(color: p.ink),
              ),
            ),
          ],
        ),
      ),
      if (chats != null && chats.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: S.x4),
          child: Text(
            HarrySheetCopy.pastEmpty,
            style: F.body.copyWith(color: p.ink2),
          ),
        ),
      for (final m in chats ?? const <HarryChatMeta>[]) ...[
        Divider(color: p.line, height: 1),
        Pressable(
          onTap: () => _openChat(m.id),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: S.x3),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    m.title.isEmpty ? HarrySheetCopy.pastUntitled : m.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: F.body.copyWith(color: p.ink),
                  ),
                ),
                const SizedBox(width: S.x3),
                Text(when(m), style: F.hint.copyWith(color: p.ink3)),
              ],
            ),
          ),
        ),
      ],
    ];
  }

  // ── the message box ────────────────────────────────────────────────────────

  Widget _composer(BuildContext c, P p, MediaQueryData media) {
    final canSend = !_s.waiting && !_s.busyElsewhere;
    final edge = OutlineInputBorder(
      borderRadius: R.rPill,
      borderSide: BorderSide(color: C.harry.withValues(alpha: .53)),
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(
        18,
        S.x2,
        18,
        media.padding.bottom > S.x4 ? media.padding.bottom : S.x4,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: TextField(
              controller: _box,
              focusNode: _focus,
              minLines: 1,
              maxLines: bigText(c) ? 2 : 4,
              maxLength: 2000,
              textInputAction: TextInputAction.send,
              textCapitalization: TextCapitalization.sentences,
              onSubmitted: (_) {
                _send();
                // Keep the keyboard for the next question.
                _focus.requestFocus();
              },
              style: F.body.copyWith(color: p.ink),
              cursorColor: C.harry,
              decoration: InputDecoration(
                hintText: HarrySheetCopy.boxHint,
                hintStyle: F.body.copyWith(color: p.ink3),
                counterText: '',
                isDense: true,
                filled: true,
                fillColor: C.harryBox,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 13,
                ),
                border: edge,
                enabledBorder: edge,
                focusedBorder: edge.copyWith(
                  borderSide: const BorderSide(color: C.harry),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Pressable(
            semanticLabel: HarrySheetCopy.send,
            onTap: canSend ? _send : null,
            child: Opacity(
              opacity: canSend ? 1 : .45,
              child: Container(
                width: S.x12,
                height: S.x12,
                decoration: const BoxDecoration(
                  color: C.accent,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  LucideIcons.arrowUp,
                  size: 22,
                  color: C.onAccent,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The small "AI" label beside his name: blue outline, as in the mock-up.
class _AiPill extends StatelessWidget {
  const _AiPill();

  @override
  Widget build(BuildContext c) => Container(
    padding: const EdgeInsets.symmetric(horizontal: S.x2, vertical: 1),
    decoration: BoxDecoration(
      borderRadius: R.rPill,
      border: Border.all(color: C.harry.withValues(alpha: .53)),
    ),
    child: Text(HarrySheetCopy.aiPill, style: F.tick.copyWith(color: C.harry)),
  );
}

/// One answer from Harry: paragraphs, bold, and bullet or numbered lists.
class _Answer extends StatelessWidget {
  final String text;
  const _Answer(this.text);

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final style = F.body.copyWith(color: p.ink, height: 1.5);
    Widget words(HarryBlock b) => Text.rich(
      TextSpan(
        children: [
          for (final s in b.spans)
            TextSpan(
              text: s.text,
              style: s.bold
                  ? const TextStyle(fontWeight: FontWeight.w700)
                  : null,
            ),
        ],
      ),
      style: style,
    );
    final blocks = parseHarryAnswer(text);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < blocks.length; i++) ...[
          if (i > 0)
            SizedBox(
              height:
                  blocks[i].kind == HarryBlockKind.paragraph ||
                      blocks[i - 1].kind == HarryBlockKind.paragraph
                  ? S.x2
                  : S.x1,
            ),
          if (blocks[i].kind == HarryBlockKind.paragraph)
            words(blocks[i])
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(left: S.x1, right: S.x2),
                  child: Text(
                    blocks[i].kind == HarryBlockKind.bullet
                        ? '•'
                        : blocks[i].marker,
                    style: style.copyWith(color: p.ink2),
                  ),
                ),
                Expanded(child: words(blocks[i])),
              ],
            ),
        ],
      ],
    );
  }
}

/// A plain line from the app: an error, or what a menu action did.
class _Line extends StatelessWidget {
  final String text;
  const _Line(this.text, {super.key});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Semantics(
      liveRegion: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: S.x4, vertical: S.x3),
        decoration: BoxDecoration(color: p.card2, borderRadius: R.rTile),
        child: Text(text, style: F.copy.copyWith(color: p.ink)),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  final String text;
  final VoidCallback? onTap;
  const _Chip(this.text, {this.onTap});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Pressable(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          borderRadius: R.rPill,
          border: Border.all(color: p.chipLine),
        ),
        child: Text(
          text,
          style: F.cap.copyWith(color: onTap == null ? p.ink3 : p.ink),
        ),
      ),
    );
  }
}

/// Thumbs up and down. One vote: after it, the chosen thumb stays lit.
class _Thumbs extends StatelessWidget {
  final bool? vote;
  final ValueChanged<bool> onVote;
  const _Thumbs({required this.vote, required this.onVote});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    Widget thumb(bool up) => Semantics(
      selected: vote == up,
      child: Pressable(
        semanticLabel: up ? HarrySheetCopy.thumbUp : HarrySheetCopy.thumbDown,
        onTap: vote == null ? () => onVote(up) : null,
        child: Icon(
          up ? LucideIcons.thumbsUp : LucideIcons.thumbsDown,
          size: 20,
          color: vote == up ? C.harry : p.ink2,
        ),
      ),
    );
    return Row(children: [thumb(true), thumb(false)]);
  }
}

/// The sheet's background: Harry's blue glowing from the top-left corner and
/// fading into the card colour. The pinned header paints the same thing over
/// the same origin, so a chat scrolls away under it without a seam.
class _GlowPainter extends CustomPainter implements GuideDecoration {
  _GlowPainter(this.radius, this.card);
  final double radius;
  final Color card;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawRect(
    Offset.zero & size,
    Paint()
      ..shader = RadialGradient(
        colors: [C.harryGlow, card],
        stops: const [0, .6],
      ).createShader(Rect.fromCircle(center: Offset.zero, radius: radius)),
  );

  @override
  bool shouldRepaint(_GlowPainter old) =>
      old.radius != radius || old.card != card;
}

/// The sheet's 1 px top edge, like a card's.
class _EdgePainter extends CustomPainter implements GuideDecoration {
  _EdgePainter(this.color);
  final Color? color;

  @override
  void paint(Canvas canvas, Size size) {
    final c = color;
    if (c == null) return;
    canvas.drawRRect(
      RRect.fromRectAndCorners(
        Rect.fromLTWH(.5, .5, size.width - 1, size.height + R.xxl),
        topLeft: const Radius.circular(R.xxl),
        topRight: const Radius.circular(R.xxl),
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..color = c,
    );
  }

  @override
  bool shouldRepaint(_EdgePainter old) => old.color != color;
}
