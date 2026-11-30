// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get languageName => 'English';

  @override
  String get languageSystem => 'System';

  @override
  String get navHome => 'Home';

  @override
  String get navLooks => 'Looks';

  @override
  String get navGallery => 'Gallery';

  @override
  String get navSettings => 'Settings';

  @override
  String get close => 'Close';

  @override
  String get cancel => 'Cancel';

  @override
  String get save => 'Save';

  @override
  String get saving => 'Saving…';

  @override
  String get clear => 'Clear';

  @override
  String get allow => 'Allow';

  @override
  String get configure => 'Configure';

  @override
  String get start => 'Start';

  @override
  String get seeAll => 'See all';

  @override
  String get syncNow => 'Sync Now';

  @override
  String get startBackgroundSync => 'Start Background Sync';

  @override
  String get stopBackgroundSync => 'Stop Background Sync';

  @override
  String get unitMbps => 'MB/s';

  @override
  String speed(String value) {
    return '$value MB/s';
  }

  @override
  String get headConnectedLead => 'Connected to ';

  @override
  String get headStoppedLead => 'Sync ';

  @override
  String get headStoppedStrong => 'stopped';

  @override
  String get autoApplyTitle => 'Auto-Apply Film Preset';

  @override
  String get autoApplyOff => 'OFF (Raw only)';

  @override
  String syncedPhotos(int count) {
    return 'Synced Photos ($count)';
  }

  @override
  String thisCameraOnly(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'This camera only. Photos from $count other cameras are in Gallery.',
      one: 'This camera only. Photos from another camera are in Gallery.',
    );
    return '$_temp0';
  }

  @override
  String get emptyTitle => 'No synced photos yet';

  @override
  String get emptyHintHome =>
      'Tap the camera card above to connect to the a6400 5 GHz hotspot.';

  @override
  String get emptyHintGallery =>
      'Photos appear here as soon as they arrive from the camera.';

  @override
  String get cardTapToStart => 'Tap to start background sync';

  @override
  String cardNetwork(String chanspec) {
    return '5 GHz · $chanspec';
  }

  @override
  String get syncedLabel => 'synced';

  @override
  String get tooltipSyncDetails => 'Sync Details & Logs';

  @override
  String get syncOff => 'Background sync is off.';

  @override
  String syncFilesWaiting(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count files waiting on the camera',
      one: '$count file waiting on the camera',
    );
    return '$_temp0';
  }

  @override
  String get syncUpToDate =>
      'Up to date. New shots appear here within seconds.';

  @override
  String syncWaitingWifi(String ssid) {
    return 'Waiting for the camera Wi-Fi ($ssid)';
  }

  @override
  String get syncRawJpegNote =>
      'A RAW+JPEG shot is two files on the card. The camera sends the best one, the RAW.';

  @override
  String syncReceiving(String file) {
    return 'Receiving $file';
  }

  @override
  String syncMoreWaiting(String speed, int count) {
    return '$speed · $count more waiting on the camera';
  }

  @override
  String get galleryTitle => 'Gallery';

  @override
  String gallerySubtitle(int count) {
    return '$count synced · DCIM/BionzLookLab · long press a frame for actions';
  }

  @override
  String chipThisCamera(int count) {
    return 'This camera ($count)';
  }

  @override
  String chipCamera(String id, int count) {
    return 'Camera $id ($count)';
  }

  @override
  String chipAllCameras(int count) {
    return 'All cameras ($count)';
  }

  @override
  String get looksTitle => 'Looks';

  @override
  String looksSubtitle(int stocks, int papers) {
    return '$stocks film stocks · $papers print papers · tap a card to auto-apply it';
  }

  @override
  String get tagCustom => 'CUSTOM';

  @override
  String get tagAutoApply => 'AUTO-APPLY';

  @override
  String get tagAuto => 'AUTO';

  @override
  String get autoApplyOffCaption =>
      'Auto-apply is off: photos arrive as they left the camera.';

  @override
  String autoApplyCaption(
    String stock,
    String paper,
    int dir,
    int halation,
    int grain,
  ) {
    return 'Auto-apply: $stock on $paper · DIR $dir · Halation $halation · Grain $grain';
  }

  @override
  String get recentEdits => 'Recent edits';

  @override
  String get recentEditsSubtitle => 'Photos you exported with a look';

  @override
  String get recentEditsEmpty =>
      'Nothing exported yet. Open a photo, pick a look, then Export.';

  @override
  String get actionsLabel => 'Actions';

  @override
  String photoInfo(String size, String kind) {
    return '$size MB · $kind';
  }

  @override
  String get kindRaw => '14-bit RAW';

  @override
  String get kindJpeg => 'JPEG';

  @override
  String get editInLookLab => 'Edit in Look Lab';

  @override
  String exportWith(String name) {
    return 'Export with $name';
  }

  @override
  String get exportWithDetail => 'Saves a graded JPEG next to the original';

  @override
  String exportedTo(String path, int ms) {
    return 'Exported $path ($ms ms)';
  }

  @override
  String get exportComplete => 'Export complete.';

  @override
  String get deviceTitle => 'Live Sync Details & Logs';

  @override
  String get wifiSettings => 'Wi-Fi settings';

  @override
  String get tileBand => '5 GHz band';

  @override
  String get tilePending => 'pending on\nthe camera';

  @override
  String get kvCamera => 'Camera';

  @override
  String get kvPipeline => 'Pipeline';

  @override
  String get cameraWaiting => 'Waiting for camera...';

  @override
  String lastError(String error) {
    return 'Last error: $error';
  }

  @override
  String get batteryNotice =>
      'Allow Unrestricted battery usage for locked-screen transfers.';

  @override
  String get transferLogs => 'Transfer Logs';

  @override
  String get noLogs => 'No transfer logs yet.';

  @override
  String photoCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count photos',
      one: '$count photo',
    );
    return '$_temp0';
  }

  @override
  String get pendingLabel => 'pending';

  @override
  String get settingsTitle => 'Settings';

  @override
  String get settingsSubtitle => 'Camera & Look Lab Settings';

  @override
  String get groupConnection => 'Camera connection';

  @override
  String get groupTransfer => 'Transfer';

  @override
  String get groupHistory => 'Photo history';

  @override
  String get groupBackground => 'Background';

  @override
  String get groupStorage => 'Where your photos are saved';

  @override
  String get groupLanguage => 'Language';

  @override
  String get stateSyncOff => 'Background sync is off';

  @override
  String get stateConnected => 'Connected';

  @override
  String get stateConnecting => 'Connecting';

  @override
  String get stateStopped => 'Stopped';

  @override
  String stateWaiting(int seconds) {
    return 'Waiting ($seconds s)';
  }

  @override
  String get powerActive => 'active';

  @override
  String get powerStandby => 'standby';

  @override
  String get powerOff => 'off';

  @override
  String get headConnectingLead => 'Connecting to ';

  @override
  String get headWaitingLead => 'Waiting for ';

  @override
  String get connectionHelp =>
      'The camera creates its own Wi-Fi network. Enter the name and password it shows.';

  @override
  String get fieldWifiName => 'Camera Wi-Fi name';

  @override
  String get fieldWifiPassword => 'Wi-Fi password';

  @override
  String get showPassword => 'Show password';

  @override
  String get hidePassword => 'Hide password';

  @override
  String get suggestNetwork => 'Suggest this network to Android';

  @override
  String get suggestNetworkDetail =>
      'Your phone joins the camera Wi-Fi by itself when it is nearby.';

  @override
  String get advanced => 'Advanced';

  @override
  String get advancedHelp =>
      'Only change this if your camera uses another address. The default is 192.168.122.1, port 8765.';

  @override
  String get fieldCameraAddress => 'Camera address';

  @override
  String get fieldPort => 'Port';

  @override
  String get undoChanges => 'Undo changes';

  @override
  String get connectionSaved => 'Camera connection saved.';

  @override
  String get instantPreview => 'Instant preview for RAW files';

  @override
  String get instantPreviewDetail =>
      'Shows the photo as soon as you take it, using the camera\'s quick preview, while the full 14-bit RAW finishes downloading.';

  @override
  String get historyEmpty => 'No photos yet';

  @override
  String get historyEmptyDetail =>
      'Photos appear here per camera once they sync.';

  @override
  String historyCamera(String id) {
    return 'Camera $id';
  }

  @override
  String historyThisCamera(String id) {
    return 'Camera $id · this camera';
  }

  @override
  String historyDetail(String photos, String date) {
    return '$photos · last on $date';
  }

  @override
  String get forget => 'Forget';

  @override
  String get clearAllHistory => 'Clear all history';

  @override
  String get clearAllHistoryDetail =>
      'Forget every photo the app lists, for every camera.';

  @override
  String get historyNote =>
      'Forgetting only hides photos from this app\'s lists. The files stay in your phone\'s gallery, and the app still knows it received them, so it does not download them again. To delete files, use your Gallery app.';

  @override
  String get forgetTitle => 'Forget photos from this camera?';

  @override
  String forgetBody(String photos, String id) {
    return '$photos from camera $id leave this app\'s list. The files stay in your phone\'s gallery.';
  }

  @override
  String forgotten(String id) {
    return 'Photos from camera $id forgotten.';
  }

  @override
  String get clearTitle => 'Clear the whole history?';

  @override
  String clearBody(String photos) {
    return 'All $photos leave this app\'s list, for every camera. The files stay in your phone\'s gallery.';
  }

  @override
  String get clearAction => 'Clear history';

  @override
  String get historyCleared => 'History cleared.';

  @override
  String get batteryTitle => 'Keep syncing with the screen off';

  @override
  String get batteryOn =>
      'On: Android lets transfers continue in the background.';

  @override
  String get batteryOff =>
      'Android may pause transfers to save battery. Tap Configure and allow unrestricted battery use.';

  @override
  String get storageTitle => 'In your phone\'s gallery, BionzLookLab album';

  @override
  String get storageDetail =>
      'Folder DCIM/BionzLookLab. RAW files are kept exactly as the camera made them; photos you give a look are saved as extra JPEGs next to them.';

  @override
  String get editorCancel => 'Cancel';

  @override
  String get editorUndo => 'Undo';

  @override
  String get editorRedo => 'Redo';

  @override
  String get editorExport => 'Export';

  @override
  String get tooltipHistogram => 'Histogram';

  @override
  String get tooltipSplit => 'Split Before / After';

  @override
  String get tooltipHoldOriginal => 'Hold for Original';

  @override
  String get badgePreview => 'PREVIEW';

  @override
  String get badgePreviewRaw => 'PREVIEW • RAW...';

  @override
  String get tagOriginal => 'ORIGINAL';

  @override
  String get tagOriginalRaw => 'ORIGINAL 14-BIT RAW';

  @override
  String get paperLabel => 'PAPER';

  @override
  String get resetZero => 'Reset 0';

  @override
  String get toolPresets => 'Presets';

  @override
  String get toolFilm => 'Film';

  @override
  String get toolLight => 'Light';

  @override
  String get toolColor => 'Color';

  @override
  String get toolDetail => 'Detail';

  @override
  String get paramExposure => 'Exposure';

  @override
  String get paramContrast => 'Contrast';

  @override
  String get paramHighlights => 'Highlights';

  @override
  String get paramShadows => 'Shadows';

  @override
  String get paramWhites => 'Whites';

  @override
  String get paramBlacks => 'Blacks';

  @override
  String get paramTemp => 'Temp';

  @override
  String get paramTint => 'Tint';

  @override
  String get paramVibrance => 'Vibrance';

  @override
  String get paramSaturation => 'Saturation';

  @override
  String get paramDirCouplers => 'DIR Couplers';

  @override
  String get paramHalation => 'Halation';

  @override
  String get paramGrain => 'Grain';

  @override
  String get paramFade => 'Fade';

  @override
  String get paramStructure => 'Structure';

  @override
  String get paramClarity => 'Clarity';

  @override
  String get paramSharpen => 'Sharpen';

  @override
  String get paramVignette => 'Vignette';

  @override
  String get presetsSheetTitle => 'SpektraFilm Presets';

  @override
  String get presetsSheetBody =>
      'Keep these settings as your own look, or start again from a neutral scan.';

  @override
  String get presetsSheetDivider => 'This look';

  @override
  String get savePreset => 'Save Preset';

  @override
  String get savePresetDetail =>
      'Name it, and auto-apply it to incoming photos if you want';

  @override
  String get reset => 'Reset';

  @override
  String get resetDetail =>
      'Neutral stock and scan, every slider back to its default';

  @override
  String get autoApplyOffShort => 'Auto-apply is off.';

  @override
  String autoApplyOnArrival(String name) {
    return 'Auto-apply on arrival: $name';
  }

  @override
  String savedPhoto(String path, int ms) {
    return 'Saved $path ($ms ms)';
  }

  @override
  String get gradedExported => 'Graded photo exported.';

  @override
  String exportFailed(String error) {
    return 'Export failed: $error';
  }

  @override
  String get savePresetTitle => 'Save SpektraFilm Preset';

  @override
  String get presetNameLabel => 'Preset Name';

  @override
  String get presetNameHint => 'e.g. Warm Street 400';

  @override
  String get presetAutoApply => 'Auto-apply to all incoming camera photos';

  @override
  String get presetDefaultName => 'Custom Look';

  @override
  String presetCopyName(String name) {
    return '$name Custom';
  }

  @override
  String presetSavedAuto(String name) {
    return 'Saved \"$name\" and enabled Auto-Apply for new photos.';
  }

  @override
  String presetSaved(String name) {
    return 'Saved preset \"$name\".';
  }

  @override
  String get groupLab => 'Lab';

  @override
  String get modsLabEntry => 'Mods (lab)';

  @override
  String get modsLabEntryDetail =>
      'Test: read the camera over a USB cable. Writes nothing.';

  @override
  String get modsLabTitle => 'Mods (lab)';

  @override
  String get modsLabIntro =>
      'Plug the phone into the camera\'s USB port, camera on, USB Connection set to Mass Storage. This screen only reads; it never writes to the camera.';

  @override
  String get modsDetect => 'Detect camera';

  @override
  String get modsDetecting => 'Reading the camera…';

  @override
  String get modsNothingWritten => 'Nothing was written to the camera.';

  @override
  String modsStage(String stage) {
    String _temp0 = intl.Intl.selectLogic(stage, {
      'done': 'Camera read.',
      'no_camera':
          'No camera found. Check the cable and that the camera is on.',
      'unsupported_mode': 'The camera is not in Mass Storage mode.',
      'permission_denied': 'USB access was refused.',
      'unplugged': 'The camera was unplugged.',
      'open_failed': 'The phone could not open the camera\'s USB port.',
      'not_a_camera': 'This USB device is not a Sony camera.',
      'transport_error':
          'The USB exchange failed. Unplug and replug the camera.',
      'other': 'Detection is not available here.',
    });
    return '$_temp0';
  }

  @override
  String get modsCamera => 'Camera';

  @override
  String get modsDebugger => 'Mod debugger';

  @override
  String modsReachable(String version) {
    return 'Reachable: $version';
  }

  @override
  String get modsNotReachable => 'Not reachable';

  @override
  String get modsCameraProgram => 'Camera program (im.elf)';

  @override
  String modsRunning(int pid) {
    return 'Running, process $pid';
  }

  @override
  String get modsOffsets => 'Library offsets';

  @override
  String get modsRamFolder => '/tmp_bt folder';

  @override
  String get modsRamYes => 'In RAM, erased at power off';

  @override
  String get modsRamNo => 'Not in RAM: install nothing';

  @override
  String get modsLoader => 'Mod Loader';

  @override
  String get modsPresent => 'Present in camera memory';

  @override
  String get modsAbsent => 'Not present';

  @override
  String get modsPocMatches => 'Present, same file as the release';

  @override
  String get modsPocDiffers => 'Present, different file';

  @override
  String get modsHooks => 'Menu hooks';

  @override
  String get modsFirmware => 'Firmware';

  @override
  String get modsNotRead => 'Not read in this step';

  @override
  String get modsUnknown => 'Unknown';

  @override
  String get modsUsb => 'USB';

  @override
  String get modsRawLog => 'Raw log';

  @override
  String get modsCopyLog => 'Copy log';

  @override
  String get modsLogCopied => 'Log copied';
}
