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
      'Cela se fait une fois, depuis un ordinateur. L\'onglet Mods du téléphone ne sait pas encore installer WiFiSync.';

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
  String get modsSubtitle => 'Ajoutez des fonctions à votre appareil Sony';

  @override
  String get modsSectionGuides => 'Guides';

  @override
  String get modsSectionSetup => 'Mise en route';

  @override
  String get modsSectionCatalog => 'Mods et ajustements';

  @override
  String get modsSectionGuidesDetail => 'Le fonctionnement, en clair';

  @override
  String get modsSectionSetupDetail => 'Votre appareil, et l\'étape suivante';

  @override
  String get modsSectionCatalogDetail =>
      'Ce que vous pouvez ajouter à l\'appareil';

  @override
  String get modsSafeTitle => 'Sûr par défaut';

  @override
  String get modsSafeBody =>
      'Les mods vivent seulement dans la mémoire de l\'appareil : éteignez-le, il revient à la normale. Tout ce qui s\'enregistre dans l\'appareil vous demande d\'abord votre accord et peut être annulé.';

  @override
  String get modsChecking => 'Vérification de l\'appareil…';

  @override
  String get modsCheckAgain => 'Vérifier à nouveau';

  @override
  String get modsUnknownModel => 'Cet appareil';

  @override
  String get modsStateUnavailable =>
      'Le téléphone ne lit pas encore l\'appareil';

  @override
  String get modsStateUnavailableHint =>
      'La lecture de l\'appareil en USB depuis le téléphone arrive bientôt.';

  @override
  String get modsStateOffline => 'Aucun appareil branché';

  @override
  String get modsStateOfflineHint =>
      'Allumez l\'appareil et branchez son câble USB.';

  @override
  String modsStateFound(String model) {
    return '$model branché';
  }

  @override
  String get modsStateFoundHint =>
      'Une étape avant les mods : la mise en route unique, depuis un ordinateur.';

  @override
  String modsStateBlocked(String model) {
    return '$model ne peut pas être préparé automatiquement';
  }

  @override
  String get modsStateBlockedHint =>
      'Cet appareil et ce firmware n\'acceptent pas le débogueur USB. Rien n\'a été modifié.';

  @override
  String modsStateUnsupported(String model) {
    return '$model n\'est pas encore pris en charge';
  }

  @override
  String get modsStateUnsupportedHint => 'Rien n\'a été modifié.';

  @override
  String modsStateHelper(String model) {
    return '$model est préparé';
  }

  @override
  String get modsStateHelperHint =>
      'Le Mod Loader démarre quand des mods sont installés.';

  @override
  String modsStateReady(String model) {
    return '$model est prêt pour les mods';
  }

  @override
  String get modsStateReadyHint =>
      'Activez ou coupez les mods sur l\'appareil : MENU → Mods.';

  @override
  String get modsFactCamera => 'Appareil';

  @override
  String get modsFactModel => 'Modèle';

  @override
  String get modsFactFirmware => 'Firmware';

  @override
  String get modsFactDebugger => 'Débogueur USB';

  @override
  String get modsFactLoader => 'Mod Loader';

  @override
  String get modsValueConnected => 'Branché';

  @override
  String get modsValueNotConnected => 'Non branché';

  @override
  String get modsValueNotRead => 'Pas encore lu';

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
  String get modsNextStep => 'Étape suivante';

  @override
  String get modsNextUnavailable =>
      'Pour l\'instant, installez les mods avec le Mod Manager sur un ordinateur : Guided Setup.\nCette page montrera votre appareil dès que le téléphone pourra le lire.';

  @override
  String get modsNextOffline =>
      'Chargez la batterie au moins à moitié.\nSur l\'appareil : MENU → Réglage → Connexion USB → Auto.\nDésactivez le mode avion.\nAllumez l\'appareil et branchez le câble USB.';

  @override
  String get modsNextFound =>
      'Sur un ordinateur, ouvrez le Mod Manager : Guided Setup, puis Install on my camera.\nL\'appareil redémarre une fois pendant cette étape. Suivez ce que dit l\'ordinateur.\nRebranchez ensuite l\'appareil au téléphone et vérifiez à nouveau.';

  @override
  String get modsNextBlocked =>
      'Les mods ne peuvent pas être installés sur cet appareil et ce firmware pour l\'instant.\nRien n\'a été modifié sur l\'appareil.';

  @override
  String get modsNextUnsupported =>
      'Rien n\'a été modifié sur l\'appareil.\nSur un ordinateur, le Mod Manager peut exporter un fichier de diagnostic en lecture seule pour aider à ajouter ce modèle.';

  @override
  String get modsNextHelper =>
      'Choisissez vos mods dans Mods et ajustements.\nL\'installation depuis le téléphone arrive bientôt. Pour l\'instant, passez par le Mod Manager sur un ordinateur.';

  @override
  String get modsNextReady =>
      'Sur l\'appareil, appuyez sur MENU et ouvrez l\'onglet Mods pour activer ou couper une fonction.\nLes mods en mémoire disparaissent quand l\'appareil s\'éteint. Réinstallez-les la fois suivante.';

  @override
  String get modsComputerTitle => 'Une seule fois, depuis un ordinateur';

  @override
  String get modsComputerBody =>
      'La première mise en route place un petit assistant sur l\'appareil, le débogueur USB. Pour l\'instant, cette étape unique se fait depuis un ordinateur, avec le Mod Manager : Guided Setup, puis Install on my camera.';

  @override
  String get modsComputerDone => 'Déjà fait sur cet appareil.';

  @override
  String get modsFirstOnPhone => 'Le premier sur le téléphone';

  @override
  String get modsInstall => 'Installer';

  @override
  String get modsComputerOnly => 'Sur ordinateur pour l\'instant';

  @override
  String get modsRuntimeTitle => 'Mods de l\'appareil';

  @override
  String get modsRuntimeNote =>
      'Ils vivent dans la mémoire de l\'appareil. Éteignez-le : il revient à la normale.';

  @override
  String modsForTarget(String model, String firmware, int count) {
    return 'Pour $model · firmware $firmware · jusqu\'à $count actifs à la fois';
  }

  @override
  String get modsTweaksTitle => 'Ajustements permanents';

  @override
  String get modsTweaksNote =>
      'Enregistrés dans l\'appareil jusqu\'à ce que vous les annuliez. Chacun vous demande d\'abord votre accord.';

  @override
  String get modsBadgeVerified => 'VÉRIFIÉ';

  @override
  String get modsBadgeUsable => 'UTILISABLE';

  @override
  String get modsBadgeExperimental => 'EXPÉRIMENTAL';

  @override
  String get modsBadgeRecommended => 'RECOMMANDÉ';

  @override
  String get modsBadgeMemory => 'MÉMOIRE SEULE';

  @override
  String get modsBadgePermanent => 'PERMANENT';

  @override
  String get modsAsksFirst => 'Demande votre accord avant d\'être installé.';

  @override
  String modsExclusive(String group) {
    return 'Un seul mod $group peut être actif à la fois.';
  }

  @override
  String get modsUndoable =>
      'Annulable depuis l\'ordinateur : Restore camera to stock.';

  @override
  String get modsWorksWith => 'Compatible avec';

  @override
  String get modsFile => 'Fichier';

  @override
  String get modsCatalogText => 'Description du Mod Manager';

  @override
  String get modsMoreDetails => 'Détails';

  @override
  String get modPlainMenuTouchFull =>
      'Utilisez l\'écran tactile dans les menus de l\'appareil : onglets, pages, fenêtres et défilement.';

  @override
  String get modPlainArrivederci =>
      'Le rendu film classique d\'ARRI pour la vidéo en S-Log3.';

  @override
  String get modPlainRearLcd60fps =>
      'Une visée plus fluide sur l\'écran arrière : 60 images par seconde au lieu de 30.';

  @override
  String get modPlainModsTabLook =>
      'Donne son icône à l\'onglet Mods du menu de l\'appareil.';

  @override
  String get modPlainOpenGateSensor =>
      'Filme avec tout le capteur 3:2, enregistré dans le fichier vidéo 16:9 habituel. À tester en premier.';

  @override
  String get modPlainOpenGate32 => 'Filme en Open Gate 3:2 à 3240 × 2160.';

  @override
  String get modWarnArrivederci =>
      'Coupez-le dans MENU → Mods avant d\'éteindre l\'appareil, sinon ses couleurs restent enregistrées dans l\'appareil.';

  @override
  String get modWarnOpenGateSensor =>
      'Vérifié seulement sur émulateur. Testez cette étape avant la version complète.';

  @override
  String get modWarnOpenGate32 =>
      'Vérifié seulement sur émulateur. Vérifiez d\'abord l\'étape capteur.';

  @override
  String get tweakPlainRecLimit =>
      'Supprime la limite de 29 min 50 s en vidéo.';

  @override
  String get tweakPlainRecLimit4k =>
      'Allonge la durée d\'enregistrement 4K sur les anciens boîtiers limités à 5 minutes.';

  @override
  String get tweakPlainLanguage =>
      'Affiche les 35 langues du menu sur les appareils bridés par région.';

  @override
  String get tweakPlainPalNtsc =>
      'Affiche le choix PAL / NTSC dans le menu Réglage de l\'appareil.';

  @override
  String get modsGuideEyebrow => 'Guide';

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
      'Les mods vivent dans la mémoire de l\'appareil. Éteignez-le : il revient à la normale.\nLes ajustements permanents sont enregistrés dans l\'appareil. Chacun vous demande d\'abord votre accord et peut être annulé.\nVous activez ou coupez les mods sur l\'appareil lui-même, dans MENU → Mods.\nTout ce que le Mod Manager change peut être annulé depuis l\'ordinateur.';

  @override
  String get guideConnectTitle => 'Brancher votre appareil';

  @override
  String get guideConnectSummary =>
      'Quatre points à vérifier avant de brancher.';

  @override
  String get guideNotFoundTitle => 'Appareil introuvable ?';

  @override
  String get guideNotFoundSummary => 'Câble, prise et autres applis.';

  @override
  String get guideNotFoundBody =>
      'Utilisez le câble fourni avec l\'appareil. Certains câbles ne font que charger et ne transmettent pas de données.\nBranchez-le directement, sans passer par un hub USB.\nFermez les autres applis photo, comme Imaging Edge ou un import de photos.\nDébranchez le câble, attendez 5 secondes, puis rebranchez-le.';

  @override
  String get guideSwitchTitle => 'Activer ou couper un mod';

  @override
  String get guideSwitchSummary => 'Sur l\'appareil, dans MENU → Mods.';

  @override
  String get guideSwitchBody =>
      'Sur l\'appareil, appuyez sur MENU et ouvrez l\'onglet Mods pour activer ou couper une fonction.\nLes mods en mémoire disparaissent quand l\'appareil s\'éteint. Réinstallez-les la fois suivante.\nArrivederci : coupez-le toujours dans MENU → Mods avant d\'éteindre, sinon son changement de couleurs reste enregistré dans l\'appareil.';

  @override
  String get guideUndoTitle => 'Annuler et revenir à l\'origine';

  @override
  String get guideUndoSummary => 'Depuis l\'ordinateur, pour l\'instant.';

  @override
  String get guideUndoBody =>
      'Dans le Mod Manager, la partie What changed & undo liste chaque changement enregistré sur votre appareil.\nUndo last install annule la dernière installation.\nRestore camera to stock annule tout : les ajustements reprennent leur valeur d\'avant et le débogueur USB est retiré.\nLes mods en mémoire n\'ont besoin de rien : éteindre l\'appareil les efface.\nUne couleur enregistrée par Arrivederci (appareil éteint avec le mod actif) ne peut pas encore être annulée automatiquement.';

  @override
  String get groupLab => 'Labo';

  @override
  String get modsLabEntry => 'Mods (lab)';

  @override
  String get modsLabEntryDetail =>
      'Essai : lire l\'appareil par câble USB. N\'écrit rien.';

  @override
  String get modsLabTitle => 'Mods (lab)';

  @override
  String get modsLabIntro =>
      'Branchez le téléphone sur le port USB de l\'appareil, appareil allumé, Connexion USB réglée sur Stockage de masse. Cet écran ne fait que lire ; il n\'écrit jamais sur l\'appareil.';

  @override
  String get modsDetect => 'Détecter l\'appareil';

  @override
  String get modsDetecting => 'Lecture de l\'appareil…';

  @override
  String get modsNothingWritten => 'Rien n\'a été écrit sur l\'appareil.';

  @override
  String modsStage(String stage) {
    String _temp0 = intl.Intl.selectLogic(stage, {
      'card_mounted': 'Android a monté la carte de l\'appareil, le téléphone n\'y a donc pas touché. Éjectez-la d\'abord : tirez les notifications, touchez la clé USB, puis Éjecter. Ne touchez jamais « configurer » : cela formate la carte.',
      'unknown_device': 'Cet appareil USB Sony n\'est pas l\'appareil photo en stockage de masse, le téléphone n\'y a donc pas touché.',
      'done': 'Appareil lu.',
      'not_read': 'Appareil sur USB, pas encore lu.',
      'no_camera': 'Aucun appareil trouvé. Vérifiez le câble et que l\'appareil est allumé.',
      'unsupported_mode': 'L\'appareil n\'est pas en mode Stockage de masse.',
      'permission_denied': 'L\'accès USB a été refusé.',
      'unplugged': 'L\'appareil a été débranché.',
      'open_failed':
          'Le téléphone n\'a pas pu ouvrir le port USB de l\'appareil.',
      'not_a_camera': 'Cet appareil USB n\'est pas un appareil photo Sony.',
      'transport_error':
          'L\'échange USB a échoué. Débranchez puis rebranchez l\'appareil.',
      'other': 'La détection n\'est pas disponible ici.',
    });
    return '$_temp0';
  }

  @override
  String get modsCamera => 'Appareil';

  @override
  String get modsDebugger => 'Débogueur de mods';

  @override
  String modsReachable(String version) {
    return 'Joignable : $version';
  }

  @override
  String get modsNotReachable => 'Injoignable';

  @override
  String get modsCameraProgram => 'Programme de l\'appareil (im.elf)';

  @override
  String modsRunning(int pid) {
    return 'En marche, processus $pid';
  }

  @override
  String get modsAbsent => 'Absent';

  @override
  String get modsHooks => 'Accroches du menu';

  @override
  String get modsFirmware => 'Micrologiciel';

  @override
  String get modsUnknown => 'Inconnu';

  @override
  String get modsUsb => 'USB';

  @override
  String get modsRawLog => 'Journal brut';

  @override
  String get modsCopyLog => 'Copier le journal';

  @override
  String get modsLogCopied => 'Journal copié';

  @override
  String get usbSafetyTitle => 'Avant de brancher l\'appareil';

  @override
  String get usbSafetyFormat =>
      'Android peut proposer de « configurer » ou de formater la carte de l\'appareil (« Clé USB Sony non prise en charge »). N\'acceptez jamais : vos photos seraient effacées. Ignorez cette notification.';

  @override
  String get usbSafetyAdapter =>
      'Branchez un adaptateur OTG USB-C sur le téléphone, puis le câble USB de l\'appareil. Un simple câble USB-C vers micro-USB ne marche pas : le téléphone reste en mode périphérique.';

  @override
  String get usbSafetyThisDevice =>
      'Dans la notification USB du téléphone, « USB contrôlé par » doit être « Cet appareil ».';

  @override
  String get usbSafetyUnplug =>
      'Ne débranchez pas pendant la lecture. Débranchez quand l\'écran indique Terminé.';

  @override
  String get usbReading => 'Lecture de l\'appareil. Ne le débranchez pas.';

  @override
  String get usbDone => 'Terminé. Vous pouvez débrancher l\'appareil.';

  @override
  String get modsStateAttached => 'Appareil branché, pas encore lu';

  @override
  String get modsStateAttachedHint =>
      'Touchez Détecter l\'appareil. Le téléphone ne fait que lire ; rien n\'est écrit.';

  @override
  String get modsUsbNextOffline =>
      'Allumez l\'appareil. Sur l\'appareil : MENU → Réglages → Connexion USB → Stockage de masse.\nDésactivez le mode avion de l\'appareil.\nBranchez un adaptateur OTG USB-C sur le téléphone, puis le câble USB de l\'appareil.';

  @override
  String get modsUsbNextAttached =>
      'Touchez Détecter l\'appareil.\nSi Android demande l\'accès USB, choisissez OK.\nAttendez Terminé avant de débrancher.';

  @override
  String get modsUsbNoAnswerNext =>
      'Étape ordinateur déjà faite sur cet appareil ? Désactivez le mode avion, redémarrez l\'appareil, puis détectez à nouveau.';

  @override
  String get modsValuePlugged => 'Branché';

  @override
  String get modsFactModFiles => 'Fichiers de mods';

  @override
  String get installWhere =>
      'Ce qui est écrit : des fichiers dans /tmp_bt et quelques modifications dans le programme de l\'appareil en marche, tous deux en mémoire vive. Rien sur la carte mémoire, rien dans la mémoire permanente de l\'appareil.';

  @override
  String get installRules =>
      'Batterie au-dessus de la moitié. Ne débranchez pas l\'appareil et gardez cet écran ouvert jusqu\'à Terminé.';

  @override
  String get installBatteryOk =>
      'La batterie de l\'appareil est au-dessus de la moitié';

  @override
  String get installContinue => 'Continuer';

  @override
  String get installConfirmTitle => 'Écrire sur l\'appareil maintenant ?';

  @override
  String get installDoNotUnplug =>
      'Ne débranchez pas l\'appareil. Gardez cet écran ouvert.';

  @override
  String installStep(String step) {
    String _temp0 = intl.Intl.selectLogic(step, {
      'scan': 'Lecture de l\'appareil',
      'verify': 'Vérification des fichiers',
      'mlv2_sync': 'Écriture dans la mémoire vive de l\'appareil',
      'receipt': 'Enregistrement du reçu',
      'other': 'En cours',
    });
    return '$_temp0';
  }

  @override
  String get installDoneTitle => 'Installé';

  @override
  String get installFailedTitle => 'Installation arrêtée';

  @override
  String get installFailedRam =>
      'Rien de permanent n\'a été modifié. Ce qui a été copié est en mémoire vive : éteignez puis rallumez l\'appareil pour l\'effacer.';

  @override
  String installUploaded(String path, int done, int total) {
    return '$path : bloc $done sur $total';
  }

  @override
  String get installReceiptSaved =>
      'Le reçu est enregistré sur le téléphone, comme l\'ordinateur l\'enregistre. Mise en route → Exporter les reçus l\'envoie vers l\'ordinateur.';

  @override
  String get modsExportReceipts => 'Exporter les reçus';

  @override
  String modsExportedReceipts(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count fichiers prêts à partager.',
      one: '1 fichier prêt à partager.',
      zero: 'Aucun reçu ni journal à exporter pour l\'instant.',
    );
    return '$_temp0';
  }

  @override
  String get modsUptime => 'Allumé depuis';

  @override
  String get phoneModsTitle => 'Installer depuis le téléphone';

  @override
  String phoneModsFor(String model, String firmware, String build) {
    return 'Pour $model · firmware $firmware · build $build';
  }

  @override
  String get phoneModsIntro =>
      'Cochez les mods voulus dans la mémoire de l\'appareil. Une installation copie Mod Loader une fois, puis chaque mod. Un mod décoché qui est dans la mémoire de l\'appareil en est retiré.';

  @override
  String get phoneModsOnPhone => 'Téléphone ou ordinateur';

  @override
  String get phoneModsNotForCamera =>
      'Pas encore disponible pour votre appareil';

  @override
  String get phoneModsNotInBuild => 'Absent de cette version de l\'app';

  @override
  String get phoneModsCustomTitle => 'Fichiers .mod personnels';

  @override
  String get phoneModsCustomNote =>
      'Vérifiés comme le + Add Custom .mod du Mod Manager. Un fichier .mod ne dit pas pour quel appareil il a été fait : n\'ajoutez que des fichiers faits pour le vôtre.';

  @override
  String get phoneModsCustomBadge => 'PERSO';

  @override
  String get phoneModsAddCustom => 'Ajouter un .mod';

  @override
  String phoneModsRemoveCustom(String name) {
    return 'Retirer $name';
  }

  @override
  String phoneModsAdded(String name) {
    return 'Ajouté : $name';
  }

  @override
  String phoneModsRefused(String reason) {
    return 'Non ajouté : $reason';
  }

  @override
  String phoneModsInstallSelected(int count) {
    return 'Installer ($count)';
  }

  @override
  String get phoneModsNoneSelected => 'Cochez au moins un mod.';

  @override
  String get phoneModsBlockedTitle => 'Impossible pour l\'instant';

  @override
  String get phoneModsNothingToDo =>
      'Rien à changer : l\'appareil a déjà ces mods et Mod Loader tourne.';

  @override
  String get phoneModsPlanTitle => 'Installer des mods depuis le téléphone';

  @override
  String get phoneModsCopy => 'Copiés dans la mémoire de l\'appareil';

  @override
  String get phoneModsKeep =>
      'Déjà dans la mémoire de l\'appareil, laissés tels quels';

  @override
  String get phoneModsWhat =>
      'Le téléphone copie Mod Loader v2 dans la mémoire de l\'appareil et l\'active dans le programme en marche, puis copie et retire les mods listés plus haut. Comptez environ une minute, plus pour les gros mods.';

  @override
  String get phoneModsUndo =>
      'Pour annuler : éteignez l\'appareil. Ce qui a été copié disparaît, rien à restaurer, sauf si un avertissement ci-dessous dit autre chose.';

  @override
  String get phoneModsChecked =>
      'Vérifié avant d\'écrire : les empreintes (SHA-256) de Mod Loader et de chaque mod du catalogue, chaque fichier personnel à nouveau avec les contrôles du Mod Manager, le modèle de l\'appareil et la disposition de son logiciel. L\'installateur vérifie ensuite les octets exacts du programme de l\'appareil et s\'arrête si quoi que ce soit diffère.';

  @override
  String get phoneModsWarnings => 'À lire avant de continuer';

  @override
  String phoneModsConfirmBody(int copy, int remove) {
    return 'Mod Loader v2 va dans la mémoire vive de l\'appareil, $copy fichiers de mods y sont copiés et $remove retirés. Éteindre l\'appareil les efface.';
  }

  @override
  String get phoneModsProgressTitle => 'Installation des mods';

  @override
  String get phoneModsDoneBody =>
      'Sur l\'appareil : MENU → Mods, puis activez chaque mod. Éteindre l\'appareil les efface.';

  @override
  String phoneModsOutcome(String outcome) {
    String _temp0 = intl.Intl.selectLogic(outcome, {
      'installed': 'Installé',
      'alreadyThere': 'Déjà là',
      'removed': 'Retiré',
      'keptFromComputer': 'Installé depuis l\'ordinateur, gardé',
      'openMenu': 'Mis à jour : ouvrez MENU',
      'other': 'Non fait',
    });
    return '$_temp0';
  }

  @override
  String get phoneModsNeedsScan =>
      'Lisez d\'abord l\'appareil : Mise en route, puis Détecter l\'appareil.';

  @override
  String phoneModsBlockedNote(String reason) {
    return 'Bloqué : $reason';
  }

  @override
  String get phoneModsReadyNote => 'Prêt à installer les mods cochés.';

  @override
  String get phoneModsAutoOn => 'S\'active tout seul';

  @override
  String get phoneModsCustomCheck =>
      'Ne vient pas de la version publiée : vérifiez qu\'il a été fait pour l\'ILCE-6400, firmware 2.00, build 8.2.5.7.';

  @override
  String phoneModsRemoveTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Ces $count mods sont effacés de la mémoire de l\'appareil',
      one: 'Effacé de la mémoire de l\'appareil',
    );
    return '$_temp0';
  }

  @override
  String get phoneModsRemoveExplain =>
      'Ils sont dans la mémoire de l\'appareil mais pas cochés ici. Cochez-les pour les garder. Si l\'un est activé dans MENU → Mods, désactivez-le d\'abord : sinon le téléphone s\'arrête avant d\'écrire quoi que ce soit.';

  @override
  String get phoneModsAcknowledge => 'J\'ai lu les avertissements ci-dessus';

  @override
  String installStoppedAt(String step) {
    return 'Arrêté à : $step';
  }

  @override
  String get installFailedNothing => 'Rien n\'a été écrit sur l\'appareil.';

  @override
  String get phoneModsIdentityUnconfirmed =>
      'Impossible de confirmer le modèle et le firmware de l\'appareil : le téléphone n\'écrit rien tant qu\'il ne lit pas ILCE-6400, firmware 2.00. Débranchez l\'appareil, rebranchez-le, puis détectez-le à nouveau.';

  @override
  String get phoneModsKeptTitle =>
      'Installés depuis l\'ordinateur, gardés (le téléphone ne peut pas les installer)';

  @override
  String phoneModsReloadPending(String name) {
    return '$name : fichier mis à jour dans la mémoire de l\'appareil. Ouvrez MENU sur l\'appareil pour le charger.';
  }
}
