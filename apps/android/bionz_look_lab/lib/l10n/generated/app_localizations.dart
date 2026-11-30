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
  /// **'Join the camera Wi-Fi automatically'**
  String get suggestNetwork;

  /// No description provided for @suggestNetworkDetail.
  ///
  /// In en, this message translates to:
  /// **'While sync runs, and again when the camera comes back. The rest of the phone keeps mobile data for the internet.'**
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

  /// No description provided for @testConnection.
  ///
  /// In en, this message translates to:
  /// **'Test connection'**
  String get testConnection;

  /// No description provided for @testingConnection.
  ///
  /// In en, this message translates to:
  /// **'Testing…'**
  String get testingConnection;

  /// No description provided for @testingConnectionLong.
  ///
  /// In en, this message translates to:
  /// **'Asking the camera…'**
  String get testingConnectionLong;

  /// No description provided for @testOk.
  ///
  /// In en, this message translates to:
  /// **'Camera {id} answered. You are all set.'**
  String testOk(String id);

  /// No description provided for @testOkBand.
  ///
  /// In en, this message translates to:
  /// **'Camera {id} answered, on Wi-Fi {band}. You are all set.'**
  String testOkBand(String id, String band);

  /// No description provided for @testNotOnCameraWifi.
  ///
  /// In en, this message translates to:
  /// **'Your phone is not on the camera\'s Wi-Fi. Check the network name and password, then join it in Android\'s Wi-Fi settings.'**
  String get testNotOnCameraWifi;

  /// No description provided for @testPasswordInvalid.
  ///
  /// In en, this message translates to:
  /// **'This password can\'t work: a Wi-Fi password has 8 to 63 characters, without accented letters.'**
  String get testPasswordInvalid;

  /// No description provided for @testNoAnswer.
  ///
  /// In en, this message translates to:
  /// **'The camera does not answer. Check that it is on and close to the phone.'**
  String get testNoAnswer;

  /// No description provided for @testWifiSyncOff.
  ///
  /// In en, this message translates to:
  /// **'The camera\'s Wi-Fi is on, but WiFiSync is not running. Open WiFiSync on the camera.'**
  String get testWifiSyncOff;

  /// No description provided for @testUnknown.
  ///
  /// In en, this message translates to:
  /// **'The test could not finish. Try again in a moment.'**
  String get testUnknown;

  /// No description provided for @testOkPlain.
  ///
  /// In en, this message translates to:
  /// **'The camera answered. You are all set.'**
  String get testOkPlain;

  /// No description provided for @testOkSyncing.
  ///
  /// In en, this message translates to:
  /// **'Connected · syncing with camera {id}. Photos come in by themselves.'**
  String testOkSyncing(String id);

  /// No description provided for @testOkSyncOff.
  ///
  /// In en, this message translates to:
  /// **'Start syncing to receive photos.'**
  String get testOkSyncOff;

  /// No description provided for @testBusy.
  ///
  /// In en, this message translates to:
  /// **'The camera is there but busy sending photos. Try again in a moment.'**
  String get testBusy;

  /// No description provided for @testCameraError.
  ///
  /// In en, this message translates to:
  /// **'The camera answered with an error. Turn WiFiSync off and on again on the camera.'**
  String get testCameraError;

  /// No description provided for @testNotOnCameraWifiJoin.
  ///
  /// In en, this message translates to:
  /// **'Your phone is not on the camera\'s Wi-Fi yet. Check the network name and password, then connect from here.'**
  String get testNotOnCameraWifiJoin;

  /// No description provided for @addressCustomNotice.
  ///
  /// In en, this message translates to:
  /// **'This app uses a different address from the camera\'s own.'**
  String get addressCustomNotice;

  /// No description provided for @useDefaultAddress.
  ///
  /// In en, this message translates to:
  /// **'Use the camera\'s default address'**
  String get useDefaultAddress;

  /// No description provided for @defaultAddressRestored.
  ///
  /// In en, this message translates to:
  /// **'Back to the camera\'s default address.'**
  String get defaultAddressRestored;

  /// No description provided for @testWrongAddressHint.
  ///
  /// In en, this message translates to:
  /// **'Your phone is on the camera\'s Wi-Fi, but this app looks for the camera at another address.'**
  String get testWrongAddressHint;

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

  /// No description provided for @storageNow.
  ///
  /// In en, this message translates to:
  /// **'Photos are saved in'**
  String get storageNow;

  /// No description provided for @storageGalleryDetail.
  ///
  /// In en, this message translates to:
  /// **'Your phone\'s gallery, as the BionzLookLab album. RAW files are kept exactly as the camera made them; photos you give a look are saved as extra JPEGs next to them.'**
  String get storageGalleryDetail;

  /// No description provided for @storageFolderDetail.
  ///
  /// In en, this message translates to:
  /// **'The folder you chose, also visible in Files. RAW files are kept exactly as the camera made them; photos you give a look are saved as JPEGs in {gallery}.'**
  String storageFolderDetail(String gallery);

  /// The chosen folder was removed, its permission revoked, or a save failed.
  ///
  /// In en, this message translates to:
  /// **'Folder not available, photos go to {gallery}. Choose it again, or another folder.'**
  String storageUnavailable(String gallery);

  /// No description provided for @storageChoose.
  ///
  /// In en, this message translates to:
  /// **'Choose a folder'**
  String get storageChoose;

  /// No description provided for @storageOpenInFiles.
  ///
  /// In en, this message translates to:
  /// **'Open in Files'**
  String get storageOpenInFiles;

  /// No description provided for @storageUseGallery.
  ///
  /// In en, this message translates to:
  /// **'Use the gallery again'**
  String get storageUseGallery;

  /// No description provided for @storageSavedIn.
  ///
  /// In en, this message translates to:
  /// **'Photos will be saved in {place}.'**
  String storageSavedIn(String place);

  /// No description provided for @storageRefused.
  ///
  /// In en, this message translates to:
  /// **'This folder cannot be used. Choose another one.'**
  String get storageRefused;

  /// No description provided for @storageOpenFailed.
  ///
  /// In en, this message translates to:
  /// **'No app can open this folder.'**
  String get storageOpenFailed;

  /// No description provided for @storageSdCard.
  ///
  /// In en, this message translates to:
  /// **'SD card'**
  String get storageSdCard;

  /// No description provided for @storagePhoneRoot.
  ///
  /// In en, this message translates to:
  /// **'Phone storage'**
  String get storagePhoneRoot;

  /// No description provided for @storageChosenFolder.
  ///
  /// In en, this message translates to:
  /// **'Chosen folder'**
  String get storageChosenFolder;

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

  /// No description provided for @cameraLinkAction.
  ///
  /// In en, this message translates to:
  /// **'Connect to the camera\'s Wi-Fi'**
  String get cameraLinkAction;

  /// No description provided for @cameraLinkConnecting.
  ///
  /// In en, this message translates to:
  /// **'Connecting…'**
  String get cameraLinkConnecting;

  /// No description provided for @cameraLinkHelp.
  ///
  /// In en, this message translates to:
  /// **'The app asks Android for the camera\'s network and uses it for photos only; the rest of the phone keeps mobile data.'**
  String get cameraLinkHelp;

  /// No description provided for @cameraLinkJoining.
  ///
  /// In en, this message translates to:
  /// **'Asking Android for {ssid}. The first time, Android asks you to confirm in its own window.'**
  String cameraLinkJoining(String ssid);

  /// No description provided for @cameraLinkConnected.
  ///
  /// In en, this message translates to:
  /// **'Connected to {ssid}, for photos only. The internet stays on mobile data.'**
  String cameraLinkConnected(String ssid);

  /// No description provided for @cameraLinkSearching.
  ///
  /// In en, this message translates to:
  /// **'Looking for your camera… The phone rejoins {ssid} by itself when the camera is back.'**
  String cameraLinkSearching(String ssid);

  /// No description provided for @cameraLinkNotFound.
  ///
  /// In en, this message translates to:
  /// **'{ssid} was not found. Is the camera on, with WiFiSync switched on in MENU → Mods?'**
  String cameraLinkNotFound(String ssid);

  /// No description provided for @cameraLinkNotJoined.
  ///
  /// In en, this message translates to:
  /// **'The phone did not join {ssid}: Android\'s window was closed, or the password does not match wifisync.cfg. Check the password, then tap Connect again.'**
  String cameraLinkNotJoined(String ssid);

  /// No description provided for @cameraLinkRefused.
  ///
  /// In en, this message translates to:
  /// **'Android asked again and the request was refused, or the password is wrong. Tap Connect, then choose {ssid} in Android\'s window.'**
  String cameraLinkRefused(String ssid);

  /// No description provided for @cameraLinkTimeout.
  ///
  /// In en, this message translates to:
  /// **'No answer from {ssid} in time. Move closer to the camera, then tap Connect again.'**
  String cameraLinkTimeout(String ssid);

  /// No description provided for @cameraLinkBadPassword.
  ///
  /// In en, this message translates to:
  /// **'This password can\'t work: a Wi-Fi password has 8 to 63 characters, without accented letters.'**
  String get cameraLinkBadPassword;

  /// No description provided for @cameraLinkNeedsPermission.
  ///
  /// In en, this message translates to:
  /// **'Android needs the Nearby Wi-Fi devices permission for this (Location on Android 12 and lower). Allow it in the app\'s settings, then tap Connect again.'**
  String get cameraLinkNeedsPermission;

  /// No description provided for @cameraLinkLost.
  ///
  /// In en, this message translates to:
  /// **'The camera\'s Wi-Fi went away. Tap Connect when the camera is back.'**
  String get cameraLinkLost;

  /// No description provided for @cameraLinkAsleepHint.
  ///
  /// In en, this message translates to:
  /// **'Camera asleep? Press the shutter halfway to wake it. Tip: set Power Save Start Time to 30 min while syncing.'**
  String get cameraLinkAsleepHint;

  /// No description provided for @cameraLinkError.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t ask Android for the camera\'s Wi-Fi: {error}'**
  String cameraLinkError(String error);

  /// No description provided for @cameraLinkSavedTip.
  ///
  /// In en, this message translates to:
  /// **'Did you join the camera network by hand before? Forget it in Android\'s Wi-Fi settings: Android may reuse that saved network, and may have marked it as having no internet.'**
  String get cameraLinkSavedTip;

  /// No description provided for @liveSyncing.
  ///
  /// In en, this message translates to:
  /// **'Syncing from the camera'**
  String get liveSyncing;

  /// No description provided for @livePaused.
  ///
  /// In en, this message translates to:
  /// **'Looking for your camera…'**
  String get livePaused;

  /// No description provided for @liveCount.
  ///
  /// In en, this message translates to:
  /// **'{done} of {total}'**
  String liveCount(int done, int total);

  /// No description provided for @liveRemaining.
  ///
  /// In en, this message translates to:
  /// **'{size} left'**
  String liveRemaining(String size);

  /// No description provided for @liveRemainingEta.
  ///
  /// In en, this message translates to:
  /// **'{size} left · {eta}'**
  String liveRemainingEta(String size, String eta);

  /// No description provided for @livePreviews.
  ///
  /// In en, this message translates to:
  /// **'Loading previews · {done} of {total}'**
  String livePreviews(int done, int total);

  /// No description provided for @liveOnCamera.
  ///
  /// In en, this message translates to:
  /// **'On the camera · {count}'**
  String liveOnCamera(int count);

  /// No description provided for @liveOnPhone.
  ///
  /// In en, this message translates to:
  /// **'On the phone · {count}'**
  String liveOnPhone(int count);

  /// No description provided for @liveTileOnCamera.
  ///
  /// In en, this message translates to:
  /// **'{name}, on the camera'**
  String liveTileOnCamera(String name);

  /// No description provided for @liveTileArriving.
  ///
  /// In en, this message translates to:
  /// **'{name}, arriving'**
  String liveTileArriving(String name);

  /// No description provided for @liveLaneNew.
  ///
  /// In en, this message translates to:
  /// **'New photos: {count} arriving'**
  String liveLaneNew(int count);

  /// No description provided for @liveLaneAsked.
  ///
  /// In en, this message translates to:
  /// **'Asked for: {count} arriving'**
  String liveLaneAsked(int count);

  /// No description provided for @liveLaneOlder.
  ///
  /// In en, this message translates to:
  /// **'Older photos: {done} of {total} · {size} left'**
  String liveLaneOlder(int done, int total, String size);

  /// No description provided for @liveTileNext.
  ///
  /// In en, this message translates to:
  /// **'UP NEXT'**
  String get liveTileNext;

  /// No description provided for @liveTileDone.
  ///
  /// In en, this message translates to:
  /// **'DONE'**
  String get liveTileDone;

  /// No description provided for @liveTileUpNext.
  ///
  /// In en, this message translates to:
  /// **'{name}, up next'**
  String liveTileUpNext(String name);

  /// No description provided for @liveGetItNow.
  ///
  /// In en, this message translates to:
  /// **'Get it now'**
  String get liveGetItNow;

  /// No description provided for @liveGetItNowQueued.
  ///
  /// In en, this message translates to:
  /// **'{name} comes next.'**
  String liveGetItNowQueued(String name);

  /// No description provided for @liveInOrder.
  ///
  /// In en, this message translates to:
  /// **'{name} arrives in its turn: this camera sends photos in order.'**
  String liveInOrder(String name);

  /// No description provided for @cameraLogTitle.
  ///
  /// In en, this message translates to:
  /// **'Camera log'**
  String get cameraLogTitle;

  /// No description provided for @cameraLogShare.
  ///
  /// In en, this message translates to:
  /// **'Share log'**
  String get cameraLogShare;

  /// No description provided for @cameraLogNote.
  ///
  /// In en, this message translates to:
  /// **'The camera\'s own messages, kept on this phone: the camera forgets them when it restarts.'**
  String get cameraLogNote;

  /// No description provided for @cameraLogEmpty.
  ///
  /// In en, this message translates to:
  /// **'Nothing from the camera yet.'**
  String get cameraLogEmpty;

  /// No description provided for @liveStillOnCamera.
  ///
  /// In en, this message translates to:
  /// **'{name} is still on the camera. You can open it as soon as it arrives.'**
  String liveStillOnCamera(String name);

  /// No description provided for @etaUnderMinute.
  ///
  /// In en, this message translates to:
  /// **'less than a minute'**
  String get etaUnderMinute;

  /// No description provided for @etaMinutes.
  ///
  /// In en, this message translates to:
  /// **'about {minutes} min'**
  String etaMinutes(int minutes);

  /// No description provided for @etaHours.
  ///
  /// In en, this message translates to:
  /// **'about {hours} h {minutes} min'**
  String etaHours(int hours, int minutes);

  /// No description provided for @sizeKb.
  ///
  /// In en, this message translates to:
  /// **'{value} KB'**
  String sizeKb(String value);

  /// No description provided for @sizeMb.
  ///
  /// In en, this message translates to:
  /// **'{value} MB'**
  String sizeMb(String value);

  /// No description provided for @sizeGb.
  ///
  /// In en, this message translates to:
  /// **'{value} GB'**
  String sizeGb(String value);

  /// No description provided for @etaHoursOnly.
  ///
  /// In en, this message translates to:
  /// **'about {hours} h'**
  String etaHoursOnly(int hours);

  /// No description provided for @livePhotosHeader.
  ///
  /// In en, this message translates to:
  /// **'Photos ({camera} on the camera, {synced} synced)'**
  String livePhotosHeader(int camera, int synced);

  /// No description provided for @exportNeedsFullPhoto.
  ///
  /// In en, this message translates to:
  /// **'Full photo not received yet. You can export it as soon as it arrives.'**
  String get exportNeedsFullPhoto;

  /// No description provided for @groupSetup.
  ///
  /// In en, this message translates to:
  /// **'Setup'**
  String get groupSetup;

  /// No description provided for @obReplayTitle.
  ///
  /// In en, this message translates to:
  /// **'Run the setup again'**
  String get obReplayTitle;

  /// No description provided for @obReplayDetail.
  ///
  /// In en, this message translates to:
  /// **'Camera: {model}. Language, Wi-Fi, permissions and film look, step by step.'**
  String obReplayDetail(String model);

  /// No description provided for @obReplayAction.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get obReplayAction;

  /// No description provided for @obStepOf.
  ///
  /// In en, this message translates to:
  /// **'Step {step} of {total}'**
  String obStepOf(int step, int total);

  /// No description provided for @obContinue.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get obContinue;

  /// No description provided for @obBack.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get obBack;

  /// No description provided for @obClose.
  ///
  /// In en, this message translates to:
  /// **'Close setup'**
  String get obClose;

  /// No description provided for @obSkipSetup.
  ///
  /// In en, this message translates to:
  /// **'Skip setup'**
  String get obSkipSetup;

  /// Regular-weight start of the welcome headline; obWelcomeStrong follows in bold.
  ///
  /// In en, this message translates to:
  /// **'Your camera\'s photos arrive on your phone as you shoot, '**
  String get obWelcomeLead;

  /// No description provided for @obWelcomeStrong.
  ///
  /// In en, this message translates to:
  /// **'with your film look.'**
  String get obWelcomeStrong;

  /// No description provided for @obWelcomeBody.
  ///
  /// In en, this message translates to:
  /// **'No account, no internet: the camera makes its own Wi-Fi and your phone joins it directly.'**
  String get obWelcomeBody;

  /// No description provided for @obWelcomeStart.
  ///
  /// In en, this message translates to:
  /// **'Set up'**
  String get obWelcomeStart;

  /// No description provided for @obLanguageTitle.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get obLanguageTitle;

  /// No description provided for @obLanguageBody.
  ///
  /// In en, this message translates to:
  /// **'Choose the app\'s language. You can change it later in Settings.'**
  String get obLanguageBody;

  /// No description provided for @obLanguageSystemDetail.
  ///
  /// In en, this message translates to:
  /// **'Same as the phone ({name})'**
  String obLanguageSystemDetail(String name);

  /// No description provided for @obCameraTitle.
  ///
  /// In en, this message translates to:
  /// **'Your camera'**
  String get obCameraTitle;

  /// No description provided for @obCameraBody.
  ///
  /// In en, this message translates to:
  /// **'Photos come from WiFiSync, a mod that runs on the camera. So far it is built for one camera.'**
  String get obCameraBody;

  /// No description provided for @obGroupSupported.
  ///
  /// In en, this message translates to:
  /// **'Works with WiFiSync'**
  String get obGroupSupported;

  /// No description provided for @obGroupNotYet.
  ///
  /// In en, this message translates to:
  /// **'Not supported yet'**
  String get obGroupNotYet;

  /// No description provided for @obCameraFirmware.
  ///
  /// In en, this message translates to:
  /// **'Firmware 2.00, both builds ({first} and {second}). Each build has its own WiFiSync package.'**
  String obCameraFirmware(String first, String second);

  /// No description provided for @obCameraEarly.
  ///
  /// In en, this message translates to:
  /// **'WiFiSync has run on an ILCE-6400 at firmware 2.00, build 8.2.5.7, including a sync that resumed after the camera\'s power-save sleep. Build 8.2.6.0 is checked offline only so far.'**
  String get obCameraEarly;

  /// No description provided for @obNotYetDetail.
  ///
  /// In en, this message translates to:
  /// **'These cameras are in the project\'s camera list, but neither WiFiSync nor the Mod Manager\'s mods are built for them yet.'**
  String get obNotYetDetail;

  /// No description provided for @obCameraUnsupportedNote.
  ///
  /// In en, this message translates to:
  /// **'The {model} can\'t send photos to the app yet. You can still finish the setup: the next step shows what works.'**
  String obCameraUnsupportedNote(String model);

  /// No description provided for @obInstallTitle.
  ///
  /// In en, this message translates to:
  /// **'Put WiFiSync on the camera'**
  String get obInstallTitle;

  /// No description provided for @obInstallBody.
  ///
  /// In en, this message translates to:
  /// **'From the phone: in the Mods tab, add WiFiSync under “Your own .mod files”. It goes away when you turn the camera off (a restart removes it), so add it again next time. Or install it from a computer.'**
  String get obInstallBody;

  /// No description provided for @obInstall1Title.
  ///
  /// In en, this message translates to:
  /// **'Install the Mod Loader'**
  String get obInstall1Title;

  /// No description provided for @obInstall1Detail.
  ///
  /// In en, this message translates to:
  /// **'With the Mod Manager on a computer, the camera connected by USB in Mass Storage mode.'**
  String get obInstall1Detail;

  /// No description provided for @obInstall2Title.
  ///
  /// In en, this message translates to:
  /// **'Add WiFiSync to the card'**
  String get obInstall2Title;

  /// No description provided for @obInstall2Detail.
  ///
  /// In en, this message translates to:
  /// **'Copy WiFiSync.mod and wifisync.cfg to the card\'s mods folder. The .cfg file holds the camera Wi-Fi name and password.'**
  String get obInstall2Detail;

  /// No description provided for @obInstall3Title.
  ///
  /// In en, this message translates to:
  /// **'Switch it on'**
  String get obInstall3Title;

  /// No description provided for @obInstall3Detail.
  ///
  /// In en, this message translates to:
  /// **'On the camera: MENU → Mods → WiFiSync, then press the centre button. The first start takes a few seconds.'**
  String get obInstall3Detail;

  /// No description provided for @obInstallNote.
  ///
  /// In en, this message translates to:
  /// **'WiFiSync lives in the camera\'s memory: switching the camera off unloads it. Turn WiFiSync off before you power the camera down.'**
  String get obInstallNote;

  /// No description provided for @obInstallGuide.
  ///
  /// In en, this message translates to:
  /// **'Open the install guide'**
  String get obInstallGuide;

  /// No description provided for @obInstallGuideFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t open the link. On a computer, go to {url}'**
  String obInstallGuideFailed(String url);

  /// No description provided for @obWifiTitle.
  ///
  /// In en, this message translates to:
  /// **'Camera Wi-Fi'**
  String get obWifiTitle;

  /// No description provided for @obWifiBody.
  ///
  /// In en, this message translates to:
  /// **'When WiFiSync is on, the camera creates its own Wi-Fi network and your phone joins it. No internet needed.'**
  String get obWifiBody;

  /// No description provided for @obWifiCfgHint.
  ///
  /// In en, this message translates to:
  /// **'Use the same name and password as ssid= and psk= in wifisync.cfg.'**
  String get obWifiCfgHint;

  /// No description provided for @obWifiPasswordLength.
  ///
  /// In en, this message translates to:
  /// **'A Wi-Fi password has 8 to 63 characters, without accented letters.'**
  String get obWifiPasswordLength;

  /// No description provided for @obUseDefaults.
  ///
  /// In en, this message translates to:
  /// **'Use defaults'**
  String get obUseDefaults;

  /// No description provided for @obPermsTitle.
  ///
  /// In en, this message translates to:
  /// **'Permissions'**
  String get obPermsTitle;

  /// No description provided for @obPermsBody.
  ///
  /// In en, this message translates to:
  /// **'Android asks for each one. Allow what you like; each line says what changes if you don\'t.'**
  String get obPermsBody;

  /// No description provided for @obPermNotifTitle.
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get obPermNotifTitle;

  /// No description provided for @obPermNotifReason.
  ///
  /// In en, this message translates to:
  /// **'Shows the sync progress and a Stop button while photos transfer.'**
  String get obPermNotifReason;

  /// No description provided for @obPermNotifSkip.
  ///
  /// In en, this message translates to:
  /// **'Without it, sync still runs, but its status won\'t show in your notifications.'**
  String get obPermNotifSkip;

  /// No description provided for @obPermNearbyTitle.
  ///
  /// In en, this message translates to:
  /// **'Nearby Wi-Fi devices'**
  String get obPermNearbyTitle;

  /// No description provided for @obPermNearbyReason.
  ///
  /// In en, this message translates to:
  /// **'Lets the app work with the camera\'s Wi-Fi network. Never used to locate you.'**
  String get obPermNearbyReason;

  /// No description provided for @obPermLocationTitle.
  ///
  /// In en, this message translates to:
  /// **'Location'**
  String get obPermLocationTitle;

  /// No description provided for @obPermLocationReason.
  ///
  /// In en, this message translates to:
  /// **'On this Android version, Wi-Fi access comes under location. The app doesn\'t use your location.'**
  String get obPermLocationReason;

  /// No description provided for @obPermWifiSkip.
  ///
  /// In en, this message translates to:
  /// **'Without it, the app may not join the camera Wi-Fi by itself; joining it in Android settings still works.'**
  String get obPermWifiSkip;

  /// No description provided for @obPermBatteryTitle.
  ///
  /// In en, this message translates to:
  /// **'Unrestricted battery'**
  String get obPermBatteryTitle;

  /// No description provided for @obPermBatteryReason.
  ///
  /// In en, this message translates to:
  /// **'Lets transfers carry on while the screen is off.'**
  String get obPermBatteryReason;

  /// No description provided for @obPermBatterySkip.
  ///
  /// In en, this message translates to:
  /// **'Without it, Android may pause transfers while the screen is off.'**
  String get obPermBatterySkip;

  /// No description provided for @obPermAllow.
  ///
  /// In en, this message translates to:
  /// **'Allow'**
  String get obPermAllow;

  /// No description provided for @obPermAllowed.
  ///
  /// In en, this message translates to:
  /// **'Allowed'**
  String get obPermAllowed;

  /// No description provided for @obPermOpenSettings.
  ///
  /// In en, this message translates to:
  /// **'Open settings'**
  String get obPermOpenSettings;

  /// No description provided for @obPermBlocked.
  ///
  /// In en, this message translates to:
  /// **'Turned off in Android settings.'**
  String get obPermBlocked;

  /// No description provided for @obPermSkipNow.
  ///
  /// In en, this message translates to:
  /// **'Skip for now'**
  String get obPermSkipNow;

  /// No description provided for @obPermLater.
  ///
  /// In en, this message translates to:
  /// **'You can change these later in Android settings.'**
  String get obPermLater;

  /// No description provided for @obLookTitle.
  ///
  /// In en, this message translates to:
  /// **'Film look on arrival'**
  String get obLookTitle;

  /// No description provided for @obLookBody.
  ///
  /// In en, this message translates to:
  /// **'Pick a look to apply to every photo as it arrives, or none. The original is always kept as it left the camera.'**
  String get obLookBody;

  /// No description provided for @obDoneTitle.
  ///
  /// In en, this message translates to:
  /// **'Ready'**
  String get obDoneTitle;

  /// No description provided for @obDoneBody.
  ///
  /// In en, this message translates to:
  /// **'Switch WiFiSync on in the camera, then start syncing. New shots appear on Home within seconds.'**
  String get obDoneBody;

  /// No description provided for @obDoneBodyUnsupported.
  ///
  /// In en, this message translates to:
  /// **'WiFiSync doesn\'t run on the {model} yet, so no photos will arrive. Everything else is ready.'**
  String obDoneBodyUnsupported(String model);

  /// No description provided for @obSumLanguage.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get obSumLanguage;

  /// No description provided for @obSumCamera.
  ///
  /// In en, this message translates to:
  /// **'Camera'**
  String get obSumCamera;

  /// No description provided for @obSumWifi.
  ///
  /// In en, this message translates to:
  /// **'Camera Wi-Fi'**
  String get obSumWifi;

  /// No description provided for @obSumPermissions.
  ///
  /// In en, this message translates to:
  /// **'Permissions'**
  String get obSumPermissions;

  /// No description provided for @obSumPermsCount.
  ///
  /// In en, this message translates to:
  /// **'{granted} of {total} allowed'**
  String obSumPermsCount(int granted, int total);

  /// No description provided for @obSumLook.
  ///
  /// In en, this message translates to:
  /// **'Film look'**
  String get obSumLook;

  /// No description provided for @obChange.
  ///
  /// In en, this message translates to:
  /// **'Change'**
  String get obChange;

  /// No description provided for @obStartSyncing.
  ///
  /// In en, this message translates to:
  /// **'Start syncing'**
  String get obStartSyncing;

  /// No description provided for @obLater.
  ///
  /// In en, this message translates to:
  /// **'Later'**
  String get obLater;

  /// No description provided for @obOpenApp.
  ///
  /// In en, this message translates to:
  /// **'Open the app'**
  String get obOpenApp;

  /// No description provided for @obWifiLater.
  ///
  /// In en, this message translates to:
  /// **'Set up later'**
  String get obWifiLater;

  /// No description provided for @obSumWifiLater.
  ///
  /// In en, this message translates to:
  /// **'To do later'**
  String get obSumWifiLater;

  /// No description provided for @obSetUpNow.
  ///
  /// In en, this message translates to:
  /// **'Set up'**
  String get obSetUpNow;

  /// No description provided for @obDoneBodyWifiLater.
  ///
  /// In en, this message translates to:
  /// **'When the camera is on with WiFiSync, connect it from Home or Settings › Camera connection.'**
  String get obDoneBodyWifiLater;

  /// No description provided for @connectCameraHint.
  ///
  /// In en, this message translates to:
  /// **'Connect your camera'**
  String get connectCameraHint;

  /// No description provided for @liveUnreadable.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 photo could not be read from the camera: the others keep coming, and it is asked for again later.} other{{count} photos could not be read from the camera: the others keep coming, and they are asked for again later.}}'**
  String liveUnreadable(int count);

  /// No description provided for @syncSuspendUnprotected.
  ///
  /// In en, this message translates to:
  /// **'WiFiSync\'s sleep protection isn\'t available for this camera\'s internal build: if the camera goes to sleep, WiFiSync may stop. Set the camera\'s power save to the longest time, or turn the camera off and on after it sleeps.'**
  String get syncSuspendUnprotected;

  /// No description provided for @obGroupModsOnly.
  ///
  /// In en, this message translates to:
  /// **'Mods only, from a computer'**
  String get obGroupModsOnly;

  /// No description provided for @obModsOnlyDetail.
  ///
  /// In en, this message translates to:
  /// **'WiFiSync is not built for this camera yet, but the Mod Manager on a computer has mods for it.'**
  String get obModsOnlyDetail;

  /// No description provided for @obCameraModsFirmware.
  ///
  /// In en, this message translates to:
  /// **'Mods for firmware {firmware}, from a computer'**
  String obCameraModsFirmware(String firmware);

  /// No description provided for @obDetectedWifi.
  ///
  /// In en, this message translates to:
  /// **'Detected over Wi-Fi: {camera}'**
  String obDetectedWifi(String camera);

  /// No description provided for @obDetectedUsb.
  ///
  /// In en, this message translates to:
  /// **'Detected over USB: {camera}'**
  String obDetectedUsb(String camera);

  /// No description provided for @obDetectedDiffers.
  ///
  /// In en, this message translates to:
  /// **'The app read a {camera} from this camera, not the one chosen here.'**
  String obDetectedDiffers(String camera);

  /// No description provided for @obUseDetected.
  ///
  /// In en, this message translates to:
  /// **'Use the {model}'**
  String obUseDetected(String model);

  /// No description provided for @obBuildMismatch.
  ///
  /// In en, this message translates to:
  /// **'Over USB the camera reads build {cameraBuild}, but the WiFiSync it last ran was made for build {packageBuild}: it will not switch on. Install the package for build {cameraBuild} (target {target}).'**
  String obBuildMismatch(
    String cameraBuild,
    String packageBuild,
    String target,
  );

  /// No description provided for @obBuildMismatchNoPackage.
  ///
  /// In en, this message translates to:
  /// **'Over USB the camera reads build {cameraBuild}, but the WiFiSync it last ran was made for build {packageBuild}: it will not switch on. No WiFiSync package is made for build {cameraBuild} yet.'**
  String obBuildMismatchNoPackage(String cameraBuild, String packageBuild);

  /// No description provided for @obInstallPackage.
  ///
  /// In en, this message translates to:
  /// **'Your camera runs build {build}: use the WiFiSync package made for it (build target {target}).'**
  String obInstallPackage(String build, String target);

  /// No description provided for @obInstallPackageAny.
  ///
  /// In en, this message translates to:
  /// **'Firmware 2.00 comes in two builds: {first}, and {second}, the one Sony\'s public updater installs. Each has its own WiFiSync package: take the one for your camera\'s build.'**
  String obInstallPackageAny(String first, String second);

  /// No description provided for @obCompatTitle.
  ///
  /// In en, this message translates to:
  /// **'What works with the {model}'**
  String obCompatTitle(String model);

  /// No description provided for @obCompatBody.
  ///
  /// In en, this message translates to:
  /// **'WiFiSync, the mod that sends photos to the app, is built for the ILCE-6400 (firmware 2.00) only so far.'**
  String get obCompatBody;

  /// No description provided for @obCompatPhotosTitle.
  ///
  /// In en, this message translates to:
  /// **'Photos over Wi-Fi'**
  String get obCompatPhotosTitle;

  /// No description provided for @obCompatPhotosNo.
  ///
  /// In en, this message translates to:
  /// **'Not yet: WiFiSync is not built for the {model}, so no photos arrive in the app.'**
  String obCompatPhotosNo(String model);

  /// No description provided for @obCompatModsTitle.
  ///
  /// In en, this message translates to:
  /// **'Mods'**
  String get obCompatModsTitle;

  /// No description provided for @obCompatModsYes.
  ///
  /// In en, this message translates to:
  /// **'Yes, from a computer: the Mod Manager has mods for the {model} at firmware {firmware}.'**
  String obCompatModsYes(String model, String firmware);

  /// No description provided for @obCompatModsNo.
  ///
  /// In en, this message translates to:
  /// **'Not yet: the Mod Manager has no mods for the {model}.'**
  String obCompatModsNo(String model);

  /// No description provided for @obCompatLooksTitle.
  ///
  /// In en, this message translates to:
  /// **'Film looks'**
  String get obCompatLooksTitle;

  /// No description provided for @obCompatLooksYes.
  ///
  /// In en, this message translates to:
  /// **'Yes: choose a look now; it applies to photos once a camera sends some.'**
  String get obCompatLooksYes;

  /// No description provided for @obCompatOtherTitle.
  ///
  /// In en, this message translates to:
  /// **'A camera with WiFiSync'**
  String get obCompatOtherTitle;

  /// No description provided for @obCompatOtherYes.
  ///
  /// In en, this message translates to:
  /// **'Recognised when it connects: the app switches to it by itself.'**
  String get obCompatOtherYes;

  /// No description provided for @cameraFirmwareFact.
  ///
  /// In en, this message translates to:
  /// **'FW {version}'**
  String cameraFirmwareFact(String version);

  /// No description provided for @cameraBuildFact.
  ///
  /// In en, this message translates to:
  /// **'(build {build})'**
  String cameraBuildFact(String build);

  /// No description provided for @cameraUnknownBuild.
  ///
  /// In en, this message translates to:
  /// **'WiFiSync, build unknown to this app'**
  String get cameraUnknownBuild;

  /// No description provided for @cameraNotListed.
  ///
  /// In en, this message translates to:
  /// **'{model}, not in the project\'s camera list'**
  String cameraNotListed(String model);

  /// No description provided for @cardNoWifiSync.
  ///
  /// In en, this message translates to:
  /// **'No WiFiSync for this camera yet'**
  String get cardNoWifiSync;

  /// No description provided for @deviceNoWifiSyncTitle.
  ///
  /// In en, this message translates to:
  /// **'WiFiSync isn\'t built for the {model} yet'**
  String deviceNoWifiSyncTitle(String model);

  /// No description provided for @deviceNoWifiSyncBody.
  ///
  /// In en, this message translates to:
  /// **'No photos can arrive from this camera for now. If you have another camera, change it here; a camera that runs WiFiSync is recognised when it connects.'**
  String get deviceNoWifiSyncBody;

  /// No description provided for @changeCamera.
  ///
  /// In en, this message translates to:
  /// **'Change camera'**
  String get changeCamera;

  /// No description provided for @syncAnyway.
  ///
  /// In en, this message translates to:
  /// **'Start syncing anyway'**
  String get syncAnyway;

  /// No description provided for @detectedSourceWifi.
  ///
  /// In en, this message translates to:
  /// **'Detected over Wi-Fi'**
  String get detectedSourceWifi;

  /// No description provided for @detectedSourceUsb.
  ///
  /// In en, this message translates to:
  /// **'Detected over USB'**
  String get detectedSourceUsb;

  /// No description provided for @detectedNone.
  ///
  /// In en, this message translates to:
  /// **'Chosen in the setup, not detected yet'**
  String get detectedNone;

  /// No description provided for @detectedSwitched.
  ///
  /// In en, this message translates to:
  /// **'{camera} detected: the app now uses it instead of the {previous}.'**
  String detectedSwitched(String camera, String previous);

  /// No description provided for @groupCamera.
  ///
  /// In en, this message translates to:
  /// **'Your camera'**
  String get groupCamera;

  /// No description provided for @cameraReadNote.
  ///
  /// In en, this message translates to:
  /// **'The app reads the model and version from the camera: over Wi-Fi when WiFiSync answers, over USB when the Mods tab reads it.'**
  String get cameraReadNote;

  /// No description provided for @kvModel.
  ///
  /// In en, this message translates to:
  /// **'Model'**
  String get kvModel;

  /// No description provided for @kvFirmware.
  ///
  /// In en, this message translates to:
  /// **'Firmware'**
  String get kvFirmware;

  /// No description provided for @kvBuild.
  ///
  /// In en, this message translates to:
  /// **'Build'**
  String get kvBuild;

  /// No description provided for @kvPackage.
  ///
  /// In en, this message translates to:
  /// **'WiFiSync package'**
  String get kvPackage;

  /// No description provided for @kvCardFolder.
  ///
  /// In en, this message translates to:
  /// **'Card folder'**
  String get kvCardFolder;

  /// No description provided for @cardFolderAll.
  ///
  /// In en, this message translates to:
  /// **'All DCF folders'**
  String get cardFolderAll;

  /// No description provided for @historyDetailIdentified.
  ///
  /// In en, this message translates to:
  /// **'{camera} · {photos} · last on {date}'**
  String historyDetailIdentified(String camera, String photos, String date);

  /// No description provided for @syncNowNothing.
  ///
  /// In en, this message translates to:
  /// **'Nothing new on the camera.'**
  String get syncNowNothing;

  /// No description provided for @syncNowComing.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 photo coming} other{{count} photos coming}}'**
  String syncNowComing(int count);

  /// No description provided for @syncNowNotConnected.
  ///
  /// In en, this message translates to:
  /// **'The camera is not connected yet. The app keeps looking for it.'**
  String get syncNowNotConnected;

  /// No description provided for @modsTitle.
  ///
  /// In en, this message translates to:
  /// **'Mods'**
  String get modsTitle;

  /// No description provided for @modsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Add features to your camera, from your phone'**
  String get modsSubtitle;

  /// No description provided for @modsSectionGuides.
  ///
  /// In en, this message translates to:
  /// **'Help'**
  String get modsSectionGuides;

  /// No description provided for @modsSafeTitle.
  ///
  /// In en, this message translates to:
  /// **'Safe by default'**
  String get modsSafeTitle;

  /// No description provided for @modsSafeBody.
  ///
  /// In en, this message translates to:
  /// **'Mods go away when you turn the camera off: it is back to normal. Anything that stays in the camera asks you first and can be undone.'**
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

  /// No description provided for @modsStateOffline.
  ///
  /// In en, this message translates to:
  /// **'Plug in your camera'**
  String get modsStateOffline;

  /// No description provided for @modsStateOfflineHint.
  ///
  /// In en, this message translates to:
  /// **'The phone finds it by itself as soon as it is plugged in.'**
  String get modsStateOfflineHint;

  /// No description provided for @modsNextOffline.
  ///
  /// In en, this message translates to:
  /// **'Charge the camera battery to at least half.\nOn the camera: MENU → Setup → USB Connection → Mass Storage.\nOn the camera: turn Airplane Mode off.\nTurn the camera on, plug a USB-C OTG adapter into the phone, then the camera\'s cable into it.'**
  String get modsNextOffline;

  /// No description provided for @modsStateAttached.
  ///
  /// In en, this message translates to:
  /// **'Camera plugged in'**
  String get modsStateAttached;

  /// No description provided for @modsStateAttachedHint.
  ///
  /// In en, this message translates to:
  /// **'Tap Check the camera. The phone only reads it: nothing is written.'**
  String get modsStateAttachedHint;

  /// No description provided for @modsUsbNextAttached.
  ///
  /// In en, this message translates to:
  /// **'Tap Check the camera.\nIf Android asks for USB access, choose OK.\nWait for Done before you unplug.'**
  String get modsUsbNextAttached;

  /// No description provided for @modsStateFound.
  ///
  /// In en, this message translates to:
  /// **'{model} needs a one-time setup'**
  String modsStateFound(String model);

  /// No description provided for @modsStateFoundHint.
  ///
  /// In en, this message translates to:
  /// **'It is done once, from a computer. After that, mods install from the phone.'**
  String get modsStateFoundHint;

  /// No description provided for @modsNextFound.
  ///
  /// In en, this message translates to:
  /// **'On a computer, open the Mod Manager and follow “Guided Setup” up to “Install on my camera”.\nThe computer asks you to restart the camera once. Follow what it says.\nThen plug the camera back into the phone and tap Check the camera.'**
  String get modsNextFound;

  /// No description provided for @modsUsbNoAnswerNext.
  ///
  /// In en, this message translates to:
  /// **'Already did the computer setup on this camera? Turn the camera\'s Airplane Mode off, restart the camera, then check it again.'**
  String get modsUsbNoAnswerNext;

  /// No description provided for @modsStateHelper.
  ///
  /// In en, this message translates to:
  /// **'{model} is ready: choose your mods'**
  String modsStateHelper(String model);

  /// No description provided for @modsStateHelperHint.
  ///
  /// In en, this message translates to:
  /// **'Tick mods below, then Install. The mod loader goes on with them.'**
  String get modsStateHelperHint;

  /// No description provided for @modsNextHelper.
  ///
  /// In en, this message translates to:
  /// **'Tick the mods you want below, then tap Install.\nThey stay on the camera until you turn it off.'**
  String get modsNextHelper;

  /// No description provided for @modsStateReady.
  ///
  /// In en, this message translates to:
  /// **'{model} is ready'**
  String modsStateReady(String model);

  /// No description provided for @modsStateReadyHint.
  ///
  /// In en, this message translates to:
  /// **'Switch mods on or off on the camera: MENU → Mods.'**
  String get modsStateReadyHint;

  /// No description provided for @modsOnCameraNow.
  ///
  /// In en, this message translates to:
  /// **'On the camera now: {mods}'**
  String modsOnCameraNow(String mods);

  /// No description provided for @modsOnCameraNone.
  ///
  /// In en, this message translates to:
  /// **'No mods on the camera yet.'**
  String get modsOnCameraNone;

  /// No description provided for @modsStateCardMounted.
  ///
  /// In en, this message translates to:
  /// **'Eject the camera\'s card first'**
  String get modsStateCardMounted;

  /// No description provided for @modsNextReady.
  ///
  /// In en, this message translates to:
  /// **'On the camera, press MENU and open the Mods tab to switch features on or off.\nMods go away when the camera turns off. Install them again next time.'**
  String get modsNextReady;

  /// No description provided for @modsStateBlocked.
  ///
  /// In en, this message translates to:
  /// **'Mods can\'t be installed on this {model}'**
  String modsStateBlocked(String model);

  /// No description provided for @modsStateBlockedHint.
  ///
  /// In en, this message translates to:
  /// **'This camera and firmware can\'t take the one-time setup. Nothing was changed.'**
  String get modsStateBlockedHint;

  /// No description provided for @modsNextBlocked.
  ///
  /// In en, this message translates to:
  /// **'Mods cannot be installed on this camera and firmware for now.\nNothing was changed on the camera.'**
  String get modsNextBlocked;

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

  /// No description provided for @modsNextUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Nothing was changed on the camera.\nTo help add this model: on a computer, the Mod Manager can export a read-only diagnostics file (“Tools & Setup”, “Export Onboarding Bundle”).'**
  String get modsNextUnsupported;

  /// No description provided for @modsStateUnavailable.
  ///
  /// In en, this message translates to:
  /// **'The phone could not use its USB port'**
  String get modsStateUnavailable;

  /// No description provided for @modsStateUnavailableHint.
  ///
  /// In en, this message translates to:
  /// **'Close and reopen the app, then plug the camera in again.'**
  String get modsStateUnavailableHint;

  /// No description provided for @modsNextUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Close and reopen the app, then plug the camera in again.\nIf it keeps happening, install mods with the Mod Manager on a computer.'**
  String get modsNextUnavailable;

  /// No description provided for @modsNextStep.
  ///
  /// In en, this message translates to:
  /// **'Next step'**
  String get modsNextStep;

  /// No description provided for @modsComputerTitle.
  ///
  /// In en, this message translates to:
  /// **'One-time setup, on a computer'**
  String get modsComputerTitle;

  /// No description provided for @modsComputerBody.
  ///
  /// In en, this message translates to:
  /// **'The first time, a small USB helper is put on the camera so mods can load. For now this is done from a computer, with the Mod Manager (“Guided Setup”, then “Install on my camera”). “Restore camera to stock” on the computer removes it again.'**
  String get modsComputerBody;

  /// No description provided for @modsComputerDone.
  ///
  /// In en, this message translates to:
  /// **'Already done on this camera.'**
  String get modsComputerDone;

  /// No description provided for @modsDetect.
  ///
  /// In en, this message translates to:
  /// **'Check the camera'**
  String get modsDetect;

  /// No description provided for @modsCheckReadOnly.
  ///
  /// In en, this message translates to:
  /// **'Read only: nothing is written.'**
  String get modsCheckReadOnly;

  /// No description provided for @usbReading.
  ///
  /// In en, this message translates to:
  /// **'Checking the camera. Don\'t unplug it.'**
  String get usbReading;

  /// No description provided for @usbDone.
  ///
  /// In en, this message translates to:
  /// **'Check done. You can unplug the camera, or install mods.'**
  String get usbDone;

  /// No description provided for @modsNothingWritten.
  ///
  /// In en, this message translates to:
  /// **'Read only: nothing was written to the camera.'**
  String get modsNothingWritten;

  /// No description provided for @usbSafetyTitle.
  ///
  /// In en, this message translates to:
  /// **'Before you plug in the camera'**
  String get usbSafetyTitle;

  /// No description provided for @usbSafetyFormat.
  ///
  /// In en, this message translates to:
  /// **'Android may offer to “set up” or format the camera\'s card (“Sony USB drive not supported”). Never accept: it would erase your photos. Close that notification.'**
  String get usbSafetyFormat;

  /// No description provided for @usbSafetyFormatShort.
  ///
  /// In en, this message translates to:
  /// **'Reminder: if Android offers to “set up” the camera\'s card, refuse. It would erase your photos.'**
  String get usbSafetyFormatShort;

  /// No description provided for @usbSafetyAdapter.
  ///
  /// In en, this message translates to:
  /// **'You need a USB-C OTG adapter on the phone, then the camera\'s USB cable. A plain USB-C to micro-USB cable doesn\'t work.'**
  String get usbSafetyAdapter;

  /// No description provided for @usbSafetyThisDevice.
  ///
  /// In en, this message translates to:
  /// **'If Android shows a USB notification, “USB controlled by” must be “This device” (the phone).'**
  String get usbSafetyThisDevice;

  /// No description provided for @usbSafetyUnplug.
  ///
  /// In en, this message translates to:
  /// **'Don\'t unplug while the phone checks or installs. Unplug once it says Done.'**
  String get usbSafetyUnplug;

  /// No description provided for @modsStage.
  ///
  /// In en, this message translates to:
  /// **'{stage, select, card_mounted{Android has opened the camera\'s card, so the phone left the camera alone. Eject the card first: pull down the notifications, tap the USB drive, then Eject. Never tap “set it up”: it would format the card.} unknown_device{This Sony USB device is not a camera in Mass Storage mode, so the phone left it alone. On the camera: MENU → Setup → USB Connection → Mass Storage.} done{Camera checked.} not_read{Camera plugged in, not checked yet.} no_camera{No camera found. Check the cable and that the camera is on.} unsupported_mode{The camera is not in Mass Storage mode. On the camera: MENU → Setup → USB Connection → Mass Storage, then plug it in again.} permission_denied{USB access was refused. Unplug the camera, plug it back in, and choose OK when Android asks.} unplugged{The camera was unplugged.} open_failed{The phone could not open the camera\'s USB port. Unplug the camera, wait 5 seconds, plug it back in.} not_a_camera{This USB device is not a Sony camera.} transport_error{The USB exchange failed. Unplug and replug the camera.} other{The camera could not be checked here.}}'**
  String modsStage(String stage);

  /// No description provided for @modsTroubleNote.
  ///
  /// In en, this message translates to:
  /// **'To ask for help or report a bug: what the phone read, and its log.'**
  String get modsTroubleNote;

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

  /// No description provided for @modsFactBuild.
  ///
  /// In en, this message translates to:
  /// **'Internal build'**
  String get modsFactBuild;

  /// No description provided for @modsFactDebugger.
  ///
  /// In en, this message translates to:
  /// **'USB helper (debugger)'**
  String get modsFactDebugger;

  /// No description provided for @modsFactLoader.
  ///
  /// In en, this message translates to:
  /// **'Mod loader'**
  String get modsFactLoader;

  /// No description provided for @modsFactPhoneFiles.
  ///
  /// In en, this message translates to:
  /// **'Phone\'s mod files'**
  String get modsFactPhoneFiles;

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

  /// No description provided for @modsValuePlugged.
  ///
  /// In en, this message translates to:
  /// **'Plugged in'**
  String get modsValuePlugged;

  /// No description provided for @modsValueNotRead.
  ///
  /// In en, this message translates to:
  /// **'Not checked yet'**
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

  /// No description provided for @modsReachable.
  ///
  /// In en, this message translates to:
  /// **'Answers: {version}'**
  String modsReachable(String version);

  /// No description provided for @modsNotReachable.
  ///
  /// In en, this message translates to:
  /// **'No answer'**
  String get modsNotReachable;

  /// No description provided for @modsCameraProgram.
  ///
  /// In en, this message translates to:
  /// **'Camera program (im.elf)'**
  String get modsCameraProgram;

  /// No description provided for @modsRunning.
  ///
  /// In en, this message translates to:
  /// **'Running, process {pid}'**
  String modsRunning(int pid);

  /// No description provided for @modsFactModFiles.
  ///
  /// In en, this message translates to:
  /// **'Mods on the camera'**
  String get modsFactModFiles;

  /// No description provided for @modsAbsent.
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get modsAbsent;

  /// No description provided for @modsHooks.
  ///
  /// In en, this message translates to:
  /// **'Menu hooks'**
  String get modsHooks;

  /// No description provided for @modsUptime.
  ///
  /// In en, this message translates to:
  /// **'On for'**
  String get modsUptime;

  /// No description provided for @modsUsb.
  ///
  /// In en, this message translates to:
  /// **'USB'**
  String get modsUsb;

  /// No description provided for @modsUnknown.
  ///
  /// In en, this message translates to:
  /// **'Unknown'**
  String get modsUnknown;

  /// No description provided for @modsRawLog.
  ///
  /// In en, this message translates to:
  /// **'Full log'**
  String get modsRawLog;

  /// No description provided for @modsCopyLog.
  ///
  /// In en, this message translates to:
  /// **'Copy log'**
  String get modsCopyLog;

  /// No description provided for @modsLogCopied.
  ///
  /// In en, this message translates to:
  /// **'Log copied'**
  String get modsLogCopied;

  /// No description provided for @modsExportReceipts.
  ///
  /// In en, this message translates to:
  /// **'Share install reports'**
  String get modsExportReceipts;

  /// No description provided for @modsExportedReceipts.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No install reports or logs to share yet.} =1{1 file ready to share.} other{{count} files ready to share.}}'**
  String modsExportedReceipts(int count);

  /// No description provided for @modsRuntimeTitle.
  ///
  /// In en, this message translates to:
  /// **'Choose your mods'**
  String get modsRuntimeTitle;

  /// No description provided for @modsBadgeMemory.
  ///
  /// In en, this message translates to:
  /// **'Until power-off'**
  String get modsBadgeMemory;

  /// No description provided for @modsRuntimeNote.
  ///
  /// In en, this message translates to:
  /// **'They go away when you turn the camera off: install them again next time.'**
  String get modsRuntimeNote;

  /// No description provided for @modsTickToInstall.
  ///
  /// In en, this message translates to:
  /// **'Tick what you want, then tap Install at the bottom.'**
  String get modsTickToInstall;

  /// No description provided for @modsForTarget.
  ///
  /// In en, this message translates to:
  /// **'For {model}, firmware {firmware}. Up to {count} mods on at once.'**
  String modsForTarget(String model, String firmware, int count);

  /// No description provided for @modsOnComputer.
  ///
  /// In en, this message translates to:
  /// **'On the computer: “{name}”'**
  String modsOnComputer(String name);

  /// No description provided for @modsMacWords.
  ///
  /// In en, this message translates to:
  /// **'Exact texts from the computer\'s Mod Manager.'**
  String get modsMacWords;

  /// No description provided for @modsBadgeRecommended.
  ///
  /// In en, this message translates to:
  /// **'Recommended'**
  String get modsBadgeRecommended;

  /// No description provided for @modsStatusVerified.
  ///
  /// In en, this message translates to:
  /// **'Tested on a camera'**
  String get modsStatusVerified;

  /// No description provided for @modsStatusUsable.
  ///
  /// In en, this message translates to:
  /// **'Works, less tested'**
  String get modsStatusUsable;

  /// No description provided for @modsStatusExperimental.
  ///
  /// In en, this message translates to:
  /// **'Experimental'**
  String get modsStatusExperimental;

  /// No description provided for @modsStatusSimulation.
  ///
  /// In en, this message translates to:
  /// **'Only tested in simulation'**
  String get modsStatusSimulation;

  /// No description provided for @modsStatusCustom.
  ///
  /// In en, this message translates to:
  /// **'Your file'**
  String get modsStatusCustom;

  /// No description provided for @modsWorksWith.
  ///
  /// In en, this message translates to:
  /// **'Works with'**
  String get modsWorksWith;

  /// No description provided for @phoneModsNotForCamera.
  ///
  /// In en, this message translates to:
  /// **'Not available for your camera yet'**
  String get phoneModsNotForCamera;

  /// No description provided for @phoneModsNoFileYet.
  ///
  /// In en, this message translates to:
  /// **'No file exists yet for your camera\'s version (firmware {firmware}, internal build {build}).'**
  String phoneModsNoFileYet(String firmware, String build);

  /// No description provided for @phoneModsNoFileModel.
  ///
  /// In en, this message translates to:
  /// **'No file exists yet for the {model} (firmware {firmware}).'**
  String phoneModsNoFileModel(String model, String firmware);

  /// No description provided for @modsComputerOnly.
  ///
  /// In en, this message translates to:
  /// **'Computer only, for now'**
  String get modsComputerOnly;

  /// No description provided for @phoneModsComputerOnlyWhy.
  ///
  /// In en, this message translates to:
  /// **'It can leave a change saved in the camera, and the phone only installs what a restart erases.'**
  String get phoneModsComputerOnlyWhy;

  /// No description provided for @phoneModsNotInBuild.
  ///
  /// In en, this message translates to:
  /// **'Missing from this version of the app'**
  String get phoneModsNotInBuild;

  /// No description provided for @phoneModsNotInBuildWhy.
  ///
  /// In en, this message translates to:
  /// **'This version of the app was built without this mod\'s file.'**
  String get phoneModsNotInBuildWhy;

  /// No description provided for @phoneModsOtherBody.
  ///
  /// In en, this message translates to:
  /// **'The phone only has mod files for the {model} (firmware {firmware}, internal build {build}).'**
  String phoneModsOtherBody(String model, String firmware, String build);

  /// No description provided for @phoneModsBuildsBeforeRead.
  ///
  /// In en, this message translates to:
  /// **'Made for internal build {builds}: the phone checks your camera\'s version before it sends it.'**
  String phoneModsBuildsBeforeRead(String builds);

  /// No description provided for @phoneModsUnknownBuild.
  ///
  /// In en, this message translates to:
  /// **'The phone could not tell your camera\'s internal build, so it sends no file made for one version.'**
  String get phoneModsUnknownBuild;

  /// No description provided for @phoneModsNoLoader.
  ///
  /// In en, this message translates to:
  /// **'Install it from a computer for now: the phone can\'t install mods on the {model} yet.'**
  String phoneModsNoLoader(String model);

  /// No description provided for @modsNotAvailableGroup.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 more mod, not available from this phone} other{{count} more mods, not available from this phone}}'**
  String modsNotAvailableGroup(int count);

  /// No description provided for @modsDevGroup.
  ///
  /// In en, this message translates to:
  /// **'Developer tests'**
  String get modsDevGroup;

  /// No description provided for @modsExclusive.
  ///
  /// In en, this message translates to:
  /// **'Only one {group} mod can be on at a time.'**
  String modsExclusive(String group);

  /// No description provided for @modsAsksFirst.
  ///
  /// In en, this message translates to:
  /// **'Asks you to confirm before it is installed.'**
  String get modsAsksFirst;

  /// No description provided for @modsMoreDetails.
  ///
  /// In en, this message translates to:
  /// **'Details'**
  String get modsMoreDetails;

  /// No description provided for @modsDetailWhat.
  ///
  /// In en, this message translates to:
  /// **'What it does'**
  String get modsDetailWhat;

  /// No description provided for @modsDetailKnow.
  ///
  /// In en, this message translates to:
  /// **'Good to know'**
  String get modsDetailKnow;

  /// No description provided for @modsDetailTested.
  ///
  /// In en, this message translates to:
  /// **'How well it is tested'**
  String get modsDetailTested;

  /// No description provided for @modsDetailWhere.
  ///
  /// In en, this message translates to:
  /// **'Where to install it'**
  String get modsDetailWhere;

  /// No description provided for @modsDetailOnPhone.
  ///
  /// In en, this message translates to:
  /// **'Can be installed from this phone'**
  String get modsDetailOnPhone;

  /// No description provided for @modsDetailPowerOff.
  ///
  /// In en, this message translates to:
  /// **'When you turn the camera off, the mod is erased and the camera is back to normal.'**
  String get modsDetailPowerOff;

  /// No description provided for @modsDetailTick.
  ///
  /// In en, this message translates to:
  /// **'Tick this mod'**
  String get modsDetailTick;

  /// No description provided for @modsDetailUntick.
  ///
  /// In en, this message translates to:
  /// **'Untick this mod'**
  String get modsDetailUntick;

  /// No description provided for @modsDetailRemove.
  ///
  /// In en, this message translates to:
  /// **'To remove it sooner: switch it off in MENU → Mods, untick it here and tap Install. Or simply turn the camera off.'**
  String get modsDetailRemove;

  /// No description provided for @modsCatalogText.
  ///
  /// In en, this message translates to:
  /// **'Details from the computer Mod Manager'**
  String get modsCatalogText;

  /// No description provided for @modsMacTitle.
  ///
  /// In en, this message translates to:
  /// **'Title'**
  String get modsMacTitle;

  /// No description provided for @modsMacSummary.
  ///
  /// In en, this message translates to:
  /// **'Summary'**
  String get modsMacSummary;

  /// No description provided for @modsMacWarning.
  ///
  /// In en, this message translates to:
  /// **'Warning'**
  String get modsMacWarning;

  /// No description provided for @modsMacStatus.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get modsMacStatus;

  /// No description provided for @modsMacIfMissing.
  ///
  /// In en, this message translates to:
  /// **'If missing'**
  String get modsMacIfMissing;

  /// No description provided for @modsFile.
  ///
  /// In en, this message translates to:
  /// **'File'**
  String get modsFile;

  /// No description provided for @modsPersistence.
  ///
  /// In en, this message translates to:
  /// **'How long it lasts'**
  String get modsPersistence;

  /// No description provided for @modsPhoneFile.
  ///
  /// In en, this message translates to:
  /// **'Phone\'s file'**
  String get modsPhoneFile;

  /// No description provided for @modsPhoneNote.
  ///
  /// In en, this message translates to:
  /// **'Phone app note'**
  String get modsPhoneNote;

  /// No description provided for @modsInEnglish.
  ///
  /// In en, this message translates to:
  /// **'Original text (English)'**
  String get modsInEnglish;

  /// No description provided for @modsMacSays.
  ///
  /// In en, this message translates to:
  /// **'On the computer:'**
  String get modsMacSays;

  /// No description provided for @modsUndoable.
  ///
  /// In en, this message translates to:
  /// **'Can be undone from the computer: {restore}.'**
  String modsUndoable(String restore);

  /// No description provided for @phoneModsCustomTitle.
  ///
  /// In en, this message translates to:
  /// **'Your own .mod files (advanced)'**
  String get phoneModsCustomTitle;

  /// No description provided for @phoneModsCustomIntro.
  ///
  /// In en, this message translates to:
  /// **'For a mod someone sent you, or that you built yourself.'**
  String get phoneModsCustomIntro;

  /// No description provided for @phoneModsCustomNote.
  ///
  /// In en, this message translates to:
  /// **'A .mod file doesn\'t say which camera it was made for: only add files made for your {model}, firmware {firmware} (internal build {build}).'**
  String phoneModsCustomNote(String model, String firmware, String build);

  /// No description provided for @phoneModsCustomNoteModel.
  ///
  /// In en, this message translates to:
  /// **'A .mod file doesn\'t say which camera it was made for: only add files made for your {model}, firmware {firmware}.'**
  String phoneModsCustomNoteModel(String model, String firmware);

  /// No description provided for @phoneModsNotOfficial.
  ///
  /// In en, this message translates to:
  /// **'Not from the official release'**
  String get phoneModsNotOfficial;

  /// No description provided for @phoneModsAddCustom.
  ///
  /// In en, this message translates to:
  /// **'Add a .mod file'**
  String get phoneModsAddCustom;

  /// No description provided for @phoneModsAddCustomHelp.
  ///
  /// In en, this message translates to:
  /// **'Pick it on your phone. The app checks it the same way as the computer before anything is sent.'**
  String get phoneModsAddCustomHelp;

  /// No description provided for @phoneModsCustomSummary.
  ///
  /// In en, this message translates to:
  /// **'Your file · {size}'**
  String phoneModsCustomSummary(String size);

  /// No description provided for @phoneModsOldFormat.
  ///
  /// In en, this message translates to:
  /// **'Old mod format (v1)'**
  String get phoneModsOldFormat;

  /// No description provided for @phoneModsAutoOn.
  ///
  /// In en, this message translates to:
  /// **'Switches on by itself'**
  String get phoneModsAutoOn;

  /// No description provided for @phoneModsRemoveCustom.
  ///
  /// In en, this message translates to:
  /// **'Remove {name}'**
  String phoneModsRemoveCustom(String name);

  /// No description provided for @phoneModsAdded.
  ///
  /// In en, this message translates to:
  /// **'Added: {name}'**
  String phoneModsAdded(String name);

  /// No description provided for @phoneModsRefused.
  ///
  /// In en, this message translates to:
  /// **'Not added: {reason}'**
  String phoneModsRefused(String reason);

  /// No description provided for @phoneModsRefusedNotMod.
  ///
  /// In en, this message translates to:
  /// **'Only .mod files can be added.'**
  String get phoneModsRefusedNotMod;

  /// No description provided for @phoneModsRefusedName.
  ///
  /// In en, this message translates to:
  /// **'The file name must end in .mod and use only letters, numbers, dots, dashes and underscores.'**
  String get phoneModsRefusedName;

  /// No description provided for @phoneModsRefusedReserved.
  ///
  /// In en, this message translates to:
  /// **'A built-in mod already uses this file name. Rename your file.'**
  String get phoneModsRefusedReserved;

  /// No description provided for @phoneModsRefusedInvalid.
  ///
  /// In en, this message translates to:
  /// **'This file is damaged, or it is not a mod the camera can load.'**
  String get phoneModsRefusedInvalid;

  /// No description provided for @phoneModsRefusedComputerOnly.
  ///
  /// In en, this message translates to:
  /// **'Arrivederci is installed from a computer only: it can leave a color change saved in the camera.'**
  String get phoneModsRefusedComputerOnly;

  /// No description provided for @phoneModsRefusedRead.
  ///
  /// In en, this message translates to:
  /// **'The phone could not read or save this file. Try again.'**
  String get phoneModsRefusedRead;

  /// No description provided for @phoneModsNoPicker.
  ///
  /// In en, this message translates to:
  /// **'No file picker on this phone.'**
  String get phoneModsNoPicker;

  /// No description provided for @modsTweaksTitle.
  ///
  /// In en, this message translates to:
  /// **'Permanent changes'**
  String get modsTweaksTitle;

  /// No description provided for @modsBadgePermanent.
  ///
  /// In en, this message translates to:
  /// **'Stays after power-off'**
  String get modsBadgePermanent;

  /// No description provided for @modsTweaksIntro.
  ///
  /// In en, this message translates to:
  /// **'They stay in the camera after you turn it off. They are made, and undone, from a computer only.'**
  String get modsTweaksIntro;

  /// No description provided for @modsTweaksComputerOnly.
  ///
  /// In en, this message translates to:
  /// **'On a computer'**
  String get modsTweaksComputerOnly;

  /// No description provided for @modsPermWhyTitle.
  ///
  /// In en, this message translates to:
  /// **'Why not from the phone'**
  String get modsPermWhyTitle;

  /// No description provided for @modsPermWhy.
  ///
  /// In en, this message translates to:
  /// **'The phone only installs what a restart erases. These changes stay in the camera\'s saved settings, so they are made with the computer\'s Mod Manager, which keeps a list of what it changed in order to undo it.'**
  String get modsPermWhy;

  /// No description provided for @modsPermHowTitle.
  ///
  /// In en, this message translates to:
  /// **'How to do it on the computer'**
  String get modsPermHowTitle;

  /// No description provided for @modsPermStepConnect.
  ///
  /// In en, this message translates to:
  /// **'Plug the camera into the computer and open the Mod Manager. It opens on “{guided}”; step 1, “{connect}”, tells you what to set on the camera.'**
  String modsPermStepConnect(String guided, String connect);

  /// No description provided for @modsPermStepAdvanced.
  ///
  /// In en, this message translates to:
  /// **'In the left column, under “{safe}”, tick “{advanced}”. Then open “{tab}”.'**
  String modsPermStepAdvanced(String safe, String advanced, String tab);

  /// No description provided for @modsPermStepSwitch.
  ///
  /// In en, this message translates to:
  /// **'In “{section}”, switch on the tweaks you want, then click “{install}” at the bottom of the window.'**
  String modsPermStepSwitch(String section, String install);

  /// No description provided for @modsPermStepConfirm.
  ///
  /// In en, this message translates to:
  /// **'The window “{title}” lists each change saved in the camera. Tick “{check}”, then click “{button}”.'**
  String modsPermStepConfirm(String title, String check, String button);

  /// No description provided for @modsPermFirstTime.
  ///
  /// In en, this message translates to:
  /// **'If mods are switched on too and the one-time setup was never done on this camera, that window also lists “{setup}”: the computer then asks you to restart the camera once.'**
  String modsPermFirstTime(String setup);

  /// No description provided for @modsPermShortcut.
  ///
  /// In en, this message translates to:
  /// **'The easiest way, for “{tweak}”: in “{guided}”, step 2, choose “{preset}”, click “{install}”, then confirm. This also installs the “{recommended}” mods.'**
  String modsPermShortcut(
    String tweak,
    String guided,
    String preset,
    String install,
    String recommended,
  );

  /// No description provided for @modsPermUndo.
  ///
  /// In en, this message translates to:
  /// **'To undo, camera plugged into the computer: in “{guided}”, “{section}”, click “{undoLast}” or “{restore}”, then turn the camera off and on.'**
  String modsPermUndo(
    String guided,
    String section,
    String undoLast,
    String restore,
  );

  /// No description provided for @phoneModsIntro.
  ///
  /// In en, this message translates to:
  /// **'Untick a mod to remove it from the camera.'**
  String get phoneModsIntro;

  /// No description provided for @phoneModsFor.
  ///
  /// In en, this message translates to:
  /// **'{model} · firmware {firmware} · internal build {build}'**
  String phoneModsFor(String model, String firmware, String build);

  /// No description provided for @phoneModsForModel.
  ///
  /// In en, this message translates to:
  /// **'{model} · firmware {firmware}'**
  String phoneModsForModel(String model, String firmware);

  /// No description provided for @phoneModsInstallSelected.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{Install} =1{Install 1 mod} other{Install {count} mods}}'**
  String phoneModsInstallSelected(int count);

  /// No description provided for @phoneModsNeedsScan.
  ///
  /// In en, this message translates to:
  /// **'Check the camera first.'**
  String get phoneModsNeedsScan;

  /// No description provided for @phoneModsReadyNote.
  ///
  /// In en, this message translates to:
  /// **'Ready. Nothing is written before you confirm.'**
  String get phoneModsReadyNote;

  /// No description provided for @phoneModsNoneSelected.
  ///
  /// In en, this message translates to:
  /// **'Tick at least one mod. To remove them all, just turn the camera off.'**
  String get phoneModsNoneSelected;

  /// No description provided for @phoneModsBlockedNote.
  ///
  /// In en, this message translates to:
  /// **'Can\'t install now: {reason}'**
  String phoneModsBlockedNote(String reason);

  /// No description provided for @phoneModsIdentityUnconfirmed.
  ///
  /// In en, this message translates to:
  /// **'The phone could not confirm this is a {model} with firmware {firmware}, so it won\'t write anything. Unplug the camera, plug it back in, and check it again.'**
  String phoneModsIdentityUnconfirmed(String model, String firmware);

  /// No description provided for @phoneModsPlanTitle.
  ///
  /// In en, this message translates to:
  /// **'Before you install'**
  String get phoneModsPlanTitle;

  /// No description provided for @phoneModsChangesTitle.
  ///
  /// In en, this message translates to:
  /// **'What changes'**
  String get phoneModsChangesTitle;

  /// No description provided for @phoneModsCopy.
  ///
  /// In en, this message translates to:
  /// **'Added to the camera'**
  String get phoneModsCopy;

  /// No description provided for @phoneModsKeep.
  ///
  /// In en, this message translates to:
  /// **'Already on the camera, unchanged'**
  String get phoneModsKeep;

  /// No description provided for @phoneModsKeptTitle.
  ///
  /// In en, this message translates to:
  /// **'Installed from the computer, kept (the phone can\'t install them)'**
  String get phoneModsKeptTitle;

  /// No description provided for @phoneModsRemoveTitle.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Removed from the camera} other{These {count} mods are removed from the camera}}'**
  String phoneModsRemoveTitle(int count);

  /// No description provided for @phoneModsRemoveSafe.
  ///
  /// In en, this message translates to:
  /// **'Your photos and the card are not touched.'**
  String get phoneModsRemoveSafe;

  /// No description provided for @phoneModsRemoveExplain.
  ///
  /// In en, this message translates to:
  /// **'They are on the camera but not ticked. Tick them to keep them. If one is switched on in MENU → Mods, switch it off first, or the phone stops before writing anything.'**
  String get phoneModsRemoveExplain;

  /// No description provided for @phoneModsKnowTitle.
  ///
  /// In en, this message translates to:
  /// **'Good to know'**
  String get phoneModsKnowTitle;

  /// No description provided for @phoneModsWhat.
  ///
  /// In en, this message translates to:
  /// **'What happens: the phone puts the mod loader, then each ticked mod, into the camera\'s working memory. About a minute, more for big mods.'**
  String get phoneModsWhat;

  /// No description provided for @installWhere.
  ///
  /// In en, this message translates to:
  /// **'Where: only in the camera\'s working memory. Nothing on the memory card, nothing in the camera\'s saved settings.'**
  String get installWhere;

  /// No description provided for @installWhereTech.
  ///
  /// In en, this message translates to:
  /// **'Technically: files in /tmp_bt and a few patches in the running camera program (im.elf), both in RAM.'**
  String get installWhereTech;

  /// No description provided for @phoneModsUndo.
  ///
  /// In en, this message translates to:
  /// **'To undo: turn the camera off. Everything copied is erased; there is nothing to restore, unless a warning below says otherwise.'**
  String get phoneModsUndo;

  /// No description provided for @phoneModsCheckedShort.
  ///
  /// In en, this message translates to:
  /// **'The phone checks every file and the camera before writing, and stops if anything doesn\'t match.'**
  String get phoneModsCheckedShort;

  /// No description provided for @phoneModsCheckedTitle.
  ///
  /// In en, this message translates to:
  /// **'What the phone checks'**
  String get phoneModsCheckedTitle;

  /// No description provided for @phoneModsChecked.
  ///
  /// In en, this message translates to:
  /// **'Checked before writing: the fingerprints (SHA-256) of Mod Loader and of each catalog mod, each custom file again with the Mod Manager\'s checks, the camera model and its software layout. The installer then checks the camera program\'s exact bytes and stops if anything differs.'**
  String get phoneModsChecked;

  /// No description provided for @installRules.
  ///
  /// In en, this message translates to:
  /// **'Battery above half. Don\'t unplug the camera, and keep this screen open until it says Done.'**
  String get installRules;

  /// No description provided for @phoneModsWarnings.
  ///
  /// In en, this message translates to:
  /// **'Read before you continue'**
  String get phoneModsWarnings;

  /// No description provided for @phoneModsWarningLine.
  ///
  /// In en, this message translates to:
  /// **'{mod}: {warning}'**
  String phoneModsWarningLine(String mod, String warning);

  /// No description provided for @installBatteryOk.
  ///
  /// In en, this message translates to:
  /// **'The camera battery is above half'**
  String get installBatteryOk;

  /// No description provided for @phoneModsAcknowledge.
  ///
  /// In en, this message translates to:
  /// **'I have read the warnings above'**
  String get phoneModsAcknowledge;

  /// No description provided for @installContinue.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get installContinue;

  /// No description provided for @installConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Write to the camera now?'**
  String get installConfirmTitle;

  /// No description provided for @phoneModsConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'{copy, plural, =0{The mod loader goes into the camera\'s working memory} =1{The mod loader and 1 mod go into the camera\'s working memory} other{The mod loader and {copy} mods go into the camera\'s working memory}}{remove, plural, =0{.} =1{, 1 is removed.} other{, {remove} are removed.}} Turning the camera off erases them.'**
  String phoneModsConfirmBody(int copy, int remove);

  /// No description provided for @phoneModsConfirmWarnings.
  ///
  /// In en, this message translates to:
  /// **'Warnings you read: {titles}'**
  String phoneModsConfirmWarnings(String titles);

  /// No description provided for @modsInstall.
  ///
  /// In en, this message translates to:
  /// **'Install on the camera'**
  String get modsInstall;

  /// No description provided for @phoneModsProgressTitle.
  ///
  /// In en, this message translates to:
  /// **'Installing mods'**
  String get phoneModsProgressTitle;

  /// No description provided for @installStep.
  ///
  /// In en, this message translates to:
  /// **'{step, select, scan{Checking the camera} verify{Checking the files} mlv2_sync{Copying to the camera} receipt{Saving the install report} other{Working}}'**
  String installStep(String step);

  /// No description provided for @installUploaded.
  ///
  /// In en, this message translates to:
  /// **'{name}: {percent} %'**
  String installUploaded(String name, int percent);

  /// No description provided for @modsLoaderName.
  ///
  /// In en, this message translates to:
  /// **'Mod loader'**
  String get modsLoaderName;

  /// No description provided for @installDoNotUnplug.
  ///
  /// In en, this message translates to:
  /// **'Do not unplug the camera. Keep this screen open.'**
  String get installDoNotUnplug;

  /// No description provided for @installDoneTitle.
  ///
  /// In en, this message translates to:
  /// **'Mods installed'**
  String get installDoneTitle;

  /// No description provided for @phoneModsDoneBody.
  ///
  /// In en, this message translates to:
  /// **'On the camera: MENU → Mods, then switch each mod on. They go away when you turn the camera off.'**
  String get phoneModsDoneBody;

  /// No description provided for @phoneModsOutcome.
  ///
  /// In en, this message translates to:
  /// **'{outcome, select, installed{Installed} alreadyThere{Already on the camera} removed{Removed} keptFromComputer{Kept (installed from the computer)} openMenu{Updated: open MENU on the camera} other{Not done}}'**
  String phoneModsOutcome(String outcome);

  /// No description provided for @phoneModsReloadPending.
  ///
  /// In en, this message translates to:
  /// **'{name}: updated. Open MENU on the camera to load the new version.'**
  String phoneModsReloadPending(String name);

  /// No description provided for @installReceiptSaved.
  ///
  /// In en, this message translates to:
  /// **'An install report is kept on the phone. To send it to a computer: Technical details, Share install reports.'**
  String get installReceiptSaved;

  /// No description provided for @phoneModsBlockedTitle.
  ///
  /// In en, this message translates to:
  /// **'Can\'t install right now'**
  String get phoneModsBlockedTitle;

  /// No description provided for @phoneModsNothingToDo.
  ///
  /// In en, this message translates to:
  /// **'Nothing to change: the camera already has these mods and the mod loader is running.'**
  String get phoneModsNothingToDo;

  /// No description provided for @installFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'Install stopped'**
  String get installFailedTitle;

  /// No description provided for @installFailedNothing.
  ///
  /// In en, this message translates to:
  /// **'Nothing was written to the camera.'**
  String get installFailedNothing;

  /// No description provided for @installFailedRam.
  ///
  /// In en, this message translates to:
  /// **'Nothing permanent was changed. Some files were copied into the camera\'s working memory: turn the camera off and on to erase them.'**
  String get installFailedRam;

  /// No description provided for @installStoppedAt.
  ///
  /// In en, this message translates to:
  /// **'Stopped at: {step}'**
  String installStoppedAt(String step);

  /// No description provided for @modsErrNotRead.
  ///
  /// In en, this message translates to:
  /// **'Check the camera first, then try again. Nothing was written.'**
  String get modsErrNotRead;

  /// No description provided for @modsErrNotReady.
  ///
  /// In en, this message translates to:
  /// **'The camera is no longer ready (unplugged or changed). Check it again. Nothing was written.'**
  String get modsErrNotReady;

  /// No description provided for @modsErrBusy.
  ///
  /// In en, this message translates to:
  /// **'Wait: the phone is still busy with the camera.'**
  String get modsErrBusy;

  /// No description provided for @modsErrNoLoader.
  ///
  /// In en, this message translates to:
  /// **'This version of the app is missing the mod loader files. Nothing was written.'**
  String get modsErrNoLoader;

  /// No description provided for @modsErrPlanNotShown.
  ///
  /// In en, this message translates to:
  /// **'The summary for these mods wasn\'t shown, so nothing was written. Tap Install again.'**
  String get modsErrPlanNotShown;

  /// No description provided for @modsErrOtherCamera.
  ///
  /// In en, this message translates to:
  /// **'Another camera is plugged in. Check it first. Nothing was written.'**
  String get modsErrOtherCamera;

  /// No description provided for @modsErrCardMounted.
  ///
  /// In en, this message translates to:
  /// **'Android has opened the camera\'s card. Eject it first: pull down the notifications, tap the USB drive, then Eject (or Settings, Storage). Never tap “set it up”: it would format the card. Then check the camera again. Nothing was sent to the camera.'**
  String get modsErrCardMounted;

  /// No description provided for @modsErrNoPermission.
  ///
  /// In en, this message translates to:
  /// **'USB access is not allowed. Check the camera again and choose OK when Android asks. Nothing was written.'**
  String get modsErrNoPermission;

  /// No description provided for @modsErrOpenFailed.
  ///
  /// In en, this message translates to:
  /// **'The phone could not open the camera\'s USB port. Unplug it, wait 5 seconds, plug it back in. Nothing was written.'**
  String get modsErrOpenFailed;

  /// No description provided for @modsErrUsbNothing.
  ///
  /// In en, this message translates to:
  /// **'The USB connection dropped. Unplug the camera, plug it back in, then try again. Nothing was written.'**
  String get modsErrUsbNothing;

  /// No description provided for @modsErrUsbWrote.
  ///
  /// In en, this message translates to:
  /// **'The USB connection dropped during the install. Turn the camera off and on: what was copied is erased.'**
  String get modsErrUsbWrote;

  /// No description provided for @modsErrUnplugged.
  ///
  /// In en, this message translates to:
  /// **'{wrote, select, yes{The camera was unplugged during the install. Turn it off and on: what was copied is erased.} other{The camera was unplugged during the install. Turn it off and on. Nothing was written.}}'**
  String modsErrUnplugged(String wrote);

  /// No description provided for @modsErrCameraChanged.
  ///
  /// In en, this message translates to:
  /// **'The camera changed since it was checked. Check it again. Nothing was written.'**
  String get modsErrCameraChanged;

  /// No description provided for @modsErrNeedsComputer.
  ///
  /// In en, this message translates to:
  /// **'This camera first needs the one-time setup, done from a computer with the Mod Manager.'**
  String get modsErrNeedsComputer;

  /// No description provided for @modsErrIdentity.
  ///
  /// In en, this message translates to:
  /// **'Read: model {readModel}, product code {code}, firmware {readFirmware}.'**
  String modsErrIdentity(String readModel, String code, String readFirmware);

  /// No description provided for @modsErrNoRoom.
  ///
  /// In en, this message translates to:
  /// **'Not enough room in the camera\'s working memory for this install. Turn the camera off and on (that empties it), then check it again. Nothing was written.'**
  String get modsErrNoRoom;

  /// No description provided for @modsErrMemoryFull.
  ///
  /// In en, this message translates to:
  /// **'The camera\'s working memory is full. Nothing was copied. Turn the camera off and on (that empties it), then check it again.'**
  String get modsErrMemoryFull;

  /// No description provided for @modsErrNotRam.
  ///
  /// In en, this message translates to:
  /// **'The phone stopped: on this camera, a restart would not erase what it copies, and a phone install must always be undone by a restart. {wrote, select, yes{No file was copied.} other{Nothing was written.}} Turn the camera off and on, then check it again.'**
  String modsErrNotRam(String wrote);

  /// No description provided for @modsErrAirplane.
  ///
  /// In en, this message translates to:
  /// **'The camera refused the copy. On the camera, turn Airplane Mode off, then try again.'**
  String get modsErrAirplane;

  /// No description provided for @modsErrModOnBefore.
  ///
  /// In en, this message translates to:
  /// **'This install would remove {names} from the camera, but a mod is still switched on. On the camera: MENU → Mods, switch every mod off, or turn the camera off and on; then check it again. Nothing was written.'**
  String modsErrModOnBefore(String names);

  /// No description provided for @modsErrModOnMid.
  ///
  /// In en, this message translates to:
  /// **'A mod was switched on during the install, so {names} was not removed and the install stopped. What was copied is only in working memory. On the camera: MENU → Mods, switch every mod off, or turn the camera off and on; then check it again.'**
  String modsErrModOnMid(String names);

  /// No description provided for @modsErrUnknownState.
  ///
  /// In en, this message translates to:
  /// **'The camera is in a state the installer doesn\'t recognize, so it stopped. Turn the camera off and on, then try again.'**
  String get modsErrUnknownState;

  /// No description provided for @modsErrFileCheck.
  ///
  /// In en, this message translates to:
  /// **'A mod file failed its check, so it was not sent. Reinstall the app.'**
  String get modsErrFileCheck;

  /// No description provided for @modsErrReload.
  ///
  /// In en, this message translates to:
  /// **'A mod could not be reloaded. Turn the camera off and on, then install again.'**
  String get modsErrReload;

  /// No description provided for @modsErrExclusive.
  ///
  /// In en, this message translates to:
  /// **'{a} and {b} can\'t both be on: untick one.'**
  String modsErrExclusive(String a, String b);

  /// No description provided for @modsErrTooMany.
  ///
  /// In en, this message translates to:
  /// **'Too many mods ticked ({count}, at most {max}). Untick some.'**
  String modsErrTooMany(int count, int max);

  /// No description provided for @modsErrWrongModel.
  ///
  /// In en, this message translates to:
  /// **'These mods are for another camera model.'**
  String get modsErrWrongModel;

  /// No description provided for @modsErrNoCamera.
  ///
  /// In en, this message translates to:
  /// **'No camera found in Mass Storage mode. Check the cable, the adapter, and that the camera is on.'**
  String get modsErrNoCamera;

  /// No description provided for @modsErrUnsupported.
  ///
  /// In en, this message translates to:
  /// **'This camera model is not supported yet. Nothing was changed.'**
  String get modsErrUnsupported;

  /// No description provided for @modsErrGeneric.
  ///
  /// In en, this message translates to:
  /// **'The install stopped on an unexpected error.'**
  String get modsErrGeneric;

  /// No description provided for @modsGuideEyebrow.
  ///
  /// In en, this message translates to:
  /// **'Help'**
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
  /// **'Mods go away when you turn the camera off: it is back to normal.\nPermanent changes stay in the camera. Each one asks you first, and the computer can undo it.\nYou switch mods on and off on the camera itself, in MENU → Mods.\nThe phone installs mods. Permanent changes and the one-time setup are done on a computer.'**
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
  /// **'Cable, adapter and other apps.'**
  String get guideNotFoundSummary;

  /// No description provided for @guideNotFoundBody.
  ///
  /// In en, this message translates to:
  /// **'Use the cable that came with the camera. Some cables only charge and can\'t carry data.\nPlug the OTG adapter straight into the phone, without a USB hub.\nClose other apps that use the camera, such as Imaging Edge or a photo import.\nUnplug the cable, wait 5 seconds, and plug it back in.'**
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
  /// **'On the camera, press MENU and open the Mods tab to switch features on or off.\nMods go away when the camera turns off. Install them again next time.\nArrivederci: always switch it off in MENU → Mods before you power off, or its color change is saved in the camera.'**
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
  /// **'On the computer, the Mod Manager\'s “What changed & undo” lists every saved change it made on your camera.\n“Undo last install” undoes the most recent install.\n“Restore camera to stock” undoes all of them: settings go back to their earlier values and the USB helper is removed.\nMods need nothing: turning the camera off erases them.\nA color change saved by Arrivederci (camera turned off with it on) can\'t be undone automatically yet.'**
  String get guideUndoBody;

  /// No description provided for @modTitleMenuTouchFull.
  ///
  /// In en, this message translates to:
  /// **'Touch menus'**
  String get modTitleMenuTouchFull;

  /// No description provided for @modPlainMenuTouchFull.
  ///
  /// In en, this message translates to:
  /// **'Use the touchscreen in the camera menus: tap tabs and options, swipe to scroll.'**
  String get modPlainMenuTouchFull;

  /// No description provided for @modTitleArrivederci.
  ///
  /// In en, this message translates to:
  /// **'ARRI look for S-Log3 video'**
  String get modTitleArrivederci;

  /// No description provided for @modPlainArrivederci.
  ///
  /// In en, this message translates to:
  /// **'ARRI\'s classic film colors and curve for your S-Log3 video.'**
  String get modPlainArrivederci;

  /// No description provided for @modWarnArrivederci.
  ///
  /// In en, this message translates to:
  /// **'For video with the S-Log3 picture profile. Switch it off in MENU → Mods before you power off the camera, or its colors stay saved in the camera.'**
  String get modWarnArrivederci;

  /// No description provided for @modTitleRearLcd60fps.
  ///
  /// In en, this message translates to:
  /// **'Smoother rear screen'**
  String get modTitleRearLcd60fps;

  /// No description provided for @modPlainRearLcd60fps.
  ///
  /// In en, this message translates to:
  /// **'Live view on the rear screen at 60 frames per second instead of 30. The viewfinder keeps its quality.'**
  String get modPlainRearLcd60fps;

  /// No description provided for @modTitleModsTabLook.
  ///
  /// In en, this message translates to:
  /// **'Mods tab icon'**
  String get modTitleModsTabLook;

  /// No description provided for @modPlainModsTabLook.
  ///
  /// In en, this message translates to:
  /// **'Gives the Mods tab of the camera menu its own icon instead of a star.'**
  String get modPlainModsTabLook;

  /// No description provided for @modKnowModsTabLook.
  ///
  /// In en, this message translates to:
  /// **'Switches on by itself once installed.'**
  String get modKnowModsTabLook;

  /// No description provided for @modTitleOpenGateSensor.
  ///
  /// In en, this message translates to:
  /// **'Open Gate video, step 1'**
  String get modTitleOpenGateSensor;

  /// No description provided for @modPlainOpenGateSensor.
  ///
  /// In en, this message translates to:
  /// **'Films with the whole 3:2 sensor, saved in the usual 16:9 video file. Try this step first.'**
  String get modPlainOpenGateSensor;

  /// No description provided for @modWarnOpenGateSensor.
  ///
  /// In en, this message translates to:
  /// **'Only tested in simulation so far. Try this step before the full version. Only one Open Gate mod at a time.'**
  String get modWarnOpenGateSensor;

  /// No description provided for @modTitleOpenGate32.
  ///
  /// In en, this message translates to:
  /// **'Open Gate video, 3:2'**
  String get modTitleOpenGate32;

  /// No description provided for @modPlainOpenGate32.
  ///
  /// In en, this message translates to:
  /// **'Records 3:2 Open Gate video at 3240 × 2160.'**
  String get modPlainOpenGate32;

  /// No description provided for @modWarnOpenGate32.
  ///
  /// In en, this message translates to:
  /// **'Only tested in simulation so far. Check step 1 first. Only one Open Gate mod at a time.'**
  String get modWarnOpenGate32;

  /// No description provided for @tweakTitleRecLimit.
  ///
  /// In en, this message translates to:
  /// **'No 30-minute video limit'**
  String get tweakTitleRecLimit;

  /// No description provided for @tweakPlainRecLimit.
  ///
  /// In en, this message translates to:
  /// **'Removes the stop at 29 min 50 s when recording video.'**
  String get tweakPlainRecLimit;

  /// No description provided for @tweakTitleRecLimit4k.
  ///
  /// In en, this message translates to:
  /// **'Longer 4K recording'**
  String get tweakTitleRecLimit4k;

  /// No description provided for @tweakPlainRecLimit4k.
  ///
  /// In en, this message translates to:
  /// **'Extends 4K recording on older bodies capped at 5 minutes.'**
  String get tweakPlainRecLimit4k;

  /// No description provided for @tweakKnowRecLimit4k.
  ///
  /// In en, this message translates to:
  /// **'Only changes something on bodies that have this limit.'**
  String get tweakKnowRecLimit4k;

  /// No description provided for @tweakTitleLanguage.
  ///
  /// In en, this message translates to:
  /// **'All 35 menu languages'**
  String get tweakTitleLanguage;

  /// No description provided for @tweakPlainLanguage.
  ///
  /// In en, this message translates to:
  /// **'Shows all 35 menu languages on region-locked cameras.'**
  String get tweakPlainLanguage;

  /// No description provided for @tweakTitlePalNtscSelector.
  ///
  /// In en, this message translates to:
  /// **'PAL / NTSC choice'**
  String get tweakTitlePalNtscSelector;

  /// No description provided for @tweakPlainPalNtsc.
  ///
  /// In en, this message translates to:
  /// **'Shows the PAL / NTSC choice in the camera\'s Setup menu.'**
  String get tweakPlainPalNtsc;

  /// No description provided for @modTitleOpenGate5400Test.
  ///
  /// In en, this message translates to:
  /// **'Open Gate 5400 test (diagnostic)'**
  String get modTitleOpenGate5400Test;

  /// No description provided for @modPlainOpenGate5400Test.
  ///
  /// In en, this message translates to:
  /// **'Developer test of a 5400 × 3600 sensor read-out.'**
  String get modPlainOpenGate5400Test;

  /// No description provided for @modKnowOpenGate5400Test.
  ///
  /// In en, this message translates to:
  /// **'Diagnostic only. Only one Open Gate mod at a time.'**
  String get modKnowOpenGate5400Test;

  /// No description provided for @modTitleRcrawEnableTest.
  ///
  /// In en, this message translates to:
  /// **'RAW over 8 bits test (diagnostic)'**
  String get modTitleRcrawEnableTest;

  /// No description provided for @modPlainRcrawEnableTest.
  ///
  /// In en, this message translates to:
  /// **'Developer test that switches a RAW setting and writes a log on the camera.'**
  String get modPlainRcrawEnableTest;

  /// No description provided for @modKnowRcrawEnableTest.
  ///
  /// In en, this message translates to:
  /// **'Diagnostic only.'**
  String get modKnowRcrawEnableTest;

  /// No description provided for @modTitleRcrawW2Probe.
  ///
  /// In en, this message translates to:
  /// **'RAW read-only probe (diagnostic)'**
  String get modTitleRcrawW2Probe;

  /// No description provided for @modPlainRcrawW2Probe.
  ///
  /// In en, this message translates to:
  /// **'Developer probe that only reads RAW state, without changing anything.'**
  String get modPlainRcrawW2Probe;

  /// No description provided for @modKnowRcrawW2Probe.
  ///
  /// In en, this message translates to:
  /// **'Diagnostic only.'**
  String get modKnowRcrawW2Probe;

  /// No description provided for @modTitlePhotonBin6mp.
  ///
  /// In en, this message translates to:
  /// **'Low-light 6 MP RAW'**
  String get modTitlePhotonBin6mp;

  /// No description provided for @modPlainPhotonBin6mp.
  ///
  /// In en, this message translates to:
  /// **'Combines neighboring pixels into a 6 MP RAW file for low light, with settings in its own menu.'**
  String get modPlainPhotonBin6mp;

  /// No description provided for @modKnowPhotonBin6mp.
  ///
  /// In en, this message translates to:
  /// **'Experimental, only tested in simulation.'**
  String get modKnowPhotonBin6mp;

  /// No description provided for @modTitleUsbStreamingTest.
  ///
  /// In en, this message translates to:
  /// **'USB streaming test (simulation only)'**
  String get modTitleUsbStreamingTest;

  /// No description provided for @modPlainUsbStreamingTest.
  ///
  /// In en, this message translates to:
  /// **'Developer test for the simulator. It refuses to run on a real camera.'**
  String get modPlainUsbStreamingTest;

  /// No description provided for @modKnowUsbStreamingTest.
  ///
  /// In en, this message translates to:
  /// **'Diagnostic only.'**
  String get modKnowUsbStreamingTest;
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
