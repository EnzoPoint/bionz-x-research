import 'package:flutter/material.dart';

import 'l10n/l10n.dart';
import 'licenses.dart';
import 'onboarding/onboarding_flow.dart';
import 'onboarding/permission_bridge.dart';
import 'onboarding/setup_store.dart';
import 'screens/home_screen.dart';
import 'services/mods_bridge.dart';
import 'services/phone_mods_bridge.dart';
import 'services/sync_bridge.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  registerBundledLicenses();
  final languages = ChannelLanguageStore();
  final setup = ChannelSetupStore();
  final language = await loadSavedLanguage(languages);
  final setupState = await loadSetupState(setup);
  runApp(
    BionzLookLabApp(
      bridge: PlatformSyncBridge(),
      languageStore: languages,
      initialLanguage: language,
      setupStore: setup,
      initialSetup: setupState,
    ),
  );
}

class BionzLookLabApp extends StatefulWidget {
  const BionzLookLabApp({
    super.key,
    required this.bridge,
    this.modsBridge,
    this.phoneModsBridge,
    this.languageStore,
    this.initialLanguage,
    this.setupStore,
    this.initialSetup,
    this.permissions,
  });

  final SyncBridge bridge;

  /// The camera for the Mods tab (a fake until the USB transport exists).
  final ModsBridge? modsBridge;

  /// The phone's mod files and install (the native channels when null).
  final PhoneModsBridge? phoneModsBridge;

  /// Where the language choice is saved (memory only when null).
  final LanguageStore? languageStore;

  /// Language code to start with, or null to follow the phone.
  final String? initialLanguage;

  /// Where the first-run setup answers are saved (memory only when null).
  final SetupStore? setupStore;

  /// Setup state to start with; null means already set up (tests, previews).
  final SetupState? initialSetup;

  /// Runtime permissions for the setup (the platform channel when null).
  final PermissionBridge? permissions;

  @override
  State<BionzLookLabApp> createState() => _BionzLookLabAppState();
}

class _BionzLookLabAppState extends State<BionzLookLabApp> {
  late final LanguageStore _store =
      widget.languageStore ?? MemoryLanguageStore(widget.initialLanguage);
  late String? _language = widget.initialLanguage;
  late final SetupController _setup = SetupController(
    store: widget.setupStore ?? MemorySetupStore(),
    initial: widget.initialSetup ?? SetupState.done,
  );

  void _setLanguage(String? code) {
    setState(() => _language = code);
    _store.save(code);
  }

  @override
  void dispose() {
    _setup.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      onGenerateTitle: (ctx) => 'BIONZ Look Lab',
      debugShowCheckedModeBanner: false,
      theme: buildLabTheme(),
      locale: _language == null ? null : Locale(_language!),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      builder: (ctx, child) => SetupScope(
        controller: _setup,
        child: AppLanguage(
          code: _language,
          onChanged: _setLanguage,
          child: child!,
        ),
      ),
      // The first-run setup until it is done (or when Settings replays it),
      // then the app.
      home: SetupGate(
        bridge: widget.bridge,
        permissions: widget.permissions ?? const ChannelPermissionBridge(),
        child: HomeScreen(
          bridge: widget.bridge,
          modsBridge: widget.modsBridge,
          phoneModsBridge: widget.phoneModsBridge,
        ),
      ),
    );
  }
}
