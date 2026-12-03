// Snag S8: the row says "EmmaFit backups", the folder on disk does not move.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/auto_backup.dart';
import 'package:openstrap_edge/l10n/app_localizations.dart';

void main() {
  test('the folder on disk keeps its name', () {
    expect(kBackupDirName, 'OpenStrap Backups');
  });

  test('the visible name is EmmaFit in every catalogue', () {
    for (final code in ['en', 'de', 'es', 'fr', 'hi', 'ru', 'th', 'zh']) {
      final arb = jsonDecode(File('lib/l10n/app_$code.arb').readAsStringSync())
          as Map<String, dynamic>;
      expect(arb['dataBackupDefaultFolderName'], contains('EmmaFit'),
          reason: code);
      final l = lookupAppLocalizations(Locale(code));
      final row = l.dataHowOftenSub(l.dataBackupDefaultFolderName, 7);
      expect(row, contains('EmmaFit'), reason: code);
      expect(row, isNot(contains('OpenStrap')), reason: code);
    }
    expect(lookupAppLocalizations(const Locale('en')).dataBackupDefaultFolderName,
        'EmmaFit backups');
  });
}
