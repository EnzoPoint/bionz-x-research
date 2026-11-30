import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../ui/lab_widgets.dart';
import '../ui/tokens.dart';
import 'camera_catalog.dart';
import 'camera_identity.dart';
import 'setup_store.dart';

/// "ILCE-6400 · FW 2.00 (build 8.2.5.7)": what the app knows about a
/// camera it read, in words; a part the camera did not give is left out.
/// A WiFiSync package this app does not know reads "WiFiSync, build
/// unknown to this app".
String describeIdentity(AppLocalizations l, CameraIdentity id) {
  if (!id.knowsModel) return l.cameraUnknownBuild;
  final name = [
    id.model == null ? l.cameraNotListed(id.modelCode) : id.modelCode,
    if (id.firmware.isNotEmpty) l.cameraFirmwareFact(id.firmware),
  ].join(' · ');
  return id.build.isEmpty ? name : '$name ${l.cameraBuildFact(id.build)}';
}

/// The camera's WiFiSync was made for another build than the one it reads
/// now, in words; null when there is no such mismatch.
String? mismatchWarning(AppLocalizations l, BuildMismatch? m) {
  if (m == null) return null;
  final target = m.neededTarget;
  return target == null
      ? l.obBuildMismatchNoPackage(m.cameraBuild, m.packageBuild)
      : l.obBuildMismatch(m.cameraBuild, m.packageBuild, target);
}

/// "Detected over Wi-Fi", "Detected over USB".
String detectionSourceLabel(AppLocalizations l, DetectionSource source) =>
    switch (source) {
      DetectionSource.wifi => l.detectedSourceWifi,
      DetectionSource.usb => l.detectedSourceUsb,
    };

/// "Detected over Wi-Fi: ILCE-6400 · FW 2.00 (build 8.2.5.7)".
String detectedLine(AppLocalizations l, CameraIdentity id) {
  final facts = describeIdentity(l, id);
  return switch (id.source) {
    DetectionSource.wifi => l.obDetectedWifi(facts),
    DetectionSource.usb => l.obDetectedUsb(facts),
  };
}

/// Notes a camera reading and, when it replaced the camera chosen in the
/// setup, says so once. Outside the setup only: there the camera step shows
/// the detected camera itself.
void noteCameraReading(BuildContext context, CameraIdentity? reading) {
  if (reading == null) return;
  final setup = SetupScope.read(context);
  if (setup == null) return;
  final before = setup.camera;
  if (!setup.noteDetected(reading) || setup.showSetup) return;
  final l = context.l10n;
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
    SnackBar(
      content: Text(
        l.detectedSwitched(describeIdentity(l, setup.detected!), before.code),
      ),
    ),
  );
}

/// Settings › Your camera: the camera the app uses, what it read from it
/// (model, firmware, build, and how), and a way to change it.
class CameraIdentityRow extends StatelessWidget {
  const CameraIdentityRow({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final setup = SetupScope.maybeOf(context);
    final camera = setup?.camera ?? CameraCatalog.defaultModel;
    final detected = setup?.detected;
    final subtitle = detected == null
        ? l.detectedNone
        : '${describeIdentity(l, detected)}\n'
              '${detectionSourceLabel(l, detected.source)}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RowGroup(
          children: [
            SettingRow(
              title: camera.code,
              subtitle: subtitle,
              trailing: TextButton(
                onPressed: setup == null
                    ? null
                    : () => setup.replay(from: SetupStep.camera),
                child: Text(l.changeCamera),
              ),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.xxs, Space.xs, Space.xxs, 0),
          child: Text(l.cameraReadNote, style: LabType.caption),
        ),
      ],
    );
  }
}
