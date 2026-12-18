import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart';

import '../helpers/app_paths.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory home;
  late Set<String> files;

  setUpAll(() async {
    home = Directory.systemTemp.createTempSync('flclash-backup-rules-');
    await useAppPaths(home);
    final usage = basename(await appPath.usageDatabasePath);
    files = {
      usage,
      '$usage-wal',
      '$usage-shm',
      '$usage-journal',
      'database.sqlite',
      'database.sqlite-wal',
      'database.sqlite-shm',
      'database.sqlite-journal',
      'shared_preferences.json',
      'config.yaml',
      'mitm',
      'tailscale',
    };
  });

  tearDownAll(() {
    if (home.existsSync()) home.deleteSync(recursive: true);
  });

  String read(String path) =>
      File(join('android/app/src/main', path)).readAsStringSync();

  Set<String> excluded(String xml, String section, {String domain = 'file'}) {
    final block = RegExp('<$section>(.*?)</$section>', dotAll: true);
    final scope = block.firstMatch(xml)?.group(1) ?? '';
    return RegExp(
      '<exclude domain="$domain" path="([^"]+)"',
    ).allMatches(scope).map((match) => match.group(1)!).toSet();
  }

  test(
    'traffic statistics and sensitive state stay out of every Android backup',
    () {
      final manifest = read('AndroidManifest.xml');
      expect(
        manifest,
        contains('android:fullBackupContent="@xml/backup_rules"'),
      );
      expect(
        manifest,
        contains('android:dataExtractionRules="@xml/data_extraction_rules"'),
      );

      final backup = read('res/xml/backup_rules.xml');
      expect(excluded(backup, 'full-backup-content'), files);
      expect(
        excluded(backup, 'full-backup-content', domain: 'sharedpref'),
        {'.'},
      );
      final extraction = read('res/xml/data_extraction_rules.xml');
      expect(excluded(extraction, 'cloud-backup'), files);
      expect(excluded(extraction, 'cloud-backup', domain: 'sharedpref'), {'.'});
      expect(excluded(extraction, 'device-transfer'), files);
      expect(
        excluded(extraction, 'device-transfer', domain: 'sharedpref'),
        {'.'},
      );
    },
  );
}
