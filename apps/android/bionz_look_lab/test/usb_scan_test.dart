// The phone's USB scan result as the native side sends it
// (ScanReport.toMap() in CameraScanner.kt).
import 'package:bionz_look_lab/models/usb_scan.dart';
import 'package:flutter_test/flutter_test.dart';

/// What ScanReport.toMap() sends for the owner's camera (fields as the
/// platform channel delivers them: ints, bools, lists, maps). "detect" is
/// the Mac's detect_camera() dict (MacDetect.kt).
final _doneMap = <dynamic, dynamic>{
  'stage': 'done',
  'message': null,
  'usbVendorId': 0x054C,
  'usbProductId': 0x0CA8,
  'usbDevices': [
    '054c:0ca8 /dev/bus/usb/002/004\n  interface 0: class 08/06/50, endpoints 81b,02b',
  ],
  'interfaceHeld': true,
  'storageVolumes': <dynamic>[],
  'detect': <dynamic, dynamic>{
    'connected': true,
    'state': 'debugger_ready',
    'transport': 'native_debugger',
    'debugger_active': true,
    'model_name': 'ILCE-6400',
    'firmware_version': '2.00',
    'mlv2_hook_state': 'unknown',
    'staged_mods': <dynamic>[],
    'uptime': '42.17',
    'im_pid': 152,
    'im_comm': 'im.elf',
    'debugger_info': 'A6400_USB_DEBUG_V1\npid=1793\nuid=0',
    'log_tail': '',
    'detail': 'Native USB debugger active in normal Mass Storage mode.',
  },
  'mlv2Status': <dynamic, dynamic>{'valid': true},
  'plan': <dynamic, dynamic>{'has_changes': true},
  'installReady': true,
  'installBlockers': <dynamic>[],
  // The phone's own facts (CameraScanner cameraFacts): build read from
  // libInfraFsys.so's fingerprint.
  'camera': <dynamic, dynamic>{
    'identity_read': true,
    'model': 'ILCE-6400',
    'model_code': '0032858730',
    'firmware': '2.00',
    'target': 'ilce_6400',
    'catalog': true,
    'build': '8.2.5.7',
    'build_status': 'known',
    'fingerprint': '61e41f02',
    'fingerprint_source':
        'FNV-1a 32 of the first 4096 bytes of /usr/lib/libInfraFsys.so',
    'build_problem': null,
    'connected': true,
  },
  'commandsSent': <dynamic, dynamic>{'scsi_inquiry': 2, 'debugger_request': 12},
  'log': [
    '+    0 ms  Read-only scan',
    '+   12 ms  Debugger INFO: A6400_USB_DEBUG_V1',
  ],
};

void main() {
  test('CameraScan reads the native map', () {
    final scan = CameraScan.fromMap(_doneMap);
    expect(scan.done, isTrue);
    expect(scan.usbId, '054c:0ca8');
    expect(scan.model, 'ILCE-6400');
    expect(scan.firmware, '2.00');
    expect(scan.imPid, 152);
    expect(scan.debuggerActive, isTrue);
    expect(scan.hookState, 'unknown');
    expect(scan.installReady, isTrue);
    expect(scan.commandsSent, {'scsi_inquiry': 2, 'debugger_request': 12});
    expect(scan.log, hasLength(2));
    expect(CameraScan.fromMap(const {}).stage, 'error');
    expect(CameraScan.fromMap(const {}).camera, isNull);
  });

  test('the camera facts: identity, target, build and fingerprint', () {
    final c = CameraScan.fromMap(_doneMap).camera!;
    expect(c.identityRead, isTrue);
    expect(
      (c.model, c.modelCode, c.firmware),
      ('ILCE-6400', '0032858730', '2.00'),
    );
    expect(c.target, 'ilce_6400');
    expect(c.hasCatalog, isTrue);
    expect(c.build, '8.2.5.7');
    expect(c.buildStatus, BuildStatus.known);
    expect(c.fingerprint, '61e41f02');
    expect(c.fingerprintSource, contains('libInfraFsys.so'));
    expect(c.buildProblem, isNull);
  });

  test('an unknown build and a body without a catalog read as such', () {
    final unknown = CameraFacts.fromMap({
      'identity_read': true,
      'model': 'ILCE-6400',
      'firmware': '2.00',
      'target': 'ilce_6400',
      'catalog': true,
      'build': null,
      'build_status': 'unknown',
      'fingerprint': '0badf00d',
      'build_problem': 'fingerprint 0badf00d is not a known build',
    });
    expect(unknown.build, isNull);
    expect(unknown.buildStatus, BuildStatus.unknown);
    expect(unknown.buildProblem, contains('0badf00d'));
    final other = CameraFacts.fromMap({
      'model': 'ZV-E10',
      'firmware': '2.00',
      'target': 'zv_e10',
      'catalog': false,
      'build_status': 'not_read',
    });
    expect(other.hasCatalog, isFalse);
    expect(other.buildStatus, BuildStatus.notRead);
    // The 6400A: one build, firmware not read.
    final a = CameraFacts.fromMap({
      'model': 'ILCE-6400A',
      'firmware': '',
      'target': 'ilce_6400a',
      'catalog': true,
      'build_status': 'single',
    });
    expect(a.firmware, '');
    expect(a.buildStatus, BuildStatus.single);
  });

  test('the native side\'s codes beside its texts', () {
    final scan = CameraScan.fromMap({
      'stage': 'done',
      'installBlockers': [
        'The one-time USB debugger setup is done from a '
            'computer, with the Mod Manager.',
      ],
      'installBlockerCodes': ['needs_computer'],
    });
    expect(scan.firstBlockerCode, 'needs_computer');
    expect(const CameraScan(stage: 'done').firstBlockerCode, 'generic');
    final failed = ModInstallResult.fromMap({
      'success': false,
      'message': 'USB exchange failed: timeout. Nothing was written.',
      'code': 'usb_lost',
    });
    expect(failed.code, 'usb_lost');
    expect(ModInstallResult.fromMap({'success': false}).code, 'generic');
    expect(ModInstallResult.failed('x', code: 'busy').code, 'busy');
  });
}
