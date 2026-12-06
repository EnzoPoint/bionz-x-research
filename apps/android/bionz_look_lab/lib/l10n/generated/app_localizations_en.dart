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
      other: 'This camera only · $count others in Gallery',
      one: 'This camera only · 1 other in Gallery',
    );
    return '$_temp0';
  }

  @override
  String get emptyTitle => 'No synced photos yet';

  @override
  String emptyHintHome(String camera, String vowel) {
    String _temp0 = intl.Intl.selectLogic(vowel, {'other': ''});
    return 'Tap the card to join the $camera Wi-Fi.$_temp0';
  }

  @override
  String get emptyHintGallery => 'Your photos arrive here.';

  @override
  String get cardTapToStart => 'Tap to start background sync';

  @override
  String get syncedLabel => 'synced';

  @override
  String get tooltipSyncDetails => 'Sync Details & Logs';

  @override
  String get syncOff => 'Background sync is off.';

  @override
  String get syncPausedAndroidLimit =>
      'Android paused the sync for today. Tap Start.';

  @override
  String get syncPausedAndroidRefused =>
      'Android blocked the background sync. Tap Start.';

  @override
  String get syncPausedNoCamera =>
      'No camera for 10 min: sync stopped. Tap Start.';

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
  String get syncUpToDate => 'Up to date.';

  @override
  String syncWaitingWifi(String ssid) {
    return 'Looking for $ssid: turn on the camera and WiFiSync.';
  }

  @override
  String get syncRawJpegNote => 'RAW+JPEG: the camera sends the RAW only.';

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
    return '$stocks film stocks · $papers papers · tap to auto-apply';
  }

  @override
  String get tagCustom => 'CUSTOM';

  @override
  String get tagAutoApply => 'AUTO-APPLY';

  @override
  String get tagAuto => 'AUTO';

  @override
  String get autoApplyOffCaption =>
      'Auto-apply is off: photos arrive as they are.';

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
  String get recentEditsEmpty => 'Nothing exported yet.';

  @override
  String get looksModeLiveIsp => 'Live ISP';

  @override
  String get looksModeMonitor => 'Monitor';

  @override
  String get looksModeFilmSim => 'Film Sim';

  @override
  String get ispCameraFallback => 'Camera ISP';

  @override
  String get ispStockLook => 'RAW / Stock';

  @override
  String get ispStandby => 'Standby';

  @override
  String get ispStatusReady => 'ISP ready';

  @override
  String get ispStatusUnsupported => 'ISP unsupported on this body';

  @override
  String ispStatusOffline(String endpoint) {
    return 'Offline ($endpoint)';
  }

  @override
  String get ispStatusUpdated => 'Live ISP updated';

  @override
  String ispStatusHttp(int code) {
    return 'ISP HTTP $code';
  }

  @override
  String get ispStatusRestored => 'Stock ISP restored';

  @override
  String get ispNoteApplied => 'Applied live to camera ISP';

  @override
  String ispNoteHttp(int code) {
    return 'Camera ISP returned HTTP $code';
  }

  @override
  String ispNoteUnreachable(String endpoint) {
    return 'Camera not reachable at $endpoint';
  }

  @override
  String get ispNoteRestored => 'Camera ISP restored to stock';

  @override
  String get ispNoteResetOffline => 'ISP sliders reset (camera offline)';

  @override
  String get ispSyncTooltip => 'Sync ISP status';

  @override
  String get ispBadgeOn => 'ISP ON';

  @override
  String get ispBadgeReady => 'READY';

  @override
  String get ispBadgeLive => 'LIVE';

  @override
  String get ispBadgeIdle => 'IDLE';

  @override
  String get ispReset => 'Reset ISP';

  @override
  String get ispBlockTitle => 'Live ISP Color Matrix & Tone';

  @override
  String get ispBlockHelp =>
      'Changes, live, the colors the camera itself gives its photos. Only on some cameras, after a setting on the card.';

  @override
  String get ispRealtime => 'Real-time Q10';

  @override
  String get ispWarmth => 'Warmth';

  @override
  String get ispApply => 'Apply to Camera ISP';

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
  String get batteryNotice => 'Allow unrestricted battery use.';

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
  String cameraStateDownloading(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Connected · downloading $count files',
      one: 'Connected · downloading 1 file',
    );
    return '$_temp0';
  }

  @override
  String get cameraStatePreviews => 'Connected · getting previews';

  @override
  String get cameraStateDownloadsPaused => 'Connected · downloads paused';

  @override
  String get cameraStateReadingCard => 'Connected · reading the card';

  @override
  String get searchingHint => 'Turn on the camera and WiFiSync.';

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
  String get fieldWifiName => 'Camera Wi-Fi name';

  @override
  String get fieldWifiPassword => 'Wi-Fi password';

  @override
  String get showPassword => 'Show password';

  @override
  String get hidePassword => 'Hide password';

  @override
  String get suggestNetwork => 'Join the camera Wi-Fi automatically';

  @override
  String get suggestNetworkDetail =>
      'While syncing. The internet stays on mobile data.';

  @override
  String get advanced => 'Advanced';

  @override
  String get advancedHelp => 'Default: 192.168.122.1, port 8765.';

  @override
  String get fieldCameraAddress => 'Camera address';

  @override
  String get fieldPort => 'Port';

  @override
  String get undoChanges => 'Undo changes';

  @override
  String get connectionSaved => 'Camera connection saved.';

  @override
  String get testConnection => 'Test connection';

  @override
  String get testingConnection => 'Testing…';

  @override
  String get testingConnectionLong => 'Asking the camera…';

  @override
  String testOk(String id) {
    return 'Camera $id answered. You are all set.';
  }

  @override
  String testOkBand(String id, String band) {
    return 'Camera $id answered, on Wi-Fi $band.';
  }

  @override
  String get testNotOnCameraWifi =>
      'The phone isn\'t on the camera\'s Wi-Fi. Join it in Wi-Fi settings.';

  @override
  String get testPasswordInvalid =>
      'This password can\'t work: 8 to 63 characters, no accents.';

  @override
  String get testNoAnswer =>
      'The camera doesn\'t answer. Is it on and close by?';

  @override
  String get testWifiSyncOff =>
      'The camera\'s Wi-Fi is on, but WiFiSync isn\'t running.';

  @override
  String get testUnknown => 'The test could not finish. Try again in a moment.';

  @override
  String get testOkPlain => 'The camera answered. You are all set.';

  @override
  String testOkSyncing(String id) {
    return 'Connected · syncing with camera $id.';
  }

  @override
  String get testOkSyncOff => 'Start syncing to receive photos.';

  @override
  String get testBusy =>
      'The camera is busy sending photos. Try again in a moment.';

  @override
  String get testCameraError =>
      'The camera answered with an error. Turn WiFiSync off and on.';

  @override
  String get testNotOnCameraWifiJoin =>
      'The phone isn\'t on the camera\'s Wi-Fi yet: connect from here.';

  @override
  String get testPhoneWifiOff =>
      'The phone\'s Wi-Fi is off: turn it on, then test again.';

  @override
  String get addressCustomNotice =>
      'This app uses a different address from the camera\'s own.';

  @override
  String get useDefaultAddress => 'Use the camera\'s default address';

  @override
  String get defaultAddressRestored => 'Back to the camera\'s default address.';

  @override
  String get testWrongAddressHint =>
      'The phone is on the right Wi-Fi, but the camera\'s address differs.';

  @override
  String get instantPreview => 'Instant preview for RAW files';

  @override
  String get instantPreviewDetail =>
      'Shows the photo as soon as you shoot, before the RAW is in.';

  @override
  String get historyEmpty => 'No photos yet';

  @override
  String get historyEmptyDetail => 'Photos appear here, camera by camera.';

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
  String get clearAllHistoryDetail => 'For every camera.';

  @override
  String get historyNote => 'Forgetting deletes no file from the phone.';

  @override
  String get forgetTitle => 'Forget photos from this camera?';

  @override
  String forgetBody(String photos, String id) {
    return '$photos from camera $id leave the list. The files stay on the phone.';
  }

  @override
  String forgotten(String id) {
    return 'Photos from camera $id forgotten.';
  }

  @override
  String get clearTitle => 'Clear the whole history?';

  @override
  String clearBody(String photos) {
    return 'All $photos leave the list. The files stay on the phone.';
  }

  @override
  String get clearAction => 'Clear history';

  @override
  String get historyCleared => 'History cleared.';

  @override
  String get batteryTitle => 'Keep syncing with the screen off';

  @override
  String get batteryOn => 'On.';

  @override
  String get batteryOff =>
      'Android may pause transfers. Tap Configure and choose Unrestricted.';

  @override
  String get storageNow => 'Photos are saved in';

  @override
  String get storageGalleryDetail =>
      'BionzLookLab album. RAW untouched; looks saved as JPEG next to them.';

  @override
  String storageFolderDetail(String gallery) {
    return 'Also in Files. RAW untouched; looks saved as JPEG in $gallery.';
  }

  @override
  String storageUnavailable(String gallery) {
    return 'Folder not available: photos go to $gallery.';
  }

  @override
  String get storageChoose => 'Choose a folder';

  @override
  String get storageOpenInFiles => 'Open in Files';

  @override
  String get storageUseGallery => 'Use the gallery again';

  @override
  String storageSavedIn(String place) {
    return 'Photos will be saved in $place.';
  }

  @override
  String get storageRefused =>
      'This folder cannot be used. Choose another one.';

  @override
  String get storageOpenFailed => 'No app can open this folder.';

  @override
  String get storageSdCard => 'SD card';

  @override
  String get storagePhoneRoot => 'Phone storage';

  @override
  String get storageChosenFolder => 'Chosen folder';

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
      'Keep these settings as a look, or start again from a neutral scan.';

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
  String get liveSyncing => 'Syncing from the camera';

  @override
  String get livePaused => 'Waiting for the camera';

  @override
  String get liveHeld => 'Paused';

  @override
  String liveCount(int done, int total) {
    return '$done of $total';
  }

  @override
  String liveRemaining(String size) {
    return '$size left';
  }

  @override
  String liveRemainingEta(String size, String eta) {
    return '$size left · $eta';
  }

  @override
  String livePreviews(int done, int total) {
    return 'Loading previews · $done of $total';
  }

  @override
  String liveOnCamera(int count) {
    return 'On the camera · $count';
  }

  @override
  String liveTileOnCamera(String name) {
    return '$name, on the camera';
  }

  @override
  String liveTileArriving(String name) {
    return '$name, arriving';
  }

  @override
  String liveLaneNew(int count) {
    return 'New shots: $count arriving';
  }

  @override
  String liveLaneAsked(int count) {
    return 'Asked for: $count arriving';
  }

  @override
  String liveLaneOlder(int done, int total, String size) {
    final intl.NumberFormat doneNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String doneString = doneNumberFormat.format(done);
    final intl.NumberFormat totalNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String totalString = totalNumberFormat.format(total);

    return 'Older photos: $doneString of $totalString downloaded · $size still to download';
  }

  @override
  String get liveTileNext => 'UP NEXT';

  @override
  String get liveTileDone => 'DONE';

  @override
  String liveTileUpNext(String name) {
    return '$name, up next';
  }

  @override
  String get liveGetItNow => 'Get it now';

  @override
  String liveGetItNowQueued(String name) {
    return '$name comes next.';
  }

  @override
  String liveInOrder(String name) {
    return '$name comes in its turn: the camera sends in order.';
  }

  @override
  String get cameraLogTitle => 'Camera log';

  @override
  String get cameraLogShare => 'Share log';

  @override
  String get cameraLogNote => 'The camera\'s messages, kept on the phone.';

  @override
  String get cameraLogEmpty => 'Nothing from the camera yet.';

  @override
  String liveStillOnCamera(String name) {
    return '$name is still on the camera.';
  }

  @override
  String get etaUnderMinute => 'less than a minute';

  @override
  String etaMinutes(int minutes) {
    return 'about $minutes min';
  }

  @override
  String etaHours(int hours, int minutes) {
    return 'about $hours h $minutes min';
  }

  @override
  String sizeKb(String value) {
    return '$value KB';
  }

  @override
  String sizeMb(String value) {
    return '$value MB';
  }

  @override
  String sizeGb(String value) {
    return '$value GB';
  }

  @override
  String etaHoursOnly(int hours) {
    return 'about $hours h';
  }

  @override
  String livePhotosHeader(int camera, int synced) {
    return 'Photos ($camera on the camera, $synced synced)';
  }

  @override
  String get exportNeedsFullPhoto => 'The full photo hasn\'t arrived yet.';

  @override
  String get cameraLinkAction => 'Connect to the camera\'s Wi-Fi';

  @override
  String get cameraLinkConnecting => 'Connecting…';

  @override
  String cameraLinkJoining(String ssid) {
    return 'Asking Android for $ssid… Confirm in its window.';
  }

  @override
  String cameraLinkConnected(String ssid) {
    return 'Connected to $ssid (photos only).';
  }

  @override
  String cameraLinkSearching(String ssid) {
    return 'Looking for your camera… The phone rejoins $ssid when it is back.';
  }

  @override
  String get cameraLinkWifiOff => 'The phone\'s Wi-Fi is off: turn it on.';

  @override
  String get cameraLinkTurnOnWifi => 'Turn on Wi-Fi';

  @override
  String cameraLinkNotFound(String ssid) {
    return '$ssid not found. Turn on the camera and WiFiSync (MENU → Mods).';
  }

  @override
  String cameraLinkNotJoined(String ssid) {
    return 'The phone didn\'t join $ssid. Check the password and the distance, then tap Connect.';
  }

  @override
  String cameraLinkRefused(String ssid) {
    return 'Android refused $ssid. Tap Connect and choose $ssid in its window.';
  }

  @override
  String cameraLinkTimeout(String ssid) {
    return 'No answer from $ssid. Move closer, then tap Connect.';
  }

  @override
  String get cameraLinkBadPassword =>
      'This password can\'t work: 8 to 63 characters, no accents.';

  @override
  String get cameraLinkNeedsPermission =>
      'Allow “Nearby devices” (or Location) for the app, then tap Connect.';

  @override
  String get cameraLinkLost =>
      'The camera\'s Wi-Fi went away. Tap Connect when it is back.';

  @override
  String get cameraLinkAsleepHint => 'Camera asleep? Half-press the shutter.';

  @override
  String cameraLinkError(String error) {
    return 'Couldn\'t ask Android for the camera\'s Wi-Fi: $error';
  }

  @override
  String get cameraLinkSavedTip =>
      'Saved the camera network by hand? Forget it in Wi-Fi settings.';

  @override
  String get groupSetup => 'Setup';

  @override
  String get obReplayTitle => 'Run the setup again';

  @override
  String obReplayDetail(String model) {
    return 'Camera: $model.';
  }

  @override
  String get obReplayAction => 'Open';

  @override
  String obStepOf(int step, int total) {
    return 'Step $step of $total';
  }

  @override
  String get obContinue => 'Continue';

  @override
  String get obBack => 'Back';

  @override
  String get obClose => 'Close setup';

  @override
  String get obSkipSetup => 'Skip setup';

  @override
  String get obWelcomeLead =>
      'Your camera\'s photos arrive on your phone as you shoot, ';

  @override
  String get obWelcomeStrong => 'with your film look.';

  @override
  String get obWelcomeBody =>
      'No account, no internet: the phone joins the camera\'s Wi-Fi.';

  @override
  String get obWelcomeStart => 'Set up';

  @override
  String get obLanguageTitle => 'Language';

  @override
  String get obLanguageBody => 'You can change it later in Settings.';

  @override
  String obLanguageSystemDetail(String name) {
    return 'Same as the phone ($name)';
  }

  @override
  String get obCameraTitle => 'Your camera';

  @override
  String obCameraBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count cameras',
      one: '1 camera',
    );
    return 'Photos come through WiFiSync, a camera mod ($_temp0 so far).';
  }

  @override
  String get obGroupSupported => 'Works with WiFiSync';

  @override
  String get obGroupNotYet => 'Not supported yet';

  @override
  String obCameraFirmware(String firmware, String first, String second) {
    return 'Firmware $firmware, both builds ($first and $second).';
  }

  @override
  String obCameraFirmwareOne(String firmware, String build) {
    return 'Firmware $firmware, build $build.';
  }

  @override
  String get obCameraEarly =>
      'WiFiSync has run on an ILCE-6400 (build 8.2.5.7). Other builds are tested off-camera only.';

  @override
  String get obNotYetDetail => 'No WiFiSync or mods for these cameras yet.';

  @override
  String obCameraUnsupportedNote(String model) {
    return 'The $model can\'t send photos yet. You can still finish the setup.';
  }

  @override
  String get obInstallTitle => 'Put WiFiSync on the camera';

  @override
  String obInstallBody(String mod) {
    return 'Mods tab: tick “$mod”, then Install. Again after each camera power-off.';
  }

  @override
  String obInstallBodyComputer(String model) {
    return 'On your $model, mods install from a computer (Mod Manager).';
  }

  @override
  String get obInstall1Title => 'Install the Mod Loader';

  @override
  String get obInstall1Detail =>
      'Mod Manager on a computer, camera on USB (Mass Storage).';

  @override
  String get obInstall2Title => 'Add WiFiSync to the card';

  @override
  String get obInstall2Detail =>
      'Copy WiFiSync.mod and wifisync.cfg (Wi-Fi name and password) to the card\'s mods folder.';

  @override
  String get obInstall3Title => 'Switch it on';

  @override
  String get obInstall3Detail =>
      'On the camera: MENU → Mods → WiFiSync, then the centre button.';

  @override
  String get obInstallNote =>
      'Turn WiFiSync off before powering the camera down.';

  @override
  String get obInstallGuide => 'Open the install guide';

  @override
  String obInstallGuideFailed(String url) {
    return 'Couldn\'t open the link. On a computer, go to $url';
  }

  @override
  String get obWifiTitle => 'Camera Wi-Fi';

  @override
  String get obWifiBody =>
      'With WiFiSync on, the camera makes its own Wi-Fi and the phone joins it.';

  @override
  String get obWifiCfgHint =>
      'Use the same name and password as ssid= and psk= in wifisync.cfg.';

  @override
  String get obWifiPasswordLength =>
      'A Wi-Fi password has 8 to 63 characters, without accented letters.';

  @override
  String get obUseDefaults => 'Use defaults';

  @override
  String get obPermsTitle => 'Permissions';

  @override
  String get obPermsBody => 'Allow what you like: each line says what changes.';

  @override
  String get obPermNotifTitle => 'Notifications';

  @override
  String get obPermNotifReason =>
      'Shows the sync progress and a Stop button while photos transfer.';

  @override
  String get obPermNotifSkip =>
      'Without it, sync status won\'t show in notifications.';

  @override
  String get obPermNearbyTitle => 'Nearby Wi-Fi devices';

  @override
  String get obPermNearbyReason =>
      'To use the camera\'s Wi-Fi. Never to locate you.';

  @override
  String get obPermLocationTitle => 'Location';

  @override
  String get obPermLocationReason =>
      'Here, Wi-Fi access comes under location. The app doesn\'t locate you.';

  @override
  String get obPermWifiSkip =>
      'Without it, join the camera\'s Wi-Fi from Android settings.';

  @override
  String get obPermBatteryTitle => 'Unrestricted battery';

  @override
  String get obPermBatteryReason =>
      'Lets transfers carry on while the screen is off.';

  @override
  String get obPermBatterySkip =>
      'Without it, Android may pause transfers while the screen is off.';

  @override
  String get obPermAllow => 'Allow';

  @override
  String get obPermAllowed => 'Allowed';

  @override
  String get obPermOpenSettings => 'Open settings';

  @override
  String get obPermBlocked => 'Turned off in Android settings.';

  @override
  String get obPermSkipNow => 'Skip for now';

  @override
  String get obPermLater => 'You can change these later in Android settings.';

  @override
  String get obLookTitle => 'Film look on arrival';

  @override
  String get obLookBody =>
      'A look applied to each photo as it arrives, or none. The original stays untouched.';

  @override
  String get obDoneTitle => 'Ready';

  @override
  String get obDoneBody =>
      'Switch WiFiSync on in the camera, then start syncing.';

  @override
  String obDoneBodyUnsupported(String model) {
    return 'WiFiSync doesn\'t run on the $model yet: no photos will arrive.';
  }

  @override
  String get obSumLanguage => 'Language';

  @override
  String get obSumCamera => 'Camera';

  @override
  String get obSumWifi => 'Camera Wi-Fi';

  @override
  String get obSumPermissions => 'Permissions';

  @override
  String obSumPermsCount(int granted, int total) {
    return '$granted of $total allowed';
  }

  @override
  String get obSumLook => 'Film look';

  @override
  String get obChange => 'Change';

  @override
  String get obStartSyncing => 'Start syncing';

  @override
  String get obLater => 'Later';

  @override
  String get obOpenApp => 'Open the app';

  @override
  String get obWifiLater => 'Set up later';

  @override
  String get obSumWifiLater => 'To do later';

  @override
  String get obSetUpNow => 'Set up';

  @override
  String get obDoneBodyWifiLater =>
      'Connect the camera from Home once it is on.';

  @override
  String get connectCameraHint => 'Connect your camera';

  @override
  String liveUnreadable(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count photos can\'t be read for now: asked for again later.',
      one: '1 photo can\'t be read for now: asked for again later.',
    );
    return '$_temp0';
  }

  @override
  String get syncSuspendUnprotected =>
      'WiFiSync may stop if the camera sleeps: set its power save to the longest time.';

  @override
  String get obGroupModsOnly => 'Mods only, from a computer';

  @override
  String get obModsOnlyDetail => 'No WiFiSync yet, but mods from a computer.';

  @override
  String obCameraModsFirmware(String firmware) {
    return 'Mods for firmware $firmware, from a computer';
  }

  @override
  String obDetectedWifi(String camera) {
    return 'Detected over Wi-Fi: $camera';
  }

  @override
  String obDetectedUsb(String camera) {
    return 'Detected over USB: $camera';
  }

  @override
  String obDetectedDiffers(String camera) {
    return 'The app read a $camera from this camera, not the one chosen here.';
  }

  @override
  String obUseDetected(String model) {
    return 'Use the $model';
  }

  @override
  String obBuildMismatch(String cameraBuild, String packageBuild) {
    return 'The camera is on build $cameraBuild (WiFiSync: $packageBuild): WiFiSync won\'t switch on.';
  }

  @override
  String obInstallPackage(String build) {
    return 'Your camera runs build $build: WiFiSync is made for it.';
  }

  @override
  String obInstallPackageAny(String firmware, String first, String second) {
    return 'WiFiSync is made for firmware $firmware ($first and $second). Check it in the camera\'s menu.';
  }

  @override
  String obInstallPackageOne(String firmware, String build) {
    return 'WiFiSync is made for firmware $firmware ($build). Check it in the camera\'s menu.';
  }

  @override
  String obCompatTitle(String model) {
    return 'What works with the $model';
  }

  @override
  String obCompatBody(String cameras) {
    return 'WiFiSync is built only for: $cameras.';
  }

  @override
  String obCompatCamera(String model, String firmware) {
    return '$model (firmware $firmware)';
  }

  @override
  String get obCompatPhotosTitle => 'Photos over Wi-Fi';

  @override
  String obCompatPhotosNo(String model) {
    return 'Not yet: no WiFiSync for the $model.';
  }

  @override
  String get obCompatModsTitle => 'Mods';

  @override
  String obCompatModsYes(String model, String firmware) {
    return 'Yes, from a computer: Mod Manager mods for the $model ($firmware).';
  }

  @override
  String obCompatModsNo(String model) {
    return 'Not yet: the Mod Manager has no mods for the $model.';
  }

  @override
  String get obCompatLooksTitle => 'Film looks';

  @override
  String get obCompatLooksYes => 'Yes: choose a look now.';

  @override
  String get obCompatOtherTitle => 'A camera with WiFiSync';

  @override
  String get obCompatOtherYes =>
      'Recognised when it connects: the app switches to it by itself.';

  @override
  String cameraFirmwareFact(String version) {
    return 'FW $version';
  }

  @override
  String cameraBuildFact(String build) {
    return '(build $build)';
  }

  @override
  String get cameraUnknownBuild => 'WiFiSync, build unknown to this app';

  @override
  String cameraNotListed(String model) {
    return '$model, not in the project\'s camera list';
  }

  @override
  String get cardNoWifiSync => 'No WiFiSync for this camera yet';

  @override
  String deviceNoWifiSyncTitle(String model) {
    return 'WiFiSync isn\'t built for the $model yet';
  }

  @override
  String get deviceNoWifiSyncBody =>
      'No photos can come from this camera yet. You can pick another one here.';

  @override
  String get changeCamera => 'Change camera';

  @override
  String get syncAnyway => 'Start syncing anyway';

  @override
  String get detectedSourceWifi => 'Detected over Wi-Fi';

  @override
  String get detectedSourceUsb => 'Detected over USB';

  @override
  String get detectedNone => 'Chosen in the setup, not detected yet';

  @override
  String detectedSwitched(String camera, String previous) {
    return '$camera detected: the app now uses it instead of the $previous.';
  }

  @override
  String get groupCamera => 'Your camera';

  @override
  String get kvModel => 'Model';

  @override
  String get kvFirmware => 'Firmware';

  @override
  String get kvBuild => 'Build';

  @override
  String get kvPackage => 'WiFiSync package';

  @override
  String get kvCardFolder => 'Card folder';

  @override
  String get cardFolderAll => 'All DCF folders';

  @override
  String historyDetailIdentified(String camera, String photos, String date) {
    return '$camera · $photos · last on $date';
  }

  @override
  String get syncNowNothing => 'Nothing new on the camera.';

  @override
  String syncNowComing(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count photos coming',
      one: '1 photo coming',
    );
    return '$_temp0';
  }

  @override
  String get syncNowNotConnected => 'The camera isn\'t connected yet.';

  @override
  String get modsTitle => 'Mods';

  @override
  String get modsHelpTitle => 'How it works';

  @override
  String get modsHowTo => 'How to do it';

  @override
  String get modsChooseTitle => 'Your camera';

  @override
  String get modsChooseIntro =>
      'Mods follow the camera chosen here. A checked camera is chosen by itself.';

  @override
  String modsChooseVersion(String version) {
    return 'Version $version';
  }

  @override
  String modsChooseSameMenu(String firmware) {
    return 'Both show firmware $firmware. Plug the camera in to know yours.';
  }

  @override
  String get modsChooseOthers => 'No mods yet';

  @override
  String get modsUnknownVersion => 'unknown version';

  @override
  String get modsTabUntilOff => 'Until switched off';

  @override
  String modsAvailableTitle(String model) {
    return 'Available for your $model';
  }

  @override
  String get modsAvailableNote => 'They go away when the camera turns off.';

  @override
  String modsNotYetTitle(String model) {
    return 'Not yet for your $model';
  }

  @override
  String modsTriedReal(String model) {
    return 'Tried on a real $model';
  }

  @override
  String get modsTriedSimulation => 'Only tried in simulation';

  @override
  String modsOnlyBuilds(String builds) {
    return 'For version $builds only.';
  }

  @override
  String modsWhyOtherBuild(String builds, String build) {
    return 'Exists for version $builds, not yet for your version $build.';
  }

  @override
  String modsWhyOtherBody(
    String other,
    String otherVowel,
    String model,
    String modelVowel,
  ) {
    String _temp0 = intl.Intl.selectLogic(otherVowel, {'other': ''});
    String _temp1 = intl.Intl.selectLogic(modelVowel, {'other': ''});
    return 'Exists for the $other, not yet for the $model.$_temp0$_temp1';
  }

  @override
  String modsWhyNotMade(String model) {
    return 'Not made for your $model yet.';
  }

  @override
  String get modsWhyKeepsSetting =>
      'Keeps a setting after power-off: not on the phone yet.';

  @override
  String modsWhyUnknownBuild(String builds) {
    return 'Made for version $builds: your camera\'s version wasn\'t recognized.';
  }

  @override
  String get modsWhyMissingFile =>
      'This file is missing from this version of the app: update the app.';

  @override
  String modsWhyNotOnPhone(String model) {
    return 'Not on the phone yet for your $model.';
  }

  @override
  String modsNoneForModel(String model) {
    return 'No mods yet for your $model';
  }

  @override
  String get modsNoneForCamera => 'No mods yet for this camera';

  @override
  String modsNoneBody(String models) {
    return 'For now, mods exist for: $models.';
  }

  @override
  String get modsOwnTitle => 'Add my own .mod file';

  @override
  String modsOwnFor(String camera) {
    return 'Only a file made for your $camera.';
  }

  @override
  String get modsOwnChoose => 'Choose';

  @override
  String phoneModsInstallOn(int count, String model, String vowel) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count mods ',
      one: '1 mod ',
      zero: '',
    );
    String _temp1 = intl.Intl.selectLogic(vowel, {'other': ''});
    return 'Install ${_temp0}on the $model$_temp1';
  }

  @override
  String get modsNoteOffline => 'Plug in the camera to install.';

  @override
  String modsNoteOtherCamera(String camera) {
    return 'Plugged in: $camera. Choose it at the top to install.';
  }

  @override
  String get modsSafeTitle => 'Safe by default';

  @override
  String get modsSafeBody =>
      'Mods go away at power-off. Anything that stays asks you first and can be undone.';

  @override
  String get modsChecking => 'Checking the camera…';

  @override
  String get modsCheckAgain => 'Check again';

  @override
  String get modsUnknownModel => 'This camera';

  @override
  String get modsStateOffline => 'Plug in your camera';

  @override
  String get modsStateOfflineHint =>
      'The phone finds it by itself as soon as it is plugged in.';

  @override
  String get modsNextOffline =>
      'Camera battery at least half.\nOn the camera: MENU → Setup → USB Connection → Mass Storage.\nAirplane Mode off.\nPlug the camera, switched on, into the phone with a USB-C OTG adapter.';

  @override
  String get modsStateAttached => 'Camera plugged in';

  @override
  String get modsStateAttachedHint => 'Tap Check the camera. Read only.';

  @override
  String get modsUsbNextAttached =>
      'Tap Check the camera.\nIf Android asks for USB access, choose OK.\nWait for Done before you unplug.';

  @override
  String modsStateFound(String model) {
    return '$model: a one-time setup first, on a computer';
  }

  @override
  String get modsStateFoundHint =>
      'Done once, with the Mod Manager on a computer.';

  @override
  String get modsNextFound =>
      'On a computer: Mod Manager → “Guided Setup” → “Install on my camera”.\nRestart the camera when the computer asks.\nPlug the camera back into the phone and tap Check the camera.';

  @override
  String get modsUsbNoAnswerNext =>
      'Already set up on a computer? Turn Airplane Mode off, restart the camera, check again.';

  @override
  String modsStateHelper(String model) {
    return '$model is ready: choose your mods';
  }

  @override
  String get modsStateHelperHint => 'Tick mods, then Install.';

  @override
  String get modsNextHelper => 'Tick the mods you want, then Install.';

  @override
  String modsStateReady(String model) {
    return '$model is ready';
  }

  @override
  String get modsStateReadyHint =>
      'Switch mods on or off on the camera: MENU → Mods.';

  @override
  String modsOnCameraNow(String mods) {
    return 'On the camera now: $mods';
  }

  @override
  String get modsOnCameraNone => 'No mods on the camera yet.';

  @override
  String get modsStateCardMounted => 'Eject the camera\'s card first';

  @override
  String get modsNextReady =>
      'On the camera: MENU → Mods to switch a mod on. Install again after each power-off.';

  @override
  String modsStateBlocked(String model) {
    return 'Mods can\'t be installed on this $model';
  }

  @override
  String get modsStateBlockedHint =>
      'This camera and firmware can\'t take the one-time setup. Nothing was changed.';

  @override
  String get modsNextBlocked =>
      'No mods for this camera and firmware yet. Nothing was changed.';

  @override
  String modsStateUnsupported(String model) {
    return '$model is not supported yet';
  }

  @override
  String get modsStateUnsupportedHint => 'Nothing was changed.';

  @override
  String get modsNextUnsupported =>
      'Nothing was changed. To help: Mod Manager → “Export Onboarding Bundle”.';

  @override
  String get modsStateUnavailable => 'The phone could not use its USB port';

  @override
  String get modsStateUnavailableHint =>
      'Close and reopen the app, then plug the camera in again.';

  @override
  String get modsNextUnavailable =>
      'Reopen the app and plug the camera in again, or use the Mod Manager.';

  @override
  String get modsComputerTitle => 'One-time setup, on a computer';

  @override
  String get modsComputerBody =>
      'The first time, a USB helper is put on the camera from a computer (Mod Manager, “Guided Setup”). “Restore camera to stock” removes it.';

  @override
  String get modsComputerDone => 'Already done on this camera.';

  @override
  String get modsDetect => 'Check the camera';

  @override
  String get modsCheckReadOnly => 'Read only: nothing is written.';

  @override
  String get usbReading => 'Checking the camera. Don\'t unplug it.';

  @override
  String get usbDone => 'Check done.';

  @override
  String get modsNothingWritten =>
      'Read only: nothing was written to the camera.';

  @override
  String get usbSafetyTitle => 'Before you plug in the camera';

  @override
  String get usbSafetyFormat =>
      'If Android offers to “set up” or format the card, refuse: it would erase your photos.';

  @override
  String get usbSafetyFormatShort =>
      'If Android offers to “set up” the card, refuse: it would erase your photos.';

  @override
  String get usbSafetyAdapter =>
      'A USB-C OTG adapter on the phone, then the camera\'s cable.';

  @override
  String get usbSafetyThisDevice =>
      '“USB controlled by”: choose “This device”.';

  @override
  String get usbSafetyUnplug => 'Don\'t unplug before Done.';

  @override
  String modsStage(String stage) {
    String _temp0 = intl.Intl.selectLogic(stage, {
      'card_mounted': 'Android has opened the camera\'s card, so the phone left the camera alone. Eject the card first: pull down the notifications, tap the USB drive, then Eject. Never tap “set it up”: it would format the card.',
      'unknown_device': 'This Sony USB device is not a camera in Mass Storage mode, so the phone left it alone. On the camera: MENU → Setup → USB Connection → Mass Storage.',
      'done': 'Camera checked.',
      'not_read': 'Camera plugged in, not checked yet.',
      'no_camera':
          'No camera found. Check the cable and that the camera is on.',
      'unsupported_mode': 'The camera is not in Mass Storage mode. On the camera: MENU → Setup → USB Connection → Mass Storage, then plug it in again.',
      'permission_denied': 'USB access was refused. Unplug the camera, plug it back in, and choose OK when Android asks.',
      'unplugged': 'The camera was unplugged.',
      'open_failed': 'The phone could not open the camera\'s USB port. Unplug the camera, wait 5 seconds, plug it back in.',
      'not_a_camera': 'This USB device is not a Sony camera.',
      'transport_error':
          'The USB exchange failed. Unplug and replug the camera.',
      'other': 'The camera could not be checked here.',
    });
    return '$_temp0';
  }

  @override
  String get modsTroubleNote => 'What the phone read, and its log.';

  @override
  String get modsFactCamera => 'Camera';

  @override
  String get modsFactModel => 'Model';

  @override
  String get modsFactFirmware => 'Firmware';

  @override
  String get modsFactBuild => 'Internal build';

  @override
  String get modsFactDebugger => 'USB helper (debugger)';

  @override
  String get modsFactLoader => 'Mod loader';

  @override
  String get modsFactPhoneFiles => 'Phone\'s mod files';

  @override
  String get modsValueConnected => 'Connected';

  @override
  String get modsValueNotConnected => 'Not connected';

  @override
  String get modsValuePlugged => 'Plugged in';

  @override
  String get modsValueNotRead => 'Not checked yet';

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
  String modsReachable(String version) {
    return 'Answers: $version';
  }

  @override
  String get modsNotReachable => 'No answer';

  @override
  String get modsCameraProgram => 'Camera program (im.elf)';

  @override
  String modsRunning(int pid) {
    return 'Running, process $pid';
  }

  @override
  String get modsFactModFiles => 'Mods on the camera';

  @override
  String get modsAbsent => 'None';

  @override
  String get modsHooks => 'Menu hooks';

  @override
  String get modsUptime => 'On for';

  @override
  String get modsUsb => 'USB';

  @override
  String get modsUnknown => 'Unknown';

  @override
  String get modsRawLog => 'Full log';

  @override
  String get modsCopyLog => 'Copy log';

  @override
  String get modsLogCopied => 'Log copied';

  @override
  String get modsExportReceipts => 'Share install reports';

  @override
  String modsExportedReceipts(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count files ready to share.',
      one: '1 file ready to share.',
      zero: 'No install reports or logs to share yet.',
    );
    return '$_temp0';
  }

  @override
  String modsForTarget(String model, String firmware, int count) {
    return 'For $model, firmware $firmware. Up to $count mods on at once.';
  }

  @override
  String modsOnComputer(String name) {
    return 'On the computer: “$name”';
  }

  @override
  String get modsMacWords => 'Exact texts from the computer\'s Mod Manager.';

  @override
  String get modsStatusVerified => 'Tried on a real camera';

  @override
  String get modsStatusUsable => 'Works, less tested';

  @override
  String get modsStatusExperimental => 'Experimental';

  @override
  String get modsStatusSimulation => 'Only tried in simulation';

  @override
  String get modsWorksWith => 'Works with';

  @override
  String phoneModsNoLoader(String model) {
    return 'The phone can\'t install mods on your $model yet: use a computer.';
  }

  @override
  String get modsDevGroup => 'Developer tests';

  @override
  String modsExclusive(String group) {
    return 'Only one $group mod can be on at a time.';
  }

  @override
  String get modsAsksFirst => 'Asks you to confirm before it is installed.';

  @override
  String get modsMoreDetails => 'Details';

  @override
  String get modsDetailWhat => 'What it does';

  @override
  String get modsDetailKnow => 'Good to know';

  @override
  String get modsDetailTested => 'How well it is tested';

  @override
  String get modsDetailPowerOff => 'Erased when you turn the camera off.';

  @override
  String get modsDetailTick => 'Tick this mod';

  @override
  String get modsDetailUntick => 'Untick this mod';

  @override
  String get modsDetailRemove =>
      'To remove it: untick it and tap Install, or turn the camera off.';

  @override
  String get modsCatalogText => 'Details from the computer Mod Manager';

  @override
  String get modsMacTitle => 'Title';

  @override
  String get modsMacSummary => 'Summary';

  @override
  String get modsMacWarning => 'Warning';

  @override
  String get modsMacStatus => 'Status';

  @override
  String get modsFile => 'File';

  @override
  String get modsPersistence => 'How long it lasts';

  @override
  String get modsInEnglish => 'Original text (English)';

  @override
  String get modsMacSays => 'On the computer:';

  @override
  String get phoneModsNotOfficial => 'Not from the official release';

  @override
  String phoneModsCustomSummary(String size) {
    return 'Your file · $size';
  }

  @override
  String get phoneModsOldFormat => 'Old mod format (v1)';

  @override
  String get phoneModsAutoOn => 'Switches on by itself';

  @override
  String phoneModsRemoveCustom(String name) {
    return 'Remove $name';
  }

  @override
  String phoneModsAdded(String name) {
    return 'Added: $name';
  }

  @override
  String phoneModsRefused(String reason) {
    return 'Not added: $reason';
  }

  @override
  String get phoneModsRefusedNotMod => 'Only .mod files can be added.';

  @override
  String get phoneModsRefusedName =>
      'A .mod name with letters, numbers, dots, dashes and underscores only.';

  @override
  String get phoneModsRefusedReserved =>
      'A built-in mod already uses this file name. Rename your file.';

  @override
  String get phoneModsRefusedInvalid =>
      'This file is damaged, or it is not a mod the camera can load.';

  @override
  String get phoneModsRefusedComputerOnly =>
      'Arrivederci installs from a computer only: it can leave a color change.';

  @override
  String get phoneModsRefusedRead =>
      'The phone could not read or save this file. Try again.';

  @override
  String get phoneModsNoPicker => 'No file picker on this phone.';

  @override
  String get phoneModsIntro => 'Untick a mod to remove it from the camera.';

  @override
  String phoneModsFor(String model, String firmware, String build) {
    return '$model · firmware $firmware · internal build $build';
  }

  @override
  String phoneModsForModel(String model, String firmware) {
    return '$model · firmware $firmware';
  }

  @override
  String get phoneModsNeedsScan => 'Check the camera first.';

  @override
  String get phoneModsReadyNote => 'Nothing is written before you confirm.';

  @override
  String get phoneModsNoneSelected => 'Tick at least one mod.';

  @override
  String phoneModsBlockedNote(String reason) {
    return 'Can\'t install now: $reason';
  }

  @override
  String phoneModsIdentityUnconfirmed(String model, String firmware) {
    return 'Could not confirm the $model at firmware $firmware: nothing will be written. Replug and check again.';
  }

  @override
  String get phoneModsPlanTitle => 'Before you install';

  @override
  String get phoneModsChangesTitle => 'What changes';

  @override
  String get phoneModsCopy => 'Added to the camera';

  @override
  String get phoneModsKeep => 'Already on the camera, unchanged';

  @override
  String get phoneModsKeptTitle =>
      'Installed from the computer, kept (the phone can\'t install them)';

  @override
  String phoneModsRemoveTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'These $count mods are removed from the camera',
      one: 'Removed from the camera',
    );
    return '$_temp0';
  }

  @override
  String get phoneModsRemoveSafe => 'Your photos and the card are not touched.';

  @override
  String get phoneModsRemoveExplain =>
      'On the camera but not ticked: tick them to keep them. Switch any active mod off first.';

  @override
  String get phoneModsKnowTitle => 'Good to know';

  @override
  String get phoneModsWhat =>
      'The loader and the ticked mods go into the camera\'s working memory. About a minute.';

  @override
  String get installWhere =>
      'Working memory only: nothing on the card, nothing saved.';

  @override
  String get installWhereTech =>
      'Technically: files in /tmp_bt and a few patches in the running camera program (im.elf), both in RAM.';

  @override
  String get phoneModsUndo =>
      'To undo: turn the camera off, unless a warning below says otherwise.';

  @override
  String get phoneModsCheckedShort =>
      'The phone checks everything before writing and stops at any mismatch.';

  @override
  String get phoneModsCheckedTitle => 'What the phone checks';

  @override
  String get phoneModsChecked =>
      'Checked before writing: the fingerprints (SHA-256) of Mod Loader and of each catalog mod, each custom file again with the Mod Manager\'s checks, the camera model and its software layout. The installer then checks the camera program\'s exact bytes and stops if anything differs.';

  @override
  String get installRules => 'Battery above half. Don\'t unplug before Done.';

  @override
  String get phoneModsWarnings => 'Read before you continue';

  @override
  String phoneModsWarningLine(String mod, String warning) {
    return '$mod: $warning';
  }

  @override
  String get installBatteryOk => 'The camera battery is above half';

  @override
  String get phoneModsAcknowledge => 'I have read the warnings above';

  @override
  String get installContinue => 'Continue';

  @override
  String get installConfirmTitle => 'Write to the camera now?';

  @override
  String phoneModsConfirmBody(int copy, int remove) {
    String _temp0 = intl.Intl.pluralLogic(
      copy,
      locale: localeName,
      other:
          'The mod loader and $copy mods go into the camera\'s working memory',
      one: 'The mod loader and 1 mod go into the camera\'s working memory',
      zero: 'The mod loader goes into the camera\'s working memory',
    );
    String _temp1 = intl.Intl.pluralLogic(
      remove,
      locale: localeName,
      other: ', $remove are removed.',
      one: ', 1 is removed.',
      zero: '.',
    );
    return '$_temp0$_temp1 Turning the camera off erases them.';
  }

  @override
  String phoneModsConfirmWarnings(String titles) {
    return 'Warnings you read: $titles';
  }

  @override
  String get modsInstall => 'Install on the camera';

  @override
  String get phoneModsProgressTitle => 'Installing mods';

  @override
  String installStep(String step) {
    String _temp0 = intl.Intl.selectLogic(step, {
      'scan': 'Checking the camera',
      'verify': 'Checking the files',
      'mlv2_sync': 'Copying to the camera',
      'receipt': 'Saving the install report',
      'other': 'Working',
    });
    return '$_temp0';
  }

  @override
  String installUploaded(String name, int percent) {
    return '$name: $percent %';
  }

  @override
  String get modsLoaderName => 'Mod loader';

  @override
  String get installDoNotUnplug => 'Don\'t unplug the camera.';

  @override
  String get installDoneTitle => 'Mods installed';

  @override
  String get phoneModsDoneBody =>
      'On the camera: MENU → Mods, switch each mod on.';

  @override
  String phoneModsOutcome(String outcome) {
    String _temp0 = intl.Intl.selectLogic(outcome, {
      'installed': 'Installed',
      'alreadyThere': 'Already on the camera',
      'removed': 'Removed',
      'keptFromComputer': 'Kept (installed from the computer)',
      'openMenu': 'Updated: open MENU on the camera',
      'other': 'Not done',
    });
    return '$_temp0';
  }

  @override
  String phoneModsReloadPending(String name) {
    return '$name: updated. Open MENU on the camera to load the new version.';
  }

  @override
  String get installReceiptSaved =>
      'Install report kept on the phone (How it works › Technical details).';

  @override
  String get phoneModsBlockedTitle => 'Can\'t install right now';

  @override
  String get phoneModsNothingToDo =>
      'Nothing to change: the camera already has these mods and the mod loader is running.';

  @override
  String get installFailedTitle => 'Install stopped';

  @override
  String get installFailedNothing => 'Nothing was written to the camera.';

  @override
  String get installFailedRam =>
      'Nothing permanent. Turn the camera off and on to erase what was copied.';

  @override
  String installStoppedAt(String step) {
    return 'Stopped at: $step';
  }

  @override
  String get modsErrNotRead =>
      'Check the camera first, then try again. Nothing was written.';

  @override
  String get modsErrNotReady =>
      'The camera is no longer ready (unplugged or changed). Check it again. Nothing was written.';

  @override
  String get modsErrBusy => 'Wait: the phone is still busy with the camera.';

  @override
  String get modsErrNoLoader =>
      'This version of the app is missing the mod loader files. Nothing was written.';

  @override
  String get modsErrPlanNotShown =>
      'The summary for these mods wasn\'t shown, so nothing was written. Tap Install again.';

  @override
  String get modsErrOtherCamera =>
      'Another camera is plugged in. Check it first. Nothing was written.';

  @override
  String get modsErrCardMounted =>
      'Android opened the camera\'s card: eject it (notifications → USB drive → Eject), then check again. Never tap “set it up”. Nothing was sent.';

  @override
  String get modsErrNoPermission =>
      'USB access refused: check again and choose OK. Nothing was written.';

  @override
  String get modsErrOpenFailed =>
      'USB port unavailable: unplug, wait 5 s, plug back in. Nothing was written.';

  @override
  String get modsErrUsbNothing =>
      'USB connection lost: plug back in, then try again. Nothing was written.';

  @override
  String get modsErrUsbWrote =>
      'USB connection lost during the install: turn the camera off and on to erase what was copied.';

  @override
  String modsErrUnplugged(String wrote) {
    String _temp0 = intl.Intl.selectLogic(wrote, {
      'yes': 'Camera unplugged during the install: turn it off and on to erase what was copied.',
      'other': 'Camera unplugged during the install. Nothing was written.',
    });
    return '$_temp0';
  }

  @override
  String get modsErrCameraChanged =>
      'The camera changed since it was checked. Check it again. Nothing was written.';

  @override
  String get modsErrNeedsComputer =>
      'This camera first needs the one-time setup, done from a computer with the Mod Manager.';

  @override
  String modsErrIdentity(String readModel, String code, String readFirmware) {
    return 'Read: model $readModel, product code $code, firmware $readFirmware.';
  }

  @override
  String get modsErrNoRoom =>
      'Not enough camera memory: turn it off and on, then check again. Nothing was written.';

  @override
  String get modsErrMemoryFull =>
      'Camera memory full: turn it off and on, then check again. Nothing was copied.';

  @override
  String modsErrNotRam(String wrote) {
    String _temp0 = intl.Intl.selectLogic(wrote, {
      'yes': 'No file was copied.',
      'other': 'Nothing was written.',
    });
    return 'Here a restart wouldn\'t erase the install, so the phone stopped. $_temp0 Turn the camera off and on.';
  }

  @override
  String get modsErrAirplane =>
      'The camera refused the copy. On the camera, turn Airplane Mode off, then try again.';

  @override
  String modsErrModOnBefore(String names) {
    return 'To remove $names, switch every mod off first (MENU → Mods) or restart the camera, then check again. Nothing was written.';
  }

  @override
  String modsErrModOnMid(String names) {
    return 'A mod was switched on during the install: $names was not removed. Switch every mod off or restart the camera, then check again.';
  }

  @override
  String get modsErrUnknownState =>
      'Unknown camera state: turn it off and on, then try again.';

  @override
  String get modsErrFileCheck =>
      'A mod file failed its check: reinstall the app.';

  @override
  String get modsErrReload =>
      'A mod could not be reloaded. Turn the camera off and on, then install again.';

  @override
  String modsErrExclusive(String a, String b) {
    return '$a and $b can\'t both be on: untick one.';
  }

  @override
  String modsErrTooMany(int count, int max) {
    return 'Too many mods ticked ($count, at most $max). Untick some.';
  }

  @override
  String get modsErrWrongModel => 'These mods are for another camera model.';

  @override
  String get modsErrNoCamera =>
      'No camera in Mass Storage mode: check the cable, the adapter and that it is on.';

  @override
  String get modsErrUnsupported =>
      'This camera model is not supported yet. Nothing was changed.';

  @override
  String get modsErrGeneric => 'The install stopped on an unexpected error.';

  @override
  String get modsGuideEyebrow => 'Help';

  @override
  String get modsGuideSource =>
      'From the Mod Manager\'s Guided Setup and user guide.';

  @override
  String get guideHowTitle => 'How mods work';

  @override
  String get guideHowSummary => 'What changes on the camera, and for how long.';

  @override
  String get guideHowBody =>
      'Mods go away when you turn the camera off: it is back to normal.\nPermanent changes stay in the camera. Each one asks you first, and the computer can undo it.\nYou switch mods on and off on the camera itself, in MENU → Mods.\nThe phone installs mods. Permanent changes and the one-time setup are done on a computer.';

  @override
  String get guideConnectTitle => 'Connect your camera';

  @override
  String get guideConnectSummary => 'Four things to check before you plug in.';

  @override
  String get guideNotFoundTitle => 'Camera not found?';

  @override
  String get guideNotFoundSummary => 'Cable, adapter and other apps.';

  @override
  String get guideNotFoundBody =>
      'Use the cable that came with the camera. Some cables only charge and can\'t carry data.\nPlug the OTG adapter straight into the phone, without a USB hub.\nClose other apps that use the camera, such as Imaging Edge or a photo import.\nUnplug the cable, wait 5 seconds, and plug it back in.';

  @override
  String get guideSwitchTitle => 'Switch mods on and off';

  @override
  String get guideSwitchSummary => 'On the camera, in MENU → Mods.';

  @override
  String get guideSwitchBody =>
      'On the camera, press MENU and open the Mods tab to switch features on or off.\nMods go away when the camera turns off. Install them again next time.\nArrivederci: always switch it off in MENU → Mods before you power off, or its color change is saved in the camera.';

  @override
  String get guideUndoTitle => 'Undo and restore';

  @override
  String get guideUndoSummary => 'From the computer, for now.';

  @override
  String get guideUndoBody =>
      'On the computer, the Mod Manager\'s “What changed & undo” lists every saved change it made on your camera.\n“Undo last install” undoes the most recent install.\n“Restore camera to stock” undoes all of them: settings go back to their earlier values and the USB helper is removed.\nMods need nothing: turning the camera off erases them.\nA color change saved by Arrivederci (camera turned off with it on) can\'t be undone automatically yet.';

  @override
  String get modTitleMenuTouchFull => 'Touch menus';

  @override
  String get modPlainMenuTouchFull => 'The touchscreen in the camera menus.';

  @override
  String get modTitleArrivederci => 'ARRI look for S-Log3 video';

  @override
  String get modPlainArrivederci =>
      'ARRI\'s classic film colors and curve for your S-Log3 video.';

  @override
  String get modWarnArrivederci =>
      'For S-Log3 video. Switch it off before power-off, or its colors stay saved.';

  @override
  String get modWarnArrivederciCurveOnly =>
      'For S-Log3 video. On this camera version it changes the tone curve only: no colour change, nothing saved at power-off, a restart returns to stock. Switch it off before filming normal footage.';

  @override
  String get modTitleRearLcd60fps => 'Smoother rear screen';

  @override
  String get modPlainRearLcd60fps => 'The rear screen at 60 fps instead of 30.';

  @override
  String get modTitleModsTabLook => 'Mods tab icon';

  @override
  String get modPlainModsTabLook =>
      'Gives the Mods tab of the camera menu its own icon instead of a star.';

  @override
  String get modKnowModsTabLook => 'Switches on by itself once installed.';

  @override
  String get modTitleOpenGateSensor => 'Open Gate video, step 1';

  @override
  String get modPlainOpenGateSensor =>
      'Video from the whole 3:2 sensor, in a 16:9 file. Try this first.';

  @override
  String get modWarnOpenGateSensor =>
      'Only tried in simulation. One Open Gate mod at a time.';

  @override
  String get modTitleOpenGate32 => 'Open Gate video, 3:2';

  @override
  String get modPlainOpenGate32 =>
      'Records 3:2 Open Gate video at 3240 × 2160.';

  @override
  String get modWarnOpenGate32 =>
      'Only tried in simulation. Try step 1 first. One Open Gate mod at a time.';

  @override
  String get modTitleWifiSync => 'Photos to your phone over Wi-Fi';

  @override
  String get modPlainWifiSync =>
      'Sends your photos to the phone over the camera\'s Wi-Fi.';

  @override
  String get modWarnWifiSync =>
      'Switch it off before power-off. Change the password in wifisync.cfg: the default one is public.';

  @override
  String get modTitleOpenGate5400Test => 'Open Gate 5400 test (diagnostic)';

  @override
  String get modPlainOpenGate5400Test =>
      'Developer test of a 5400 × 3600 sensor read-out.';

  @override
  String get modKnowOpenGate5400Test =>
      'Diagnostic only. Only one Open Gate mod at a time.';

  @override
  String get modTitleRcrawEnableTest => 'RAW over 8 bits test (diagnostic)';

  @override
  String get modPlainRcrawEnableTest =>
      'Developer test that switches a RAW setting and writes a log on the camera.';

  @override
  String get modKnowRcrawEnableTest => 'Diagnostic only.';

  @override
  String get modTitleRcrawW2Probe => 'RAW read-only probe (diagnostic)';

  @override
  String get modPlainRcrawW2Probe =>
      'Developer probe that only reads RAW state, without changing anything.';

  @override
  String get modKnowRcrawW2Probe => 'Diagnostic only.';

  @override
  String get modTitlePhotonBin6mp => 'Low-light 6 MP RAW';

  @override
  String get modPlainPhotonBin6mp =>
      'Bins pixels into a 6 MP RAW for low light.';

  @override
  String get modKnowPhotonBin6mp => 'Experimental, only tried in simulation.';

  @override
  String get modTitleUsbStreamingTest => 'USB streaming test (simulation only)';

  @override
  String get modPlainUsbStreamingTest =>
      'Developer test for the simulator. It refuses to run on a real camera.';

  @override
  String get modKnowUsbStreamingTest => 'Diagnostic only.';

  @override
  String get modTitleFilmSimulations => 'Fujifilm film looks';

  @override
  String get modPlainFilmSimulations =>
      '13 Fujifilm and film looks for your photos and videos, picked from a strip over the live view.';

  @override
  String get modWarnFilmSimulations =>
      'Starts as a small badge when you switch it on in MENU → Mods: pick a look to apply it. Switching it off puts the camera\'s own colors back.';

  @override
  String get modTitleFilmPost => 'Film grain and glow on JPEGs';

  @override
  String get modPlainFilmPost =>
      'Adds film grain, a glow around bright areas, Color Chrome and clarity to your JPEG photos, following the look picked in Fujifilm film looks.';

  @override
  String get modWarnFilmPost =>
      'Goes with Fujifilm film looks: with no look picked there, your JPEGs stay as they are. Switch it on or off in MENU → Mods.';

  @override
  String get modTitleRawLive => 'RAW video (RawLive)';

  @override
  String get modPlainRawLive =>
      'Films 24p RAW video instead of Sony\'s movie: 11-bit, 2016 pixels wide, with sound. Experimental: some frames are repeats of the previous one.';

  @override
  String get modWarnRawLive =>
      'Runs only in the camera\'s memory: nothing is written to its permanent memory. It is gone after a restart and must be turned ON again; OFF or a restart undoes everything. Do not use it together with WiFiSync. Battery above 50 %. Use a card kept for RAW video, or one already backed up.';

  @override
  String get modTitleModsUi => 'Animated Mods menu';

  @override
  String get modPlainModsUi =>
      'Replaces the list in the camera\'s Mods tab with animated cards you can touch.';

  @override
  String get modTitleCine422 => 'Cinema video suite';

  @override
  String get modPlainCine422 =>
      'Higher-quality movie settings in one mod: 10-bit 4K, 6K scaled to 1080p, higher bitrates, softer sharpening and no movie noise reduction.';

  @override
  String get modWarnCine422 =>
      'Only checked in a simulator, not on a real camera yet. Turn it OFF in MENU → Mods before switching the camera off.';

  @override
  String get modTitleSilentShutterUnlock => 'Silent shooting unlocked';

  @override
  String get modPlainSilentShutterUnlock =>
      'Lets you use Picture Profiles, Picture Effects, HDR, Multi Frame NR, all exposure modes and the flash while silent shooting is on.';

  @override
  String get modWarnSilentShutterUnlock =>
      'Only checked in a simulator, not on a real camera yet. With silent shooting the flash only syncs at 1/20 s or slower. Do not use it together with Silent Flash Unlock.';

  @override
  String cardTileOnPhone(String name) {
    return '$name, on the phone';
  }

  @override
  String get filterAll => 'All';

  @override
  String get filterNotOnPhone => 'Not on phone';

  @override
  String get filterRaw => 'RAW';

  @override
  String get filterJpeg => 'JPEG';

  @override
  String get filterProtected => 'Protected';

  @override
  String get cardNoMatch => 'No photo here.';

  @override
  String get downloadAll => 'Download all';

  @override
  String get cardEdit => 'Edit';

  @override
  String cardSizeEta(String size, String eta) {
    return '$size · $eta';
  }

  @override
  String get cardAsked => 'Download asked for.';

  @override
  String get cardCameraOff => 'Turn your camera back on to download it.';

  @override
  String cardQueued(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Downloading $count files.',
      one: 'Downloading 1 file.',
    );
    return '$_temp0';
  }

  @override
  String get cardQueuedCameraOff =>
      'It will download when your camera is back on.';

  @override
  String get cardSmallPreview =>
      'Small preview only: download it to see it full size.';

  @override
  String batchTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Download $count photos?',
      one: 'Download 1 photo?',
    );
    return '$_temp0';
  }

  @override
  String batchBody(String size, String eta) {
    return '$size in all, $eta.';
  }

  @override
  String batchBodyNoSpeed(String size) {
    return '$size in all.';
  }

  @override
  String get batchNote => 'You can pause or cancel at any time.';

  @override
  String get batchPairs => 'For photos shot in RAW+JPEG';

  @override
  String get pickBoth => 'Both';

  @override
  String get batchAction => 'Download';

  @override
  String dlTitle(int done, int total) {
    return 'Downloading files: $done of $total';
  }

  @override
  String dlPausedTitle(int done, int total) {
    return 'Paused: $done of $total files';
  }

  @override
  String get dlPause => 'Pause';

  @override
  String get dlResume => 'Resume';

  @override
  String get dlCancel => 'Cancel';

  @override
  String get dlCancelled => 'Stopped. The files that came stay on the phone.';

  @override
  String previewsComing(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Getting previews from the camera: $count left',
      one: 'Getting previews from the camera: 1 left',
    );
    return '$_temp0';
  }

  @override
  String cardReading(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Reading the card in your camera: $count photos found',
      one: 'Reading the card in your camera: 1 photo found',
      zero: 'Reading the card in your camera…',
    );
    return '$_temp0';
  }

  @override
  String get cardNoCatalog =>
      'This WiFiSync has no catalog: previews first, full files on request.';

  @override
  String get cardNeedsCatalog =>
      'These photos need the WiFiSync version with a catalog.';

  @override
  String cardGoneFromCamera(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count photos are no longer on the camera.',
      one: '1 photo is no longer on the camera.',
    );
    return '$_temp0';
  }

  @override
  String get editorFetchingFull =>
      'Getting the full photo… The export follows.';

  @override
  String get dlPausedNote => 'Full files wait. Previews still arrive.';

  @override
  String syncStepFailed(String error) {
    String _temp0 = intl.Intl.selectLogic(error, {'other': ''});
    return 'Something went wrong with the camera: the app tries again.$_temp0';
  }

  @override
  String cardFailedLine(String names) {
    return 'Didn\'t arrive: $names. Try again from Downloads, in Gallery.';
  }

  @override
  String get editorPausedFull => 'Downloads are paused: resume them to export.';

  @override
  String get galleryDownloads => 'Downloads';

  @override
  String galleryDownloadsLeft(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Downloads, $count files left',
      one: 'Downloads, 1 file left',
    );
    return '$_temp0';
  }

  @override
  String galleryCount(int total, int onPhone) {
    String _temp0 = intl.Intl.pluralLogic(
      total,
      locale: localeName,
      other: '$total photos',
      one: '1 photo',
    );
    return '$_temp0 · $onPhone on the phone';
  }

  @override
  String galleryCountPhone(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count photos on the phone',
      one: '1 photo on the phone',
      zero: 'No photo on the phone yet',
    );
    return '$_temp0';
  }

  @override
  String galleryConnected(String camera, String vowel, String state) {
    String _temp0 = intl.Intl.selectLogic(vowel, {'other': ''});
    return 'Connected to $camera · $state$_temp0';
  }

  @override
  String get galleryStateUpToDate => 'previews up to date';

  @override
  String get galleryStatePreviews => 'previews coming';

  @override
  String get galleryStateReading => 'reading the card';

  @override
  String galleryStateArriving(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count files arriving',
      one: '1 file arriving',
    );
    return '$_temp0';
  }

  @override
  String get galleryStatePaused => 'downloads paused';

  @override
  String gallerySummary(int count) {
    return '$count not on the phone yet';
  }

  @override
  String galleryProgress(int done, int total) {
    return 'Downloading: $done of $total';
  }

  @override
  String galleryProgressPaused(int done, int total) {
    return 'Paused: $done of $total';
  }

  @override
  String get gallerySeeList => 'See the list';

  @override
  String galleryFailed(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count files didn\'t arrive',
      one: '1 file didn\'t arrive',
    );
    return '$_temp0';
  }

  @override
  String get legendPreview => 'Preview · on camera';

  @override
  String get legendPreviewShort => 'Preview';

  @override
  String get legendWaiting => 'Waiting';

  @override
  String get legendOnPhone => 'On phone';

  @override
  String get markUpNext => 'Up next';

  @override
  String get dayToday => 'Today';

  @override
  String get dayYesterday => 'Yesterday';

  @override
  String get dayUnknown => 'No date';

  @override
  String dayHeader(String day, int count) {
    return '$day · $count';
  }

  @override
  String tileWaiting(String name) {
    return '$name, waiting';
  }

  @override
  String tileUpNext(String name) {
    return '$name, up next';
  }

  @override
  String tileDownloading(String name, int percent) {
    return '$name, downloading, $percent %';
  }

  @override
  String tileFailed(String name) {
    return '$name, didn\'t arrive';
  }

  @override
  String dlCount(int done, int total) {
    return '$done of $total';
  }

  @override
  String dlCountPaused(int done, int total) {
    return 'Paused · $done of $total';
  }

  @override
  String get dlCancelAll => 'Cancel all';

  @override
  String get dlFinishFirst => 'The file in progress finishes first.';

  @override
  String dlInProgress(int count) {
    return 'Downloading · $count';
  }

  @override
  String dlWaiting(int count) {
    return 'Waiting · $count';
  }

  @override
  String dlWaitingMore(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'And $count more',
      one: 'And 1 more',
    );
    return '$_temp0';
  }

  @override
  String get dlFinishingThenPause => 'Finishes, then pauses';

  @override
  String get dlFailedWhy => 'The camera couldn\'t send it';

  @override
  String get dlRetry => 'Try again';

  @override
  String get dlEmpty => 'Nothing in progress. New photos arrive as previews.';

  @override
  String dlKindSize(String kind, String size) {
    return '$kind · $size';
  }

  @override
  String get sheetPreview => 'Preview';

  @override
  String get sheetOnPhone => 'On phone';

  @override
  String get sheetStillOnCamera => 'The full file is still on the camera.';

  @override
  String get sheetFullOnPhone => 'The full file is on the phone.';

  @override
  String get sheetFileToDownload => 'File to download';

  @override
  String sheetPickBoth(String size) {
    return 'Both · $size';
  }

  @override
  String get sheetGoesFirst => 'Goes before the waiting files.';

  @override
  String sheetEtaGoesFirst(String eta) {
    return '$eta. Goes before the waiting files.';
  }

  @override
  String get vrPhotos => 'Photos';

  @override
  String get vrVideo => 'RAW video';

  @override
  String get vrLooking => 'Looking for clips…';

  @override
  String vrClipCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count RAW clips',
      one: '1 RAW clip',
      zero: 'No RAW clip',
    );
    return '$_temp0';
  }

  @override
  String get vrEmpty =>
      'No RAW clip yet. Plug in a card reader or the camera, or turn on WiFiSync, then pull down to look again.';

  @override
  String get vrSourcesTitle => 'Sources';

  @override
  String get vrPickCard => 'Choose the SD card (card reader or camera by USB)';

  @override
  String get vrPickCardAgain => 'Choose the SD card again';

  @override
  String get vrPickCardTitle => 'Choose the SD card';

  @override
  String get vrPickCardHelp =>
      'Android opens its folder picker. Select the top of the SD card (the drive that shows DCIM and RAWLIVE), or the RAWLIVE folder itself, then tap \"Use this folder\" and \"Allow\". You do it once: the app remembers it.\n\nCamera plugged in by USB: on the camera, set Menu > Setup > USB Connection to Mass Storage first. In MTP or PC Remote mode Android does not show the RAWLIVE folder.\n\nRead only: the app never writes to the card. A USB-C card reader is faster than the camera\'s cable.';

  @override
  String get vrPickCardOpen => 'Open the picker';

  @override
  String get vrCardMissing =>
      'The SD card cannot be read: plug the card reader or the camera back in, then pull down. If it still fails, choose the card again.';

  @override
  String get vrCardMtp =>
      'The camera is in MTP mode: Android does not show the RAWLIVE folder that way. On the camera set USB Connection to Mass Storage, plug it in again and choose the card again.';

  @override
  String get vrCardNoClipFolder =>
      'No RAWLIVE folder in the folder chosen. Choose the top of the SD card (where DCIM is) or RAWLIVE itself. No RAW video filmed yet? Then this is normal.';

  @override
  String get vrSortNewest => 'Newest first';

  @override
  String get vrSortOldest => 'Oldest first';

  @override
  String vrTileLabel(String name, String length, String where) {
    return 'Clip $name, $length, $where';
  }

  @override
  String get vrOnCamera => 'on the camera';

  @override
  String get vrOnCard => 'on the SD card';

  @override
  String get vrOnUsb => 'on the camera (USB)';

  @override
  String get vrOnPhone => 'on the phone';

  @override
  String get vrFormat => 'Format';

  @override
  String vrBits(int bits) {
    return '$bits bits';
  }

  @override
  String get vrCadence => 'Frame rate';

  @override
  String get vrBurstRate => 'about 4.7 fps (burst)';

  @override
  String vrFps(String fps) {
    return '$fps fps';
  }

  @override
  String get vrLength => 'Length';

  @override
  String vrFrames(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count frames',
      one: '1 frame',
    );
    return '$_temp0';
  }

  @override
  String get vrSize => 'Size';

  @override
  String vrFiles(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count files',
      one: '1 file',
    );
    return '$_temp0';
  }

  @override
  String get vrDropped => 'Dropped frames';

  @override
  String get vrGetTitle => 'Get the clip';

  @override
  String get vrAdvised => 'advised';

  @override
  String get vrRouteReader => 'Card reader';

  @override
  String get vrRouteUsb => 'USB cable to the camera';

  @override
  String get vrRouteWifi => 'Wi-Fi';

  @override
  String vrWifiSlow(String wifi, String reader) {
    return '$wifi over Wi-Fi; with a card reader, $reader.';
  }

  @override
  String get vrUsbNote =>
      'Not checked yet: Android may write a folder on the card when it mounts the camera. Ask before the first try.';

  @override
  String vrGetBy(String route) {
    return 'Get it by $route';
  }

  @override
  String get vrSeeTransfer => 'See the transfer';

  @override
  String get vrDevelop => 'Develop';

  @override
  String get vrTransferTitle => 'Getting the clip';

  @override
  String vrTransferBy(String route) {
    return 'Transfer · $route';
  }

  @override
  String get vrReceived => 'received';

  @override
  String get vrRate => 'rate';

  @override
  String get vrLeft => 'left';

  @override
  String get vrFilesChecked => 'files complete';

  @override
  String get vrFilesIn => 'Files in';

  @override
  String get vrTransferDone =>
      'The clip is on the phone. The card was only read.';

  @override
  String vrTransferPaused(String done, String total) {
    return 'Paused: $done of $total, resumes at the same place';
  }

  @override
  String vrTransferFailed(String why) {
    return 'Stopped: $why. Resume starts from the last complete part.';
  }

  @override
  String get vrTransferKeepsGoing =>
      'Stay in the app while it copies; if it stops, it resumes where it was.';

  @override
  String get vrPause => 'Pause';

  @override
  String get vrResume => 'Resume';

  @override
  String get vrCancel => 'Cancel';

  @override
  String get vrDevelopTitle => 'Develop';

  @override
  String get vrExport => 'Export';

  @override
  String get vrHistogram => 'Histogram';

  @override
  String get vrWaveform => 'Waveform';

  @override
  String get vrRenderStandard => 'Standard';

  @override
  String get vrRenderLog => 'Log';

  @override
  String get vrRenderHdr => 'HDR (HLG)';

  @override
  String get vrExposure => 'Exposure';

  @override
  String get vrBalance => 'Balance';

  @override
  String get vrTint => 'Tint';

  @override
  String get vrCurve => 'Curve';

  @override
  String get vrCurveHint => 'tap to add, double tap to reset';

  @override
  String get vrLens => 'Lens corrections';

  @override
  String get vrLensVignetting => 'Vignetting';

  @override
  String get vrLensDistortion => 'Distortion';

  @override
  String get vrLensCa => 'Colour fringes';

  @override
  String get vrCurveOut => 'Curve';

  @override
  String get vrDepth => 'Depth';

  @override
  String get vrDngDepth => 'sensor codes, about 12 useful bits';

  @override
  String get vrFree => 'Free on the phone';

  @override
  String vrNoRoom(String need, String free) {
    return 'It needs $need, the phone has $free.';
  }

  @override
  String get vrCancelExport => 'Cancel the export';

  @override
  String vrExportAs(String format) {
    return 'Export as $format';
  }

  @override
  String get vrFmtHevc => 'HEVC 10 bits';

  @override
  String get vrFmtHevcSub => '.mp4 · plays everywhere · default';

  @override
  String get vrFmtProResSub => '.mov · for editing on a computer';

  @override
  String get vrFmtProRes4444Sub => '.mov · 4:4:4, heavier, for grading';

  @override
  String get vrFmtDng => 'DNG sequence';

  @override
  String vrFmtDngSub(int count) {
    return '$count files · full grading in DaVinci Resolve';
  }

  @override
  String get vrPro => 'pro';

  @override
  String get vrRealViews => 'Real views';

  @override
  String vrRealViewsValue(int percent, String seconds) {
    return '$percent % · longest still $seconds s';
  }

  @override
  String get vrFill => 'Frame fill';

  @override
  String get vrFillRepeat => 'Repeat';

  @override
  String get vrFillRepeatSub =>
      'Real images only: a view is held until the next one';

  @override
  String get vrFillBlend => 'Blend';

  @override
  String get vrFillBlendSub =>
      'Smoother, but held frames become cross-fades: not real images';

  @override
  String get vrFillVfr => 'Variable frame rate';

  @override
  String get vrFillVfrSub =>
      'Real images only, each at its own time (HEVC MP4 only)';

  @override
  String get vrFillBlendWarn =>
      'Blend makes up frames between real views: they are not real images.';

  @override
  String get vrFillDngNote =>
      'A DNG sequence keeps every 24p frame; repeated ones are listed in its _frames.csv file.';

  @override
  String get vrFillVfrNote =>
      'Variable frame rate needs HEVC: ProRes is written at a fixed cadence.';

  @override
  String get vrEncoding => 'Encoding';

  @override
  String vrFramesOf(int done, int total) {
    return '$done / $total fr.';
  }

  @override
  String vrExportDone(String size, String path) {
    return 'Ready: $size, in $path';
  }

  @override
  String vrExportFailed(String why) {
    return 'Export stopped: $why';
  }

  @override
  String get vrExportCancelled => 'Export cancelled; no partial file is left.';

  @override
  String get vrExportKeepsGoing => 'Stay in the app until it is done.';

  @override
  String get vrErrEngineMissing =>
      'The develop engine is not in this version of the app yet.';

  @override
  String get vrErrProResMissing =>
      'ProRes export is not in this version of the app.';

  @override
  String get vrErrNotOnPhone => 'Get the clip on the phone first.';

  @override
  String get vrErrNoSource => 'Choose the card or the camera first.';

  @override
  String get vrErrClipGone => 'This clip is not there any more.';

  @override
  String get vrErrNoWholeFrame =>
      'No whole frame in this clip: the camera wrote none to the card.';

  @override
  String get vrErrHevcNot10Bit =>
      'This phone cannot write a true 10-bit HEVC. Export ProRes or a DNG sequence instead.';

  @override
  String get vrErrUnknown => 'something went wrong';

  @override
  String vrErrOther(String detail) {
    return '$detail';
  }

  @override
  String get rawGuideTitle => 'How to film RAW video';

  @override
  String get rawGuideSummary =>
      'RawLive on the A6400: from the Mods tab to an exported clip.';

  @override
  String get rawGuideWhatTitle => 'What you get';

  @override
  String get rawGuideWhatBody =>
      'RAW video straight from the sensor: you set colours, white balance and brightness later, in Develop.\n2016 pixels wide, 11 bits, 24 frames per second only, with sound from the camera\'s microphone.\nExperimental: it does not always manage 24 real pictures a second. A missed picture is replaced by the previous one, so you may see small stutters, mostly when the camera moves.';

  @override
  String get rawGuideBeforeTitle => 'Before you start';

  @override
  String get rawGuideBeforeBody =>
      'An A6400 with firmware 2.00 (build 8.2.5.7). On any other version RawLive refuses to start and changes nothing.\nMovie mode at 24p: MENU → Record Setting → 24p. 4K, 25p, 30p and higher are refused.\nBattery above 50 %.\nA card kept for RAW video, or one already backed up, with plenty of free space: one minute is about 2.4 GB.\nFocus before you press REC, or use manual focus (MF): a half-press during a clip costs pictures.\nFilm on the rear screen: the viewfinder pauses the RAW capture (the sound goes on).\nNot together with WiFiSync: turn WiFiSync OFF first.';

  @override
  String get rawGuideRamTitle => 'Camera memory only';

  @override
  String get rawGuideRamBody =>
      'RawLive runs only in the camera\'s memory: nothing is written to its permanent memory.\nIt is gone after a restart: turn it ON again each time.\nOFF, or a restart, undoes everything.\nIf the camera freezes, take the battery out for 10 seconds. Nothing permanent is left behind.';

  @override
  String get rawGuideStepsTitle => 'Step by step';

  @override
  String get rawGuideStepsBody =>
      'In the Mods tab, choose RAW video (RawLive), read the memory warning and install it. Mod Loader must already be on the camera.\nOn the camera: MENU → Mods → RawLive → ON. It checks the camera, tests the card and says it is ready.\nIn the same menu, Trigger: REC (default), C1 or C2. With C1 or C2, REC keeps filming Sony\'s movie.\nGeometry (lines): 720 is the smoothest, 844 the default; more lines need a fast card and stutter more.\nFrame on the rear screen, focus, then press your trigger: a beep and a red REC with a timer. Press it again to stop: another beep.\nWhen you are done, turn RawLive OFF or switch the camera off.';

  @override
  String get rawGuideClipsTitle => 'Get your clips';

  @override
  String get rawGuideClipsBody =>
      'Best: take the card out and put it in a USB-C card reader on the phone. A 40-second clip copies in about a minute.\nWiFiSync shows RAW clips too, but it is slow: several minutes per clip.\nIn Gallery → RAW video, choose the SD card (its top, where DCIM and RAWLIVE are), tap a clip, then Get it.';

  @override
  String get rawGuideExportTitle => 'Export';

  @override
  String get rawGuideExportBody =>
      'Tap Develop to set exposure, white balance and lens corrections, then Export.\nHEVC 10 bits (.mp4): to watch and share. The default.\nProRes (FFmpeg) (.mov): to edit on a computer.\nProRes 4444 (.mov): for heavy colour grading. Bigger files.\nDNG sequence: the full RAW, for DaVinci Resolve.\nFrame fill: Repeat (default) holds the last real picture until the next one, so the speed is right and the sound stays in sync. Blend is smoother but makes up cross-fades that are not real pictures. Variable frame rate (HEVC only) keeps each real picture at its own time; it is not checked on a real phone yet. A DNG sequence lists the repeated frames in its _frames.csv file.';

  @override
  String get rawGuideTroubleTitle => 'Camera messages';

  @override
  String get rawGuideTroubleBody =>
      'The camera\'s messages are in French for now.\n“passe en 24p”: the camera is not in 24p. Set 24p, then RawLive OFF and ON.\n“carte pleine”: the card is full. Copy your clips, format the card, then OFF and ON.\n“Carte lente”: the card is slow. Choose 844 or 720 lines, or use a faster card.\n“Sony filme”: Sony\'s own movie is running. Stop it, then press your RAW trigger.\n“firmware non reconnu”: not build 8.2.5.7. RawLive cannot run on this camera; nothing was changed.\nNo new clip: check that RawLive is ON and which button Trigger uses.\nThe camera froze: do not take a photo; take the battery out for 10 seconds. Nothing permanent was changed.';

  @override
  String get rawGuideOpenMods => 'Open the Mods tab';

  @override
  String get rawGuideSource => 'From the RawLive user guide.';
}
