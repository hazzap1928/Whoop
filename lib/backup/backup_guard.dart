// backup_guard.dart — the never-send list, enforced in two places.
//
//   1. WHAT IS READ. [kBackupReadableTables] is the complete list of local
//      tables the backup may query. The reader asserts every query against
//      it, so a table that is not on the list cannot be read by accident.
//   2. WHAT IS SENT. [sanitizeForBackup] walks every outgoing record and drops
//      any field whose name is on [isForbiddenBackupKey]. The stored day
//      payloads hold none of these today (checked against a real database);
//      this is the net for the day an engine change adds one.
//
// Never sent: her name or profile details, GPS / location, journal, food,
// medication, cycle tracking, ECG, Apple Health imports, anything from the AI
// coach.

/// Every local table the backup is allowed to read. Read only.
const Set<String> kBackupReadableTables = {
  'decoded_onehz', // 1 Hz heart rate → averaged per minute before sending
  'input_rev', // which 15-minute stretches of 1 Hz data changed
  'day_result', // one stored result per day
  'metric_series', // the per-day figures the trend screens read
  'metric_method', // where each figure came from
  'sleep_override', // "Not sleep" / corrected sleep times
  'sleep_nap', // logged and rejected naps
  'sessions', // workouts (the route lives in another table, never read)
  'band_battery', // latest band battery %, for the run log
  'sync_cursor', // last band sync time, for the run log
};

/// Tables that hold something on the never-send list. Listed so a test can
/// prove none of them ever becomes readable.
///
/// Naming `observation` here is a ban, not a read: nothing in the backup
/// queries it, and nothing computed reads it (OBSERVATION_SPEC §3;
/// `observation_isolation_test` allows this file for that reason only).
const Set<String> kBackupForbiddenTables = {
  'workout_route',
  'workout_split',
  'journal',
  'journal_metric',
  'journal_field_def',
  'food_entry',
  'food_def',
  'med_def',
  'med_dose',
  'cycle_log',
  'cycle_symptom',
  'ecg_reading',
  'ecg_reading_packet',
  'ecg_raw_packet',
  'imported_measurement',
  'imported_workout',
  'observation',
  'external_hr',
  'lab_result',
  'lab_marker_def',
  'notifications',
};

const Set<String> _forbiddenExact = {
  // location
  'lat', 'lng', 'lon', 'latitude', 'longitude', 'gps', 'route', 'polyline',
  'location', 'altitude', 'coords', 'coordinates',
  // who she is
  'name', 'first_name', 'last_name', 'full_name', 'email', 'phone', 'dob',
  'date_of_birth', 'birthday', 'birth_year', 'age', 'sex', 'gender', 'weight',
  'weight_kg', 'height', 'height_cm', 'profile',
  // free text and logs she wrote
  'title', 'journal', 'tags', 'food', 'meal', 'meals', 'medication',
  'medications', 'meds', 'symptoms',
  // cycle tracking, ECG, coach
  'cycle_log', 'cycle_phase', 'cycle_day', 'period_start', 'period_end',
  'ecg', 'coach',
};

const List<String> _forbiddenPrefixes = [
  'gps_', 'route_', 'location_', 'journal_', 'food_', 'med_', 'ecg_',
  'coach_', 'profile_',
];

/// True when a field with this name must never leave the phone.
///
/// Sleep "cycles" (`cycles`, `cycle_count`, `cycle_series`) are sleep-stage
/// cycles, not cycle tracking, and are allowed.
bool isForbiddenBackupKey(String key) {
  final k = key.toLowerCase();
  if (_forbiddenExact.contains(k)) return true;
  for (final p in _forbiddenPrefixes) {
    if (k.startsWith(p)) return true;
  }
  return false;
}

/// The result of [sanitizeForBackup]: the cleaned value and how many fields
/// were dropped from it.
class Sanitized {
  final Object? value;
  final int dropped;
  const Sanitized(this.value, this.dropped);
}

/// A deep copy of [value] with every forbidden field removed. Never throws:
/// anything that is not JSON-shaped is replaced by its string form.
Sanitized sanitizeForBackup(Object? value) {
  var dropped = 0;
  Object? walk(Object? v) {
    if (v is Map) {
      final out = <String, Object?>{};
      for (final e in v.entries) {
        final k = e.key.toString();
        if (isForbiddenBackupKey(k)) {
          dropped++;
          continue;
        }
        out[k] = walk(e.value);
      }
      return out;
    }
    if (v is List) return [for (final x in v) walk(x)];
    if (v is double) return v.isFinite ? v : null; // NaN is not valid JSON
    if (v == null || v is num || v is bool || v is String) return v;
    return v.toString();
  }

  return Sanitized(walk(value), dropped);
}
