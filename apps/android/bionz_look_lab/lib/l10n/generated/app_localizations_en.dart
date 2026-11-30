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
  String get navMods => 'Mods';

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
    return 'Looking for $ssid. Check that the camera is on and WiFiSync is running.';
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
  String get wifiSettings => 'Wi-Fi settings';

  @override
  String get kvPipeline => 'Pipeline';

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
  String get cameraBrand => 'Sony';

  @override
  String get cameraModel => 'a6400';

  @override
  String get cameraSpecLine => 'ILCE-6400 · APS-C 24 MP · Wi-Fi 5 GHz';

  @override
  String get cameraStateOff => 'Not connected · sync is off';

  @override
  String cameraStateReceiving(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Connected · receiving $count photos',
      one: 'Connected · receiving $count photo',
    );
    return '$_temp0';
  }

  @override
  String get searchingHint =>
      'Check that the camera is on and WiFiSync is running.';

  @override
  String get factWaiting => 'Waiting on the camera';

  @override
  String get factLastPhoto => 'Last photo';

  @override
  String get factSpeed => 'Transfer speed';

  @override
  String get factNone => 'None yet';

  @override
  String get sinceJustNow => 'just now';

  @override
  String sinceMinutes(int minutes) {
    return '$minutes min ago';
  }

  @override
  String sinceHours(int hours) {
    return '$hours h ago';
  }

  @override
  String get startSyncing => 'Start syncing';

  @override
  String get stopSyncing => 'Stop syncing';

  @override
  String get techDetails => 'Technical details';

  @override
  String get kvNetwork => 'Wi-Fi network';

  @override
  String get kvChannel => 'Channel';

  @override
  String get kvAddress => 'Address';

  @override
  String get kvCameraId => 'Camera ID';

  @override
  String get kvPower => 'Power';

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
  String get stateConnected => 'Connected';

  @override
  String get stateWaiting => 'Looking for your camera…';

  @override
  String get headBlockedStrong => 'blocked';

  @override
  String get tryAgainNow => 'Try again now';

  @override
  String get troubleStorageFull => 'Phone storage is full';

  @override
  String get troubleStorageFullHint =>
      'Free some space; the photos then come in by themselves.';

  @override
  String get troubleSaveRefused => 'Photos cannot be saved on the phone';

  @override
  String get troubleSaveRefusedHint =>
      'Check that the phone\'s storage is available, then try again.';

  @override
  String get troubleDamaged => 'A photo arrived damaged';

  @override
  String get troubleDamagedHint =>
      'The app asks the camera for it again by itself.';

  @override
  String get troubleCamera => 'The camera refused a photo';

  @override
  String get troubleCameraHint =>
      'If it keeps happening, turn WiFiSync off and on again on the camera.';

  @override
  String get troubleOther => 'Photos are not coming through';

  @override
  String get troubleOtherHint =>
      'The cause is under Technical details on the camera page.';

  @override
  String get powerActive => 'active';

  @override
  String get powerStandby => 'standby';

  @override
  String get powerOff => 'off';

  @override
  String get headWaitingLead => 'Looking for your ';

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
  String get modsTitle => 'Mods';

  @override
  String get modsSubtitle => 'Add features to your Sony camera';

  @override
  String get modsSectionGuides => 'Guides';

  @override
  String get modsSectionSetup => 'Setup';

  @override
  String get modsSectionCatalog => 'Mods & Tweaks';

  @override
  String get modsSectionGuidesDetail => 'How it works, in plain words';

  @override
  String get modsSectionSetupDetail => 'Your camera, and the next step';

  @override
  String get modsSectionCatalogDetail => 'What you can add to the camera';

  @override
  String get modsSafeTitle => 'Safe by default';

  @override
  String get modsSafeBody =>
      'Camera mods only live in the camera\'s memory: turn the camera off and it is back to normal. Anything saved in the camera asks you first and can be undone.';

  @override
  String get modsChecking => 'Checking the camera…';

  @override
  String get modsCheckAgain => 'Check again';

  @override
  String get modsUnknownModel => 'This camera';

  @override
  String get modsStateUnavailable => 'The phone cannot read the camera yet';

  @override
  String get modsStateUnavailableHint =>
      'Reading the camera over USB from the phone is coming next.';

  @override
  String get modsStateOffline => 'No camera connected';

  @override
  String get modsStateOfflineHint =>
      'Turn the camera on and plug in its USB cable.';

  @override
  String modsStateFound(String model) {
    return '$model connected';
  }

  @override
  String get modsStateFoundHint =>
      'One step before mods: the one-time setup, from a computer.';

  @override
  String modsStateBlocked(String model) {
    return '$model cannot be set up automatically';
  }

  @override
  String get modsStateBlockedHint =>
      'This camera and firmware cannot take the USB debugger. Nothing was changed.';

  @override
  String modsStateUnsupported(String model) {
    return '$model is not supported yet';
  }

  @override
  String get modsStateUnsupportedHint => 'Nothing was changed.';

  @override
  String modsStateHelper(String model) {
    return '$model is set up';
  }

  @override
  String get modsStateHelperHint =>
      'The Mod Loader starts when mods are installed.';

  @override
  String modsStateReady(String model) {
    return '$model is ready for mods';
  }

  @override
  String get modsStateReadyHint =>
      'Switch mods on or off on the camera: MENU → Mods.';

  @override
  String get modsFactCamera => 'Camera';

  @override
  String get modsFactModel => 'Model';

  @override
  String get modsFactFirmware => 'Firmware';

  @override
  String get modsFactDebugger => 'USB debugger';

  @override
  String get modsFactLoader => 'Mod Loader';

  @override
  String get modsValueConnected => 'Connected';

  @override
  String get modsValueNotConnected => 'Not connected';

  @override
  String get modsValueNotRead => 'Not read yet';

  @override
  String get modsValueInstalled => 'Installed';

  @override
  String get modsValueNotInstalled => 'Not installed';

  @override
  String get modsValueRunning => 'Running';

  @override
  String get modsValueStaged => 'Copied, not started';

  @override
  String get modsValueStopped => 'Not running';

  @override
  String get modsValueUnknown => 'Unknown';

  @override
  String get modsNextStep => 'Next step';

  @override
  String get modsNextUnavailable =>
      'For now, install mods with the Mod Manager on a computer: Guided Setup.\nThis page will show your camera once the phone can read it.';

  @override
  String get modsNextOffline =>
      'Charge the battery to at least half.\nOn the camera: MENU → Setup → USB Connection → Auto.\nTurn Airplane Mode off.\nTurn the camera on and plug in the USB cable.';

  @override
  String get modsNextFound =>
      'On a computer, open the Mod Manager: Guided Setup, then Install on my camera.\nThe camera restarts once during that step. Follow what the computer says.\nThen plug the camera back into the phone and check again.';

  @override
  String get modsNextBlocked =>
      'Mods cannot be installed on this camera and firmware for now.\nNothing was changed on the camera.';

  @override
  String get modsNextUnsupported =>
      'Nothing was changed on the camera.\nOn a computer, the Mod Manager can export a read-only diagnostics file to help add this model.';

  @override
  String get modsNextHelper =>
      'Choose your mods in Mods & Tweaks.\nInstalling from the phone is coming next. For now, use the Mod Manager on a computer.';

  @override
  String get modsNextReady =>
      'On the camera, press MENU and open the Mods tab to switch features on or off.\nMemory-only mods go away when the camera turns off. Install them again next time.';

  @override
  String get modsComputerTitle => 'Done once, from a computer';

  @override
  String get modsComputerBody =>
      'The first setup puts a small helper on the camera, the USB debugger. For now this one-time step is done from a computer, with the Mod Manager: Guided Setup, then Install on my camera.';

  @override
  String get modsComputerDone => 'Already done on this camera.';

  @override
  String get modsFirstOnPhone => 'First on the phone';

  @override
  String get modsInstall => 'Install';

  @override
  String get modsComingNext => 'Coming next';

  @override
  String get modsComputerOnly => 'Computer only for now';

  @override
  String get modsRuntimeTitle => 'Camera mods';

  @override
  String get modsRuntimeNote =>
      'They live in the camera\'s memory. Turn the camera off and it is back to normal.';

  @override
  String modsForTarget(String model, String firmware, int count) {
    return 'For $model · firmware $firmware · up to $count on at once';
  }

  @override
  String get modsTweaksTitle => 'Permanent tweaks';

  @override
  String get modsTweaksNote =>
      'Saved in the camera until you undo them. Each one asks you first.';

  @override
  String get modsBadgeVerified => 'VERIFIED';

  @override
  String get modsBadgeUsable => 'USABLE';

  @override
  String get modsBadgeExperimental => 'EXPERIMENTAL';

  @override
  String get modsBadgeRecommended => 'RECOMMENDED';

  @override
  String get modsBadgeMemory => 'MEMORY ONLY';

  @override
  String get modsBadgePermanent => 'PERMANENT';

  @override
  String get modsAsksFirst => 'Asks you to confirm before it is installed.';

  @override
  String modsExclusive(String group) {
    return 'Only one $group mod can be on at a time.';
  }

  @override
  String get modsUndoable =>
      'Can be undone from the computer: Restore camera to stock.';

  @override
  String get modsWorksWith => 'Works with';

  @override
  String get modsFile => 'File';

  @override
  String get modsCatalogText => 'Mod Manager description';

  @override
  String get modsMoreDetails => 'Details';

  @override
  String get modPlainMenuTouchFull =>
      'Use the touchscreen in the camera\'s menus: tabs, pages, pop-ups and scrolling.';

  @override
  String get modPlainArrivederci =>
      'ARRI\'s classic film look for S-Log3 video.';

  @override
  String get modPlainRearLcd60fps =>
      'Smoother live view on the rear screen: 60 frames per second instead of 30.';

  @override
  String get modPlainModsTabLook =>
      'Gives the Mods tab of the camera menu its own icon.';

  @override
  String get modPlainOpenGateSensor =>
      'Films with the whole 3:2 sensor, saved in the usual 16:9 video file. Test this stage first.';

  @override
  String get modPlainOpenGate32 =>
      'Records 3:2 Open Gate video at 3240 × 2160.';

  @override
  String get modWarnArrivederci =>
      'Turn it off in MENU → Mods before you power off the camera, or its colors stay saved in the camera.';

  @override
  String get modWarnOpenGateSensor =>
      'Checked in emulators only. Test this stage before the full version.';

  @override
  String get modWarnOpenGate32 =>
      'Checked in emulators only. Check the sensor stage first.';

  @override
  String get tweakPlainRecLimit =>
      'Removes the 29 min 50 s limit on video recording.';

  @override
  String get tweakPlainRecLimit4k =>
      'Extends the 4K recording time on older bodies capped at 5 minutes.';

  @override
  String get tweakPlainLanguage =>
      'Shows all 35 menu languages on region-locked cameras.';

  @override
  String get tweakPlainPalNtsc =>
      'Shows the PAL / NTSC choice in the camera\'s Setup menu.';

  @override
  String get modsGuideEyebrow => 'Guide';

  @override
  String get modsGuideSource =>
      'From the Mod Manager\'s Guided Setup and user guide.';

  @override
  String get guideHowTitle => 'How mods work';

  @override
  String get guideHowSummary => 'What changes on the camera, and for how long.';

  @override
  String get guideHowBody =>
      'Camera mods live in the camera\'s memory. Turn the camera off and it is back to normal.\nPermanent tweaks are saved in the camera. Each one asks you first and can be undone.\nYou switch mods on and off on the camera itself, in MENU → Mods.\nEverything the Mod Manager changes can be undone from the computer.';

  @override
  String get guideConnectTitle => 'Connect your camera';

  @override
  String get guideConnectSummary => 'Four things to check before you plug in.';

  @override
  String get guideNotFoundTitle => 'Camera not found?';

  @override
  String get guideNotFoundSummary => 'Cable, port and other apps.';

  @override
  String get guideNotFoundBody =>
      'Use the cable that came with the camera. Some cables only charge and cannot carry data.\nPlug it straight in, not through a USB hub.\nClose other camera apps, such as Imaging Edge or a photo import.\nUnplug the cable, wait 5 seconds, and plug it back in.';

  @override
  String get guideSwitchTitle => 'Switch mods on and off';

  @override
  String get guideSwitchSummary => 'On the camera, in MENU → Mods.';

  @override
  String get guideSwitchBody =>
      'On the camera, press MENU and open the Mods tab to switch features on or off.\nMemory-only mods go away when the camera turns off. Install them again next time.\nArrivederci: always turn it off in MENU → Mods before you power off, or its color change is saved in the camera.';

  @override
  String get guideUndoTitle => 'Undo and restore';

  @override
  String get guideUndoSummary => 'From the computer, for now.';

  @override
  String get guideUndoBody =>
      'In the Mod Manager, What changed & undo lists every saved change it made on your camera.\nUndo last install reverts the most recent install.\nRestore camera to stock reverts all of them: tweaks go back to their earlier values and the USB debugger is removed.\nMemory-only mods need nothing: turning the camera off clears them.\nA color change saved by Arrivederci (camera turned off with it on) cannot be undone automatically yet.';
}
