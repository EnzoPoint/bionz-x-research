import 'dart:io';

import 'package:bionz_look_lab/models/mods_models.dart';
import 'package:bionz_look_lab/services/mods_bridge.dart';
import 'package:flutter_test/flutter_test.dart';

ModsCatalog _bundled() =>
    ModsCatalog.fromJson(File(ModsCatalog.assetPath).readAsStringSync());

void main() {
  test('the bundled catalog has both Mod Manager targets', () {
    final cat = _bundled();
    expect(cat.targets.map((t) => t.targetId), ['ilce_6400', 'ilce_6400a']);
    final a6400 = cat.forModel('ILCE-6400')!;
    expect(a6400.firmware, '2.00');
    expect(a6400.maxActiveMods, 12);
    expect(a6400.mods.first.id, firstPhoneModId);
    expect(a6400.mods.first.recommended, isTrue);
    expect(a6400.tweaks.map((t) => t.id), [
      'recLimit',
      'recLimit4k',
      'language',
      'palNtscSelector',
    ]);
  });

  test('persistence comes from the catalog, unknown reads as permanent', () {
    for (final t in _bundled().targets) {
      expect(
        t.mods.every((m) => m.persistence == ModPersistence.ramOnly),
        isTrue,
      );
      expect(
        t.tweaks.every((w) => w.persistence == ModPersistence.permanent),
        isTrue,
      );
      expect(t.tweaks.every((w) => w.requiresAck), isTrue);
    }
    expect(ModPersistence.parse('ram_only'), ModPersistence.ramOnly);
    expect(ModPersistence.parse('permanent_flash'), ModPersistence.permanent);
    expect(ModPersistence.parse('something_new'), ModPersistence.permanent);
  });

  test('the camera model picks its catalog, ILCE-6400 by default', () {
    final cat = _bundled();
    expect(cat.forModel('ILCE-6400A')!.targetId, 'ilce_6400a');
    expect(cat.forModel(null)!.targetId, 'ilce_6400');
    expect(cat.forModel('ILCE-6100')!.targetId, 'ilce_6400');
    expect(const ModsCatalog([]).forModel('ILCE-6400'), isNull);
    // On the 6400A the touch mod is "usable", so not the Recommended set.
    final touchA = cat.forModel('ILCE-6400A')!.mods.first;
    expect(touchA.id, firstPhoneModId);
    expect(touchA.recommended, isFalse);
  });

  test('camera status reads the detect_camera() map', () {
    expect(
      ModsCameraStatus.fromMap(const {'connected': false, 'state': 'offline'})
          .state,
      ModsCameraState.offline,
    );
    final found = ModsCameraStatus.fromMap(const {
      'connected': true,
      'state': 'msc_verified',
      'model_name': 'ILCE-6400',
      'firmware_version': '2.00',
      'mlv2_hook_state': 'none',
      'staged_mods': [],
    });
    expect(found.state, ModsCameraState.found);
    expect(found.connected, isTrue);
    expect(found.debuggerInstalled, isFalse);
    expect(found.model, 'ILCE-6400');

    final ready = ModsCameraStatus.fromMap(const {
      'connected': true,
      'state': 'debugger_ready',
      'model_name': 'ILCE-6400',
      'firmware_version': '',
      'mlv2_hook_state': 'v2',
      'staged_mods': [
        {'filename': 'MenuTouchFull.mod', 'bytes': 2940},
      ],
    });
    expect(ready.debuggerInstalled, isTrue);
    expect(ready.loaderRunning, isTrue);
    expect(ready.firmware, isNull);
    expect(ready.stagedMods, ['MenuTouchFull.mod']);
    expect(
      ModsCameraStatus.fromMap(const {'mlv2_hook_state': 'v2_core_staged'})
          .loader,
      ModLoaderState.staged,
    );
  });

  test('the fake bridge answers the three test statuses', () async {
    expect(
      (await FakeModsBridge().scanCamera()).state,
      ModsCameraState.unavailable,
    );
    expect((await FakeModsBridge.noCamera().scanCamera()).connected, isFalse);
    final noDebugger = await FakeModsBridge.withoutDebugger().scanCamera();
    expect(noDebugger.connected, isTrue);
    expect(noDebugger.debuggerInstalled, isFalse);
    final bridge = FakeModsBridge.ready();
    final ready = await bridge.scanCamera();
    expect(ready.debuggerInstalled && ready.loaderRunning, isTrue);
    expect(bridge.scans, 1);
  });
}
