import 'package:flutter/material.dart';

import 'screens/home_screen.dart';
import 'services/sync_bridge.dart';
import 'ui/theme.dart';

void main() {
  runApp(BionzLookLabApp(bridge: PlatformSyncBridge()));
}

class BionzLookLabApp extends StatelessWidget {
  const BionzLookLabApp({super.key, required this.bridge});

  final SyncBridge bridge;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'BIONZ Look Lab',
      debugShowCheckedModeBanner: false,
      theme: buildLabTheme(),
      home: HomeScreen(bridge: bridge),
    );
  }
}
