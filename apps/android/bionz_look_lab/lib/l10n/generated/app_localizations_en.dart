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
  String get suggestNetwork => 'Join the camera Wi-Fi automatically';

  @override
  String get suggestNetworkDetail =>
      'While sync runs, and again when the camera comes back. The rest of the phone keeps mobile data for the internet.';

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
    return 'Camera $id answered, on Wi-Fi $band. You are all set.';
  }

  @override
  String get testNotOnCameraWifi =>
      'Your phone is not on the camera\'s Wi-Fi. Check the network name and password, then join it in Android\'s Wi-Fi settings.';

  @override
  String get testPasswordInvalid =>
      'This password can\'t work: a Wi-Fi password has 8 to 63 characters, without accented letters.';

  @override
  String get testNoAnswer =>
      'The camera does not answer. Check that it is on and close to the phone.';

  @override
  String get testWifiSyncOff =>
      'The camera\'s Wi-Fi is on, but WiFiSync is not running. Open WiFiSync on the camera.';

  @override
  String get testUnknown => 'The test could not finish. Try again in a moment.';

  @override
  String get testOkPlain => 'The camera answered. You are all set.';

  @override
  String testOkSyncing(String id) {
    return 'Connected · syncing with camera $id. Photos come in by themselves.';
  }

  @override
  String get testOkSyncOff => 'Start syncing to receive photos.';

  @override
  String get testBusy =>
      'The camera is there but busy sending photos. Try again in a moment.';

  @override
  String get testCameraError =>
      'The camera answered with an error. Turn WiFiSync off and on again on the camera.';

  @override
  String get testNotOnCameraWifiJoin =>
      'Your phone is not on the camera\'s Wi-Fi yet. Check the network name and password, then connect from here.';

  @override
  String get addressCustomNotice =>
      'This app uses a different address from the camera\'s own.';

  @override
  String get useDefaultAddress => 'Use the camera\'s default address';

  @override
  String get defaultAddressRestored => 'Back to the camera\'s default address.';

  @override
  String get testWrongAddressHint =>
      'Your phone is on the camera\'s Wi-Fi, but this app looks for the camera at another address.';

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
  String get storageNow => 'Photos are saved in';

  @override
  String get storageGalleryDetail =>
      'Your phone\'s gallery, as the BionzLookLab album. RAW files are kept exactly as the camera made them; photos you give a look are saved as extra JPEGs next to them.';

  @override
  String storageFolderDetail(String gallery) {
    return 'The folder you chose, also visible in Files. RAW files are kept exactly as the camera made them; photos you give a look are saved as JPEGs in $gallery.';
  }

  @override
  String storageUnavailable(String gallery) {
    return 'Folder not available, photos go to $gallery. Choose it again, or another folder.';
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
  String get cameraLinkAction => 'Connect to the camera\'s Wi-Fi';

  @override
  String get cameraLinkConnecting => 'Connecting…';

  @override
  String get cameraLinkHelp =>
      'The app asks Android for the camera\'s network and uses it for photos only; the rest of the phone keeps mobile data.';

  @override
  String cameraLinkJoining(String ssid) {
    return 'Asking Android for $ssid. The first time, Android asks you to confirm in its own window.';
  }

  @override
  String cameraLinkConnected(String ssid) {
    return 'Connected to $ssid, for photos only. The internet stays on mobile data.';
  }

  @override
  String cameraLinkSearching(String ssid) {
    return 'Looking for your camera… The phone rejoins $ssid by itself when the camera is back.';
  }

  @override
  String cameraLinkNotFound(String ssid) {
    return '$ssid was not found. Is the camera on, with WiFiSync switched on in MENU → Mods?';
  }

  @override
  String cameraLinkNotJoined(String ssid) {
    return 'The phone did not join $ssid: Android\'s window was closed, or the password does not match wifisync.cfg. Check the password, then tap Connect again.';
  }

  @override
  String cameraLinkRefused(String ssid) {
    return 'Android asked again and the request was refused, or the password is wrong. Tap Connect, then choose $ssid in Android\'s window.';
  }

  @override
  String cameraLinkTimeout(String ssid) {
    return 'No answer from $ssid in time. Move closer to the camera, then tap Connect again.';
  }

  @override
  String get cameraLinkBadPassword =>
      'This password can\'t work: a Wi-Fi password has 8 to 63 characters, without accented letters.';

  @override
  String get cameraLinkNeedsPermission =>
      'Android needs the Nearby Wi-Fi devices permission for this (Location on Android 12 and lower). Allow it in the app\'s settings, then tap Connect again.';

  @override
  String get cameraLinkLost =>
      'The camera\'s Wi-Fi went away. Tap Connect when the camera is back.';

  @override
  String get cameraLinkAsleepHint =>
      'Camera asleep? Press the shutter halfway to wake it. Tip: set Power Save Start Time to 30 min while syncing.';

  @override
  String cameraLinkError(String error) {
    return 'Couldn\'t ask Android for the camera\'s Wi-Fi: $error';
  }

  @override
  String get cameraLinkSavedTip =>
      'Did you join the camera network by hand before? Forget it in Android\'s Wi-Fi settings: Android may reuse that saved network, and may have marked it as having no internet.';

  @override
  String get liveSyncing => 'Syncing from the camera';

  @override
  String get livePaused => 'Looking for your camera…';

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
  String liveOnPhone(int count) {
    return 'On the phone · $count';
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
    return 'New photos: $count arriving';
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

    return 'Older photos: $doneString of $totalString · $size left';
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
    return '$name arrives in its turn: this camera sends photos in order.';
  }

  @override
  String get cameraLogTitle => 'Camera log';

  @override
  String get cameraLogShare => 'Share log';

  @override
  String get cameraLogNote =>
      'The camera\'s own messages, kept on this phone: the camera forgets them when it restarts.';

  @override
  String get cameraLogEmpty => 'Nothing from the camera yet.';

  @override
  String liveStillOnCamera(String name) {
    return '$name is still on the camera. You can open it as soon as it arrives.';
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
  String get exportNeedsFullPhoto =>
      'Full photo not received yet. You can export it as soon as it arrives.';

  @override
  String get groupSetup => 'Setup';

  @override
  String get obReplayTitle => 'Run the setup again';

  @override
  String obReplayDetail(String model) {
    return 'Camera: $model. Language, Wi-Fi, permissions and film look, step by step.';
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
      'No account, no internet: the camera makes its own Wi-Fi and your phone joins it directly.';

  @override
  String get obWelcomeStart => 'Set up';

  @override
  String get obLanguageTitle => 'Language';

  @override
  String get obLanguageBody =>
      'Choose the app\'s language. You can change it later in Settings.';

  @override
  String obLanguageSystemDetail(String name) {
    return 'Same as the phone ($name)';
  }

  @override
  String get obCameraTitle => 'Your camera';

  @override
  String get obCameraBody =>
      'Photos come from WiFiSync, a mod that runs on the camera. So far it is built for one camera.';

  @override
  String get obGroupSupported => 'Works with WiFiSync';

  @override
  String get obGroupNotYet => 'Not supported yet';

  @override
  String obCameraFirmware(String first, String second) {
    return 'Firmware 2.00, both builds ($first and $second). Each build has its own WiFiSync package.';
  }

  @override
  String get obCameraEarly =>
      'WiFiSync has run on an ILCE-6400 at firmware 2.00, build 8.2.5.7, including a sync that resumed after the camera\'s power-save sleep. Build 8.2.6.0 is checked offline only so far.';

  @override
  String get obNotYetDetail =>
      'These cameras are in the project\'s camera list, but neither WiFiSync nor the Mod Manager\'s mods are built for them yet.';

  @override
  String obCameraUnsupportedNote(String model) {
    return 'The $model can\'t send photos to the app yet. You can still finish the setup: the next step shows what works.';
  }

  @override
  String get obInstallTitle => 'Put WiFiSync on the camera';

  @override
  String get obInstallBody =>
      'From the phone: in the Mods tab, add WiFiSync under “Your own .mod files”. It goes away when you turn the camera off (a restart removes it), so add it again next time. Or install it from a computer.';

  @override
  String get obInstall1Title => 'Install the Mod Loader';

  @override
  String get obInstall1Detail =>
      'With the Mod Manager on a computer, the camera connected by USB in Mass Storage mode.';

  @override
  String get obInstall2Title => 'Add WiFiSync to the card';

  @override
  String get obInstall2Detail =>
      'Copy WiFiSync.mod and wifisync.cfg to the card\'s mods folder. The .cfg file holds the camera Wi-Fi name and password.';

  @override
  String get obInstall3Title => 'Switch it on';

  @override
  String get obInstall3Detail =>
      'On the camera: MENU → Mods → WiFiSync, then press the centre button. The first start takes a few seconds.';

  @override
  String get obInstallNote =>
      'WiFiSync lives in the camera\'s memory: switching the camera off unloads it. Turn WiFiSync off before you power the camera down.';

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
      'When WiFiSync is on, the camera creates its own Wi-Fi network and your phone joins it. No internet needed.';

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
  String get obPermsBody =>
      'Android asks for each one. Allow what you like; each line says what changes if you don\'t.';

  @override
  String get obPermNotifTitle => 'Notifications';

  @override
  String get obPermNotifReason =>
      'Shows the sync progress and a Stop button while photos transfer.';

  @override
  String get obPermNotifSkip =>
      'Without it, sync still runs, but its status won\'t show in your notifications.';

  @override
  String get obPermNearbyTitle => 'Nearby Wi-Fi devices';

  @override
  String get obPermNearbyReason =>
      'Lets the app work with the camera\'s Wi-Fi network. Never used to locate you.';

  @override
  String get obPermLocationTitle => 'Location';

  @override
  String get obPermLocationReason =>
      'On this Android version, Wi-Fi access comes under location. The app doesn\'t use your location.';

  @override
  String get obPermWifiSkip =>
      'Without it, the app may not join the camera Wi-Fi by itself; joining it in Android settings still works.';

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
      'Pick a look to apply to every photo as it arrives, or none. The original is always kept as it left the camera.';

  @override
  String get obDoneTitle => 'Ready';

  @override
  String get obDoneBody =>
      'Switch WiFiSync on in the camera, then start syncing. New shots appear on Home within seconds.';

  @override
  String obDoneBodyUnsupported(String model) {
    return 'WiFiSync doesn\'t run on the $model yet, so no photos will arrive. Everything else is ready.';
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
      'When the camera is on with WiFiSync, connect it from Home or Settings › Camera connection.';

  @override
  String get connectCameraHint => 'Connect your camera';

  @override
  String liveUnreadable(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count photos could not be read from the camera: the others keep coming, and they are asked for again later.',
      one: '1 photo could not be read from the camera: the others keep coming, and it is asked for again later.',
    );
    return '$_temp0';
  }

  @override
  String get syncSuspendUnprotected =>
      'WiFiSync\'s sleep protection isn\'t available for this camera\'s internal build: if the camera goes to sleep, WiFiSync may stop. Set the camera\'s power save to the longest time, or turn the camera off and on after it sleeps.';

  @override
  String get obGroupModsOnly => 'Mods only, from a computer';

  @override
  String get obModsOnlyDetail =>
      'WiFiSync is not built for this camera yet, but the Mod Manager on a computer has mods for it.';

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
  String obBuildMismatch(
    String cameraBuild,
    String packageBuild,
    String target,
  ) {
    return 'Over USB the camera reads build $cameraBuild, but the WiFiSync it last ran was made for build $packageBuild: it will not switch on. Install the package for build $cameraBuild (target $target).';
  }

  @override
  String obBuildMismatchNoPackage(String cameraBuild, String packageBuild) {
    return 'Over USB the camera reads build $cameraBuild, but the WiFiSync it last ran was made for build $packageBuild: it will not switch on. No WiFiSync package is made for build $cameraBuild yet.';
  }

  @override
  String obInstallPackage(String build, String target) {
    return 'Your camera runs build $build: use the WiFiSync package made for it (build target $target).';
  }

  @override
  String obInstallPackageAny(String first, String second) {
    return 'Firmware 2.00 comes in two builds: $first, and $second, the one Sony\'s public updater installs. Each has its own WiFiSync package: take the one for your camera\'s build.';
  }

  @override
  String obCompatTitle(String model) {
    return 'What works with the $model';
  }

  @override
  String get obCompatBody =>
      'WiFiSync, the mod that sends photos to the app, is built for the ILCE-6400 (firmware 2.00) only so far.';

  @override
  String get obCompatPhotosTitle => 'Photos over Wi-Fi';

  @override
  String obCompatPhotosNo(String model) {
    return 'Not yet: WiFiSync is not built for the $model, so no photos arrive in the app.';
  }

  @override
  String get obCompatModsTitle => 'Mods';

  @override
  String obCompatModsYes(String model, String firmware) {
    return 'Yes, from a computer: the Mod Manager has mods for the $model at firmware $firmware.';
  }

  @override
  String obCompatModsNo(String model) {
    return 'Not yet: the Mod Manager has no mods for the $model.';
  }

  @override
  String get obCompatLooksTitle => 'Film looks';

  @override
  String get obCompatLooksYes =>
      'Yes: choose a look now; it applies to photos once a camera sends some.';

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
      'No photos can arrive from this camera for now. If you have another camera, change it here; a camera that runs WiFiSync is recognised when it connects.';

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
  String get cameraReadNote =>
      'The app reads the model and version from the camera: over Wi-Fi when WiFiSync answers, over USB when the Mods tab reads it.';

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
  String get syncNowNotConnected =>
      'The camera is not connected yet. The app keeps looking for it.';

  @override
  String get modsTitle => 'Mods';

  @override
  String get modsSubtitle => 'Add features to your camera, from your phone';

  @override
  String get modsSectionGuides => 'Help';

  @override
  String get modsSafeTitle => 'Safe by default';

  @override
  String get modsSafeBody =>
      'Mods go away when you turn the camera off: it is back to normal. Anything that stays in the camera asks you first and can be undone.';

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
      'Charge the camera battery to at least half.\nOn the camera: MENU → Setup → USB Connection → Mass Storage.\nOn the camera: turn Airplane Mode off.\nTurn the camera on, plug a USB-C OTG adapter into the phone, then the camera\'s cable into it.';

  @override
  String get modsStateAttached => 'Camera plugged in';

  @override
  String get modsStateAttachedHint =>
      'Tap Check the camera. The phone only reads it: nothing is written.';

  @override
  String get modsUsbNextAttached =>
      'Tap Check the camera.\nIf Android asks for USB access, choose OK.\nWait for Done before you unplug.';

  @override
  String modsStateFound(String model) {
    return '$model needs a one-time setup';
  }

  @override
  String get modsStateFoundHint =>
      'It is done once, from a computer. After that, mods install from the phone.';

  @override
  String get modsNextFound =>
      'On a computer, open the Mod Manager and follow “Guided Setup” up to “Install on my camera”.\nThe computer asks you to restart the camera once. Follow what it says.\nThen plug the camera back into the phone and tap Check the camera.';

  @override
  String get modsUsbNoAnswerNext =>
      'Already did the computer setup on this camera? Turn the camera\'s Airplane Mode off, restart the camera, then check it again.';

  @override
  String modsStateHelper(String model) {
    return '$model is ready: choose your mods';
  }

  @override
  String get modsStateHelperHint =>
      'Tick mods below, then Install. The mod loader goes on with them.';

  @override
  String get modsNextHelper =>
      'Tick the mods you want below, then tap Install.\nThey stay on the camera until you turn it off.';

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
      'On the camera, press MENU and open the Mods tab to switch features on or off.\nMods go away when the camera turns off. Install them again next time.';

  @override
  String modsStateBlocked(String model) {
    return 'Mods can\'t be installed on this $model';
  }

  @override
  String get modsStateBlockedHint =>
      'This camera and firmware can\'t take the one-time setup. Nothing was changed.';

  @override
  String get modsNextBlocked =>
      'Mods cannot be installed on this camera and firmware for now.\nNothing was changed on the camera.';

  @override
  String modsStateUnsupported(String model) {
    return '$model is not supported yet';
  }

  @override
  String get modsStateUnsupportedHint => 'Nothing was changed.';

  @override
  String get modsNextUnsupported =>
      'Nothing was changed on the camera.\nTo help add this model: on a computer, the Mod Manager can export a read-only diagnostics file (“Tools & Setup”, “Export Onboarding Bundle”).';

  @override
  String get modsStateUnavailable => 'The phone could not use its USB port';

  @override
  String get modsStateUnavailableHint =>
      'Close and reopen the app, then plug the camera in again.';

  @override
  String get modsNextUnavailable =>
      'Close and reopen the app, then plug the camera in again.\nIf it keeps happening, install mods with the Mod Manager on a computer.';

  @override
  String get modsNextStep => 'Next step';

  @override
  String get modsComputerTitle => 'One-time setup, on a computer';

  @override
  String get modsComputerBody =>
      'The first time, a small USB helper is put on the camera so mods can load. For now this is done from a computer, with the Mod Manager (“Guided Setup”, then “Install on my camera”). “Restore camera to stock” on the computer removes it again.';

  @override
  String get modsComputerDone => 'Already done on this camera.';

  @override
  String get modsDetect => 'Check the camera';

  @override
  String get modsCheckReadOnly => 'Read only: nothing is written.';

  @override
  String get usbReading => 'Checking the camera. Don\'t unplug it.';

  @override
  String get usbDone =>
      'Check done. You can unplug the camera, or install mods.';

  @override
  String get modsNothingWritten =>
      'Read only: nothing was written to the camera.';

  @override
  String get usbSafetyTitle => 'Before you plug in the camera';

  @override
  String get usbSafetyFormat =>
      'Android may offer to “set up” or format the camera\'s card (“Sony USB drive not supported”). Never accept: it would erase your photos. Close that notification.';

  @override
  String get usbSafetyFormatShort =>
      'Reminder: if Android offers to “set up” the camera\'s card, refuse. It would erase your photos.';

  @override
  String get usbSafetyAdapter =>
      'You need a USB-C OTG adapter on the phone, then the camera\'s USB cable. A plain USB-C to micro-USB cable doesn\'t work.';

  @override
  String get usbSafetyThisDevice =>
      'If Android shows a USB notification, “USB controlled by” must be “This device” (the phone).';

  @override
  String get usbSafetyUnplug =>
      'Don\'t unplug while the phone checks or installs. Unplug once it says Done.';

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
  String get modsTroubleNote =>
      'To ask for help or report a bug: what the phone read, and its log.';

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
  String get modsRuntimeTitle => 'Choose your mods';

  @override
  String get modsBadgeMemory => 'Until power-off';

  @override
  String get modsRuntimeNote =>
      'They go away when you turn the camera off: install them again next time.';

  @override
  String get modsTickToInstall =>
      'Tick what you want, then tap Install at the bottom.';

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
  String get modsBadgeRecommended => 'Recommended';

  @override
  String get modsStatusVerified => 'Tested on a camera';

  @override
  String get modsStatusUsable => 'Works, less tested';

  @override
  String get modsStatusExperimental => 'Experimental';

  @override
  String get modsStatusSimulation => 'Only tested in simulation';

  @override
  String get modsStatusCustom => 'Your file';

  @override
  String get modsWorksWith => 'Works with';

  @override
  String get phoneModsNotForCamera => 'Not available for your camera yet';

  @override
  String phoneModsNoFileYet(String firmware, String build) {
    return 'No file exists yet for your camera\'s version (firmware $firmware, internal build $build).';
  }

  @override
  String phoneModsNoFileModel(String model, String firmware) {
    return 'No file exists yet for the $model (firmware $firmware).';
  }

  @override
  String get modsComputerOnly => 'Computer only, for now';

  @override
  String get phoneModsComputerOnlyWhy =>
      'It can leave a change saved in the camera, and the phone only installs what a restart erases.';

  @override
  String get phoneModsNotInBuild => 'Missing from this version of the app';

  @override
  String get phoneModsNotInBuildWhy =>
      'This version of the app was built without this mod\'s file.';

  @override
  String phoneModsOtherBody(String model, String firmware, String build) {
    return 'The phone only has mod files for the $model (firmware $firmware, internal build $build).';
  }

  @override
  String phoneModsBuildsBeforeRead(String builds) {
    return 'Made for internal build $builds: the phone checks your camera\'s version before it sends it.';
  }

  @override
  String get phoneModsUnknownBuild =>
      'The phone could not tell your camera\'s internal build, so it sends no file made for one version.';

  @override
  String phoneModsNoLoader(String model) {
    return 'Install it from a computer for now: the phone can\'t install mods on the $model yet.';
  }

  @override
  String modsNotAvailableGroup(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count more mods, not available from this phone',
      one: '1 more mod, not available from this phone',
    );
    return '$_temp0';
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
  String get modsDetailWhere => 'Where to install it';

  @override
  String get modsDetailOnPhone => 'Can be installed from this phone';

  @override
  String get modsDetailPowerOff =>
      'When you turn the camera off, the mod is erased and the camera is back to normal.';

  @override
  String get modsDetailTick => 'Tick this mod';

  @override
  String get modsDetailUntick => 'Untick this mod';

  @override
  String get modsDetailRemove =>
      'To remove it sooner: switch it off in MENU → Mods, untick it here and tap Install. Or simply turn the camera off.';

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
  String get modsMacIfMissing => 'If missing';

  @override
  String get modsFile => 'File';

  @override
  String get modsPersistence => 'How long it lasts';

  @override
  String get modsPhoneFile => 'Phone\'s file';

  @override
  String get modsPhoneNote => 'Phone app note';

  @override
  String get modsInEnglish => 'Original text (English)';

  @override
  String get modsMacSays => 'On the computer:';

  @override
  String modsUndoable(String restore) {
    return 'Can be undone from the computer: $restore.';
  }

  @override
  String get phoneModsCustomTitle => 'Your own .mod files (advanced)';

  @override
  String get phoneModsCustomIntro =>
      'For a mod someone sent you, or that you built yourself.';

  @override
  String phoneModsCustomNote(String model, String firmware, String build) {
    return 'A .mod file doesn\'t say which camera it was made for: only add files made for your $model, firmware $firmware (internal build $build).';
  }

  @override
  String phoneModsCustomNoteModel(String model, String firmware) {
    return 'A .mod file doesn\'t say which camera it was made for: only add files made for your $model, firmware $firmware.';
  }

  @override
  String get phoneModsNotOfficial => 'Not from the official release';

  @override
  String get phoneModsAddCustom => 'Add a .mod file';

  @override
  String get phoneModsAddCustomHelp =>
      'Pick it on your phone. The app checks it the same way as the computer before anything is sent.';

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
      'The file name must end in .mod and use only letters, numbers, dots, dashes and underscores.';

  @override
  String get phoneModsRefusedReserved =>
      'A built-in mod already uses this file name. Rename your file.';

  @override
  String get phoneModsRefusedInvalid =>
      'This file is damaged, or it is not a mod the camera can load.';

  @override
  String get phoneModsRefusedComputerOnly =>
      'Arrivederci is installed from a computer only: it can leave a color change saved in the camera.';

  @override
  String get phoneModsRefusedRead =>
      'The phone could not read or save this file. Try again.';

  @override
  String get phoneModsNoPicker => 'No file picker on this phone.';

  @override
  String get modsTweaksTitle => 'Permanent changes';

  @override
  String get modsBadgePermanent => 'Stays after power-off';

  @override
  String get modsTweaksIntro =>
      'They stay in the camera after you turn it off. They are made, and undone, from a computer only.';

  @override
  String get modsTweaksComputerOnly => 'On a computer';

  @override
  String get modsPermWhyTitle => 'Why not from the phone';

  @override
  String get modsPermWhy =>
      'The phone only installs what a restart erases. These changes stay in the camera\'s saved settings, so they are made with the computer\'s Mod Manager, which keeps a list of what it changed in order to undo it.';

  @override
  String get modsPermHowTitle => 'How to do it on the computer';

  @override
  String modsPermStepConnect(String guided, String connect) {
    return 'Plug the camera into the computer and open the Mod Manager. It opens on “$guided”; step 1, “$connect”, tells you what to set on the camera.';
  }

  @override
  String modsPermStepAdvanced(String safe, String advanced, String tab) {
    return 'In the left column, under “$safe”, tick “$advanced”. Then open “$tab”.';
  }

  @override
  String modsPermStepSwitch(String section, String install) {
    return 'In “$section”, switch on the tweaks you want, then click “$install” at the bottom of the window.';
  }

  @override
  String modsPermStepConfirm(String title, String check, String button) {
    return 'The window “$title” lists each change saved in the camera. Tick “$check”, then click “$button”.';
  }

  @override
  String modsPermFirstTime(String setup) {
    return 'If mods are switched on too and the one-time setup was never done on this camera, that window also lists “$setup”: the computer then asks you to restart the camera once.';
  }

  @override
  String modsPermShortcut(
    String tweak,
    String guided,
    String preset,
    String install,
    String recommended,
  ) {
    return 'The easiest way, for “$tweak”: in “$guided”, step 2, choose “$preset”, click “$install”, then confirm. This also installs the “$recommended” mods.';
  }

  @override
  String modsPermUndo(
    String guided,
    String section,
    String undoLast,
    String restore,
  ) {
    return 'To undo, camera plugged into the computer: in “$guided”, “$section”, click “$undoLast” or “$restore”, then turn the camera off and on.';
  }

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
  String phoneModsInstallSelected(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Install $count mods',
      one: 'Install 1 mod',
      zero: 'Install',
    );
    return '$_temp0';
  }

  @override
  String get phoneModsNeedsScan => 'Check the camera first.';

  @override
  String get phoneModsReadyNote =>
      'Ready. Nothing is written before you confirm.';

  @override
  String get phoneModsNoneSelected =>
      'Tick at least one mod. To remove them all, just turn the camera off.';

  @override
  String phoneModsBlockedNote(String reason) {
    return 'Can\'t install now: $reason';
  }

  @override
  String phoneModsIdentityUnconfirmed(String model, String firmware) {
    return 'The phone could not confirm this is a $model with firmware $firmware, so it won\'t write anything. Unplug the camera, plug it back in, and check it again.';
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
      'They are on the camera but not ticked. Tick them to keep them. If one is switched on in MENU → Mods, switch it off first, or the phone stops before writing anything.';

  @override
  String get phoneModsKnowTitle => 'Good to know';

  @override
  String get phoneModsWhat =>
      'What happens: the phone puts the mod loader, then each ticked mod, into the camera\'s working memory. About a minute, more for big mods.';

  @override
  String get installWhere =>
      'Where: only in the camera\'s working memory. Nothing on the memory card, nothing in the camera\'s saved settings.';

  @override
  String get installWhereTech =>
      'Technically: files in /tmp_bt and a few patches in the running camera program (im.elf), both in RAM.';

  @override
  String get phoneModsUndo =>
      'To undo: turn the camera off. Everything copied is erased; there is nothing to restore, unless a warning below says otherwise.';

  @override
  String get phoneModsCheckedShort =>
      'The phone checks every file and the camera before writing, and stops if anything doesn\'t match.';

  @override
  String get phoneModsCheckedTitle => 'What the phone checks';

  @override
  String get phoneModsChecked =>
      'Checked before writing: the fingerprints (SHA-256) of Mod Loader and of each catalog mod, each custom file again with the Mod Manager\'s checks, the camera model and its software layout. The installer then checks the camera program\'s exact bytes and stops if anything differs.';

  @override
  String get installRules =>
      'Battery above half. Don\'t unplug the camera, and keep this screen open until it says Done.';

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
  String get installDoNotUnplug =>
      'Do not unplug the camera. Keep this screen open.';

  @override
  String get installDoneTitle => 'Mods installed';

  @override
  String get phoneModsDoneBody =>
      'On the camera: MENU → Mods, then switch each mod on. They go away when you turn the camera off.';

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
      'An install report is kept on the phone. To send it to a computer: Technical details, Share install reports.';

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
      'Nothing permanent was changed. Some files were copied into the camera\'s working memory: turn the camera off and on to erase them.';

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
      'Android has opened the camera\'s card. Eject it first: pull down the notifications, tap the USB drive, then Eject (or Settings, Storage). Never tap “set it up”: it would format the card. Then check the camera again. Nothing was sent to the camera.';

  @override
  String get modsErrNoPermission =>
      'USB access is not allowed. Check the camera again and choose OK when Android asks. Nothing was written.';

  @override
  String get modsErrOpenFailed =>
      'The phone could not open the camera\'s USB port. Unplug it, wait 5 seconds, plug it back in. Nothing was written.';

  @override
  String get modsErrUsbNothing =>
      'The USB connection dropped. Unplug the camera, plug it back in, then try again. Nothing was written.';

  @override
  String get modsErrUsbWrote =>
      'The USB connection dropped during the install. Turn the camera off and on: what was copied is erased.';

  @override
  String modsErrUnplugged(String wrote) {
    String _temp0 = intl.Intl.selectLogic(wrote, {
      'yes': 'The camera was unplugged during the install. Turn it off and on: what was copied is erased.',
      'other': 'The camera was unplugged during the install. Turn it off and on. Nothing was written.',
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
      'Not enough room in the camera\'s working memory for this install. Turn the camera off and on (that empties it), then check it again. Nothing was written.';

  @override
  String get modsErrMemoryFull =>
      'The camera\'s working memory is full. Nothing was copied. Turn the camera off and on (that empties it), then check it again.';

  @override
  String modsErrNotRam(String wrote) {
    String _temp0 = intl.Intl.selectLogic(wrote, {
      'yes': 'No file was copied.',
      'other': 'Nothing was written.',
    });
    return 'The phone stopped: on this camera, a restart would not erase what it copies, and a phone install must always be undone by a restart. $_temp0 Turn the camera off and on, then check it again.';
  }

  @override
  String get modsErrAirplane =>
      'The camera refused the copy. On the camera, turn Airplane Mode off, then try again.';

  @override
  String modsErrModOnBefore(String names) {
    return 'This install would remove $names from the camera, but a mod is still switched on. On the camera: MENU → Mods, switch every mod off, or turn the camera off and on; then check it again. Nothing was written.';
  }

  @override
  String modsErrModOnMid(String names) {
    return 'A mod was switched on during the install, so $names was not removed and the install stopped. What was copied is only in working memory. On the camera: MENU → Mods, switch every mod off, or turn the camera off and on; then check it again.';
  }

  @override
  String get modsErrUnknownState =>
      'The camera is in a state the installer doesn\'t recognize, so it stopped. Turn the camera off and on, then try again.';

  @override
  String get modsErrFileCheck =>
      'A mod file failed its check, so it was not sent. Reinstall the app.';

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
      'No camera found in Mass Storage mode. Check the cable, the adapter, and that the camera is on.';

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
  String get modPlainMenuTouchFull =>
      'Use the touchscreen in the camera menus: tap tabs and options, swipe to scroll.';

  @override
  String get modTitleArrivederci => 'ARRI look for S-Log3 video';

  @override
  String get modPlainArrivederci =>
      'ARRI\'s classic film colors and curve for your S-Log3 video.';

  @override
  String get modWarnArrivederci =>
      'For video with the S-Log3 picture profile. Switch it off in MENU → Mods before you power off the camera, or its colors stay saved in the camera.';

  @override
  String get modTitleRearLcd60fps => 'Smoother rear screen';

  @override
  String get modPlainRearLcd60fps =>
      'Live view on the rear screen at 60 frames per second instead of 30. The viewfinder keeps its quality.';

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
      'Films with the whole 3:2 sensor, saved in the usual 16:9 video file. Try this step first.';

  @override
  String get modWarnOpenGateSensor =>
      'Only tested in simulation so far. Try this step before the full version. Only one Open Gate mod at a time.';

  @override
  String get modTitleOpenGate32 => 'Open Gate video, 3:2';

  @override
  String get modPlainOpenGate32 =>
      'Records 3:2 Open Gate video at 3240 × 2160.';

  @override
  String get modWarnOpenGate32 =>
      'Only tested in simulation so far. Check step 1 first. Only one Open Gate mod at a time.';

  @override
  String get tweakTitleRecLimit => 'No 30-minute video limit';

  @override
  String get tweakPlainRecLimit =>
      'Removes the stop at 29 min 50 s when recording video.';

  @override
  String get tweakTitleRecLimit4k => 'Longer 4K recording';

  @override
  String get tweakPlainRecLimit4k =>
      'Extends 4K recording on older bodies capped at 5 minutes.';

  @override
  String get tweakKnowRecLimit4k =>
      'Only changes something on bodies that have this limit.';

  @override
  String get tweakTitleLanguage => 'All 35 menu languages';

  @override
  String get tweakPlainLanguage =>
      'Shows all 35 menu languages on region-locked cameras.';

  @override
  String get tweakTitlePalNtscSelector => 'PAL / NTSC choice';

  @override
  String get tweakPlainPalNtsc =>
      'Shows the PAL / NTSC choice in the camera\'s Setup menu.';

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
      'Combines neighboring pixels into a 6 MP RAW file for low light, with settings in its own menu.';

  @override
  String get modKnowPhotonBin6mp => 'Experimental, only tested in simulation.';

  @override
  String get modTitleUsbStreamingTest => 'USB streaming test (simulation only)';

  @override
  String get modPlainUsbStreamingTest =>
      'Developer test for the simulator. It refuses to run on a real camera.';

  @override
  String get modKnowUsbStreamingTest => 'Diagnostic only.';
}
