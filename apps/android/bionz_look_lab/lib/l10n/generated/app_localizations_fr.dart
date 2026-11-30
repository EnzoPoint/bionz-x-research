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
  String get suggestNetwork => 'Proposer ce réseau à Android';

  @override
  String get suggestNetworkDetail =>
      'Votre téléphone rejoint tout seul le Wi-Fi de l\'appareil quand il est à portée.';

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
  String get storageTitle => 'Dans la galerie du téléphone, album BionzLookLab';

  @override
  String get storageDetail =>
      'Dossier DCIM/BionzLookLab. Les RAW sont gardés tels que l\'appareil les a créés ; les photos retouchées avec une pellicule sont enregistrées en plus, en JPEG, à côté.';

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
  String get modsComingNext => 'Bientôt';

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
}
