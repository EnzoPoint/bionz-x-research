import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_fr.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'generated/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('fr'),
  ];

  /// This language's own name, shown in the language picker.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get languageName;

  /// Follow the phone's language.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get languageSystem;

  /// No description provided for @navHome.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get navHome;

  /// No description provided for @navLooks.
  ///
  /// In en, this message translates to:
  /// **'Looks'**
  String get navLooks;

  /// No description provided for @navGallery.
  ///
  /// In en, this message translates to:
  /// **'Gallery'**
  String get navGallery;

  /// No description provided for @navMods.
  ///
  /// In en, this message translates to:
  /// **'Mods'**
  String get navMods;

  /// No description provided for @navSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get navSettings;

  /// No description provided for @close.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get close;

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @save.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get save;

  /// No description provided for @saving.
  ///
  /// In en, this message translates to:
  /// **'Saving…'**
  String get saving;

  /// No description provided for @clear.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get clear;

  /// No description provided for @allow.
  ///
  /// In en, this message translates to:
  /// **'Allow'**
  String get allow;

  /// No description provided for @configure.
  ///
  /// In en, this message translates to:
  /// **'Configure'**
  String get configure;

  /// No description provided for @start.
  ///
  /// In en, this message translates to:
  /// **'Start'**
  String get start;

  /// No description provided for @seeAll.
  ///
  /// In en, this message translates to:
  /// **'See all'**
  String get seeAll;

  /// No description provided for @syncNow.
  ///
  /// In en, this message translates to:
  /// **'Sync Now'**
  String get syncNow;

  /// No description provided for @startBackgroundSync.
  ///
  /// In en, this message translates to:
  /// **'Start Background Sync'**
  String get startBackgroundSync;

  /// No description provided for @speed.
  ///
  /// In en, this message translates to:
  /// **'{value} MB/s'**
  String speed(String value);

  /// Regular-weight start of the Home headline; the camera name follows in bold.
  ///
  /// In en, this message translates to:
  /// **'Connected to '**
  String get headConnectedLead;

  /// No description provided for @headStoppedLead.
  ///
  /// In en, this message translates to:
  /// **'Sync '**
  String get headStoppedLead;

  /// No description provided for @headStoppedStrong.
  ///
  /// In en, this message translates to:
  /// **'stopped'**
  String get headStoppedStrong;

  /// No description provided for @autoApplyTitle.
  ///
  /// In en, this message translates to:
  /// **'Auto-Apply Film Preset'**
  String get autoApplyTitle;

  /// No description provided for @autoApplyOff.
  ///
  /// In en, this message translates to:
  /// **'OFF (Raw only)'**
  String get autoApplyOff;

  /// No description provided for @syncedPhotos.
  ///
  /// In en, this message translates to:
  /// **'Synced Photos ({count})'**
  String syncedPhotos(int count);

  /// No description provided for @thisCameraOnly.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{This camera only. Photos from another camera are in Gallery.} other{This camera only. Photos from {count} other cameras are in Gallery.}}'**
  String thisCameraOnly(int count);

  /// No description provided for @emptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No synced photos yet'**
  String get emptyTitle;

  /// No description provided for @emptyHintHome.
  ///
  /// In en, this message translates to:
  /// **'Tap the camera card above to connect to the a6400 5 GHz hotspot.'**
  String get emptyHintHome;

  /// No description provided for @emptyHintGallery.
  ///
  /// In en, this message translates to:
  /// **'Photos appear here as soon as they arrive from the camera.'**
  String get emptyHintGallery;

  /// No description provided for @cardTapToStart.
  ///
  /// In en, this message translates to:
  /// **'Tap to start background sync'**
  String get cardTapToStart;

  /// No description provided for @syncedLabel.
  ///
  /// In en, this message translates to:
  /// **'synced'**
  String get syncedLabel;

  /// No description provided for @tooltipSyncDetails.
  ///
  /// In en, this message translates to:
  /// **'Sync Details & Logs'**
  String get tooltipSyncDetails;

  /// No description provided for @syncOff.
  ///
  /// In en, this message translates to:
  /// **'Background sync is off.'**
  String get syncOff;

  /// No description provided for @syncFilesWaiting.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} file waiting on the camera} other{{count} files waiting on the camera}}'**
  String syncFilesWaiting(int count);

  /// No description provided for @syncUpToDate.
  ///
  /// In en, this message translates to:
  /// **'Up to date. New shots appear here within seconds.'**
  String get syncUpToDate;

  /// No description provided for @syncWaitingWifi.
  ///
  /// In en, this message translates to:
  /// **'Looking for {ssid}. Check that the camera is on and WiFiSync is running.'**
  String syncWaitingWifi(String ssid);

  /// No description provided for @syncRawJpegNote.
  ///
  /// In en, this message translates to:
  /// **'A RAW+JPEG shot is two files on the card. The camera sends the best one, the RAW.'**
  String get syncRawJpegNote;

  /// No description provided for @syncReceiving.
  ///
  /// In en, this message translates to:
  /// **'Receiving {file}'**
  String syncReceiving(String file);

  /// No description provided for @syncMoreWaiting.
  ///
  /// In en, this message translates to:
  /// **'{speed} · {count} more waiting on the camera'**
  String syncMoreWaiting(String speed, int count);

  /// No description provided for @galleryTitle.
  ///
  /// In en, this message translates to:
  /// **'Gallery'**
  String get galleryTitle;

  /// No description provided for @chipThisCamera.
  ///
  /// In en, this message translates to:
  /// **'This camera ({count})'**
  String chipThisCamera(int count);

  /// No description provided for @chipCamera.
  ///
  /// In en, this message translates to:
  /// **'Camera {id} ({count})'**
  String chipCamera(String id, int count);

  /// No description provided for @chipAllCameras.
  ///
  /// In en, this message translates to:
  /// **'All cameras ({count})'**
  String chipAllCameras(int count);

  /// No description provided for @looksTitle.
  ///
  /// In en, this message translates to:
  /// **'Looks'**
  String get looksTitle;

  /// No description provided for @looksSubtitle.
  ///
  /// In en, this message translates to:
  /// **'{stocks} film stocks · {papers} print papers · tap a card to auto-apply it'**
  String looksSubtitle(int stocks, int papers);

  /// No description provided for @tagCustom.
  ///
  /// In en, this message translates to:
  /// **'CUSTOM'**
  String get tagCustom;

  /// No description provided for @tagAutoApply.
  ///
  /// In en, this message translates to:
  /// **'AUTO-APPLY'**
  String get tagAutoApply;

  /// No description provided for @tagAuto.
  ///
  /// In en, this message translates to:
  /// **'AUTO'**
  String get tagAuto;

  /// No description provided for @autoApplyOffCaption.
  ///
  /// In en, this message translates to:
  /// **'Auto-apply is off: photos arrive as they left the camera.'**
  String get autoApplyOffCaption;

  /// No description provided for @autoApplyCaption.
  ///
  /// In en, this message translates to:
  /// **'Auto-apply: {stock} on {paper} · DIR {dir} · Halation {halation} · Grain {grain}'**
  String autoApplyCaption(
    String stock,
    String paper,
    int dir,
    int halation,
    int grain,
  );

  /// No description provided for @recentEdits.
  ///
  /// In en, this message translates to:
  /// **'Recent edits'**
  String get recentEdits;

  /// No description provided for @recentEditsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Photos you exported with a look'**
  String get recentEditsSubtitle;

  /// No description provided for @recentEditsEmpty.
  ///
  /// In en, this message translates to:
  /// **'Nothing exported yet. Open a photo, pick a look, then Export.'**
  String get recentEditsEmpty;

  /// No description provided for @actionsLabel.
  ///
  /// In en, this message translates to:
  /// **'Actions'**
  String get actionsLabel;

  /// No description provided for @photoInfo.
  ///
  /// In en, this message translates to:
  /// **'{size} MB · {kind}'**
  String photoInfo(String size, String kind);

  /// No description provided for @kindRaw.
  ///
  /// In en, this message translates to:
  /// **'14-bit RAW'**
  String get kindRaw;

  /// No description provided for @kindJpeg.
  ///
  /// In en, this message translates to:
  /// **'JPEG'**
  String get kindJpeg;

  /// No description provided for @editInLookLab.
  ///
  /// In en, this message translates to:
  /// **'Edit in Look Lab'**
  String get editInLookLab;

  /// No description provided for @exportWith.
  ///
  /// In en, this message translates to:
  /// **'Export with {name}'**
  String exportWith(String name);

  /// No description provided for @exportWithDetail.
  ///
  /// In en, this message translates to:
  /// **'Saves a graded JPEG next to the original'**
  String get exportWithDetail;

  /// No description provided for @exportedTo.
  ///
  /// In en, this message translates to:
  /// **'Exported {path} ({ms} ms)'**
  String exportedTo(String path, int ms);

  /// No description provided for @exportComplete.
  ///
  /// In en, this message translates to:
  /// **'Export complete.'**
  String get exportComplete;

  /// No description provided for @wifiSettings.
  ///
  /// In en, this message translates to:
  /// **'Wi-Fi settings'**
  String get wifiSettings;

  /// No description provided for @kvPipeline.
  ///
  /// In en, this message translates to:
  /// **'Pipeline'**
  String get kvPipeline;

  /// No description provided for @lastError.
  ///
  /// In en, this message translates to:
  /// **'Last error: {error}'**
  String lastError(String error);

  /// No description provided for @batteryNotice.
  ///
  /// In en, this message translates to:
  /// **'Allow Unrestricted battery usage for locked-screen transfers.'**
  String get batteryNotice;

  /// No description provided for @transferLogs.
  ///
  /// In en, this message translates to:
  /// **'Transfer Logs'**
  String get transferLogs;

  /// No description provided for @noLogs.
  ///
  /// In en, this message translates to:
  /// **'No transfer logs yet.'**
  String get noLogs;

  /// No description provided for @photoCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} photo} other{{count} photos}}'**
  String photoCount(int count);

  /// No description provided for @cameraBrand.
  ///
  /// In en, this message translates to:
  /// **'Sony'**
  String get cameraBrand;

  /// No description provided for @cameraModel.
  ///
  /// In en, this message translates to:
  /// **'a6400'**
  String get cameraModel;

  /// No description provided for @cameraSpecLine.
  ///
  /// In en, this message translates to:
  /// **'ILCE-6400 · APS-C 24 MP · Wi-Fi 5 GHz'**
  String get cameraSpecLine;

  /// No description provided for @cameraStateOff.
  ///
  /// In en, this message translates to:
  /// **'Not connected · sync is off'**
  String get cameraStateOff;

  /// No description provided for @cameraStateReceiving.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Connected · receiving {count} photo} other{Connected · receiving {count} photos}}'**
  String cameraStateReceiving(int count);

  /// No description provided for @searchingHint.
  ///
  /// In en, this message translates to:
  /// **'Check that the camera is on and WiFiSync is running.'**
  String get searchingHint;

  /// No description provided for @factWaiting.
  ///
  /// In en, this message translates to:
  /// **'Waiting on the camera'**
  String get factWaiting;

  /// No description provided for @factLastPhoto.
  ///
  /// In en, this message translates to:
  /// **'Last photo'**
  String get factLastPhoto;

  /// No description provided for @factSpeed.
  ///
  /// In en, this message translates to:
  /// **'Transfer speed'**
  String get factSpeed;

  /// No description provided for @factNone.
  ///
  /// In en, this message translates to:
  /// **'None yet'**
  String get factNone;

  /// No description provided for @sinceJustNow.
  ///
  /// In en, this message translates to:
  /// **'just now'**
  String get sinceJustNow;

  /// No description provided for @sinceMinutes.
  ///
  /// In en, this message translates to:
  /// **'{minutes} min ago'**
  String sinceMinutes(int minutes);

  /// No description provided for @sinceHours.
  ///
  /// In en, this message translates to:
  /// **'{hours} h ago'**
  String sinceHours(int hours);

  /// No description provided for @startSyncing.
  ///
  /// In en, this message translates to:
  /// **'Start syncing'**
  String get startSyncing;

  /// No description provided for @stopSyncing.
  ///
  /// In en, this message translates to:
  /// **'Stop syncing'**
  String get stopSyncing;

  /// No description provided for @techDetails.
  ///
  /// In en, this message translates to:
  /// **'Technical details'**
  String get techDetails;

  /// No description provided for @kvNetwork.
  ///
  /// In en, this message translates to:
  /// **'Wi-Fi network'**
  String get kvNetwork;

  /// No description provided for @kvChannel.
  ///
  /// In en, this message translates to:
  /// **'Channel'**
  String get kvChannel;

  /// No description provided for @kvAddress.
  ///
  /// In en, this message translates to:
  /// **'Address'**
  String get kvAddress;

  /// No description provided for @kvCameraId.
  ///
  /// In en, this message translates to:
  /// **'Camera ID'**
  String get kvCameraId;

  /// No description provided for @kvPower.
  ///
  /// In en, this message translates to:
  /// **'Power'**
  String get kvPower;

  /// No description provided for @settingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsTitle;

  /// No description provided for @settingsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Camera & Look Lab Settings'**
  String get settingsSubtitle;

  /// No description provided for @groupConnection.
  ///
  /// In en, this message translates to:
  /// **'Camera connection'**
  String get groupConnection;

  /// No description provided for @groupTransfer.
  ///
  /// In en, this message translates to:
  /// **'Transfer'**
  String get groupTransfer;

  /// No description provided for @groupHistory.
  ///
  /// In en, this message translates to:
  /// **'Photo history'**
  String get groupHistory;

  /// No description provided for @groupBackground.
  ///
  /// In en, this message translates to:
  /// **'Background'**
  String get groupBackground;

  /// No description provided for @groupStorage.
  ///
  /// In en, this message translates to:
  /// **'Where your photos are saved'**
  String get groupStorage;

  /// No description provided for @groupLanguage.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get groupLanguage;

  /// No description provided for @stateConnected.
  ///
  /// In en, this message translates to:
  /// **'Connected'**
  String get stateConnected;

  /// Sync is on and the camera is not reached yet (never show retry timings).
  ///
  /// In en, this message translates to:
  /// **'Looking for your camera…'**
  String get stateWaiting;

  /// No description provided for @headBlockedStrong.
  ///
  /// In en, this message translates to:
  /// **'blocked'**
  String get headBlockedStrong;

  /// No description provided for @tryAgainNow.
  ///
  /// In en, this message translates to:
  /// **'Try again now'**
  String get tryAgainNow;

  /// No description provided for @troubleStorageFull.
  ///
  /// In en, this message translates to:
  /// **'Phone storage is full'**
  String get troubleStorageFull;

  /// No description provided for @troubleStorageFullHint.
  ///
  /// In en, this message translates to:
  /// **'Free some space; the photos then come in by themselves.'**
  String get troubleStorageFullHint;

  /// No description provided for @troubleSaveRefused.
  ///
  /// In en, this message translates to:
  /// **'Photos cannot be saved on the phone'**
  String get troubleSaveRefused;

  /// No description provided for @troubleSaveRefusedHint.
  ///
  /// In en, this message translates to:
  /// **'Check that the phone\'s storage is available, then try again.'**
  String get troubleSaveRefusedHint;

  /// No description provided for @troubleDamaged.
  ///
  /// In en, this message translates to:
  /// **'A photo arrived damaged'**
  String get troubleDamaged;

  /// No description provided for @troubleDamagedHint.
  ///
  /// In en, this message translates to:
  /// **'The app asks the camera for it again by itself.'**
  String get troubleDamagedHint;

  /// No description provided for @troubleCamera.
  ///
  /// In en, this message translates to:
  /// **'The camera refused a photo'**
  String get troubleCamera;

  /// No description provided for @troubleCameraHint.
  ///
  /// In en, this message translates to:
  /// **'If it keeps happening, turn WiFiSync off and on again on the camera.'**
  String get troubleCameraHint;

  /// No description provided for @troubleOther.
  ///
  /// In en, this message translates to:
  /// **'Photos are not coming through'**
  String get troubleOther;

  /// No description provided for @troubleOtherHint.
  ///
  /// In en, this message translates to:
  /// **'The cause is under Technical details on the camera page.'**
  String get troubleOtherHint;

  /// No description provided for @powerActive.
  ///
  /// In en, this message translates to:
  /// **'active'**
  String get powerActive;

  /// No description provided for @powerStandby.
  ///
  /// In en, this message translates to:
  /// **'standby'**
  String get powerStandby;

  /// No description provided for @powerOff.
  ///
  /// In en, this message translates to:
  /// **'off'**
  String get powerOff;

  /// No description provided for @headWaitingLead.
  ///
  /// In en, this message translates to:
  /// **'Looking for your '**
  String get headWaitingLead;

  /// No description provided for @connectionHelp.
  ///
  /// In en, this message translates to:
  /// **'The camera creates its own Wi-Fi network. Enter the name and password it shows.'**
  String get connectionHelp;

  /// No description provided for @fieldWifiName.
  ///
  /// In en, this message translates to:
  /// **'Camera Wi-Fi name'**
  String get fieldWifiName;

  /// No description provided for @fieldWifiPassword.
  ///
  /// In en, this message translates to:
  /// **'Wi-Fi password'**
  String get fieldWifiPassword;

  /// No description provided for @showPassword.
  ///
  /// In en, this message translates to:
  /// **'Show password'**
  String get showPassword;

  /// No description provided for @hidePassword.
  ///
  /// In en, this message translates to:
  /// **'Hide password'**
  String get hidePassword;

  /// No description provided for @suggestNetwork.
  ///
  /// In en, this message translates to:
  /// **'Suggest this network to Android'**
  String get suggestNetwork;

  /// No description provided for @suggestNetworkDetail.
  ///
  /// In en, this message translates to:
  /// **'Your phone joins the camera Wi-Fi by itself when it is nearby.'**
  String get suggestNetworkDetail;

  /// No description provided for @advanced.
  ///
  /// In en, this message translates to:
  /// **'Advanced'**
  String get advanced;

  /// No description provided for @advancedHelp.
  ///
  /// In en, this message translates to:
  /// **'Only change this if your camera uses another address. The default is 192.168.122.1, port 8765.'**
  String get advancedHelp;

  /// No description provided for @fieldCameraAddress.
  ///
  /// In en, this message translates to:
  /// **'Camera address'**
  String get fieldCameraAddress;

  /// No description provided for @fieldPort.
  ///
  /// In en, this message translates to:
  /// **'Port'**
  String get fieldPort;

  /// No description provided for @undoChanges.
  ///
  /// In en, this message translates to:
  /// **'Undo changes'**
  String get undoChanges;

  /// No description provided for @connectionSaved.
  ///
  /// In en, this message translates to:
  /// **'Camera connection saved.'**
  String get connectionSaved;

  /// No description provided for @instantPreview.
  ///
  /// In en, this message translates to:
  /// **'Instant preview for RAW files'**
  String get instantPreview;

  /// No description provided for @instantPreviewDetail.
  ///
  /// In en, this message translates to:
  /// **'Shows the photo as soon as you take it, using the camera\'s quick preview, while the full 14-bit RAW finishes downloading.'**
  String get instantPreviewDetail;

  /// No description provided for @historyEmpty.
  ///
  /// In en, this message translates to:
  /// **'No photos yet'**
  String get historyEmpty;

  /// No description provided for @historyEmptyDetail.
  ///
  /// In en, this message translates to:
  /// **'Photos appear here per camera once they sync.'**
  String get historyEmptyDetail;

  /// No description provided for @historyCamera.
  ///
  /// In en, this message translates to:
  /// **'Camera {id}'**
  String historyCamera(String id);

  /// No description provided for @historyThisCamera.
  ///
  /// In en, this message translates to:
  /// **'Camera {id} · this camera'**
  String historyThisCamera(String id);

  /// No description provided for @historyDetail.
  ///
  /// In en, this message translates to:
  /// **'{photos} · last on {date}'**
  String historyDetail(String photos, String date);

  /// No description provided for @forget.
  ///
  /// In en, this message translates to:
  /// **'Forget'**
  String get forget;

  /// No description provided for @clearAllHistory.
  ///
  /// In en, this message translates to:
  /// **'Clear all history'**
  String get clearAllHistory;

  /// No description provided for @clearAllHistoryDetail.
  ///
  /// In en, this message translates to:
  /// **'Forget every photo the app lists, for every camera.'**
  String get clearAllHistoryDetail;

  /// No description provided for @historyNote.
  ///
  /// In en, this message translates to:
  /// **'Forgetting only hides photos from this app\'s lists. The files stay in your phone\'s gallery, and the app still knows it received them, so it does not download them again. To delete files, use your Gallery app.'**
  String get historyNote;

  /// No description provided for @forgetTitle.
  ///
  /// In en, this message translates to:
  /// **'Forget photos from this camera?'**
  String get forgetTitle;

  /// No description provided for @forgetBody.
  ///
  /// In en, this message translates to:
  /// **'{photos} from camera {id} leave this app\'s list. The files stay in your phone\'s gallery.'**
  String forgetBody(String photos, String id);

  /// No description provided for @forgotten.
  ///
  /// In en, this message translates to:
  /// **'Photos from camera {id} forgotten.'**
  String forgotten(String id);

  /// No description provided for @clearTitle.
  ///
  /// In en, this message translates to:
  /// **'Clear the whole history?'**
  String get clearTitle;

  /// No description provided for @clearBody.
  ///
  /// In en, this message translates to:
  /// **'All {photos} leave this app\'s list, for every camera. The files stay in your phone\'s gallery.'**
  String clearBody(String photos);

  /// No description provided for @clearAction.
  ///
  /// In en, this message translates to:
  /// **'Clear history'**
  String get clearAction;

  /// No description provided for @historyCleared.
  ///
  /// In en, this message translates to:
  /// **'History cleared.'**
  String get historyCleared;

  /// No description provided for @batteryTitle.
  ///
  /// In en, this message translates to:
  /// **'Keep syncing with the screen off'**
  String get batteryTitle;

  /// No description provided for @batteryOn.
  ///
  /// In en, this message translates to:
  /// **'On: Android lets transfers continue in the background.'**
  String get batteryOn;

  /// No description provided for @batteryOff.
  ///
  /// In en, this message translates to:
  /// **'Android may pause transfers to save battery. Tap Configure and allow unrestricted battery use.'**
  String get batteryOff;

  /// No description provided for @storageTitle.
  ///
  /// In en, this message translates to:
  /// **'In your phone\'s gallery, BionzLookLab album'**
  String get storageTitle;

  /// No description provided for @storageDetail.
  ///
  /// In en, this message translates to:
  /// **'Folder DCIM/BionzLookLab. RAW files are kept exactly as the camera made them; photos you give a look are saved as extra JPEGs next to them.'**
  String get storageDetail;

  /// No description provided for @editorCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get editorCancel;

  /// No description provided for @editorUndo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get editorUndo;

  /// No description provided for @editorRedo.
  ///
  /// In en, this message translates to:
  /// **'Redo'**
  String get editorRedo;

  /// No description provided for @editorExport.
  ///
  /// In en, this message translates to:
  /// **'Export'**
  String get editorExport;

  /// No description provided for @tooltipHistogram.
  ///
  /// In en, this message translates to:
  /// **'Histogram'**
  String get tooltipHistogram;

  /// No description provided for @tooltipSplit.
  ///
  /// In en, this message translates to:
  /// **'Split Before / After'**
  String get tooltipSplit;

  /// No description provided for @tooltipHoldOriginal.
  ///
  /// In en, this message translates to:
  /// **'Hold for Original'**
  String get tooltipHoldOriginal;

  /// No description provided for @badgePreview.
  ///
  /// In en, this message translates to:
  /// **'PREVIEW'**
  String get badgePreview;

  /// No description provided for @badgePreviewRaw.
  ///
  /// In en, this message translates to:
  /// **'PREVIEW • RAW...'**
  String get badgePreviewRaw;

  /// No description provided for @tagOriginal.
  ///
  /// In en, this message translates to:
  /// **'ORIGINAL'**
  String get tagOriginal;

  /// No description provided for @tagOriginalRaw.
  ///
  /// In en, this message translates to:
  /// **'ORIGINAL 14-BIT RAW'**
  String get tagOriginalRaw;

  /// No description provided for @paperLabel.
  ///
  /// In en, this message translates to:
  /// **'PAPER'**
  String get paperLabel;

  /// No description provided for @resetZero.
  ///
  /// In en, this message translates to:
  /// **'Reset 0'**
  String get resetZero;

  /// No description provided for @toolPresets.
  ///
  /// In en, this message translates to:
  /// **'Presets'**
  String get toolPresets;

  /// No description provided for @toolFilm.
  ///
  /// In en, this message translates to:
  /// **'Film'**
  String get toolFilm;

  /// No description provided for @toolLight.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get toolLight;

  /// No description provided for @toolColor.
  ///
  /// In en, this message translates to:
  /// **'Color'**
  String get toolColor;

  /// No description provided for @toolDetail.
  ///
  /// In en, this message translates to:
  /// **'Detail'**
  String get toolDetail;

  /// No description provided for @paramExposure.
  ///
  /// In en, this message translates to:
  /// **'Exposure'**
  String get paramExposure;

  /// No description provided for @paramContrast.
  ///
  /// In en, this message translates to:
  /// **'Contrast'**
  String get paramContrast;

  /// No description provided for @paramHighlights.
  ///
  /// In en, this message translates to:
  /// **'Highlights'**
  String get paramHighlights;

  /// No description provided for @paramShadows.
  ///
  /// In en, this message translates to:
  /// **'Shadows'**
  String get paramShadows;

  /// No description provided for @paramWhites.
  ///
  /// In en, this message translates to:
  /// **'Whites'**
  String get paramWhites;

  /// No description provided for @paramBlacks.
  ///
  /// In en, this message translates to:
  /// **'Blacks'**
  String get paramBlacks;

  /// No description provided for @paramTemp.
  ///
  /// In en, this message translates to:
  /// **'Temp'**
  String get paramTemp;

  /// No description provided for @paramTint.
  ///
  /// In en, this message translates to:
  /// **'Tint'**
  String get paramTint;

  /// No description provided for @paramVibrance.
  ///
  /// In en, this message translates to:
  /// **'Vibrance'**
  String get paramVibrance;

  /// No description provided for @paramSaturation.
  ///
  /// In en, this message translates to:
  /// **'Saturation'**
  String get paramSaturation;

  /// No description provided for @paramDirCouplers.
  ///
  /// In en, this message translates to:
  /// **'DIR Couplers'**
  String get paramDirCouplers;

  /// No description provided for @paramHalation.
  ///
  /// In en, this message translates to:
  /// **'Halation'**
  String get paramHalation;

  /// No description provided for @paramGrain.
  ///
  /// In en, this message translates to:
  /// **'Grain'**
  String get paramGrain;

  /// No description provided for @paramFade.
  ///
  /// In en, this message translates to:
  /// **'Fade'**
  String get paramFade;

  /// No description provided for @paramStructure.
  ///
  /// In en, this message translates to:
  /// **'Structure'**
  String get paramStructure;

  /// No description provided for @paramClarity.
  ///
  /// In en, this message translates to:
  /// **'Clarity'**
  String get paramClarity;

  /// No description provided for @paramSharpen.
  ///
  /// In en, this message translates to:
  /// **'Sharpen'**
  String get paramSharpen;

  /// No description provided for @paramVignette.
  ///
  /// In en, this message translates to:
  /// **'Vignette'**
  String get paramVignette;

  /// No description provided for @presetsSheetTitle.
  ///
  /// In en, this message translates to:
  /// **'SpektraFilm Presets'**
  String get presetsSheetTitle;

  /// No description provided for @presetsSheetBody.
  ///
  /// In en, this message translates to:
  /// **'Keep these settings as your own look, or start again from a neutral scan.'**
  String get presetsSheetBody;

  /// No description provided for @presetsSheetDivider.
  ///
  /// In en, this message translates to:
  /// **'This look'**
  String get presetsSheetDivider;

  /// No description provided for @savePreset.
  ///
  /// In en, this message translates to:
  /// **'Save Preset'**
  String get savePreset;

  /// No description provided for @savePresetDetail.
  ///
  /// In en, this message translates to:
  /// **'Name it, and auto-apply it to incoming photos if you want'**
  String get savePresetDetail;

  /// No description provided for @reset.
  ///
  /// In en, this message translates to:
  /// **'Reset'**
  String get reset;

  /// No description provided for @resetDetail.
  ///
  /// In en, this message translates to:
  /// **'Neutral stock and scan, every slider back to its default'**
  String get resetDetail;

  /// No description provided for @autoApplyOffShort.
  ///
  /// In en, this message translates to:
  /// **'Auto-apply is off.'**
  String get autoApplyOffShort;

  /// No description provided for @autoApplyOnArrival.
  ///
  /// In en, this message translates to:
  /// **'Auto-apply on arrival: {name}'**
  String autoApplyOnArrival(String name);

  /// No description provided for @savedPhoto.
  ///
  /// In en, this message translates to:
  /// **'Saved {path} ({ms} ms)'**
  String savedPhoto(String path, int ms);

  /// No description provided for @gradedExported.
  ///
  /// In en, this message translates to:
  /// **'Graded photo exported.'**
  String get gradedExported;

  /// No description provided for @exportFailed.
  ///
  /// In en, this message translates to:
  /// **'Export failed: {error}'**
  String exportFailed(String error);

  /// No description provided for @savePresetTitle.
  ///
  /// In en, this message translates to:
  /// **'Save SpektraFilm Preset'**
  String get savePresetTitle;

  /// No description provided for @presetNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Preset Name'**
  String get presetNameLabel;

  /// No description provided for @presetNameHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. Warm Street 400'**
  String get presetNameHint;

  /// No description provided for @presetAutoApply.
  ///
  /// In en, this message translates to:
  /// **'Auto-apply to all incoming camera photos'**
  String get presetAutoApply;

  /// No description provided for @presetDefaultName.
  ///
  /// In en, this message translates to:
  /// **'Custom Look'**
  String get presetDefaultName;

  /// No description provided for @presetCopyName.
  ///
  /// In en, this message translates to:
  /// **'{name} Custom'**
  String presetCopyName(String name);

  /// No description provided for @presetSavedAuto.
  ///
  /// In en, this message translates to:
  /// **'Saved \"{name}\" and enabled Auto-Apply for new photos.'**
  String presetSavedAuto(String name);

  /// No description provided for @presetSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved preset \"{name}\".'**
  String presetSaved(String name);

  /// No description provided for @modsTitle.
  ///
  /// In en, this message translates to:
  /// **'Mods'**
  String get modsTitle;

  /// No description provided for @modsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Add features to your Sony camera'**
  String get modsSubtitle;

  /// No description provided for @modsSectionGuides.
  ///
  /// In en, this message translates to:
  /// **'Guides'**
  String get modsSectionGuides;

  /// No description provided for @modsSectionSetup.
  ///
  /// In en, this message translates to:
  /// **'Setup'**
  String get modsSectionSetup;

  /// No description provided for @modsSectionCatalog.
  ///
  /// In en, this message translates to:
  /// **'Mods & Tweaks'**
  String get modsSectionCatalog;

  /// No description provided for @modsSectionGuidesDetail.
  ///
  /// In en, this message translates to:
  /// **'How it works, in plain words'**
  String get modsSectionGuidesDetail;

  /// No description provided for @modsSectionSetupDetail.
  ///
  /// In en, this message translates to:
  /// **'Your camera, and the next step'**
  String get modsSectionSetupDetail;

  /// No description provided for @modsSectionCatalogDetail.
  ///
  /// In en, this message translates to:
  /// **'What you can add to the camera'**
  String get modsSectionCatalogDetail;

  /// No description provided for @modsSafeTitle.
  ///
  /// In en, this message translates to:
  /// **'Safe by default'**
  String get modsSafeTitle;

  /// No description provided for @modsSafeBody.
  ///
  /// In en, this message translates to:
  /// **'Camera mods only live in the camera\'s memory: turn the camera off and it is back to normal. Anything saved in the camera asks you first and can be undone.'**
  String get modsSafeBody;

  /// No description provided for @modsChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking the camera…'**
  String get modsChecking;

  /// No description provided for @modsCheckAgain.
  ///
  /// In en, this message translates to:
  /// **'Check again'**
  String get modsCheckAgain;

  /// No description provided for @modsUnknownModel.
  ///
  /// In en, this message translates to:
  /// **'This camera'**
  String get modsUnknownModel;

  /// No description provided for @modsStateUnavailable.
  ///
  /// In en, this message translates to:
  /// **'The phone cannot read the camera yet'**
  String get modsStateUnavailable;

  /// No description provided for @modsStateUnavailableHint.
  ///
  /// In en, this message translates to:
  /// **'Reading the camera over USB from the phone is coming next.'**
  String get modsStateUnavailableHint;

  /// No description provided for @modsStateOffline.
  ///
  /// In en, this message translates to:
  /// **'No camera connected'**
  String get modsStateOffline;

  /// No description provided for @modsStateOfflineHint.
  ///
  /// In en, this message translates to:
  /// **'Turn the camera on and plug in its USB cable.'**
  String get modsStateOfflineHint;

  /// No description provided for @modsStateFound.
  ///
  /// In en, this message translates to:
  /// **'{model} connected'**
  String modsStateFound(String model);

  /// No description provided for @modsStateFoundHint.
  ///
  /// In en, this message translates to:
  /// **'One step before mods: the one-time setup, from a computer.'**
  String get modsStateFoundHint;

  /// No description provided for @modsStateBlocked.
  ///
  /// In en, this message translates to:
  /// **'{model} cannot be set up automatically'**
  String modsStateBlocked(String model);

  /// No description provided for @modsStateBlockedHint.
  ///
  /// In en, this message translates to:
  /// **'This camera and firmware cannot take the USB debugger. Nothing was changed.'**
  String get modsStateBlockedHint;

  /// No description provided for @modsStateUnsupported.
  ///
  /// In en, this message translates to:
  /// **'{model} is not supported yet'**
  String modsStateUnsupported(String model);

  /// No description provided for @modsStateUnsupportedHint.
  ///
  /// In en, this message translates to:
  /// **'Nothing was changed.'**
  String get modsStateUnsupportedHint;

  /// No description provided for @modsStateHelper.
  ///
  /// In en, this message translates to:
  /// **'{model} is set up'**
  String modsStateHelper(String model);

  /// No description provided for @modsStateHelperHint.
  ///
  /// In en, this message translates to:
  /// **'The Mod Loader starts when mods are installed.'**
  String get modsStateHelperHint;

  /// No description provided for @modsStateReady.
  ///
  /// In en, this message translates to:
  /// **'{model} is ready for mods'**
  String modsStateReady(String model);

  /// No description provided for @modsStateReadyHint.
  ///
  /// In en, this message translates to:
  /// **'Switch mods on or off on the camera: MENU → Mods.'**
  String get modsStateReadyHint;

  /// No description provided for @modsFactCamera.
  ///
  /// In en, this message translates to:
  /// **'Camera'**
  String get modsFactCamera;

  /// No description provided for @modsFactModel.
  ///
  /// In en, this message translates to:
  /// **'Model'**
  String get modsFactModel;

  /// No description provided for @modsFactFirmware.
  ///
  /// In en, this message translates to:
  /// **'Firmware'**
  String get modsFactFirmware;

  /// No description provided for @modsFactDebugger.
  ///
  /// In en, this message translates to:
  /// **'USB debugger'**
  String get modsFactDebugger;

  /// No description provided for @modsFactLoader.
  ///
  /// In en, this message translates to:
  /// **'Mod Loader'**
  String get modsFactLoader;

  /// No description provided for @modsValueConnected.
  ///
  /// In en, this message translates to:
  /// **'Connected'**
  String get modsValueConnected;

  /// No description provided for @modsValueNotConnected.
  ///
  /// In en, this message translates to:
  /// **'Not connected'**
  String get modsValueNotConnected;

  /// No description provided for @modsValueNotRead.
  ///
  /// In en, this message translates to:
  /// **'Not read yet'**
  String get modsValueNotRead;

  /// No description provided for @modsValueInstalled.
  ///
  /// In en, this message translates to:
  /// **'Installed'**
  String get modsValueInstalled;

  /// No description provided for @modsValueNotInstalled.
  ///
  /// In en, this message translates to:
  /// **'Not installed'**
  String get modsValueNotInstalled;

  /// No description provided for @modsValueRunning.
  ///
  /// In en, this message translates to:
  /// **'Running'**
  String get modsValueRunning;

  /// No description provided for @modsValueStaged.
  ///
  /// In en, this message translates to:
  /// **'Copied, not started'**
  String get modsValueStaged;

  /// No description provided for @modsValueStopped.
  ///
  /// In en, this message translates to:
  /// **'Not running'**
  String get modsValueStopped;

  /// No description provided for @modsValueUnknown.
  ///
  /// In en, this message translates to:
  /// **'Unknown'**
  String get modsValueUnknown;

  /// No description provided for @modsNextStep.
  ///
  /// In en, this message translates to:
  /// **'Next step'**
  String get modsNextStep;

  /// No description provided for @modsNextUnavailable.
  ///
  /// In en, this message translates to:
  /// **'For now, install mods with the Mod Manager on a computer: Guided Setup.\nThis page will show your camera once the phone can read it.'**
  String get modsNextUnavailable;

  /// No description provided for @modsNextOffline.
  ///
  /// In en, this message translates to:
  /// **'Charge the battery to at least half.\nOn the camera: MENU → Setup → USB Connection → Auto.\nTurn Airplane Mode off.\nTurn the camera on and plug in the USB cable.'**
  String get modsNextOffline;

  /// No description provided for @modsNextFound.
  ///
  /// In en, this message translates to:
  /// **'On a computer, open the Mod Manager: Guided Setup, then Install on my camera.\nThe camera restarts once during that step. Follow what the computer says.\nThen plug the camera back into the phone and check again.'**
  String get modsNextFound;

  /// No description provided for @modsNextBlocked.
  ///
  /// In en, this message translates to:
  /// **'Mods cannot be installed on this camera and firmware for now.\nNothing was changed on the camera.'**
  String get modsNextBlocked;

  /// No description provided for @modsNextUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Nothing was changed on the camera.\nOn a computer, the Mod Manager can export a read-only diagnostics file to help add this model.'**
  String get modsNextUnsupported;

  /// No description provided for @modsNextHelper.
  ///
  /// In en, this message translates to:
  /// **'Choose your mods in Mods & Tweaks.\nInstalling from the phone is coming next. For now, use the Mod Manager on a computer.'**
  String get modsNextHelper;

  /// No description provided for @modsNextReady.
  ///
  /// In en, this message translates to:
  /// **'On the camera, press MENU and open the Mods tab to switch features on or off.\nMemory-only mods go away when the camera turns off. Install them again next time.'**
  String get modsNextReady;

  /// No description provided for @modsComputerTitle.
  ///
  /// In en, this message translates to:
  /// **'Done once, from a computer'**
  String get modsComputerTitle;

  /// No description provided for @modsComputerBody.
  ///
  /// In en, this message translates to:
  /// **'The first setup puts a small helper on the camera, the USB debugger. For now this one-time step is done from a computer, with the Mod Manager: Guided Setup, then Install on my camera.'**
  String get modsComputerBody;

  /// No description provided for @modsComputerDone.
  ///
  /// In en, this message translates to:
  /// **'Already done on this camera.'**
  String get modsComputerDone;

  /// No description provided for @modsFirstOnPhone.
  ///
  /// In en, this message translates to:
  /// **'First on the phone'**
  String get modsFirstOnPhone;

  /// No description provided for @modsInstall.
  ///
  /// In en, this message translates to:
  /// **'Install'**
  String get modsInstall;

  /// No description provided for @modsComingNext.
  ///
  /// In en, this message translates to:
  /// **'Coming next'**
  String get modsComingNext;

  /// No description provided for @modsComputerOnly.
  ///
  /// In en, this message translates to:
  /// **'Computer only for now'**
  String get modsComputerOnly;

  /// No description provided for @modsRuntimeTitle.
  ///
  /// In en, this message translates to:
  /// **'Camera mods'**
  String get modsRuntimeTitle;

  /// No description provided for @modsRuntimeNote.
  ///
  /// In en, this message translates to:
  /// **'They live in the camera\'s memory. Turn the camera off and it is back to normal.'**
  String get modsRuntimeNote;

  /// No description provided for @modsForTarget.
  ///
  /// In en, this message translates to:
  /// **'For {model} · firmware {firmware} · up to {count} on at once'**
  String modsForTarget(String model, String firmware, int count);

  /// No description provided for @modsTweaksTitle.
  ///
  /// In en, this message translates to:
  /// **'Permanent tweaks'**
  String get modsTweaksTitle;

  /// No description provided for @modsTweaksNote.
  ///
  /// In en, this message translates to:
  /// **'Saved in the camera until you undo them. Each one asks you first.'**
  String get modsTweaksNote;

  /// No description provided for @modsBadgeVerified.
  ///
  /// In en, this message translates to:
  /// **'VERIFIED'**
  String get modsBadgeVerified;

  /// No description provided for @modsBadgeUsable.
  ///
  /// In en, this message translates to:
  /// **'USABLE'**
  String get modsBadgeUsable;

  /// No description provided for @modsBadgeExperimental.
  ///
  /// In en, this message translates to:
  /// **'EXPERIMENTAL'**
  String get modsBadgeExperimental;

  /// No description provided for @modsBadgeRecommended.
  ///
  /// In en, this message translates to:
  /// **'RECOMMENDED'**
  String get modsBadgeRecommended;

  /// No description provided for @modsBadgeMemory.
  ///
  /// In en, this message translates to:
  /// **'MEMORY ONLY'**
  String get modsBadgeMemory;

  /// No description provided for @modsBadgePermanent.
  ///
  /// In en, this message translates to:
  /// **'PERMANENT'**
  String get modsBadgePermanent;

  /// No description provided for @modsAsksFirst.
  ///
  /// In en, this message translates to:
  /// **'Asks you to confirm before it is installed.'**
  String get modsAsksFirst;

  /// No description provided for @modsExclusive.
  ///
  /// In en, this message translates to:
  /// **'Only one {group} mod can be on at a time.'**
  String modsExclusive(String group);

  /// No description provided for @modsUndoable.
  ///
  /// In en, this message translates to:
  /// **'Can be undone from the computer: Restore camera to stock.'**
  String get modsUndoable;

  /// No description provided for @modsWorksWith.
  ///
  /// In en, this message translates to:
  /// **'Works with'**
  String get modsWorksWith;

  /// No description provided for @modsFile.
  ///
  /// In en, this message translates to:
  /// **'File'**
  String get modsFile;

  /// No description provided for @modsCatalogText.
  ///
  /// In en, this message translates to:
  /// **'Mod Manager description'**
  String get modsCatalogText;

  /// No description provided for @modsMoreDetails.
  ///
  /// In en, this message translates to:
  /// **'Details'**
  String get modsMoreDetails;

  /// No description provided for @modPlainMenuTouchFull.
  ///
  /// In en, this message translates to:
  /// **'Use the touchscreen in the camera\'s menus: tabs, pages, pop-ups and scrolling.'**
  String get modPlainMenuTouchFull;

  /// No description provided for @modPlainArrivederci.
  ///
  /// In en, this message translates to:
  /// **'ARRI\'s classic film look for S-Log3 video.'**
  String get modPlainArrivederci;

  /// No description provided for @modPlainRearLcd60fps.
  ///
  /// In en, this message translates to:
  /// **'Smoother live view on the rear screen: 60 frames per second instead of 30.'**
  String get modPlainRearLcd60fps;

  /// No description provided for @modPlainModsTabLook.
  ///
  /// In en, this message translates to:
  /// **'Gives the Mods tab of the camera menu its own icon.'**
  String get modPlainModsTabLook;

  /// No description provided for @modPlainOpenGateSensor.
  ///
  /// In en, this message translates to:
  /// **'Films with the whole 3:2 sensor, saved in the usual 16:9 video file. Test this stage first.'**
  String get modPlainOpenGateSensor;

  /// No description provided for @modPlainOpenGate32.
  ///
  /// In en, this message translates to:
  /// **'Records 3:2 Open Gate video at 3240 × 2160.'**
  String get modPlainOpenGate32;

  /// No description provided for @modWarnArrivederci.
  ///
  /// In en, this message translates to:
  /// **'Turn it off in MENU → Mods before you power off the camera, or its colors stay saved in the camera.'**
  String get modWarnArrivederci;

  /// No description provided for @modWarnOpenGateSensor.
  ///
  /// In en, this message translates to:
  /// **'Checked in emulators only. Test this stage before the full version.'**
  String get modWarnOpenGateSensor;

  /// No description provided for @modWarnOpenGate32.
  ///
  /// In en, this message translates to:
  /// **'Checked in emulators only. Check the sensor stage first.'**
  String get modWarnOpenGate32;

  /// No description provided for @tweakPlainRecLimit.
  ///
  /// In en, this message translates to:
  /// **'Removes the 29 min 50 s limit on video recording.'**
  String get tweakPlainRecLimit;

  /// No description provided for @tweakPlainRecLimit4k.
  ///
  /// In en, this message translates to:
  /// **'Extends the 4K recording time on older bodies capped at 5 minutes.'**
  String get tweakPlainRecLimit4k;

  /// No description provided for @tweakPlainLanguage.
  ///
  /// In en, this message translates to:
  /// **'Shows all 35 menu languages on region-locked cameras.'**
  String get tweakPlainLanguage;

  /// No description provided for @tweakPlainPalNtsc.
  ///
  /// In en, this message translates to:
  /// **'Shows the PAL / NTSC choice in the camera\'s Setup menu.'**
  String get tweakPlainPalNtsc;

  /// No description provided for @modsGuideEyebrow.
  ///
  /// In en, this message translates to:
  /// **'Guide'**
  String get modsGuideEyebrow;

  /// No description provided for @modsGuideSource.
  ///
  /// In en, this message translates to:
  /// **'From the Mod Manager\'s Guided Setup and user guide.'**
  String get modsGuideSource;

  /// No description provided for @guideHowTitle.
  ///
  /// In en, this message translates to:
  /// **'How mods work'**
  String get guideHowTitle;

  /// No description provided for @guideHowSummary.
  ///
  /// In en, this message translates to:
  /// **'What changes on the camera, and for how long.'**
  String get guideHowSummary;

  /// No description provided for @guideHowBody.
  ///
  /// In en, this message translates to:
  /// **'Camera mods live in the camera\'s memory. Turn the camera off and it is back to normal.\nPermanent tweaks are saved in the camera. Each one asks you first and can be undone.\nYou switch mods on and off on the camera itself, in MENU → Mods.\nEverything the Mod Manager changes can be undone from the computer.'**
  String get guideHowBody;

  /// No description provided for @guideConnectTitle.
  ///
  /// In en, this message translates to:
  /// **'Connect your camera'**
  String get guideConnectTitle;

  /// No description provided for @guideConnectSummary.
  ///
  /// In en, this message translates to:
  /// **'Four things to check before you plug in.'**
  String get guideConnectSummary;

  /// No description provided for @guideNotFoundTitle.
  ///
  /// In en, this message translates to:
  /// **'Camera not found?'**
  String get guideNotFoundTitle;

  /// No description provided for @guideNotFoundSummary.
  ///
  /// In en, this message translates to:
  /// **'Cable, port and other apps.'**
  String get guideNotFoundSummary;

  /// No description provided for @guideNotFoundBody.
  ///
  /// In en, this message translates to:
  /// **'Use the cable that came with the camera. Some cables only charge and cannot carry data.\nPlug it straight in, not through a USB hub.\nClose other camera apps, such as Imaging Edge or a photo import.\nUnplug the cable, wait 5 seconds, and plug it back in.'**
  String get guideNotFoundBody;

  /// No description provided for @guideSwitchTitle.
  ///
  /// In en, this message translates to:
  /// **'Switch mods on and off'**
  String get guideSwitchTitle;

  /// No description provided for @guideSwitchSummary.
  ///
  /// In en, this message translates to:
  /// **'On the camera, in MENU → Mods.'**
  String get guideSwitchSummary;

  /// No description provided for @guideSwitchBody.
  ///
  /// In en, this message translates to:
  /// **'On the camera, press MENU and open the Mods tab to switch features on or off.\nMemory-only mods go away when the camera turns off. Install them again next time.\nArrivederci: always turn it off in MENU → Mods before you power off, or its color change is saved in the camera.'**
  String get guideSwitchBody;

  /// No description provided for @guideUndoTitle.
  ///
  /// In en, this message translates to:
  /// **'Undo and restore'**
  String get guideUndoTitle;

  /// No description provided for @guideUndoSummary.
  ///
  /// In en, this message translates to:
  /// **'From the computer, for now.'**
  String get guideUndoSummary;

  /// No description provided for @guideUndoBody.
  ///
  /// In en, this message translates to:
  /// **'In the Mod Manager, What changed & undo lists every saved change it made on your camera.\nUndo last install reverts the most recent install.\nRestore camera to stock reverts all of them: tweaks go back to their earlier values and the USB debugger is removed.\nMemory-only mods need nothing: turning the camera off clears them.\nA color change saved by Arrivederci (camera turned off with it on) cannot be undone automatically yet.'**
  String get guideUndoBody;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'fr'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'fr':
      return AppLocalizationsFr();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
