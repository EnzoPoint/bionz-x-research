// assets/mods/catalog.json is generated from the Mod Manager's own files
// (src/a6400/mod_manager/catalog.py, tools/mod_manager_ui/) and the French
// in tool/mods_catalog_fr.json by tool/gen_mods_catalog.py. These tests run
// the generator, so the phone's words cannot drift from the computer's.
import 'dart:convert';
import 'dart:io';

import 'package:bionz_look_lab/models/mods_models.dart';
import 'package:flutter_test/flutter_test.dart';

const _tool = 'tool/gen_mods_catalog.py';

/// python3 when this machine has it; the tests are skipped otherwise.
final String? _python = () {
  for (final candidate in ['python3', 'python']) {
    try {
      final r = Process.runSync(candidate, ['--version']);
      if (r.exitCode == 0) return candidate;
    } on ProcessException {
      // Not on this machine.
    }
  }
  return null;
}();

ProcessResult _run(List<String> args) => Process.runSync(
  _python!,
  [_tool, ...args],
  stdoutEncoding: utf8,
  stderrEncoding: utf8,
);

void main() {
  final skip = _python == null ? 'python3 is not installed' : null;

  test('catalog.json is what the generator writes (--check)', () {
    final r = _run(['--check']);
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    expect(r.stdout, contains('catalog.json is up to date.'));
  }, skip: skip);

  test('a catalog that differs from the Mod Manager fails the check', () {
    final dir = Directory.systemTemp.createTempSync('mods_catalog_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final stale = File('${dir.path}/catalog.json')
      ..writeAsStringSync(
        File(ModsCatalog.assetPath)
            .readAsStringSync()
            .replaceFirst('Missing RearLcd60fps.mod', 'Missing it'),
      );
    final r = _run(['--check', '--output', stale.path]);
    expect(r.exitCode, 1);
    expect(r.stdout, contains('is out of date'));
  }, skip: skip);

  test('a Mod Manager text without French stops the generator', () {
    final dir = Directory.systemTemp.createTempSync('mods_french_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final source = json.decode(
      File('tool/mods_catalog_fr.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final texts =
        Map<String, dynamic>.of(source['texts'] as Map<String, dynamic>)
          ..remove('Removes the 29m50s continuous movie recording cap.')
          ..['An English text the Mod Manager no longer has'] = 'Vieux';
    final french = File('${dir.path}/fr.json')
      ..writeAsStringSync(json.encode({...source, 'texts': texts}));
    final r = _run(['--check', '--french', french.path]);
    expect(r.exitCode, isNot(0));
    expect(
      r.stderr,
      contains(
        "no French for: 'Removes the 29m50s continuous movie recording cap.'",
      ),
    );
    expect(r.stderr, contains('French no longer used'));
  }, skip: skip);

  test('the Mod Manager window words the phone quotes are all there', () {
    final ui = ModsCatalog.fromJson(
      File(ModsCatalog.assetPath).readAsStringSync(),
    ).ui;
    for (final key in [
      'guided_setup',
      'connect_step',
      'safe_title',
      'advanced_toggle',
      'mods_tab',
      'runtime_section',
      'runtime_pill',
      'add_custom',
      'tweaks_section',
      'tweaks_pill',
      'install_bar',
      'confirm_title',
      'confirm_check',
      'confirm_button',
      'first_time_setup',
      'preset_recording',
      'preset_recommended',
      'wizard_install',
      'undo_section',
      'undo_last',
      'restore_stock',
    ]) {
      expect(ui.labels[key], isNotEmpty, reason: key);
    }
    expect(ui.status('verified', 'en'), 'Verified');
    expect(ui.status('verified', 'fr'), 'Vérifié');
    expect(ui.status('custom', 'en'), 'Custom');
    expect(ui.presetRecordingTweaks, ['recLimit']);
    expect(ui.persistenceRam, 'RAM-only (cleared on reboot)');
    expect(ui.permanentMessageIn('fr'), isNot(ui.permanentMessage));
  });

  test('every text shown for the ILCE-6400 has its French', () {
    final target = ModsCatalog.fromJson(
      File(ModsCatalog.assetPath).readAsStringSync(),
    ).forModel('ILCE-6400')!;
    for (final m in target.mods) {
      expect(m.translatedTo('fr'), isTrue, reason: m.id);
      expect(m.unavailableReason, isNotEmpty, reason: m.id);
      expect(
        m.unavailableReasonIn('fr'),
        isNot(m.unavailableReason),
        reason: m.id,
      );
    }
    for (final w in target.tweaks) {
      expect(w.translatedTo('fr'), isTrue, reason: w.id);
      expect(w.summaryIn('fr'), isNot(w.summary), reason: w.id);
    }
  });
}
