// Metric — the canonical {value, unit, confidence, tier, label, inputs_used}
// shape every backend metric returns (see CONFIDENCE.md §6). Parsed defensively:
// the backend is finalized in parallel, so any field may be missing.

/// Confidence/honesty tier from CONFIDENCE.md.
enum MetricTier { authoritative, high, estimate, relative, unknown }

MetricTier _tierFrom(Object? raw) {
  switch (raw?.toString().toUpperCase()) {
    // 'AUTH' is the string the analytics package actually emits
    // (`Tier.auth` in lib/src/onehz/types.dart) — 'AUTHORITATIVE' was our own
    // invention and matched nothing. Until this line, every user-stated fact
    // (the manual sleep override at derivation_engine.dart writes
    // `tier: ana.Tier.auth`) parsed to MetricTier.unknown and lost its tier on
    // the way to the screen. Both spellings are accepted so old stored
    // day_result rows keep parsing.
    case 'AUTH':
    case 'AUTHORITATIVE':
      return MetricTier.authoritative;
    case 'HIGH':
      return MetricTier.high;
    case 'ESTIMATE':
      return MetricTier.estimate;
    case 'RELATIVE':
      return MetricTier.relative;
    default:
      return MetricTier.unknown;
  }
}

class Metric {
  final num? value;
  final String? unit;
  final double confidence; // 0..1
  final MetricTier tier;
  final String? label;
  final List<String> inputsUsed;
  final bool beta;

  /// Optional honesty / machine-readable note from the metric envelope. Carries
  /// the `need_baseline:have=H,need=N` convention for baseline-gated abstentions
  /// so the UI can render "Need N more nights" instead of a bare "—".
  final String? note;

  const Metric({
    this.value,
    this.unit,
    this.confidence = 0,
    this.tier = MetricTier.unknown,
    this.label,
    this.inputsUsed = const [],
    this.beta = false,
    this.note,
  });

  /// Parsed `need_baseline:have=H,need=N` → remaining nights (need − have, ≥1),
  /// or null when this metric is not a baseline-gated abstention. Drives the
  /// "Need N more nights" copy.
  int? get needMoreNights => needMoreNightsFromNote(note);

  /// A metric with no real data — renders as "—".
  static const empty = Metric();

  /// True when there's no number to show. CONFIDENCE rule #1.
  bool get isEmpty => value == null || confidence <= 0;

  bool get isEstimate => tier == MetricTier.estimate;
  bool get isRelative => tier == MetricTier.relative;

  /// Normalized 0..1 for ring color, given a max scale (e.g. 21 for strain,
  /// 100 for readiness). Clamped.
  double normalized(num max) {
    final v = value;
    if (v == null || max == 0) return double.nan;
    return (v / max).clamp(0.0, 1.0).toDouble();
  }

  /// Parse from a metric object OR from a bare scalar with an external `flags`
  /// entry ({c, tier, label}) — daily/sleep rows carry per-metric flags.
  factory Metric.parse(Object? raw, {Map<String, dynamic>? flag}) {
    // Case A: the metric is itself an object.
    if (raw is Map) {
      final m = raw.cast<String, dynamic>();
      return Metric(
        value: _num(m['value']),
        unit: m['unit']?.toString(),
        confidence: _dbl(m['confidence']),
        tier: _tierFrom(m['tier']),
        label: m['label']?.toString(),
        inputsUsed: _list(m['inputs_used']),
        beta: _bool(m['beta']) || _tierFrom(m['tier']) == MetricTier.estimate,
        note: m['note']?.toString(),
      );
    }
    // Case B: a scalar value + a separate flags entry {c, tier, label, beta}.
    final f = flag ?? const {};
    final tier = _tierFrom(f['tier']);
    return Metric(
      value: _num(raw),
      unit: f['unit']?.toString(),
      confidence: f.containsKey('c')
          ? _dbl(f['c'])
          : (raw == null ? 0.0 : 1.0), // bare value with no flag → assume known
      tier: tier,
      label: f['label']?.toString(),
      inputsUsed: _list(f['inputs_used']),
      beta: _bool(f['beta']) || _bool(f['x']) || tier == MetricTier.estimate,
    );
  }

  static num? _num(Object? v) {
    if (v is num) return v;
    if (v is String) return num.tryParse(v);
    return null;
  }

  static double _dbl(Object? v) {
    if (v is num) return v.toDouble();
    if (v is String) return double.tryParse(v) ?? 0;
    return 0;
  }

  static bool _bool(Object? v) => v == true || v == 1 || v == '1' || v == 'true';

  static List<String> _list(Object? v) {
    if (v is List) return v.map((e) => e.toString()).toList();
    return const [];
  }
}

/// Parse the analytics `need_baseline:have=H,need=N` note convention into the
/// number of additional nights still required (need − have, floored at 1), or
/// null if [note] isn't a need_baseline note. Lets any screen turn a baseline-
/// gated abstention into "Need N more nights" copy.
int? needMoreNightsFromNote(String? note) {
  if (note == null || !note.contains('need_baseline:')) return null;
  final m = RegExp(r'have=(\d+),need=(\d+)').firstMatch(note);
  if (m == null) return null;
  final have = int.tryParse(m.group(1)!);
  final need = int.tryParse(m.group(2)!);
  if (have == null || need == null) return null;
  final remaining = need - have;
  return remaining < 1 ? 1 : remaining;
}

/// The two numbers behind the same note — nights banked and nights needed.
///
/// A baseline gate is the only absence that is PROGRESS rather than a gap, so
/// it is the only one a ring can honestly draw: an arc at have/need is going
/// somewhere, where an arc at zero would be a low score. Null for every other
/// note, which is what keeps that arc off an absence that is not progress.
({int have, int need})? baselineCountsFromNote(String? note) {
  if (note == null || !note.contains('need_baseline:')) return null;
  final m = RegExp(r'have=(\d+),need=(\d+)').firstMatch(note);
  if (m == null) return null;
  final have = int.tryParse(m.group(1)!);
  final need = int.tryParse(m.group(2)!);
  if (have == null || need == null || need <= 0) return null;
  return (have: have, need: need);
}

/// A natural-language "need more data" message from a need_baseline note.
/// [unit] picks the wording: 'nights' (sleep/recovery/HRV-baseline metrics) →
/// "Need N more nights"; 'days' (activity/fitness) → "Wear N more days to
/// unlock". Returns null when [note] isn't a need_baseline note.
String? needMessageFromNote(String? note, {String unit = 'nights'}) {
  final n = needMoreNightsFromNote(note);
  if (n == null) return null;
  if (unit == 'days') {
    return 'Wear $n more day${n == 1 ? '' : 's'} to unlock';
  }
  return 'Need $n more night${n == 1 ? '' : 's'}';
}

/// Machine-readable note token — `key:arg`, no space after the colon. The
/// pipeline's prose notes ('refused: the red and IR channels …') keep theirs,
/// which is what tells the two apart.
final _machineNote = RegExp(r'^[a-z][a-z0-9_]*:\S');

final _noteCounts = RegExp(r'have=(\d+),need=(\d+)');
final _noteInput = RegExp(r'name=([a-z0-9_]+)');

/// `need_input:name=X` → the missing INPUT, named in words the user can act on.
/// The input, never the metric that wanted it: "calories" is not something
/// anyone can go and fix, "your weight" is. A name with no sentence here falls
/// through to null and the card says it does not know — which is correct, and
/// is the only safe default for a key added after this map was written.
const _inputWhy = {
  'age': 'Your age is not on file, and this is worked out from it.',
  'weight_kg': 'Your weight is not on file, and this is worked out from it.',
  'height_cm': 'Your height is not on file, and this is worked out from it.',
  'sex': 'Your sex is not on file, and the formula behind this needs it.',
  'wake_hr': 'No waking heart rate was recorded for this day.',
  'hr_samples': 'Too few heart-rate samples were recorded to work this out.',
  'resting_hr':
      'There is no resting heart rate from a scored night to measure against.',
  'scored_night': 'There is no scored night to read this from.',
  'nn_beats': 'Too few clean beat-to-beat intervals to work this out.',
  'resp_windows':
      'Too few half-hour stretches of clean breathing through the night to '
          'compare against each other.',
  'skin_temp': 'No skin temperature was recorded for this night.',
  'accel_1hz': 'No motion was recorded alongside the heart rate.',
  // NOT a wait-and-it-fills absence: an imported day has no raw behind it to
  // re-derive from, so the copy must not imply that wearing the band will
  // backfill it. 284 of whoop-5's 287 days are this.
  'imported_day':
      'This day came from an import that only covers the night, so there is '
          'nothing recorded for the waking day.',
  'today_activity':
      'Today has not produced any activity to read yet — nothing has reached '
          'the app for it.',
  'tst_min': 'That night has no total sleep time behind it.',
  'wake_time': 'That night has no wake time behind it.',
  'efficiency': 'That night has no sleep efficiency behind it.',
  'observed_ceiling':
      'The band has not yet held a high enough heart rate through a hard '
          'effort to measure a ceiling from.',
  // DISTINCT from `observed_ceiling`, and the distinction is the whole point:
  // there IS a held ceiling, it is on the screen with its date, and the card
  // would otherwise ask for the thing it is simultaneously showing.
  'maximal_effort':
      'Your highest heart rate so far is well below what your age predicts, '
          'so the zones stay on the age estimate until the band sees a harder '
          'effort.',
  'resting_hr_days':
      'Not enough nights of resting heart rate behind the reserve yet.',
  'manual_zones':
      'You have set your zones manually, so there is no measured reserve '
          'anchor to plot a distribution against.',
  'sessions':
      'Too few recorded sessions to describe a pattern rather than noise.',
};

/// THE REASON THE DATA GAVE, as a sentence — or null when nothing said why.
///
/// A screen may only state a cause it was handed. Notes arrive in two shapes:
/// `key:arg` is machine-readable and gets its sentence written here, and
/// everything else the pipeline emits is already prose and passes through. A
/// machine token nobody has written a sentence for returns NULL rather than
/// being printed raw or paraphrased — the caller then says it does not know,
/// which is the whole point. Inventing a plausible cause is the defect this
/// exists to stop: a false diagnosis with an unactionable fix costs more trust
/// than a bare absence, because the user does the thing and nothing happens.
String? whyFromNote(String? note, {String unit = 'nights'}) {
  final s = note?.trim() ?? '';
  if (s.isEmpty) return null;
  final need = needMessageFromNote(s, unit: unit);
  if (need != null) return need;
  if (s.startsWith('need_input:')) {
    final why = _inputWhy[_noteInput.firstMatch(s)?.group(1)];
    if (why == null) return null;
    final c = _noteCounts.firstMatch(s);
    return c == null ? why : '$why There were ${c[1]}, and it needs ${c[2]}.';
  }
  if (s.startsWith('unknown_device_family')) {
    // `id=none` is an unstamped recording; any other id is a known device
    // this number has no calibration for yet (a wearable with no motion
    // channel, say), and "not stamped" would be false there.
    if (!s.endsWith('id=none') && s.contains('id=')) {
      return 'This number has to be calibrated per device, and there is no '
          'calibration for this one yet, so it is withheld rather than '
          'guessed.';
    }
    return 'These recordings are not stamped with which strap made them, and '
        'this number has to be calibrated per strap, so it is withheld rather '
        'than guessed.';
  }
  // The pipeline's own "we could not attribute this" marker. It exists so an
  // absence never has to borrow a plausible reason, so it renders as no reason.
  if (s == 'unknown_cause') return null;
  if (_machineNote.hasMatch(s)) return null;
  // Snag S11: the pipeline's "there was no night" notes are written for
  // whoever maintains it, not for the person wearing the band. Matched by how
  // they start, because the readiness one can carry a " Refused: …" tail.
  for (final e in _plainWhy.entries) {
    if (s.startsWith(e.key)) return e.value;
  }
  // A note the APP wrote is already a sentence for the user ("Last night is
  // still being worked out.") and is shown as written.
  if (_plainSentence.hasMatch(s) && !_engineMark.hasMatch(s)) return s;
  // Every other prose note is engine text nobody has written plain words for.
  // It is hidden behind one plain line rather than shown raw. Still non-null:
  // callers branch on "the pipeline gave a reason", and it did.
  return unit == 'days' ? kNotEnoughDataDay : kNotEnoughDataNight;
}

/// Reads as a sentence: a capital, then lower case, to a full stop.
final _plainSentence = RegExp(r'^[A-Z][a-z].*\.$', dotAll: true);

/// What engine notes carry and app sentences never do: maths glyphs, an em
/// dash or bracketed aside, or a word in capitals (HRV and ECG excepted).
final _engineMark =
    RegExp(r'[≥≤×°Δ—()]|\b(?!HRV\b|ECG\b)[A-Z]{2,}\b');

const kNotEnoughDataNight = 'Not enough data last night';
const kNotEnoughDataDay = 'Not enough data for this day';

/// [whyFromNote] for the BREATHING-RATE estimator's notes, which get proper
/// sentences because the Health screen shows them on an ordinary night. Kept
/// apart from [_plainWhy] because other estimators start their notes the same
/// way ("too few beats…", "artifact fraction…") and mean something else.
String? respWhyFromNote(String? note) {
  final s = note?.trim() ?? '';
  for (final e in _respWhy.entries) {
    if (s.startsWith(e.key)) return e.value;
  }
  return whyFromNote(note);
}

const _respNoRhythm =
    'No steady breathing rhythm could be picked out last night.';
const _respTiming = "Last night's heartbeat timing wasn't clean enough to "
    'work out a breathing rate.';
const _respWhy = {
  'too few beats': 'Too few clean heartbeats were recorded last night to work '
      'out a breathing rate.',
  'too few green-ADC samples': 'Too few clean heartbeats were recorded last '
      'night to work out a breathing rate.',
  'artifact fraction': "Last night's heart signal was too noisy to work out a "
      'breathing rate.',
  'non-finite beat time': _respTiming,
  'regressing beat time': _respTiming,
  'degenerate beat times': _respTiming,
  'degenerate timestamps': _respTiming,
  'sleeping heart rate': 'Your heart rate was too slow last night for '
      'breathing to be read reliably from it, so no rate is shown.',
  'window spans': 'Too little clean sleep was recorded last night to work out '
      'a breathing rate.',
  'no stable HF respiratory peak': _respNoRhythm,
  'no respiratory-band peak': _respNoRhythm,
  'neither RSA nor RIIV': _respNoRhythm,
  'HF peak unstable': 'The breathing readings through the night disagreed too '
      'much to give one reliable number.',
};

/// Engine prose → the same reason in plain words. Wording only: every entry
/// says what its note says, with the internals taken out. The sentences are
/// also keys in `l10n/display_text.dart`, so change both together.
const _plainWhy = {
  'no readiness inputs present':
      "No sleep was recorded for this night, so recovery can't be scored.",
  'no sleep was scored for this day':
      'No sleep was recorded for this night, and resting heart rate is only '
          'measured while you sleep.',
  'short night: under 3 h of sleep':
      'This night was under 3 hours, which is too short to read a resting '
          'heart rate from.',
  'no sleep-session RMSSD tonight':
      "There is no overnight HRV for this night, so it can't be scored.",
};

/// Pull a per-metric flag map ({c, tier, label, beta}) out of a row's `flags`
/// blob, which may be a JSON string or an already-decoded map.
Map<String, dynamic>? flagFor(Object? flags, String key) {
  if (flags is Map) {
    final v = flags[key];
    if (v is Map) return v.cast<String, dynamic>();
  }
  return null;
}
