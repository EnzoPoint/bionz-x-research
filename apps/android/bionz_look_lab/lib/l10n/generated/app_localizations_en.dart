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
      'You do this once, on a computer. The phone\'s Mods tab can\'t install WiFiSync yet.';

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
      'card_mounted': 'Android has the camera\'s card mounted, so the phone left it alone. Eject it first: pull down the notifications, tap the USB drive, then Eject. Never tap “set it up”: it formats the card.',
      'unknown_device': 'This Sony USB device is not the camera in Mass Storage mode, so the phone left it alone.',
      'done': 'Camera read.',
      'not_read': 'Camera on USB, not read yet.',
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
  String get modsAbsent => 'Not present';

  @override
  String get modsHooks => 'Menu hooks';

  @override
  String get modsFirmware => 'Firmware';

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

  @override
  String get usbSafetyTitle => 'Before you plug in the camera';

  @override
  String get usbSafetyFormat =>
      'Android may offer to “set up” or format the camera\'s card (“Sony USB drive not supported”). Never accept: it would erase your photos. Dismiss that notification.';

  @override
  String get usbSafetyAdapter =>
      'Plug a USB-C OTG adapter into the phone, then the camera\'s USB cable. A plain USB-C to micro-USB cable does not work: the phone stays a USB device.';

  @override
  String get usbSafetyThisDevice =>
      'In the phone\'s USB notification, “USB controlled by” must be “This device”.';

  @override
  String get usbSafetyUnplug =>
      'Do not unplug while the phone reads the camera. Unplug once it says Done.';

  @override
  String get usbReading => 'Reading the camera. Do not unplug it.';

  @override
  String get usbDone => 'Done. You can unplug the camera.';

  @override
  String get modsStateAttached => 'Camera plugged in, not read yet';

  @override
  String get modsStateAttachedHint =>
      'Tap Detect camera. The phone only reads; nothing is written.';

  @override
  String get modsUsbNextOffline =>
      'Turn the camera on. On the camera: MENU → Setup → USB Connection → Mass Storage.\nTurn the camera\'s Airplane Mode off.\nPlug a USB-C OTG adapter into the phone, then the camera\'s USB cable.';

  @override
  String get modsUsbNextAttached =>
      'Tap Detect camera.\nIf Android asks for USB access, choose OK.\nWait for Done before you unplug.';

  @override
  String get modsUsbNoAnswerNext =>
      'Computer step already done on this camera? Turn Airplane Mode off, restart the camera, then detect again.';

  @override
  String get modsValuePlugged => 'Plugged in';

  @override
  String get modsFactModFiles => 'Mod files';

  @override
  String get installWhere =>
      'What is written: files in /tmp_bt and a few patches in the running camera program, both in the camera\'s RAM. Nothing goes on the memory card or into the camera\'s permanent memory.';

  @override
  String get installRules =>
      'Battery above half. Do not unplug the camera and keep this screen open until it says Done.';

  @override
  String get installBatteryOk => 'The camera battery is above half';

  @override
  String get installContinue => 'Continue';

  @override
  String get installConfirmTitle => 'Write to the camera now?';

  @override
  String get installDoNotUnplug =>
      'Do not unplug the camera. Keep this screen open.';

  @override
  String installStep(String step) {
    String _temp0 = intl.Intl.selectLogic(step, {
      'scan': 'Reading the camera',
      'verify': 'Checking the files',
      'mlv2_sync': 'Writing to the camera\'s RAM',
      'receipt': 'Saving the receipt',
      'other': 'Working',
    });
    return '$_temp0';
  }

  @override
  String get installDoneTitle => 'Installed';

  @override
  String get installFailedTitle => 'Install stopped';

  @override
  String get installFailedRam =>
      'Nothing permanent was changed. Whatever was copied is in the camera\'s RAM: turn the camera off and on to clear it.';

  @override
  String installUploaded(String path, int done, int total) {
    return '$path: block $done of $total';
  }

  @override
  String get installReceiptSaved =>
      'The receipt is saved on the phone, as the computer saves it. Setup → Export receipts sends it to the computer.';

  @override
  String get modsExportReceipts => 'Export receipts';

  @override
  String modsExportedReceipts(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count files ready to share.',
      one: '1 file ready to share.',
      zero: 'No receipts or logs to export yet.',
    );
    return '$_temp0';
  }

  @override
  String get modsUptime => 'Uptime';

  @override
  String get phoneModsTitle => 'Install from the phone';

  @override
  String phoneModsFor(String model, String firmware, String build) {
    return 'For $model · firmware $firmware · build $build';
  }

  @override
  String get phoneModsIntro =>
      'Tick the mods you want in the camera\'s memory. One install copies Mod Loader once, then each mod. A mod you untick that is in the camera\'s memory is removed from it.';

  @override
  String get phoneModsOnPhone => 'Phone or computer';

  @override
  String get phoneModsNotForCamera => 'Not available for your camera yet';

  @override
  String get phoneModsNotInBuild => 'Not in this build of the app';

  @override
  String get phoneModsCustomTitle => 'Custom .mod files';

  @override
  String get phoneModsCustomNote =>
      'Checked like the Mod Manager\'s + Add Custom .mod. A .mod file does not say which camera it was made for: only add files made for yours.';

  @override
  String get phoneModsCustomBadge => 'CUSTOM';

  @override
  String get phoneModsAddCustom => 'Add custom .mod';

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
  String phoneModsInstallSelected(int count) {
    return 'Install ($count)';
  }

  @override
  String get phoneModsNoneSelected => 'Tick at least one mod.';

  @override
  String get phoneModsBlockedTitle => 'Not possible now';

  @override
  String get phoneModsNothingToDo =>
      'Nothing to change: the camera already has these mods, and Mod Loader is running.';

  @override
  String get phoneModsPlanTitle => 'Install mods from the phone';

  @override
  String get phoneModsCopy => 'Copied into the camera\'s memory';

  @override
  String get phoneModsKeep => 'Already in the camera\'s memory, left as is';

  @override
  String get phoneModsWhat =>
      'The phone copies Mod Loader v2 into the camera\'s memory and switches it on in the running camera program, then copies and removes the mods listed above. It takes about a minute, more for big mods.';

  @override
  String get phoneModsUndo =>
      'To undo: turn the camera off. What was copied goes away and nothing needs restoring, except where a warning below says otherwise.';

  @override
  String get phoneModsChecked =>
      'Checked before writing: the fingerprints (SHA-256) of Mod Loader and of each catalog mod, each custom file again with the Mod Manager\'s checks, the camera model and its software layout. The installer then checks the camera program\'s exact bytes and stops if anything differs.';

  @override
  String get phoneModsWarnings => 'Read before you continue';

  @override
  String phoneModsConfirmBody(int copy, int remove) {
    return 'Mod Loader v2 goes into the camera\'s RAM, $copy mod files are copied there and $remove removed. Turning the camera off removes them.';
  }

  @override
  String get phoneModsProgressTitle => 'Installing mods';

  @override
  String get phoneModsDoneBody =>
      'On the camera: MENU → Mods, then switch each mod on. Turning the camera off removes them.';

  @override
  String phoneModsOutcome(String outcome) {
    String _temp0 = intl.Intl.selectLogic(outcome, {
      'installed': 'Installed',
      'alreadyThere': 'Already there',
      'removed': 'Removed',
      'keptFromComputer': 'Installed from the computer, kept',
      'openMenu': 'Updated: open MENU',
      'other': 'Not done',
    });
    return '$_temp0';
  }

  @override
  String get phoneModsNeedsScan =>
      'Needs a camera read first: Setup, then Detect camera.';

  @override
  String phoneModsBlockedNote(String reason) {
    return 'Blocked: $reason';
  }

  @override
  String get phoneModsReadyNote => 'Ready to install the ticked mods.';

  @override
  String get phoneModsAutoOn => 'Switches on by itself';

  @override
  String get phoneModsCustomCheck =>
      'Not from the release: check it was built for the ILCE-6400, firmware 2.00, build 8.2.5.7.';

  @override
  String phoneModsRemoveTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'These $count mods are deleted from the camera\'s memory',
      one: 'Deleted from the camera\'s memory',
    );
    return '$_temp0';
  }

  @override
  String get phoneModsRemoveExplain =>
      'They are in the camera\'s memory but not ticked here. Tick them to keep them. If one is switched on in MENU → Mods, switch it off first: otherwise the phone stops before writing anything.';

  @override
  String get phoneModsAcknowledge => 'I have read the warnings above';

  @override
  String installStoppedAt(String step) {
    return 'Stopped at: $step';
  }

  @override
  String get installFailedNothing => 'Nothing was written to the camera.';

  @override
  String get phoneModsIdentityUnconfirmed =>
      'Could not confirm the camera model and firmware: the phone writes nothing until it reads ILCE-6400, firmware 2.00. Unplug the camera, plug it back, and detect it again.';

  @override
  String get phoneModsKeptTitle =>
      'Installed from the computer, kept (the phone cannot install them)';

  @override
  String phoneModsReloadPending(String name) {
    return '$name: file updated in the camera\'s memory. Open MENU on the camera to load it.';
  }
}
