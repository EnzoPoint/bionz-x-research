import 'package:flutter/material.dart';

import 'l10n/l10n.dart';
import 'screens/home_screen.dart';
import 'services/mods_bridge.dart';
import 'services/sync_bridge.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final languages = ChannelLanguageStore();
  final language = await loadSavedLanguage(languages);
  runApp(
    BionzLookLabApp(
      bridge: PlatformSyncBridge(),
      languageStore: languages,
      initialLanguage: language,
    ),
  );
}

class BionzLookLabApp extends StatefulWidget {
  const BionzLookLabApp({
    super.key,
    required this.bridge,
    this.modsBridge,
    this.languageStore,
    this.initialLanguage,
  });

  final SyncBridge bridge;

  /// The camera for the Mods tab (a fake until the USB transport exists).
  final ModsBridge? modsBridge;

  /// Where the language choice is saved (memory only when null).
  final LanguageStore? languageStore;

  /// Language code to start with, or null to follow the phone.
  final String? initialLanguage;

  @override
  State<BionzLookLabApp> createState() => _BionzLookLabAppState();
}

class _BionzLookLabAppState extends State<BionzLookLabApp> {
  late final LanguageStore _store =
      widget.languageStore ?? MemoryLanguageStore(widget.initialLanguage);
  late String? _language = widget.initialLanguage;

  void _setLanguage(String? code) {
    setState(() => _language = code);
    _store.save(code);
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
      builder: (ctx, child) =>
          AppLanguage(code: _language, onChanged: _setLanguage, child: child!),
      home: HomeScreen(bridge: widget.bridge, modsBridge: widget.modsBridge),
    );
  }
}
