// harry_markup.dart — the little formatting an answer from Harry may carry:
// bold, bullet lists and numbered lists. Nothing else.
//
// An answer is text written by an AI, so it is treated as untrusted. This is
// deliberately not a Markdown renderer: there is no code here that could load
// an image or open a link. `![alt](url)` and `[text](url)` are shown as their
// words only, and the address is dropped.

enum HarryBlockKind { paragraph, bullet, numbered }

/// A run of text, bold or not.
typedef HarrySpan = ({String text, bool bold});

class HarryBlock {
  const HarryBlock(this.kind, this.spans, {this.marker = ''});
  final HarryBlockKind kind;
  final List<HarrySpan> spans;

  /// "1." for a numbered item; empty otherwise.
  final String marker;

  String get text => spans.map((s) => s.text).join();
}

final _bullet = RegExp(r'^\s*[-*•]\s+(.*)$');
final _numbered = RegExp(r'^\s*(\d{1,3})[.)]\s+(.*)$');
final _heading = RegExp(r'^\s*#{1,6}\s+(.*)$');
final _image = RegExp(r'!\[([^\]]*)\]\([^)]*\)');
final _link = RegExp(r'\[([^\]]+)\]\([^)]*\)');
final _bold = RegExp(r'\*\*(.+?)\*\*|__(.+?)__');
final _italic = RegExp(r'(?<![*\w])\*(?!\s)([^*\n]+?)(?<!\s)\*(?![*\w])');

List<HarrySpan> _spans(String line, {bool allBold = false}) {
  var s = line
      .replaceAllMapped(_image, (m) => m[1] ?? '')
      .replaceAllMapped(_link, (m) => m[1] ?? '')
      .replaceAll('`', '');
  final out = <HarrySpan>[];
  void add(String t, bool bold) {
    t = t.replaceAllMapped(_italic, (m) => m[1] ?? '');
    if (t.isNotEmpty) out.add((text: t, bold: bold || allBold));
  }

  var at = 0;
  for (final m in _bold.allMatches(s)) {
    add(s.substring(at, m.start), false);
    add(m[1] ?? m[2] ?? '', true);
    at = m.end;
  }
  add(s.substring(at), false);
  return out;
}

/// Splits [answer] into paragraphs and list items.
List<HarryBlock> parseHarryAnswer(String answer) {
  final blocks = <HarryBlock>[];
  final para = <String>[];
  void flush() {
    if (para.isEmpty) return;
    blocks.add(HarryBlock(HarryBlockKind.paragraph, _spans(para.join(' '))));
    para.clear();
  }

  for (final raw in answer.replaceAll('\r\n', '\n').split('\n')) {
    final line = raw.trimRight();
    if (line.trim().isEmpty) {
      flush();
      continue;
    }
    final h = _heading.firstMatch(line);
    final b = _bullet.firstMatch(line);
    final n = _numbered.firstMatch(line);
    if (h != null) {
      flush();
      blocks.add(HarryBlock(
          HarryBlockKind.paragraph, _spans(h[1]!, allBold: true)));
    } else if (b != null) {
      flush();
      blocks.add(HarryBlock(HarryBlockKind.bullet, _spans(b[1]!)));
    } else if (n != null) {
      flush();
      blocks.add(HarryBlock(HarryBlockKind.numbered, _spans(n[2]!),
          marker: '${n[1]}.'));
    } else {
      para.add(line.trim());
    }
  }
  flush();
  return [
    for (final b in blocks)
      if (b.spans.isNotEmpty) b,
  ];
}
