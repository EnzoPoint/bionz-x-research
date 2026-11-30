// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for French (`fr`).
class AppLocalizationsFr extends AppLocalizations {
  AppLocalizationsFr([String locale = 'fr']) : super(locale);

  @override
  String get languageName => 'Français';

  @override
  String get languageSystem => 'Système';

  @override
  String get navHome => 'Accueil';

  @override
  String get navLooks => 'Pellicules';

  @override
  String get navGallery => 'Galerie';

  @override
  String get navMods => 'Mods';

  @override
  String get navSettings => 'Réglages';

  @override
  String get close => 'Fermer';

  @override
  String get cancel => 'Annuler';

  @override
  String get save => 'Enregistrer';

  @override
  String get saving => 'Enregistrement…';

  @override
  String get clear => 'Effacer';

  @override
  String get allow => 'Autoriser';

  @override
  String get configure => 'Régler';

  @override
  String get start => 'Démarrer';

  @override
  String get seeAll => 'Tout voir';

  @override
  String get syncNow => 'Synchroniser';

  @override
  String get startBackgroundSync => 'Lancer la synchro';

  @override
  String speed(String value) {
    return '$value Mo/s';
  }

  @override
  String get headConnectedLead => 'Connecté à ';

  @override
  String get headStoppedLead => 'Synchro ';

  @override
  String get headStoppedStrong => 'arrêtée';

  @override
  String get autoApplyTitle => 'Pellicule appliquée à l\'arrivée';

  @override
  String get autoApplyOff => 'Aucune (RAW seul)';

  @override
  String syncedPhotos(int count) {
    return 'Photos synchronisées ($count)';
  }

  @override
  String thisCameraOnly(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Uniquement cet appareil. Les photos de $count autres appareils sont dans la Galerie.',
      one: 'Uniquement cet appareil. Les photos d\'un autre appareil sont dans la Galerie.',
    );
    return '$_temp0';
  }

  @override
  String get emptyTitle => 'Aucune photo pour l\'instant';

  @override
  String get emptyHintHome =>
      'Touchez la carte de l\'appareil pour vous connecter au Wi-Fi 5 GHz de l\'a6400.';

  @override
  String get emptyHintGallery =>
      'Vos photos arrivent ici dès que l\'appareil les envoie.';

  @override
  String get cardTapToStart => 'Touchez pour lancer la synchro';

  @override
  String get syncedLabel => 'synchronisées';

  @override
  String get tooltipSyncDetails => 'Détails de la synchro';

  @override
  String get syncOff => 'La synchro en arrière-plan est arrêtée.';

  @override
  String syncFilesWaiting(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count fichiers en attente sur l\'appareil',
      one: '$count fichier en attente sur l\'appareil',
    );
    return '$_temp0';
  }

  @override
  String get syncUpToDate =>
      'Tout est à jour. Vos nouvelles photos arrivent ici en quelques secondes.';

  @override
  String syncWaitingWifi(String ssid) {
    return 'Recherche de $ssid. Vérifiez que l\'appareil est allumé et que WiFiSync est lancé.';
  }

  @override
  String get syncRawJpegNote =>
      'En RAW+JPEG, une photo fait deux fichiers sur la carte. L\'appareil envoie le meilleur des deux : le RAW.';

  @override
  String syncReceiving(String file) {
    return 'Réception de $file';
  }

  @override
  String syncMoreWaiting(String speed, int count) {
    return '$speed · encore $count en attente sur l\'appareil';
  }

  @override
  String get galleryTitle => 'Galerie';

  @override
  String chipThisCamera(int count) {
    return 'Cet appareil ($count)';
  }

  @override
  String chipCamera(String id, int count) {
    return 'Appareil $id ($count)';
  }

  @override
  String chipAllCameras(int count) {
    return 'Tous les appareils ($count)';
  }

  @override
  String get looksTitle => 'Pellicules';

  @override
  String looksSubtitle(int stocks, int papers) {
    return '$stocks pellicules · $papers papiers de tirage · touchez une carte pour l\'appliquer à l\'arrivée';
  }

  @override
  String get tagCustom => 'PERSO';

  @override
  String get tagAutoApply => 'À L\'ARRIVÉE';

  @override
  String get tagAuto => 'AUTO';

  @override
  String get autoApplyOffCaption =>
      'Aucune pellicule à l\'arrivée : les photos restent telles que l\'appareil les a prises.';

  @override
  String autoApplyCaption(
    String stock,
    String paper,
    int dir,
    int halation,
    int grain,
  ) {
    return 'À l\'arrivée : $stock sur $paper · DIR $dir · Halo $halation · Grain $grain';
  }

  @override
  String get recentEdits => 'Retouches récentes';

  @override
  String get recentEditsSubtitle =>
      'Les photos que vous avez exportées avec une pellicule';

  @override
  String get recentEditsEmpty =>
      'Rien d\'exporté pour l\'instant. Ouvrez une photo, choisissez une pellicule, puis Exporter.';

  @override
  String get actionsLabel => 'Actions';

  @override
  String photoInfo(String size, String kind) {
    return '$size Mo · $kind';
  }

  @override
  String get kindRaw => 'RAW 14 bits';

  @override
  String get kindJpeg => 'JPEG';

  @override
  String get editInLookLab => 'Retoucher dans Look Lab';

  @override
  String exportWith(String name) {
    return 'Exporter avec $name';
  }

  @override
  String get exportWithDetail =>
      'Enregistre un JPEG retouché à côté de l\'original';

  @override
  String exportedTo(String path, int ms) {
    return 'Exporté : $path ($ms ms)';
  }

  @override
  String get exportComplete => 'Export terminé.';

  @override
  String get wifiSettings => 'Réglages Wi-Fi';

  @override
  String get kvPipeline => 'Traitement';

  @override
  String lastError(String error) {
    return 'Dernière erreur : $error';
  }

  @override
  String get batteryNotice =>
      'Autorisez l\'usage illimité de la batterie pour continuer écran verrouillé.';

  @override
  String get transferLogs => 'Journal des transferts';

  @override
  String get noLogs => 'Aucun transfert pour l\'instant.';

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
  String get cameraSpecLine => 'ILCE-6400 · APS-C 24 Mpx · Wi-Fi 5 GHz';

  @override
  String get cameraStateOff => 'Non connecté · synchro arrêtée';

  @override
  String cameraStateReceiving(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Connecté · réception de $count photos',
      one: 'Connecté · réception de $count photo',
    );
    return '$_temp0';
  }

  @override
  String get searchingHint =>
      'Vérifiez que l\'appareil est allumé et que WiFiSync est lancé.';

  @override
  String get factWaiting => 'En attente sur l\'appareil';

  @override
  String get factLastPhoto => 'Dernière photo';

  @override
  String get factSpeed => 'Vitesse de transfert';

  @override
  String get factNone => 'Aucune pour l\'instant';

  @override
  String get sinceJustNow => 'à l\'instant';

  @override
  String sinceMinutes(int minutes) {
    return 'il y a $minutes min';
  }

  @override
  String sinceHours(int hours) {
    return 'il y a $hours h';
  }

  @override
  String get startSyncing => 'Lancer la synchro';

  @override
  String get stopSyncing => 'Arrêter la synchro';

  @override
  String get techDetails => 'Détails techniques';

  @override
  String get kvNetwork => 'Réseau Wi-Fi';

  @override
  String get kvChannel => 'Canal';

  @override
  String get kvAddress => 'Adresse';

  @override
  String get kvCameraId => 'Identifiant';

  @override
  String get kvPower => 'Alimentation';

  @override
  String get settingsTitle => 'Réglages';

  @override
  String get settingsSubtitle => 'Appareil et Look Lab';

  @override
  String get groupConnection => 'Connexion à l\'appareil';

  @override
  String get groupTransfer => 'Transfert';

  @override
  String get groupHistory => 'Historique des photos';

  @override
  String get groupBackground => 'Arrière-plan';

  @override
  String get groupStorage => 'Où sont enregistrées vos photos';

  @override
  String get groupLanguage => 'Langue';

  @override
  String get stateConnected => 'Connecté';

  @override
  String get stateWaiting => 'Recherche de votre appareil…';

  @override
  String get headBlockedStrong => 'bloquée';

  @override
  String get tryAgainNow => 'Réessayer maintenant';

  @override
  String get troubleStorageFull => 'Le stockage du téléphone est plein';

  @override
  String get troubleStorageFullHint =>
      'Libérez de la place : les photos arriveront ensuite d\'elles-mêmes.';

  @override
  String get troubleSaveRefused =>
      'Les photos ne peuvent pas être enregistrées sur le téléphone';

  @override
  String get troubleSaveRefusedHint =>
      'Vérifiez que le stockage du téléphone est disponible, puis réessayez.';

  @override
  String get troubleDamaged => 'Une photo est arrivée abîmée';

  @override
  String get troubleDamagedHint =>
      'L\'app la redemande à l\'appareil d\'elle-même.';

  @override
  String get troubleCamera => 'L\'appareil a refusé une photo';

  @override
  String get troubleCameraHint =>
      'Si cela se répète, éteignez puis rallumez WiFiSync sur l\'appareil.';

  @override
  String get troubleOther => 'Les photos ne passent pas';

  @override
  String get troubleOtherHint =>
      'La cause est dans Détails techniques, sur la page de l\'appareil.';

  @override
  String get powerActive => 'allumé';

  @override
  String get powerStandby => 'en veille';

  @override
  String get powerOff => 'éteint';

  @override
  String get headWaitingLead => 'Recherche de votre ';

  @override
  String get connectionHelp =>
      'L\'appareil crée son propre réseau Wi-Fi. Saisissez le nom et le mot de passe qu\'il affiche.';

  @override
  String get fieldWifiName => 'Nom du Wi-Fi de l\'appareil';

  @override
  String get fieldWifiPassword => 'Mot de passe Wi-Fi';

  @override
  String get showPassword => 'Afficher le mot de passe';

  @override
  String get hidePassword => 'Masquer le mot de passe';

  @override
  String get suggestNetwork =>
      'Rejoindre le Wi-Fi de l\'appareil automatiquement';

  @override
  String get suggestNetworkDetail =>
      'Pendant la synchro, et à nouveau quand l\'appareil revient. Le reste du téléphone garde les données mobiles pour internet.';

  @override
  String get advanced => 'Avancé';

  @override
  String get advancedHelp =>
      'À modifier seulement si votre appareil utilise une autre adresse. Par défaut : 192.168.122.1, port 8765.';

  @override
  String get fieldCameraAddress => 'Adresse de l\'appareil';

  @override
  String get fieldPort => 'Port';

  @override
  String get undoChanges => 'Annuler les modifications';

  @override
  String get connectionSaved => 'Connexion à l\'appareil enregistrée.';

  @override
  String get testConnection => 'Tester la connexion';

  @override
  String get testingConnection => 'Test en cours…';

  @override
  String get testingConnectionLong => 'On interroge l\'appareil…';

  @override
  String testOk(String id) {
    return 'L\'appareil $id a répondu. Tout est prêt.';
  }

  @override
  String testOkBand(String id, String band) {
    return 'L\'appareil $id a répondu, en Wi-Fi $band. Tout est prêt.';
  }

  @override
  String get testNotOnCameraWifi =>
      'Votre téléphone n\'est pas sur le Wi-Fi de l\'appareil. Vérifiez le nom et le mot de passe du réseau, puis rejoignez-le dans les Paramètres Wi-Fi d\'Android.';

  @override
  String get testPasswordInvalid =>
      'Ce mot de passe ne peut pas marcher : un mot de passe Wi-Fi compte de 8 à 63 caractères, sans lettres accentuées.';

  @override
  String get testNoAnswer =>
      'L\'appareil ne répond pas. Vérifiez qu\'il est allumé et proche du téléphone.';

  @override
  String get testWifiSyncOff =>
      'Le Wi-Fi de l\'appareil fonctionne, mais WiFiSync n\'est pas lancé. Ouvrez WiFiSync sur l\'appareil.';

  @override
  String get testUnknown =>
      'Le test n\'a pas pu aboutir. Réessayez dans un instant.';

  @override
  String get testOkPlain => 'L\'appareil a répondu. Tout est prêt.';

  @override
  String testOkSyncing(String id) {
    return 'Connecté · synchro en cours avec l\'appareil $id. Les photos arrivent d\'elles-mêmes.';
  }

  @override
  String get testOkSyncOff => 'Lancez la synchro pour recevoir les photos.';

  @override
  String get testBusy =>
      'L\'appareil est là mais occupé à envoyer des photos. Réessayez dans un instant.';

  @override
  String get testCameraError =>
      'L\'appareil a répondu par une erreur. Éteignez puis rallumez WiFiSync sur l\'appareil.';

  @override
  String get testNotOnCameraWifiJoin =>
      'Votre téléphone n\'est pas encore sur le Wi-Fi de l\'appareil. Vérifiez le nom et le mot de passe du réseau, puis connectez-vous d\'ici.';

  @override
  String get addressCustomNotice =>
      'L\'app utilise une autre adresse que celle de l\'appareil.';

  @override
  String get useDefaultAddress => 'Utiliser l\'adresse de l\'appareil';

  @override
  String get defaultAddressRestored => 'Adresse de l\'appareil rétablie.';

  @override
  String get testWrongAddressHint =>
      'Votre téléphone est bien sur le Wi-Fi de l\'appareil, mais l\'app le cherche à une autre adresse.';

  @override
  String get instantPreview => 'Aperçu immédiat des RAW';

  @override
  String get instantPreviewDetail =>
      'Affiche la photo dès la prise de vue grâce à l\'aperçu rapide de l\'appareil, pendant que le RAW 14 bits finit d\'arriver.';

  @override
  String get historyEmpty => 'Aucune photo pour l\'instant';

  @override
  String get historyEmptyDetail =>
      'Les photos apparaissent ici, appareil par appareil, dès qu\'elles arrivent.';

  @override
  String historyCamera(String id) {
    return 'Appareil $id';
  }

  @override
  String historyThisCamera(String id) {
    return 'Appareil $id · cet appareil';
  }

  @override
  String historyDetail(String photos, String date) {
    return '$photos · dernière le $date';
  }

  @override
  String get forget => 'Oublier';

  @override
  String get clearAllHistory => 'Effacer tout l\'historique';

  @override
  String get clearAllHistoryDetail =>
      'Oublier toutes les photos listées, pour tous les appareils.';

  @override
  String get historyNote =>
      'Oublier masque seulement les photos dans les listes de l\'app. Les fichiers restent dans la galerie du téléphone, et l\'app sait qu\'elle les a déjà reçues : elle ne les télécharge pas une seconde fois. Pour supprimer les fichiers, passez par l\'app Galerie.';

  @override
  String get forgetTitle => 'Oublier les photos de cet appareil ?';

  @override
  String forgetBody(String photos, String id) {
    return '$photos de l\'appareil $id quittent la liste de l\'app. Les fichiers restent dans la galerie du téléphone.';
  }

  @override
  String forgotten(String id) {
    return 'Photos de l\'appareil $id oubliées.';
  }

  @override
  String get clearTitle => 'Effacer tout l\'historique ?';

  @override
  String clearBody(String photos) {
    return 'Les $photos quittent la liste de l\'app, pour tous les appareils. Les fichiers restent dans la galerie du téléphone.';
  }

  @override
  String get clearAction => 'Effacer l\'historique';

  @override
  String get historyCleared => 'Historique effacé.';

  @override
  String get batteryTitle => 'Continuer écran éteint';

  @override
  String get batteryOn =>
      'Activé : Android laisse les transferts continuer en arrière-plan.';

  @override
  String get batteryOff =>
      'Android peut suspendre les transferts pour économiser la batterie. Touchez Régler et autorisez l\'usage illimité.';

  @override
  String get storageNow => 'Vos photos sont enregistrées dans';

  @override
  String get storageGalleryDetail =>
      'La galerie du téléphone, album BionzLookLab. Les RAW sont gardés tels que l\'appareil les a créés ; les photos retouchées avec une pellicule sont enregistrées en plus, en JPEG, à côté.';

  @override
  String storageFolderDetail(String gallery) {
    return 'Le dossier que vous avez choisi, visible aussi dans Fichiers. Les RAW sont gardés tels que l\'appareil les a créés ; les photos retouchées avec une pellicule sont enregistrées en JPEG dans $gallery.';
  }

  @override
  String storageUnavailable(String gallery) {
    return 'Dossier indisponible, les photos vont dans $gallery. Choisissez-le de nouveau, ou un autre dossier.';
  }

  @override
  String get storageChoose => 'Choisir un dossier';

  @override
  String get storageOpenInFiles => 'Ouvrir dans Fichiers';

  @override
  String get storageUseGallery => 'Revenir à la galerie';

  @override
  String storageSavedIn(String place) {
    return 'Les photos seront enregistrées dans $place.';
  }

  @override
  String get storageRefused =>
      'Ce dossier ne peut pas être utilisé. Choisissez-en un autre.';

  @override
  String get storageOpenFailed =>
      'Aucune application ne peut ouvrir ce dossier.';

  @override
  String get storageSdCard => 'Carte SD';

  @override
  String get storagePhoneRoot => 'Mémoire du téléphone';

  @override
  String get storageChosenFolder => 'Dossier choisi';

  @override
  String get editorCancel => 'Annuler';

  @override
  String get editorUndo => 'Annuler l\'action';

  @override
  String get editorRedo => 'Rétablir';

  @override
  String get editorExport => 'Exporter';

  @override
  String get tooltipHistogram => 'Histogramme';

  @override
  String get tooltipSplit => 'Avant / après côte à côte';

  @override
  String get tooltipHoldOriginal => 'Maintenir pour voir l\'original';

  @override
  String get badgePreview => 'APERÇU';

  @override
  String get badgePreviewRaw => 'APERÇU • RAW…';

  @override
  String get tagOriginal => 'ORIGINAL';

  @override
  String get tagOriginalRaw => 'ORIGINAL RAW 14 BITS';

  @override
  String get paperLabel => 'PAPIER';

  @override
  String get resetZero => 'Remettre à 0';

  @override
  String get toolPresets => 'Préréglages';

  @override
  String get toolFilm => 'Pellicule';

  @override
  String get toolLight => 'Lumière';

  @override
  String get toolColor => 'Couleur';

  @override
  String get toolDetail => 'Détail';

  @override
  String get paramExposure => 'Exposition';

  @override
  String get paramContrast => 'Contraste';

  @override
  String get paramHighlights => 'Hautes lumières';

  @override
  String get paramShadows => 'Ombres';

  @override
  String get paramWhites => 'Blancs';

  @override
  String get paramBlacks => 'Noirs';

  @override
  String get paramTemp => 'Température';

  @override
  String get paramTint => 'Teinte';

  @override
  String get paramVibrance => 'Vibrance';

  @override
  String get paramSaturation => 'Saturation';

  @override
  String get paramDirCouplers => 'Coupleurs DIR';

  @override
  String get paramHalation => 'Halo';

  @override
  String get paramGrain => 'Grain';

  @override
  String get paramFade => 'Délavé';

  @override
  String get paramStructure => 'Structure';

  @override
  String get paramClarity => 'Clarté';

  @override
  String get paramSharpen => 'Netteté';

  @override
  String get paramVignette => 'Vignetage';

  @override
  String get presetsSheetTitle => 'Préréglages SpektraFilm';

  @override
  String get presetsSheetBody =>
      'Gardez ces réglages comme votre propre pellicule, ou repartez d\'un scan neutre.';

  @override
  String get presetsSheetDivider => 'Ce rendu';

  @override
  String get savePreset => 'Enregistrer le préréglage';

  @override
  String get savePresetDetail =>
      'Donnez-lui un nom, et appliquez-le aux photos qui arrivent si vous voulez';

  @override
  String get reset => 'Réinitialiser';

  @override
  String get resetDetail =>
      'Pellicule et scan neutres, chaque curseur revient à sa valeur par défaut';

  @override
  String get autoApplyOffShort => 'Aucune pellicule à l\'arrivée.';

  @override
  String autoApplyOnArrival(String name) {
    return 'Appliqué à l\'arrivée : $name';
  }

  @override
  String savedPhoto(String path, int ms) {
    return 'Enregistré : $path ($ms ms)';
  }

  @override
  String get gradedExported => 'Photo retouchée exportée.';

  @override
  String exportFailed(String error) {
    return 'Échec de l\'export : $error';
  }

  @override
  String get savePresetTitle => 'Enregistrer le préréglage SpektraFilm';

  @override
  String get presetNameLabel => 'Nom du préréglage';

  @override
  String get presetNameHint => 'ex. Rue chaude 400';

  @override
  String get presetAutoApply =>
      'Appliquer à toutes les photos qui arrivent de l\'appareil';

  @override
  String get presetDefaultName => 'Ma pellicule';

  @override
  String presetCopyName(String name) {
    return '$name perso';
  }

  @override
  String presetSavedAuto(String name) {
    return '« $name » enregistré et appliqué aux nouvelles photos.';
  }

  @override
  String presetSaved(String name) {
    return 'Préréglage « $name » enregistré.';
  }

  @override
  String get cameraLinkAction => 'Se connecter au Wi-Fi de l\'appareil';

  @override
  String get cameraLinkConnecting => 'Connexion…';

  @override
  String get cameraLinkHelp =>
      'L\'app demande à Android le réseau de l\'appareil et ne s\'en sert que pour les photos ; le reste du téléphone garde les données mobiles.';

  @override
  String cameraLinkJoining(String ssid) {
    return 'Demande de $ssid à Android. La première fois, Android vous demande de confirmer dans sa propre fenêtre.';
  }

  @override
  String cameraLinkConnected(String ssid) {
    return 'Connecté à $ssid, pour les photos seulement. Internet reste sur les données mobiles.';
  }

  @override
  String cameraLinkSearching(String ssid) {
    return 'Recherche de votre appareil… Le téléphone rejoint $ssid tout seul dès que l\'appareil revient.';
  }

  @override
  String cameraLinkNotFound(String ssid) {
    return '$ssid est introuvable. L\'appareil est-il allumé, avec WiFiSync activé dans MENU → Mods ?';
  }

  @override
  String cameraLinkNotJoined(String ssid) {
    return 'Le téléphone n\'a pas rejoint $ssid : la fenêtre d\'Android a été fermée, ou le mot de passe ne correspond pas à wifisync.cfg. Vérifiez le mot de passe, puis touchez Se connecter.';
  }

  @override
  String cameraLinkRefused(String ssid) {
    return 'Android a redemandé et la demande a été refusée, ou le mot de passe est faux. Touchez Se connecter, puis choisissez $ssid dans la fenêtre d\'Android.';
  }

  @override
  String cameraLinkTimeout(String ssid) {
    return 'Pas de réponse de $ssid à temps. Rapprochez-vous de l\'appareil, puis touchez Se connecter.';
  }

  @override
  String get cameraLinkBadPassword =>
      'Ce mot de passe ne peut pas marcher : un mot de passe Wi-Fi compte de 8 à 63 caractères, sans lettres accentuées.';

  @override
  String get cameraLinkNeedsPermission =>
      'Android demande l\'autorisation Appareils Wi-Fi à proximité (Position jusqu\'à Android 12). Autorisez-la dans les Paramètres d\'Android, à la page de l\'app, puis touchez Se connecter.';

  @override
  String get cameraLinkLost =>
      'Le Wi-Fi de l\'appareil a disparu. Touchez Se connecter quand l\'appareil est de retour.';

  @override
  String get cameraLinkAsleepHint =>
      'Appareil en veille ? Appuyez à mi-course sur le déclencheur pour le réveiller. Astuce : réglez le délai de mise en veille sur 30 min pendant la synchro.';

  @override
  String cameraLinkError(String error) {
    return 'Impossible de demander le Wi-Fi de l\'appareil à Android : $error';
  }

  @override
  String get cameraLinkSavedTip =>
      'Vous aviez rejoint le réseau de l\'appareil à la main ? Oubliez-le dans les Paramètres Wi-Fi d\'Android : Android peut réutiliser ce réseau enregistré, et l\'avoir marqué « sans internet ».';

  @override
  String get liveSyncing => 'Synchronisation depuis l\'appareil';

  @override
  String get livePaused => 'Recherche de votre appareil…';

  @override
  String liveCount(int done, int total) {
    return '$done sur $total';
  }

  @override
  String liveRemaining(String size) {
    return '$size restants';
  }

  @override
  String liveRemainingEta(String size, String eta) {
    return '$size restants · $eta';
  }

  @override
  String livePreviews(int done, int total) {
    return 'Chargement des aperçus · $done sur $total';
  }

  @override
  String liveOnCamera(int count) {
    return 'Sur l\'appareil · $count';
  }

  @override
  String liveOnPhone(int count) {
    return 'Sur le téléphone · $count';
  }

  @override
  String liveTileOnCamera(String name) {
    return '$name, sur l\'appareil';
  }

  @override
  String liveTileArriving(String name) {
    return '$name, en cours de copie';
  }

  @override
  String liveLaneNew(int count) {
    return 'Nouvelles photos : $count en route';
  }

  @override
  String liveLaneAsked(int count) {
    return 'Demandées : $count en route';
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

    return 'Photos plus anciennes : $doneString sur $totalString · $size restants';
  }

  @override
  String get liveTileNext => 'À SUIVRE';

  @override
  String get liveTileDone => 'REÇUE';

  @override
  String liveTileUpNext(String name) {
    return '$name, à suivre';
  }

  @override
  String get liveGetItNow => 'Récupérer maintenant';

  @override
  String liveGetItNowQueued(String name) {
    return 'La photo $name arrive juste après.';
  }

  @override
  String liveInOrder(String name) {
    return 'La photo $name arrive à son tour : cet appareil envoie les photos dans l\'ordre.';
  }

  @override
  String get cameraLogTitle => 'Journal de l\'appareil';

  @override
  String get cameraLogShare => 'Partager le journal';

  @override
  String get cameraLogNote =>
      'Les messages de l\'appareil, gardés sur ce téléphone : l\'appareil les oublie quand il redémarre.';

  @override
  String get cameraLogEmpty => 'Rien de l\'appareil pour l\'instant.';

  @override
  String liveStillOnCamera(String name) {
    return 'La photo $name est encore sur l\'appareil. Vous pourrez l\'ouvrir dès son arrivée.';
  }

  @override
  String get etaUnderMinute => 'moins d\'une minute';

  @override
  String etaMinutes(int minutes) {
    return 'environ $minutes min';
  }

  @override
  String etaHours(int hours, int minutes) {
    return 'environ $hours h $minutes min';
  }

  @override
  String sizeKb(String value) {
    return '$value Ko';
  }

  @override
  String sizeMb(String value) {
    return '$value Mo';
  }

  @override
  String sizeGb(String value) {
    return '$value Go';
  }

  @override
  String etaHoursOnly(int hours) {
    return 'environ $hours h';
  }

  @override
  String livePhotosHeader(int camera, int synced) {
    String _temp0 = intl.Intl.pluralLogic(
      synced,
      locale: localeName,
      other: '$synced synchronisées',
      one: '$synced synchronisée',
    );
    return 'Photos ($camera sur l\'appareil, $_temp0)';
  }

  @override
  String get exportNeedsFullPhoto =>
      'La photo complète n\'est pas encore arrivée. Vous pourrez l\'exporter dès son arrivée.';

  @override
  String get groupSetup => 'Configuration';

  @override
  String get obReplayTitle => 'Refaire la configuration';

  @override
  String obReplayDetail(String model) {
    return 'Appareil : $model. Langue, Wi-Fi, autorisations et pellicule, étape par étape.';
  }

  @override
  String get obReplayAction => 'Ouvrir';

  @override
  String obStepOf(int step, int total) {
    return 'Étape $step sur $total';
  }

  @override
  String get obContinue => 'Continuer';

  @override
  String get obBack => 'Retour';

  @override
  String get obClose => 'Fermer la configuration';

  @override
  String get obSkipSetup => 'Passer';

  @override
  String get obWelcomeLead =>
      'Vos photos arrivent sur votre téléphone au fil de la prise de vue, ';

  @override
  String get obWelcomeStrong => 'avec votre rendu pellicule.';

  @override
  String get obWelcomeBody =>
      'Sans compte ni internet : l\'appareil crée son propre Wi-Fi et votre téléphone s\'y connecte directement.';

  @override
  String get obWelcomeStart => 'Commencer';

  @override
  String get obLanguageTitle => 'Langue';

  @override
  String get obLanguageBody =>
      'Choisissez la langue de l\'app. Vous pourrez la changer plus tard dans les Réglages.';

  @override
  String obLanguageSystemDetail(String name) {
    return 'Comme le téléphone ($name)';
  }

  @override
  String get obCameraTitle => 'Votre appareil';

  @override
  String get obCameraBody =>
      'Les photos passent par WiFiSync, un mod qui tourne sur l\'appareil. Pour l\'instant, il existe pour un seul boîtier.';

  @override
  String get obGroupSupported => 'Compatible WiFiSync';

  @override
  String get obGroupNotYet => 'Pas encore compatible';

  @override
  String obCameraFirmware(String first, String second) {
    return 'Firmware 2.00, dans ses deux versions internes ($first et $second). Chacune a son propre paquet WiFiSync.';
  }

  @override
  String get obCameraEarly =>
      'WiFiSync a tourné sur un ILCE-6400 en firmware 2.00, version interne 8.2.5.7, y compris une synchro reprise après la mise en veille de l\'appareil. La version 8.2.6.0 n\'est vérifiée que hors ligne pour l\'instant.';

  @override
  String get obNotYetDetail =>
      'Ces boîtiers figurent dans la liste du projet, mais ni WiFiSync ni les mods du Mod Manager n\'existent encore pour eux.';

  @override
  String obCameraUnsupportedNote(String model) {
    return 'Le $model ne peut pas encore envoyer ses photos à l\'app. Vous pouvez quand même finir la configuration : l\'étape suivante dit ce qui marche.';
  }

  @override
  String get obInstallTitle => 'Installer WiFiSync sur l\'appareil';

  @override
  String get obInstallBody =>
      'Depuis le téléphone : dans l\'onglet Mods, ajoutez WiFiSync dans « Vos fichiers .mod ». Il s\'efface quand vous éteignez l\'appareil (un redémarrage le retire) : ajoutez-le à nouveau la fois suivante. Ou installez-le depuis un ordinateur.';

  @override
  String get obInstall1Title => 'Installer le Mod Loader';

  @override
  String get obInstall1Detail =>
      'Avec le Mod Manager sur un ordinateur, l\'appareil branché en USB en mode Stockage de masse.';

  @override
  String get obInstall2Title => 'Ajouter WiFiSync sur la carte';

  @override
  String get obInstall2Detail =>
      'Copiez WiFiSync.mod et wifisync.cfg dans le dossier mods de la carte. Le fichier .cfg contient le nom et le mot de passe du Wi-Fi de l\'appareil.';

  @override
  String get obInstall3Title => 'L\'activer';

  @override
  String get obInstall3Detail =>
      'Sur l\'appareil : MENU → Mods → WiFiSync, puis appuyez au centre de la molette. Le premier démarrage prend quelques secondes.';

  @override
  String get obInstallNote =>
      'WiFiSync vit dans la mémoire de l\'appareil : éteindre l\'appareil le décharge. Désactivez WiFiSync avant d\'éteindre l\'appareil.';

  @override
  String get obInstallGuide => 'Ouvrir le guide d\'installation';

  @override
  String obInstallGuideFailed(String url) {
    return 'Impossible d\'ouvrir le lien. Sur un ordinateur, allez sur $url';
  }

  @override
  String get obWifiTitle => 'Wi-Fi de l\'appareil';

  @override
  String get obWifiBody =>
      'Quand WiFiSync est activé, l\'appareil crée son propre réseau Wi-Fi et votre téléphone s\'y connecte. Pas besoin d\'internet.';

  @override
  String get obWifiCfgHint =>
      'Reprenez le nom et le mot de passe de ssid= et psk= dans wifisync.cfg.';

  @override
  String get obWifiPasswordLength =>
      'Un mot de passe Wi-Fi compte de 8 à 63 caractères, sans lettres accentuées.';

  @override
  String get obUseDefaults => 'Valeurs par défaut';

  @override
  String get obPermsTitle => 'Autorisations';

  @override
  String get obPermsBody =>
      'Android vous les demande une par une. Autorisez ce que vous voulez : chaque ligne dit ce qui change si vous refusez.';

  @override
  String get obPermNotifTitle => 'Notifications';

  @override
  String get obPermNotifReason =>
      'Affiche la progression et un bouton Arrêter pendant les transferts.';

  @override
  String get obPermNotifSkip =>
      'Sans elles, la synchro tourne quand même, mais son état n\'apparaît pas dans vos notifications.';

  @override
  String get obPermNearbyTitle => 'Appareils Wi-Fi à proximité';

  @override
  String get obPermNearbyReason =>
      'Permet à l\'app d\'utiliser le Wi-Fi de l\'appareil photo. Jamais pour vous localiser.';

  @override
  String get obPermLocationTitle => 'Position';

  @override
  String get obPermLocationReason =>
      'Sur cette version d\'Android, l\'accès au Wi-Fi passe par la position. L\'app ne s\'en sert pas.';

  @override
  String get obPermWifiSkip =>
      'Sans elle, l\'app risque de ne pas rejoindre seule le Wi-Fi de l\'appareil ; le rejoindre depuis les Paramètres d\'Android reste possible.';

  @override
  String get obPermBatteryTitle => 'Batterie sans restriction';

  @override
  String get obPermBatteryReason => 'Les transferts continuent écran éteint.';

  @override
  String get obPermBatterySkip =>
      'Sans elle, Android peut mettre les transferts en pause écran éteint.';

  @override
  String get obPermAllow => 'Autoriser';

  @override
  String get obPermAllowed => 'Autorisé';

  @override
  String get obPermOpenSettings => 'Ouvrir les réglages';

  @override
  String get obPermBlocked => 'Désactivé dans les Paramètres d\'Android.';

  @override
  String get obPermSkipNow => 'Passer pour l\'instant';

  @override
  String get obPermLater =>
      'Vous pourrez les changer plus tard dans les Paramètres d\'Android.';

  @override
  String get obLookTitle => 'Pellicule à l\'arrivée';

  @override
  String get obLookBody =>
      'Choisissez un rendu appliqué à chaque photo dès son arrivée, ou aucun. L\'original reste toujours tel que l\'appareil l\'a pris.';

  @override
  String get obDoneTitle => 'C\'est prêt';

  @override
  String get obDoneBody =>
      'Activez WiFiSync sur l\'appareil, puis lancez la synchro. Vos nouvelles photos arrivent sur l\'Accueil en quelques secondes.';

  @override
  String obDoneBodyUnsupported(String model) {
    return 'WiFiSync ne tourne pas encore sur le $model : aucune photo n\'arrivera. Tout le reste est prêt.';
  }

  @override
  String get obSumLanguage => 'Langue';

  @override
  String get obSumCamera => 'Appareil';

  @override
  String get obSumWifi => 'Wi-Fi de l\'appareil';

  @override
  String get obSumPermissions => 'Autorisations';

  @override
  String obSumPermsCount(int granted, int total) {
    return '$granted sur $total autorisées';
  }

  @override
  String get obSumLook => 'Pellicule';

  @override
  String get obChange => 'Modifier';

  @override
  String get obStartSyncing => 'Lancer la synchro';

  @override
  String get obLater => 'Plus tard';

  @override
  String get obOpenApp => 'Ouvrir l\'app';

  @override
  String get obWifiLater => 'Configurer plus tard';

  @override
  String get obSumWifiLater => 'À faire plus tard';

  @override
  String get obSetUpNow => 'Configurer';

  @override
  String get obDoneBodyWifiLater =>
      'Quand l\'appareil est allumé avec WiFiSync, connectez-le depuis l\'Accueil ou Réglages › Connexion à l\'appareil.';

  @override
  String get connectCameraHint => 'Connecter votre appareil';

  @override
  String liveUnreadable(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count photos n\'ont pas pu être lues sur l\'appareil : les autres continuent d\'arriver, elles seront redemandées plus tard.',
      one: '1 photo n\'a pas pu être lue sur l\'appareil : les autres continuent d\'arriver, elle sera redemandée plus tard.',
    );
    return '$_temp0';
  }

  @override
  String get syncSuspendUnprotected =>
      'La protection de WiFiSync contre la mise en veille n\'est pas disponible pour la version interne de cet appareil : si l\'appareil se met en veille, WiFiSync peut s\'arrêter. Réglez l\'économie d\'énergie de l\'appareil sur la durée la plus longue, ou éteignez puis rallumez l\'appareil après une mise en veille.';

  @override
  String get obGroupModsOnly => 'Mods seulement, depuis un ordinateur';

  @override
  String get obModsOnlyDetail =>
      'WiFiSync n\'existe pas encore pour cet appareil, mais le Mod Manager sur ordinateur a des mods pour lui.';

  @override
  String obCameraModsFirmware(String firmware) {
    return 'Mods pour le firmware $firmware, depuis un ordinateur';
  }

  @override
  String obDetectedWifi(String camera) {
    return 'Détecté en Wi-Fi : $camera';
  }

  @override
  String obDetectedUsb(String camera) {
    return 'Détecté en USB : $camera';
  }

  @override
  String obDetectedDiffers(String camera) {
    return 'L\'app a lu un $camera sur cet appareil, pas celui choisi ici.';
  }

  @override
  String obUseDetected(String model) {
    return 'Prendre le $model';
  }

  @override
  String obBuildMismatch(
    String cameraBuild,
    String packageBuild,
    String target,
  ) {
    return 'En USB, l\'appareil indique la version interne $cameraBuild, mais le WiFiSync qu\'il a fait tourner en dernier était fait pour la $packageBuild : il ne s\'allumera pas. Installez le paquet de la version $cameraBuild (cible $target).';
  }

  @override
  String obBuildMismatchNoPackage(String cameraBuild, String packageBuild) {
    return 'En USB, l\'appareil indique la version interne $cameraBuild, mais le WiFiSync qu\'il a fait tourner en dernier était fait pour la $packageBuild : il ne s\'allumera pas. Aucun paquet WiFiSync n\'existe encore pour la version $cameraBuild.';
  }

  @override
  String obInstallPackage(String build, String target) {
    return 'Votre appareil est en version interne $build : prenez le paquet WiFiSync fait pour elle (cible $target).';
  }

  @override
  String obInstallPackageAny(String first, String second) {
    return 'Le firmware 2.00 existe en deux versions internes : $first, et $second, celle qu\'installe la mise à jour publique de Sony. Chacune a son paquet WiFiSync : prenez celui de la version de votre appareil.';
  }

  @override
  String obCompatTitle(String model) {
    return 'Ce qui marche avec le $model';
  }

  @override
  String get obCompatBody =>
      'WiFiSync, le mod qui envoie les photos à l\'app, n\'existe pour l\'instant que pour l\'ILCE-6400 (firmware 2.00).';

  @override
  String get obCompatPhotosTitle => 'Photos en Wi-Fi';

  @override
  String obCompatPhotosNo(String model) {
    return 'Pas encore : WiFiSync n\'existe pas pour le $model, aucune photo n\'arrive dans l\'app.';
  }

  @override
  String get obCompatModsTitle => 'Mods';

  @override
  String obCompatModsYes(String model, String firmware) {
    return 'Oui, depuis un ordinateur : le Mod Manager a des mods pour le $model en firmware $firmware.';
  }

  @override
  String obCompatModsNo(String model) {
    return 'Pas encore : le Mod Manager n\'a pas de mods pour le $model.';
  }

  @override
  String get obCompatLooksTitle => 'Pellicules';

  @override
  String get obCompatLooksYes =>
      'Oui : choisissez une pellicule maintenant, elle s\'appliquera aux photos dès qu\'un appareil en enverra.';

  @override
  String get obCompatOtherTitle => 'Un appareil avec WiFiSync';

  @override
  String get obCompatOtherYes =>
      'Reconnu dès qu\'il se connecte : l\'app passe dessus d\'elle-même.';

  @override
  String cameraFirmwareFact(String version) {
    return 'FW $version';
  }

  @override
  String cameraBuildFact(String build) {
    return '(version interne $build)';
  }

  @override
  String get cameraUnknownBuild =>
      'WiFiSync, version interne inconnue de l\'app';

  @override
  String cameraNotListed(String model) {
    return '$model, absent de la liste du projet';
  }

  @override
  String get cardNoWifiSync => 'Pas encore de WiFiSync pour cet appareil';

  @override
  String deviceNoWifiSyncTitle(String model) {
    return 'WiFiSync n\'existe pas encore pour le $model';
  }

  @override
  String get deviceNoWifiSyncBody =>
      'Aucune photo ne peut arriver de cet appareil pour l\'instant. Si vous avez un autre appareil, changez-le ici ; un appareil avec WiFiSync est reconnu dès qu\'il se connecte.';

  @override
  String get changeCamera => 'Changer d\'appareil';

  @override
  String get syncAnyway => 'Synchroniser quand même';

  @override
  String get detectedSourceWifi => 'Détecté en Wi-Fi';

  @override
  String get detectedSourceUsb => 'Détecté en USB';

  @override
  String get detectedNone => 'Choisi dans la configuration, pas encore détecté';

  @override
  String detectedSwitched(String camera, String previous) {
    return '$camera détecté : l\'app l\'utilise à la place du $previous.';
  }

  @override
  String get groupCamera => 'Votre appareil';

  @override
  String get cameraReadNote =>
      'L\'app lit le modèle et la version sur l\'appareil : en Wi-Fi quand WiFiSync répond, en USB quand l\'onglet Mods le lit.';

  @override
  String get kvModel => 'Modèle';

  @override
  String get kvFirmware => 'Firmware';

  @override
  String get kvBuild => 'Version interne';

  @override
  String get kvPackage => 'Paquet WiFiSync';

  @override
  String get kvCardFolder => 'Dossier de la carte';

  @override
  String get cardFolderAll => 'Tous les dossiers DCF';

  @override
  String historyDetailIdentified(String camera, String photos, String date) {
    return '$camera · $photos · dernière le $date';
  }

  @override
  String get syncNowNothing => 'Rien de nouveau sur l\'appareil.';

  @override
  String syncNowComing(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count photos arrivent',
      one: '$count photo arrive',
    );
    return '$_temp0';
  }

  @override
  String get syncNowNotConnected =>
      'L\'appareil n\'est pas encore connecté. L\'app continue de le chercher.';

  @override
  String get modsTitle => 'Mods';

  @override
  String get modsSubtitle =>
      'Ajoutez des fonctions à votre appareil, depuis le téléphone';

  @override
  String get modsSectionGuides => 'Aide';

  @override
  String get modsSafeTitle => 'Sûr par défaut';

  @override
  String get modsSafeBody =>
      'Les mods s\'effacent quand vous éteignez l\'appareil : il redevient normal. Tout ce qui reste dans l\'appareil vous demande d\'abord votre accord et peut être annulé.';

  @override
  String get modsChecking => 'Vérification de l\'appareil…';

  @override
  String get modsCheckAgain => 'Vérifier à nouveau';

  @override
  String get modsUnknownModel => 'Cet appareil';

  @override
  String get modsStateOffline => 'Branchez votre appareil';

  @override
  String get modsStateOfflineHint =>
      'Le téléphone le repère tout seul dès qu\'il est branché.';

  @override
  String get modsNextOffline =>
      'Chargez la batterie de l\'appareil au moins à moitié.\nSur l\'appareil : MENU → Réglage → Connexion USB → Stockage de masse.\nSur l\'appareil : désactivez le mode avion.\nAllumez l\'appareil, branchez un adaptateur USB-C OTG sur le téléphone, puis le câble de l\'appareil dessus.';

  @override
  String get modsStateAttached => 'Appareil branché';

  @override
  String get modsStateAttachedHint =>
      'Touchez Vérifier l\'appareil. Le téléphone ne fait que lire : rien n\'est écrit.';

  @override
  String get modsUsbNextAttached =>
      'Touchez Vérifier l\'appareil.\nSi Android demande l\'accès USB, choisissez OK.\nAttendez Terminé avant de débrancher.';

  @override
  String modsStateFound(String model) {
    return '$model : une préparation unique d\'abord';
  }

  @override
  String get modsStateFoundHint =>
      'Elle se fait une fois, depuis un ordinateur. Ensuite, les mods s\'installent depuis le téléphone.';

  @override
  String get modsNextFound =>
      'Sur un ordinateur, ouvrez le Mod Manager et suivez « Guided Setup » jusqu\'à « Install on my camera » (boutons en anglais).\nL\'ordinateur vous demande de redémarrer l\'appareil une fois. Suivez ce qu\'il dit.\nRebranchez ensuite l\'appareil au téléphone et touchez Vérifier l\'appareil.';

  @override
  String get modsUsbNoAnswerNext =>
      'Préparation sur ordinateur déjà faite sur cet appareil ? Désactivez le mode avion de l\'appareil, redémarrez-le, puis vérifiez-le à nouveau.';

  @override
  String modsStateHelper(String model) {
    return '$model est prêt : choisissez vos mods';
  }

  @override
  String get modsStateHelperHint =>
      'Cochez des mods ci-dessous, puis Installer. Le chargeur de mods part avec eux.';

  @override
  String get modsNextHelper =>
      'Cochez les mods voulus ci-dessous, puis touchez Installer.\nIls restent sur l\'appareil jusqu\'à ce que vous l\'éteigniez.';

  @override
  String modsStateReady(String model) {
    return '$model est prêt';
  }

  @override
  String get modsStateReadyHint =>
      'Activez ou coupez les mods sur l\'appareil : MENU → Mods.';

  @override
  String modsOnCameraNow(String mods) {
    return 'Sur l\'appareil en ce moment : $mods';
  }

  @override
  String get modsOnCameraNone => 'Aucun mod sur l\'appareil pour l\'instant.';

  @override
  String get modsStateCardMounted => 'Éjectez d\'abord la carte de l\'appareil';

  @override
  String get modsNextReady =>
      'Sur l\'appareil, appuyez sur MENU et ouvrez l\'onglet Mods pour activer ou couper une fonction.\nLes mods s\'effacent quand l\'appareil s\'éteint. Réinstallez-les la fois suivante.';

  @override
  String modsStateBlocked(String model) {
    return 'Les mods ne peuvent pas être installés sur cet appareil ($model)';
  }

  @override
  String get modsStateBlockedHint =>
      'Cet appareil et ce firmware n\'acceptent pas la préparation unique. Rien n\'a été modifié.';

  @override
  String get modsNextBlocked =>
      'Les mods ne peuvent pas être installés sur cet appareil et ce firmware pour l\'instant.\nRien n\'a été modifié sur l\'appareil.';

  @override
  String modsStateUnsupported(String model) {
    return '$model n\'est pas encore pris en charge';
  }

  @override
  String get modsStateUnsupportedHint => 'Rien n\'a été modifié.';

  @override
  String get modsNextUnsupported =>
      'Rien n\'a été modifié sur l\'appareil.\nPour aider à ajouter ce modèle : sur un ordinateur, le Mod Manager peut exporter un fichier de diagnostic en lecture seule (« Tools & Setup », « Export Onboarding Bundle »).';

  @override
  String get modsStateUnavailable =>
      'Le téléphone n\'a pas pu utiliser son port USB';

  @override
  String get modsStateUnavailableHint =>
      'Fermez puis rouvrez l\'app, puis rebranchez l\'appareil.';

  @override
  String get modsNextUnavailable =>
      'Fermez puis rouvrez l\'app, puis rebranchez l\'appareil.\nSi cela se répète, installez les mods avec le Mod Manager sur un ordinateur.';

  @override
  String get modsNextStep => 'Étape suivante';

  @override
  String get modsComputerTitle => 'Préparation unique, sur ordinateur';

  @override
  String get modsComputerBody =>
      'La première fois, un petit outil USB est placé sur l\'appareil pour que les mods puissent se charger. Pour l\'instant, cela se fait depuis un ordinateur, avec le Mod Manager (« Guided Setup », puis « Install on my camera »). « Restore camera to stock » sur l\'ordinateur le retire.';

  @override
  String get modsComputerDone => 'Déjà fait sur cet appareil.';

  @override
  String get modsDetect => 'Vérifier l\'appareil';

  @override
  String get modsCheckReadOnly => 'Lecture seule : rien n\'est écrit.';

  @override
  String get usbReading => 'Vérification de l\'appareil. Ne le débranchez pas.';

  @override
  String get usbDone =>
      'Vérification terminée. Vous pouvez débrancher l\'appareil, ou installer des mods.';

  @override
  String get modsNothingWritten =>
      'Lecture seule : rien n\'a été écrit sur l\'appareil.';

  @override
  String get usbSafetyTitle => 'Avant de brancher l\'appareil';

  @override
  String get usbSafetyFormat =>
      'Android peut proposer de « configurer » ou de formater la carte de l\'appareil (« Clé USB Sony non prise en charge »). N\'acceptez jamais : vos photos seraient effacées. Fermez cette notification.';

  @override
  String get usbSafetyFormatShort =>
      'Rappel : si Android propose de « configurer » la carte de l\'appareil, refusez. Vos photos seraient effacées.';

  @override
  String get usbSafetyAdapter =>
      'Il faut un adaptateur USB-C OTG sur le téléphone, puis le câble USB de l\'appareil. Un simple câble USB-C vers micro-USB ne marche pas.';

  @override
  String get usbSafetyThisDevice =>
      'Si Android affiche une notification USB, « USB contrôlé par » doit être « Cet appareil » (ici, le téléphone).';

  @override
  String get usbSafetyUnplug =>
      'Ne débranchez pas pendant une vérification ou une installation. Débranchez quand l\'écran indique Terminé.';

  @override
  String modsStage(String stage) {
    String _temp0 = intl.Intl.selectLogic(stage, {
      'card_mounted': 'Android a ouvert la carte de l\'appareil, le téléphone n\'a donc pas touché à l\'appareil. Éjectez d\'abord la carte : tirez les notifications, touchez la clé USB, puis Éjecter. Ne touchez jamais « configurer » : cela formaterait la carte.',
      'unknown_device': 'Cet appareil USB Sony n\'est pas un appareil photo en Stockage de masse, le téléphone n\'y a donc pas touché. Sur l\'appareil : MENU → Réglage → Connexion USB → Stockage de masse.',
      'done': 'Appareil vérifié.',
      'not_read': 'Appareil branché, pas encore vérifié.',
      'no_camera': 'Aucun appareil trouvé. Vérifiez le câble et que l\'appareil est allumé.',
      'unsupported_mode': 'L\'appareil n\'est pas en Stockage de masse. Sur l\'appareil : MENU → Réglage → Connexion USB → Stockage de masse, puis rebranchez-le.',
      'permission_denied': 'L\'accès USB a été refusé. Débranchez puis rebranchez l\'appareil, et choisissez OK quand Android le demande.',
      'unplugged': 'L\'appareil a été débranché.',
      'open_failed': 'Le téléphone n\'a pas pu ouvrir le port USB de l\'appareil. Débranchez l\'appareil, attendez 5 secondes, rebranchez-le.',
      'not_a_camera': 'Cet appareil USB n\'est pas un appareil photo Sony.',
      'transport_error':
          'L\'échange USB a échoué. Débranchez puis rebranchez l\'appareil.',
      'other': 'L\'appareil n\'a pas pu être vérifié ici.',
    });
    return '$_temp0';
  }

  @override
  String get modsTroubleNote =>
      'Pour demander de l\'aide ou signaler un bug : ce que le téléphone a lu, et son journal.';

  @override
  String get modsFactCamera => 'Appareil';

  @override
  String get modsFactModel => 'Modèle';

  @override
  String get modsFactFirmware => 'Firmware';

  @override
  String get modsFactBuild => 'Version interne';

  @override
  String get modsFactDebugger => 'Outil USB (débogueur)';

  @override
  String get modsFactLoader => 'Chargeur de mods (Mod Loader)';

  @override
  String get modsFactPhoneFiles => 'Fichiers du téléphone';

  @override
  String get modsValueConnected => 'Branché';

  @override
  String get modsValueNotConnected => 'Non branché';

  @override
  String get modsValuePlugged => 'Branché';

  @override
  String get modsValueNotRead => 'Pas encore vérifié';

  @override
  String get modsValueInstalled => 'Installé';

  @override
  String get modsValueNotInstalled => 'Non installé';

  @override
  String get modsValueRunning => 'Actif';

  @override
  String get modsValueStaged => 'Copié, pas lancé';

  @override
  String get modsValueStopped => 'Arrêté';

  @override
  String get modsValueUnknown => 'Inconnu';

  @override
  String modsReachable(String version) {
    return 'Répond : $version';
  }

  @override
  String get modsNotReachable => 'Pas de réponse';

  @override
  String get modsCameraProgram => 'Programme de l\'appareil (im.elf)';

  @override
  String modsRunning(int pid) {
    return 'En marche, processus $pid';
  }

  @override
  String get modsFactModFiles => 'Mods sur l\'appareil';

  @override
  String get modsAbsent => 'Aucun';

  @override
  String get modsHooks => 'Accroches du menu';

  @override
  String get modsUptime => 'Allumé depuis';

  @override
  String get modsUsb => 'USB';

  @override
  String get modsUnknown => 'Inconnu';

  @override
  String get modsRawLog => 'Journal complet';

  @override
  String get modsCopyLog => 'Copier le journal';

  @override
  String get modsLogCopied => 'Journal copié';

  @override
  String get modsExportReceipts => 'Partager les comptes rendus';

  @override
  String modsExportedReceipts(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count fichiers prêts à partager.',
      one: '1 fichier prêt à partager.',
      zero: 'Aucun compte rendu ni journal à partager pour l\'instant.',
    );
    return '$_temp0';
  }

  @override
  String get modsRuntimeTitle => 'Choisissez vos mods';

  @override
  String get modsBadgeMemory => 'Jusqu\'à l\'extinction';

  @override
  String get modsRuntimeNote =>
      'Ils s\'effacent quand vous éteignez l\'appareil : réinstallez-les la fois suivante.';

  @override
  String get modsTickToInstall =>
      'Cochez ce que vous voulez, puis touchez Installer en bas.';

  @override
  String modsForTarget(String model, String firmware, int count) {
    return 'Pour $model, firmware $firmware. Jusqu\'à $count mods actifs à la fois.';
  }

  @override
  String modsOnComputer(String name) {
    return 'Sur l\'ordinateur : « $name »';
  }

  @override
  String get modsMacWords =>
      'Textes exacts du Mod Manager de l\'ordinateur, traduits, avec l\'original anglais.';

  @override
  String get modsBadgeRecommended => 'Recommandé';

  @override
  String get modsStatusVerified => 'Testé sur un appareil';

  @override
  String get modsStatusUsable => 'Fonctionne, moins testé';

  @override
  String get modsStatusExperimental => 'Expérimental';

  @override
  String get modsStatusSimulation => 'Testé seulement en simulation';

  @override
  String get modsStatusCustom => 'Votre fichier';

  @override
  String get modsWorksWith => 'Compatible avec';

  @override
  String get phoneModsNotForCamera =>
      'Pas encore disponible pour votre appareil';

  @override
  String phoneModsNoFileYet(String firmware, String build) {
    return 'Aucun fichier n\'existe encore pour la version de votre appareil (firmware $firmware, version interne $build).';
  }

  @override
  String phoneModsNoFileModel(String model, String firmware) {
    return 'Aucun fichier n\'existe encore pour l\'$model (firmware $firmware).';
  }

  @override
  String get modsComputerOnly => 'Sur ordinateur seulement, pour l\'instant';

  @override
  String get phoneModsComputerOnlyWhy =>
      'Il peut laisser un changement enregistré dans l\'appareil, et le téléphone n\'installe que ce qu\'un redémarrage efface.';

  @override
  String get phoneModsNotInBuild => 'Absent de cette version de l\'app';

  @override
  String get phoneModsNotInBuildWhy =>
      'Cette version de l\'app a été construite sans le fichier de ce mod.';

  @override
  String phoneModsOtherBody(String model, String firmware, String build) {
    return 'Le téléphone n\'a de fichiers de mods que pour l\'$model (firmware $firmware, version interne $build).';
  }

  @override
  String phoneModsBuildsBeforeRead(String builds) {
    return 'Fait pour la version interne $builds : le téléphone vérifie la version de votre appareil avant de l\'envoyer.';
  }

  @override
  String get phoneModsUnknownBuild =>
      'Le téléphone n\'a pas pu reconnaître la version interne de votre appareil : il n\'envoie aucun fichier fait pour une seule version.';

  @override
  String phoneModsNoLoader(String model) {
    return 'Installez-le depuis un ordinateur pour l\'instant : le téléphone ne sait pas encore installer de mods sur l\'$model.';
  }

  @override
  String modsNotAvailableGroup(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count autres mods, pas disponibles depuis ce téléphone',
      one: '1 autre mod, pas disponible depuis ce téléphone',
    );
    return '$_temp0';
  }

  @override
  String get modsDevGroup => 'Tests pour développeurs';

  @override
  String modsExclusive(String group) {
    return 'Un seul mod $group peut être actif à la fois.';
  }

  @override
  String get modsAsksFirst => 'Demande votre accord avant d\'être installé.';

  @override
  String get modsMoreDetails => 'Détails';

  @override
  String get modsDetailWhat => 'Ce que ça fait';

  @override
  String get modsDetailKnow => 'À savoir';

  @override
  String get modsDetailTested => 'Niveau de test';

  @override
  String get modsDetailWhere => 'Où l\'installer';

  @override
  String get modsDetailOnPhone => 'Installable depuis ce téléphone';

  @override
  String get modsDetailPowerOff =>
      'Quand vous éteignez l\'appareil, le mod s\'efface et l\'appareil redevient normal.';

  @override
  String get modsDetailTick => 'Cocher ce mod';

  @override
  String get modsDetailUntick => 'Décocher ce mod';

  @override
  String get modsDetailRemove =>
      'Pour l\'enlever plus tôt : coupez-le dans MENU → Mods, décochez-le ici et touchez Installer. Ou éteignez simplement l\'appareil.';

  @override
  String get modsCatalogText => 'Détails du Mod Manager (ordinateur)';

  @override
  String get modsMacTitle => 'Titre';

  @override
  String get modsMacSummary => 'Résumé';

  @override
  String get modsMacWarning => 'Avertissement';

  @override
  String get modsMacStatus => 'Statut';

  @override
  String get modsMacIfMissing => 'Si absent';

  @override
  String get modsFile => 'Fichier';

  @override
  String get modsPersistence => 'Durée';

  @override
  String get modsPhoneFile => 'Fichier du téléphone';

  @override
  String get modsPhoneNote => 'Note de l\'app';

  @override
  String get modsInEnglish => 'Texte original (anglais)';

  @override
  String get modsMacSays => 'Sur l\'ordinateur :';

  @override
  String modsUndoable(String restore) {
    return 'Annulable depuis l\'ordinateur : $restore.';
  }

  @override
  String get phoneModsCustomTitle => 'Vos fichiers .mod (avancé)';

  @override
  String get phoneModsCustomIntro =>
      'Pour un mod qu\'on vous a envoyé, ou que vous avez compilé vous-même.';

  @override
  String phoneModsCustomNote(String model, String firmware, String build) {
    return 'Un fichier .mod ne dit pas pour quel appareil il a été fait : n\'ajoutez que des fichiers faits pour votre $model, firmware $firmware (version interne $build).';
  }

  @override
  String phoneModsCustomNoteModel(String model, String firmware) {
    return 'Un fichier .mod ne dit pas pour quel appareil il a été fait : n\'ajoutez que des fichiers faits pour votre $model, firmware $firmware.';
  }

  @override
  String get phoneModsNotOfficial => 'Hors version officielle';

  @override
  String get phoneModsAddCustom => 'Ajouter un fichier .mod';

  @override
  String get phoneModsAddCustomHelp =>
      'Choisissez-le sur votre téléphone. L\'app le vérifie comme l\'ordinateur avant tout envoi.';

  @override
  String phoneModsCustomSummary(String size) {
    return 'Votre fichier · $size';
  }

  @override
  String get phoneModsOldFormat => 'Ancien format de mod (v1)';

  @override
  String get phoneModsAutoOn => 'S\'active tout seul';

  @override
  String phoneModsRemoveCustom(String name) {
    return 'Retirer $name';
  }

  @override
  String phoneModsAdded(String name) {
    return 'Ajouté : $name';
  }

  @override
  String phoneModsRefused(String reason) {
    return 'Non ajouté : $reason';
  }

  @override
  String get phoneModsRefusedNotMod => 'Seuls les fichiers .mod sont acceptés.';

  @override
  String get phoneModsRefusedName =>
      'Le nom du fichier doit finir par .mod et n\'utiliser que des lettres, chiffres, points, tirets et soulignés.';

  @override
  String get phoneModsRefusedReserved =>
      'Un mod intégré porte déjà ce nom de fichier. Renommez votre fichier.';

  @override
  String get phoneModsRefusedInvalid =>
      'Ce fichier est abîmé, ou ce n\'est pas un mod que l\'appareil sait charger.';

  @override
  String get phoneModsRefusedComputerOnly =>
      'Arrivederci s\'installe depuis un ordinateur seulement : il peut laisser un changement de couleurs enregistré dans l\'appareil.';

  @override
  String get phoneModsRefusedRead =>
      'Le téléphone n\'a pas pu lire ou garder ce fichier. Réessayez.';

  @override
  String get phoneModsNoPicker =>
      'Pas de sélecteur de fichiers sur ce téléphone.';

  @override
  String get modsTweaksTitle => 'Changements permanents';

  @override
  String get modsBadgePermanent => 'Reste après l\'extinction';

  @override
  String get modsTweaksIntro =>
      'Ils restent dans l\'appareil après l\'extinction. Ils se font, et s\'annulent, depuis un ordinateur seulement.';

  @override
  String get modsTweaksComputerOnly => 'Sur ordinateur';

  @override
  String get modsPermWhyTitle => 'Pourquoi pas depuis le téléphone';

  @override
  String get modsPermWhy =>
      'Le téléphone n\'installe que ce qu\'un redémarrage efface. Ces changements restent dans les réglages enregistrés de l\'appareil : ils se font avec le Mod Manager de l\'ordinateur, qui garde la liste de ce qu\'il a changé pour pouvoir l\'annuler.';

  @override
  String get modsPermHowTitle => 'Comment faire sur l\'ordinateur';

  @override
  String modsPermStepConnect(String guided, String connect) {
    return 'Branchez l\'appareil à l\'ordinateur et ouvrez le Mod Manager. Il s\'ouvre sur « $guided » ; l\'étape 1, « $connect », dit quoi régler sur l\'appareil.';
  }

  @override
  String modsPermStepAdvanced(String safe, String advanced, String tab) {
    return 'Dans la colonne de gauche, sous « $safe », cochez « $advanced ». Ouvrez ensuite « $tab ».';
  }

  @override
  String modsPermStepSwitch(String section, String install) {
    return 'Dans « $section », activez les ajustements voulus, puis cliquez sur « $install » en bas de la fenêtre.';
  }

  @override
  String modsPermStepConfirm(String title, String check, String button) {
    return 'La fenêtre « $title » liste chaque changement enregistré dans l\'appareil. Cochez « $check », puis cliquez sur « $button ».';
  }

  @override
  String modsPermFirstTime(String setup) {
    return 'Si des mods sont aussi activés et que la préparation unique n\'a jamais été faite sur cet appareil, cette fenêtre liste aussi « $setup » : l\'ordinateur vous demande alors de redémarrer l\'appareil une fois.';
  }

  @override
  String modsPermShortcut(
    String tweak,
    String guided,
    String preset,
    String install,
    String recommended,
  ) {
    return 'Le plus simple, pour « $tweak » : dans « $guided », étape 2, choisissez « $preset », cliquez sur « $install », puis confirmez. Cela installe aussi les mods « $recommended ».';
  }

  @override
  String modsPermUndo(
    String guided,
    String section,
    String undoLast,
    String restore,
  ) {
    return 'Pour annuler, appareil branché à l\'ordinateur : dans « $guided », « $section », cliquez sur « $undoLast » ou « $restore », puis éteignez et rallumez l\'appareil.';
  }

  @override
  String get phoneModsIntro =>
      'Décochez un mod pour le retirer de l\'appareil.';

  @override
  String phoneModsFor(String model, String firmware, String build) {
    return '$model · firmware $firmware · version interne $build';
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
      other: 'Installer $count mods',
      one: 'Installer 1 mod',
      zero: 'Installer',
    );
    return '$_temp0';
  }

  @override
  String get phoneModsNeedsScan => 'Vérifiez d\'abord l\'appareil.';

  @override
  String get phoneModsReadyNote =>
      'Prêt. Rien n\'est écrit avant votre confirmation.';

  @override
  String get phoneModsNoneSelected =>
      'Cochez au moins un mod. Pour tout enlever, éteignez simplement l\'appareil.';

  @override
  String phoneModsBlockedNote(String reason) {
    return 'Installation impossible pour l\'instant : $reason';
  }

  @override
  String phoneModsIdentityUnconfirmed(String model, String firmware) {
    return 'Le téléphone n\'a pas pu confirmer qu\'il s\'agit d\'un $model en firmware $firmware, il n\'écrira donc rien. Débranchez l\'appareil, rebranchez-le, puis vérifiez-le à nouveau.';
  }

  @override
  String get phoneModsPlanTitle => 'Avant d\'installer';

  @override
  String get phoneModsChangesTitle => 'Ce qui change';

  @override
  String get phoneModsCopy => 'Ajoutés à l\'appareil';

  @override
  String get phoneModsKeep => 'Déjà sur l\'appareil, inchangés';

  @override
  String get phoneModsKeptTitle =>
      'Installés depuis l\'ordinateur, gardés (le téléphone ne sait pas les installer)';

  @override
  String phoneModsRemoveTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Ces $count mods sont retirés de l\'appareil',
      one: 'Retiré de l\'appareil',
    );
    return '$_temp0';
  }

  @override
  String get phoneModsRemoveSafe =>
      'Vos photos et la carte ne sont pas touchées.';

  @override
  String get phoneModsRemoveExplain =>
      'Ils sont sur l\'appareil mais pas cochés. Cochez-les pour les garder. Si l\'un est activé dans MENU → Mods, coupez-le d\'abord, sinon le téléphone s\'arrête avant d\'écrire quoi que ce soit.';

  @override
  String get phoneModsKnowTitle => 'À savoir';

  @override
  String get phoneModsWhat =>
      'Ce qui se passe : le téléphone place le chargeur de mods, puis chaque mod coché, dans la mémoire de travail de l\'appareil. Environ une minute, plus pour les gros mods.';

  @override
  String get installWhere =>
      'Où : seulement dans la mémoire de travail de l\'appareil. Rien sur la carte mémoire, rien dans les réglages enregistrés de l\'appareil.';

  @override
  String get installWhereTech =>
      'Techniquement : des fichiers dans /tmp_bt et quelques modifications du programme de l\'appareil en marche (im.elf), tous deux en mémoire vive.';

  @override
  String get phoneModsUndo =>
      'Pour annuler : éteignez l\'appareil. Tout ce qui a été copié s\'efface, rien à restaurer, sauf si un avertissement ci-dessous dit autre chose.';

  @override
  String get phoneModsCheckedShort =>
      'Le téléphone vérifie chaque fichier et l\'appareil avant d\'écrire, et s\'arrête si quelque chose ne correspond pas.';

  @override
  String get phoneModsCheckedTitle => 'Ce que le téléphone vérifie';

  @override
  String get phoneModsChecked =>
      'Vérifié avant d\'écrire : les empreintes (SHA-256) de Mod Loader et de chaque mod du catalogue, chaque fichier personnel à nouveau avec les contrôles du Mod Manager, le modèle de l\'appareil et la disposition de son logiciel. L\'installateur vérifie ensuite les octets exacts du programme de l\'appareil et s\'arrête si quoi que ce soit diffère.';

  @override
  String get installRules =>
      'Batterie au-dessus de la moitié. Ne débranchez pas l\'appareil, et gardez cet écran ouvert jusqu\'à Terminé.';

  @override
  String get phoneModsWarnings => 'À lire avant de continuer';

  @override
  String phoneModsWarningLine(String mod, String warning) {
    return '$mod : $warning';
  }

  @override
  String get installBatteryOk =>
      'La batterie de l\'appareil est au-dessus de la moitié';

  @override
  String get phoneModsAcknowledge => 'J\'ai lu les avertissements ci-dessus';

  @override
  String get installContinue => 'Continuer';

  @override
  String get installConfirmTitle => 'Écrire sur l\'appareil maintenant ?';

  @override
  String phoneModsConfirmBody(int copy, int remove) {
    String _temp0 = intl.Intl.pluralLogic(
      copy,
      locale: localeName,
      other:
          'Le chargeur de mods et $copy mods vont dans la mémoire de travail de l\'appareil',
      one: 'Le chargeur de mods et 1 mod vont dans la mémoire de travail de l\'appareil',
      zero: 'Le chargeur de mods va dans la mémoire de travail de l\'appareil',
    );
    String _temp1 = intl.Intl.pluralLogic(
      remove,
      locale: localeName,
      other: ', $remove sont retirés.',
      one: ', 1 est retiré.',
      zero: '.',
    );
    return '$_temp0$_temp1 Éteindre l\'appareil les efface.';
  }

  @override
  String phoneModsConfirmWarnings(String titles) {
    return 'Avertissements lus : $titles';
  }

  @override
  String get modsInstall => 'Installer sur l\'appareil';

  @override
  String get phoneModsProgressTitle => 'Installation des mods';

  @override
  String installStep(String step) {
    String _temp0 = intl.Intl.selectLogic(step, {
      'scan': 'Vérification de l\'appareil',
      'verify': 'Vérification des fichiers',
      'mlv2_sync': 'Copie vers l\'appareil',
      'receipt': 'Enregistrement du compte rendu',
      'other': 'En cours',
    });
    return '$_temp0';
  }

  @override
  String installUploaded(String name, int percent) {
    return '$name : $percent %';
  }

  @override
  String get modsLoaderName => 'Chargeur de mods';

  @override
  String get installDoNotUnplug =>
      'Ne débranchez pas l\'appareil. Gardez cet écran ouvert.';

  @override
  String get installDoneTitle => 'Mods installés';

  @override
  String get phoneModsDoneBody =>
      'Sur l\'appareil : MENU → Mods, puis activez chaque mod. Ils s\'effacent quand vous éteignez l\'appareil.';

  @override
  String phoneModsOutcome(String outcome) {
    String _temp0 = intl.Intl.selectLogic(outcome, {
      'installed': 'Installé',
      'alreadyThere': 'Déjà sur l\'appareil',
      'removed': 'Retiré',
      'keptFromComputer': 'Gardé (installé depuis l\'ordinateur)',
      'openMenu': 'Mis à jour : ouvrez MENU sur l\'appareil',
      'other': 'Pas fait',
    });
    return '$_temp0';
  }

  @override
  String phoneModsReloadPending(String name) {
    return '$name : mis à jour. Ouvrez MENU sur l\'appareil pour charger la nouvelle version.';
  }

  @override
  String get installReceiptSaved =>
      'Un compte rendu de l\'installation est gardé sur le téléphone. Pour l\'envoyer vers un ordinateur : Détails techniques, Partager les comptes rendus.';

  @override
  String get phoneModsBlockedTitle => 'Installation impossible pour l\'instant';

  @override
  String get phoneModsNothingToDo =>
      'Rien à changer : l\'appareil a déjà ces mods et le chargeur de mods tourne.';

  @override
  String get installFailedTitle => 'Installation arrêtée';

  @override
  String get installFailedNothing => 'Rien n\'a été écrit sur l\'appareil.';

  @override
  String get installFailedRam =>
      'Rien de permanent n\'a été modifié. Des fichiers ont été copiés dans la mémoire de travail de l\'appareil : éteignez-le puis rallumez-le pour les effacer.';

  @override
  String installStoppedAt(String step) {
    return 'Arrêté à : $step';
  }

  @override
  String get modsErrNotRead =>
      'Vérifiez d\'abord l\'appareil, puis réessayez. Rien n\'a été écrit.';

  @override
  String get modsErrNotReady =>
      'L\'appareil n\'est plus prêt (débranché ou changé). Vérifiez-le à nouveau. Rien n\'a été écrit.';

  @override
  String get modsErrBusy =>
      'Patientez : le téléphone est encore occupé avec l\'appareil.';

  @override
  String get modsErrNoLoader =>
      'Il manque à cette version de l\'app les fichiers du chargeur de mods. Rien n\'a été écrit.';

  @override
  String get modsErrPlanNotShown =>
      'Le récapitulatif de ces mods n\'a pas été montré, rien n\'a donc été écrit. Touchez à nouveau Installer.';

  @override
  String get modsErrOtherCamera =>
      'Un autre appareil est branché. Vérifiez-le d\'abord. Rien n\'a été écrit.';

  @override
  String get modsErrCardMounted =>
      'Android a ouvert la carte de l\'appareil. Éjectez-la d\'abord : tirez les notifications, touchez la clé USB, puis Éjecter (ou Paramètres, Stockage). Ne touchez jamais « configurer » : cela formaterait la carte. Vérifiez ensuite l\'appareil à nouveau. Rien n\'a été envoyé à l\'appareil.';

  @override
  String get modsErrNoPermission =>
      'L\'accès USB n\'est pas autorisé. Vérifiez à nouveau l\'appareil et choisissez OK quand Android le demande. Rien n\'a été écrit.';

  @override
  String get modsErrOpenFailed =>
      'Le téléphone n\'a pas pu ouvrir le port USB de l\'appareil. Débranchez-le, attendez 5 secondes, rebranchez-le. Rien n\'a été écrit.';

  @override
  String get modsErrUsbNothing =>
      'La connexion USB a lâché. Débranchez l\'appareil, rebranchez-le, puis réessayez. Rien n\'a été écrit.';

  @override
  String get modsErrUsbWrote =>
      'La connexion USB a lâché pendant l\'installation. Éteignez puis rallumez l\'appareil : ce qui a été copié s\'efface.';

  @override
  String modsErrUnplugged(String wrote) {
    String _temp0 = intl.Intl.selectLogic(wrote, {
      'yes': 'L\'appareil a été débranché pendant l\'installation. Éteignez-le puis rallumez-le : ce qui a été copié s\'efface.',
      'other': 'L\'appareil a été débranché pendant l\'installation. Éteignez-le puis rallumez-le. Rien n\'a été écrit.',
    });
    return '$_temp0';
  }

  @override
  String get modsErrCameraChanged =>
      'L\'appareil a changé depuis sa vérification. Vérifiez-le à nouveau. Rien n\'a été écrit.';

  @override
  String get modsErrNeedsComputer =>
      'Cet appareil a d\'abord besoin de la préparation unique, faite depuis un ordinateur avec le Mod Manager.';

  @override
  String modsErrIdentity(String readModel, String code, String readFirmware) {
    return 'Lu : modèle $readModel, code produit $code, firmware $readFirmware.';
  }

  @override
  String get modsErrNoRoom =>
      'Pas assez de place dans la mémoire de travail de l\'appareil pour cette installation. Éteignez puis rallumez l\'appareil (cela la vide), puis vérifiez-le à nouveau. Rien n\'a été écrit.';

  @override
  String get modsErrMemoryFull =>
      'La mémoire de travail de l\'appareil est pleine. Rien n\'a été copié. Éteignez puis rallumez l\'appareil (cela la vide), puis vérifiez-le à nouveau.';

  @override
  String modsErrNotRam(String wrote) {
    String _temp0 = intl.Intl.selectLogic(wrote, {
      'yes': 'Aucun fichier n\'a été copié.',
      'other': 'Rien n\'a été écrit.',
    });
    return 'Le téléphone s\'est arrêté : sur cet appareil, un redémarrage n\'effacerait pas ce qu\'il copie, alors qu\'une installation depuis le téléphone doit toujours s\'annuler par un redémarrage. $_temp0 Éteignez puis rallumez l\'appareil, puis vérifiez-le à nouveau.';
  }

  @override
  String get modsErrAirplane =>
      'L\'appareil a refusé la copie. Sur l\'appareil, désactivez le mode avion, puis réessayez.';

  @override
  String modsErrModOnBefore(String names) {
    return 'Cette installation retirerait $names de l\'appareil, mais un mod est encore activé. Sur l\'appareil : MENU → Mods, coupez tous les mods, ou éteignez puis rallumez l\'appareil ; vérifiez-le ensuite à nouveau. Rien n\'a été écrit.';
  }

  @override
  String modsErrModOnMid(String names) {
    return 'Un mod a été activé pendant l\'installation : $names n\'a pas été retiré et l\'installation s\'est arrêtée. Ce qui a été copié n\'est qu\'en mémoire de travail. Sur l\'appareil : MENU → Mods, coupez tous les mods, ou éteignez puis rallumez l\'appareil ; vérifiez-le ensuite à nouveau.';
  }

  @override
  String get modsErrUnknownState =>
      'L\'appareil est dans un état que l\'installateur ne reconnaît pas, il s\'est donc arrêté. Éteignez puis rallumez l\'appareil, puis réessayez.';

  @override
  String get modsErrFileCheck =>
      'Un fichier de mod n\'a pas passé sa vérification, il n\'a donc pas été envoyé. Réinstallez l\'app.';

  @override
  String get modsErrReload =>
      'Un mod n\'a pas pu être rechargé. Éteignez puis rallumez l\'appareil, puis réinstallez.';

  @override
  String modsErrExclusive(String a, String b) {
    return '$a et $b ne peuvent pas être actifs ensemble : décochez-en un.';
  }

  @override
  String modsErrTooMany(int count, int max) {
    return 'Trop de mods cochés ($count, $max au plus). Décochez-en.';
  }

  @override
  String get modsErrWrongModel =>
      'Ces mods sont pour un autre modèle d\'appareil.';

  @override
  String get modsErrNoCamera =>
      'Aucun appareil trouvé en Stockage de masse. Vérifiez le câble, l\'adaptateur, et que l\'appareil est allumé.';

  @override
  String get modsErrUnsupported =>
      'Ce modèle d\'appareil n\'est pas encore pris en charge. Rien n\'a été modifié.';

  @override
  String get modsErrGeneric =>
      'L\'installation s\'est arrêtée sur une erreur inattendue.';

  @override
  String get modsGuideEyebrow => 'Aide';

  @override
  String get modsGuideSource =>
      'D\'après le Guided Setup et le guide du Mod Manager.';

  @override
  String get guideHowTitle => 'Comment marchent les mods';

  @override
  String get guideHowSummary =>
      'Ce qui change sur l\'appareil, et pour combien de temps.';

  @override
  String get guideHowBody =>
      'Les mods s\'effacent quand vous éteignez l\'appareil : il redevient normal.\nLes changements permanents restent dans l\'appareil. Chacun vous demande d\'abord votre accord, et l\'ordinateur peut l\'annuler.\nVous activez ou coupez les mods sur l\'appareil lui-même, dans MENU → Mods.\nLe téléphone installe les mods. Les changements permanents et la préparation unique se font sur ordinateur.';

  @override
  String get guideConnectTitle => 'Brancher votre appareil';

  @override
  String get guideConnectSummary =>
      'Quatre points à vérifier avant de brancher.';

  @override
  String get guideNotFoundTitle => 'Appareil introuvable ?';

  @override
  String get guideNotFoundSummary => 'Câble, adaptateur et autres applis.';

  @override
  String get guideNotFoundBody =>
      'Utilisez le câble fourni avec l\'appareil. Certains câbles ne font que charger et ne transmettent pas de données.\nBranchez l\'adaptateur OTG directement sur le téléphone, sans hub USB.\nFermez les autres applis qui utilisent l\'appareil, comme Imaging Edge ou un import de photos.\nDébranchez le câble, attendez 5 secondes, puis rebranchez-le.';

  @override
  String get guideSwitchTitle => 'Activer ou couper un mod';

  @override
  String get guideSwitchSummary => 'Sur l\'appareil, dans MENU → Mods.';

  @override
  String get guideSwitchBody =>
      'Sur l\'appareil, appuyez sur MENU et ouvrez l\'onglet Mods pour activer ou couper une fonction.\nLes mods s\'effacent quand l\'appareil s\'éteint. Réinstallez-les la fois suivante.\nArrivederci : coupez-le toujours dans MENU → Mods avant d\'éteindre, sinon son changement de couleurs reste enregistré dans l\'appareil.';

  @override
  String get guideUndoTitle => 'Annuler et revenir à l\'origine';

  @override
  String get guideUndoSummary => 'Depuis l\'ordinateur, pour l\'instant.';

  @override
  String get guideUndoBody =>
      'Sur l\'ordinateur, la partie « What changed & undo » du Mod Manager liste chaque changement enregistré sur votre appareil.\n« Undo last install » annule la dernière installation.\n« Restore camera to stock » annule tout : les réglages reprennent leur valeur d\'avant et l\'outil USB est retiré.\nLes mods n\'ont besoin de rien : éteindre l\'appareil les efface.\nUne couleur enregistrée par Arrivederci (appareil éteint avec le mod actif) ne peut pas encore être annulée automatiquement.';

  @override
  String get modTitleMenuTouchFull => 'Menus tactiles';

  @override
  String get modPlainMenuTouchFull =>
      'Utilisez l\'écran tactile dans les menus de l\'appareil : touchez onglets et options, faites défiler du doigt.';

  @override
  String get modTitleArrivederci => 'Rendu ARRI pour la vidéo S-Log3';

  @override
  String get modPlainArrivederci =>
      'Les couleurs et la courbe « ARRI Classic » pour vos vidéos en S-Log3.';

  @override
  String get modWarnArrivederci =>
      'Pour la vidéo avec le profil d\'image S-Log3. Coupez-le dans MENU → Mods avant d\'éteindre l\'appareil, sinon ses couleurs restent enregistrées dans l\'appareil.';

  @override
  String get modTitleRearLcd60fps => 'Écran arrière plus fluide';

  @override
  String get modPlainRearLcd60fps =>
      'La visée sur l\'écran arrière passe à 60 images par seconde au lieu de 30. Le viseur garde sa qualité.';

  @override
  String get modTitleModsTabLook => 'Icône de l\'onglet Mods';

  @override
  String get modPlainModsTabLook =>
      'Donne son icône à l\'onglet Mods du menu de l\'appareil, au lieu d\'une étoile.';

  @override
  String get modKnowModsTabLook => 'S\'active tout seul une fois installé.';

  @override
  String get modTitleOpenGateSensor => 'Vidéo Open Gate, étape 1';

  @override
  String get modPlainOpenGateSensor =>
      'Filme avec tout le capteur 3:2, enregistré dans le fichier vidéo 16:9 habituel. À essayer en premier.';

  @override
  String get modWarnOpenGateSensor =>
      'Testé seulement en simulation pour l\'instant. Essayez cette étape avant la version complète. Un seul mod Open Gate à la fois.';

  @override
  String get modTitleOpenGate32 => 'Vidéo Open Gate, 3:2';

  @override
  String get modPlainOpenGate32 => 'Filme en Open Gate 3:2 à 3240 × 2160.';

  @override
  String get modWarnOpenGate32 =>
      'Testé seulement en simulation pour l\'instant. Vérifiez d\'abord l\'étape 1. Un seul mod Open Gate à la fois.';

  @override
  String get tweakTitleRecLimit => 'Plus de limite de 30 min en vidéo';

  @override
  String get tweakPlainRecLimit => 'Supprime l\'arrêt à 29 min 50 s en vidéo.';

  @override
  String get tweakTitleRecLimit4k => '4K plus longue';

  @override
  String get tweakPlainRecLimit4k =>
      'Allonge l\'enregistrement 4K sur les anciens boîtiers limités à 5 minutes.';

  @override
  String get tweakKnowRecLimit4k =>
      'Ne change rien sur les boîtiers sans cette limite.';

  @override
  String get tweakTitleLanguage => 'Les 35 langues du menu';

  @override
  String get tweakPlainLanguage =>
      'Affiche les 35 langues du menu sur les appareils bridés par région.';

  @override
  String get tweakTitlePalNtscSelector => 'Choix PAL / NTSC';

  @override
  String get tweakPlainPalNtsc =>
      'Affiche le choix PAL / NTSC dans le menu Réglage de l\'appareil.';

  @override
  String get modTitleOpenGate5400Test => 'Test Open Gate 5400 (diagnostic)';

  @override
  String get modPlainOpenGate5400Test =>
      'Test de développeur d\'une lecture du capteur en 5400 × 3600.';

  @override
  String get modKnowOpenGate5400Test =>
      'Diagnostic seulement. Un seul mod Open Gate à la fois.';

  @override
  String get modTitleRcrawEnableTest => 'Test RAW plus de 8 bits (diagnostic)';

  @override
  String get modPlainRcrawEnableTest =>
      'Test de développeur qui bascule un réglage RAW et écrit un journal sur l\'appareil.';

  @override
  String get modKnowRcrawEnableTest => 'Diagnostic seulement.';

  @override
  String get modTitleRcrawW2Probe => 'Lecture RAW seule (diagnostic)';

  @override
  String get modPlainRcrawW2Probe =>
      'Sonde de développeur qui lit l\'état RAW sans rien changer.';

  @override
  String get modKnowRcrawW2Probe => 'Diagnostic seulement.';

  @override
  String get modTitlePhotonBin6mp => 'RAW 6 MP basse lumière';

  @override
  String get modPlainPhotonBin6mp =>
      'Regroupe les pixels voisins en un RAW de 6 MP pour la basse lumière, avec ses réglages dans son propre menu.';

  @override
  String get modKnowPhotonBin6mp =>
      'Expérimental, testé seulement en simulation.';

  @override
  String get modTitleUsbStreamingTest =>
      'Test de streaming USB (simulation seulement)';

  @override
  String get modPlainUsbStreamingTest =>
      'Test de développeur pour le simulateur. Il refuse de tourner sur un vrai appareil.';

  @override
  String get modKnowUsbStreamingTest => 'Diagnostic seulement.';
}
