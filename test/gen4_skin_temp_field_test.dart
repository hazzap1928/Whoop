// WHOOP 4 skin temperature is the u16 at byte 72 of a v24 record, in tenths
// of a degree C. The u16 at byte 68 (`skin_temp_raw`) is not a temperature
// and nothing may read it as one.
//
// The three records below are real ones, copied from the protocol package's
// decode_parity_cases.json (kind r24). Across that file byte 72 runs from 348
// to 354 while byte 68 runs from 562 to 962.

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/derive_prepare.dart';
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/data/models.dart';
import 'package:openstrap_edge/data/v24_skin_temp.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _real348 =
    '2f1805cf3ded019762d269107d805454016d00000000000000000000308c0fdc2079473d9af9cfbde13a94be2954823f00c0e2c69af9cfbde13a94be2954823f28029602a90398025c01000b010c020c0000000000140001600c000000000000';
const _real350 =
    '2f1805f13ced01c261d2698848805454016202d802f5010000000000609f0fff80de233d3dda19be5c87a9be7b14803f0020dc463dda19be5c87a9be7b14803f16028402bc0286025e01000b010c020c0000000000370001510c000000000000';
const _real354 =
    '2f1805c0b4ed0187d6d269402b80545e014601a4030000000000004000c32aff80f11b3c9aa1353f00fc253f14cea0bd00004ec69aa1353f00fc253f14cea0bd10029b02b6039d0262015009010c020c10000000000000046818000000000000';

Uint8List _bytes(String hex) => Uint8List.fromList([
      for (var i = 0; i < hex.length; i += 2)
        int.parse(hex.substring(i, i + 2), radix: 16),
    ]);

int _u16(Uint8List b, int at) => b[at] | (b[at + 1] << 8);

Sample _sample(int ts, int counter, {int? cand}) => Sample(
      tsEpoch: ts,
      counter: counter,
      hr: 60,
      rrIntervalsMs: const [1000],
      ax: 0.1,
      ay: 0.2,
      az: 0.9,
      spo2RedRaw: 1,
      spo2IrRaw: 2,
      skinTempRaw: 937, // byte 68: stored, never a temperature
      skinTempCand: cand,
    );

RawRecord _raw(int ts, int counter) => RawRecord(
      counter: counter,
      packetType: 47,
      hex: 'feed$counter',
      capturedAt: ts * 1000,
      recTs: ts,
    );

Future<List<String>> _columns(Database db, String table) async => [
      for (final c in await db.rawQuery('PRAGMA table_info($table)'))
        c['name'] as String,
    ];

void main() {
  group('v24SkinTempCand', () {
    test('real records read 34.8, 35.0 and 35.4 °C from byte 72', () {
      expect(v24SkinTempCand(_bytes(_real348)), 348);
      expect(v24SkinTempCand(_bytes(_real350)), 350);
      expect(v24SkinTempCand(_bytes(_real354)), 354);
      // Not byte 68, which on the same records reads 937, 700 and 950.
      expect(_u16(_bytes(_real348), 68), 937);
      expect(_u16(_bytes(_real350), 68), 700);
      expect(_u16(_bytes(_real354), 68), 950);
    });

    test('a short record has no temperature', () {
      final b = _bytes(_real348);
      expect(v24SkinTempCand(Uint8List.sublistView(b, 0, 95)), isNull);
      expect(v24SkinTempCand(Uint8List(0)), isNull);
      // One byte too long is not a v24 record either.
      expect(v24SkinTempCand(Uint8List.fromList([...b, 0])), isNull);
    });

    test('a v12 or v25 record has no temperature', () {
      for (final version in [12, 25]) {
        final b = _bytes(_real348)..[1] = version;
        expect(v24SkinTempCand(b), isNull, reason: 'version $version');
      }
    });

    test('another packet type has no temperature', () {
      final b = _bytes(_real348)..[0] = 0x2e;
      expect(v24SkinTempCand(b), isNull);
    });

    test('wrong slot bits at 74, 76 or 78 mean no temperature', () {
      for (final at in [74, 76, 78]) {
        final b = _bytes(_real348);
        b[at] = (b[at] & 0xf0) | ((b[at] + 1) & 0x0f);
        expect(v24SkinTempCand(b), isNull, reason: 'byte $at');
      }
    });
  });

  group('scale', () {
    test('WHOOP 4 is tenths of a degree, the others hundredths', () {
      expect(skinTempCountsPerC('gen4'), 10);
      expect(skinTempCountsPerC('gen5'), 100);
      expect(skinTempCountsPerC('colmi'), 100);
      // No device stamp: nothing says which scale the counts are in.
      expect(skinTempCountsPerC(null), isNull);
    });
  });

  group('substrate', () {
    test('a row with byte 72 carries it', () {
      final sub = substrateFromDecodedPage([
        for (var t = 0; t < 3; t++)
          {
            'rec_ts': 1000 + t,
            'hr': 60,
            'skin_temp_raw': 937,
            'skin_temp_cand': 348 + t,
          },
      ], const []);
      expect(sub.skinTemp, [348, 349, 350]);
    });

    test('a row with byte 68 but no byte 72 gives no temperature', () {
      final sub = substrateFromDecodedPage([
        for (var t = 0; t < 3; t++)
          {'rec_ts': 2000 + t, 'hr': 60, 'skin_temp_raw': 937},
      ], const []);
      expect(sub.skinTemp, [0, 0, 0],
          reason: '0 is the absent sentinel; byte 68 must never stand in');
    });
  });

  group('decoded_onehz.skin_temp_cand', () {
    setUpAll(() {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    });

    tearDown(() async {
      await LocalDb.close();
    });

    Future<String> fresh(String name) async {
      await LocalDb.close();
      LocalDb.dbName = name;
      final path = p.join(await databaseFactory.getDatabasesPath(), name);
      await databaseFactory.deleteDatabase(path);
      return path;
    }

    test('the reading is stored, and a record without one stores NULL',
        () async {
      await fresh('gen4_skin_temp_store.db');
      await LocalDb.commitSyncBatch(
        [_raw(1000, 1), _raw(1001, 2)],
        [_sample(1000, 1, cand: 348), _sample(1001, 2)],
      );
      final db = await LocalDb.instance;
      final rows = await db.rawQuery(
          'SELECT rec_ts, skin_temp_cand AS c, skin_temp_raw AS r '
          'FROM decoded_onehz ORDER BY rec_ts');
      expect([for (final r in rows) r['c']], [348, null]);
      // The old column and what it holds are left alone.
      expect([for (final r in rows) r['r']], [937, 937]);
    });

    test('upgrading an existing database keeps every row and adds the column '
        'empty', () async {
      final path = await fresh('gen4_skin_temp_upgrade.db');
      await LocalDb.commitSyncBatch(
        [for (var i = 0; i < 50; i++) _raw(5000 + i, i + 1)],
        [for (var i = 0; i < 50; i++) _sample(5000 + i, i + 1, cand: 340)],
      );
      final before = await (await LocalDb.instance).rawQuery(
          'SELECT rec_ts, hr, skin_temp_raw FROM decoded_onehz ORDER BY rec_ts');
      expect(before, hasLength(50));
      await LocalDb.close();

      // Put the file back to how the shipped build left it: no such column.
      final old = await databaseFactory.openDatabase(path);
      await old.execute('ALTER TABLE decoded_onehz DROP COLUMN skin_temp_cand');
      expect(await _columns(old, 'decoded_onehz'),
          isNot(contains('skin_temp_cand')));
      await old.close();

      final db = await LocalDb.instance;
      expect(await _columns(db, 'decoded_onehz'), contains('skin_temp_cand'));
      final after = await db.rawQuery(
          'SELECT rec_ts, hr, skin_temp_raw FROM decoded_onehz ORDER BY rec_ts');
      expect(after, before);
      // Never backfilled: an old row has no byte 72 to offer.
      expect(
          (await db.rawQuery('SELECT COUNT(*) AS n FROM decoded_onehz '
                  'WHERE skin_temp_cand IS NOT NULL'))
              .first['n'],
          0);
      expect((await LocalDb.schemaHealth())['ok'], isTrue);
    });
  });
}
