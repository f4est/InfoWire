import 'package:flutter/material.dart';
import 'screens/catalog_screen.dart';
import 'services/firestore_sync_service.dart';
import 'services/local_cache_service.dart';
import 'state/app_state.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final cacheService = LocalCacheService();
  final syncService = FirestoreSyncService(cacheService);
  final appState = AppState(
    cacheService: cacheService,
    syncService: syncService,
  );
  appState.init();
  runApp(InfoWireApp(appState: appState));
}

class InfoWireApp extends StatefulWidget {
  final AppState appState;

  const InfoWireApp({super.key, required this.appState});

  @override
  State<InfoWireApp> createState() => _InfoWireAppState();
}

class _InfoWireAppState extends State<InfoWireApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Automatically pull Firestore updates when returning to the app
    if (state == AppLifecycleState.resumed) {
      widget.appState.syncNow(silent: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'InfoWire',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: Colors.indigo,
        useMaterial3: true,
        brightness: Brightness.light,
      ),
      darkTheme: ThemeData(
        colorSchemeSeed: Colors.indigo,
        useMaterial3: true,
        brightness: Brightness.dark,
      ),
      themeMode: ThemeMode.system,
      home: CatalogScreen(appState: widget.appState),
    );
  }
}
