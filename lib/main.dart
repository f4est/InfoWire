import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'screens/home_shell.dart';
import 'screens/login_screen.dart';
import 'services/app_update_service.dart';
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
  final _updateService = AppUpdateService();
  final _navKey = GlobalKey<NavigatorState>();
  bool _checkingNightUpdate = false;
  bool _obscureContent = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _maybeRunNightUpdateCheck();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final shouldObscure = state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden;
    if (shouldObscure != _obscureContent) {
      setState(() => _obscureContent = shouldObscure);
    }

    if (state == AppLifecycleState.resumed) {
      if (widget.appState.autoSyncOnResume) {
        widget.appState.syncNow(silent: true);
      }
      widget.appState.checkForAppUpdate(silent: true);
      _maybeRunNightUpdateCheck();
    }
  }

  Future<void> _maybeRunNightUpdateCheck() async {
    if (_checkingNightUpdate) return;
    final now = DateTime.now();
    // Night window: 23:00 - 06:00
    final inNightWindow = now.hour >= 23 || now.hour < 6;
    if (!inNightWindow) return;

    final enabled = await widget.appState.cacheService.getNightAutoUpdate();
    if (!enabled) return;

    final dayKey = '${now.year}-${now.month}-${now.day}';
    final lastDay = await widget.appState.cacheService.getLastNightCheckDay();
    if (lastDay == dayKey) return;

    _checkingNightUpdate = true;
    try {
      await widget.appState.cacheService.setLastNightCheckDay(dayKey);
      final info = await _updateService.checkForUpdate(
        LocalCacheService.defaultGithubRepo,
      );
      if (!info.hasUpdate || !mounted) return;
      final ctx = _navKey.currentContext;
      if (ctx == null || !ctx.mounted) return;

      showDialog<void>(
        context: ctx,
        builder: (dCtx) => AlertDialog(
          title: Text('Доступно обновление v${info.latestVersion}'),
          content: const Text(
            'Найдена новая версия InfoWire. Скачать и установить сейчас?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dCtx),
              child: const Text('Позже'),
            ),
            FilledButton(
              onPressed: () {
                Navigator.pop(dCtx);
                _updateService.downloadAndInstallApk(
                  apkUrl: info.apkDownloadUrl,
                  onProgress: (_) {},
                );
              },
              child: const Text('Установить'),
            ),
          ],
        ),
      );
    } catch (_) {
      // Ignore silent night update check errors
    } finally {
      _checkingNightUpdate = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    const lightScheme = ColorScheme.light(
      primary: Color(0xFF0284C7),
      onPrimary: Colors.white,
      primaryContainer: Color(0xFFE0F2FE),
      onPrimaryContainer: Color(0xFF0C4A6E),
      secondary: Color(0xFFD97706),
      secondaryContainer: Color(0xFFFEF3C7),
      onSecondaryContainer: Color(0xFF78350F),
      surface: Color(0xFFF4F6F9),
      surfaceContainerLow: Colors.white,
      surfaceContainer: Color(0xFFF8FAFC),
      surfaceContainerHighest: Color(0xFFE2E8F0),
      outlineVariant: Color(0xFFCBD5E1),
    );

    const darkScheme = ColorScheme.dark(
      primary: Color(0xFF22D3EE),
      onPrimary: Color(0xFF083344),
      primaryContainer: Color(0xFF164E63),
      onPrimaryContainer: Color(0xFFCFFAFE),
      secondary: Color(0xFFF59E0B),
      secondaryContainer: Color(0xFF2A2115),
      onSecondaryContainer: Color(0xFFFDE68A),
      surface: Color(0xFF0B101B),
      surfaceContainerLow: Color(0xFF131B2B),
      surfaceContainer: Color(0xFF172133),
      surfaceContainerHighest: Color(0xFF1E293B),
      outlineVariant: Color(0xFF334155),
    );

    ThemeData buildTheme(ColorScheme scheme) {
      final base = ThemeData(
        colorScheme: scheme,
        useMaterial3: true,
        scaffoldBackgroundColor: scheme.surface,
      );
      final textTheme = GoogleFonts.manropeTextTheme(base.textTheme);

      return base.copyWith(
        textTheme: textTheme,
        appBarTheme: AppBarTheme(
          backgroundColor: scheme.surface,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          centerTitle: false,
          titleTextStyle: GoogleFonts.manrope(
            color: scheme.onSurface,
            fontSize: 20,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.3,
          ),
        ),
        cardTheme: CardThemeData(
          color: scheme.surfaceContainerLow,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          fillColor: scheme.brightness == Brightness.light
              ? Colors.white
              : scheme.surfaceContainerHighest,
        ),
        navigationBarTheme: NavigationBarThemeData(
          backgroundColor: scheme.surfaceContainerLow,
          indicatorColor: scheme.primaryContainer,
          indicatorShape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          elevation: 0,
          height: 62,
          labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
          iconTheme: WidgetStateProperty.resolveWith((states) {
            final selected = states.contains(WidgetState.selected);
            return IconThemeData(
              color: selected ? scheme.primary : scheme.onSurfaceVariant,
              size: 22,
            );
          }),
          labelTextStyle: WidgetStateProperty.resolveWith((states) {
            final selected = states.contains(WidgetState.selected);
            return GoogleFonts.manrope(
              fontSize: 11.5,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? scheme.primary : scheme.onSurfaceVariant,
            );
          }),
        ),
      );
    }

    return ListenableBuilder(
      listenable: widget.appState,
      builder: (context, _) {
        final state = widget.appState;
        final Widget homeWidget;
        if (state.isAuthChecking) {
          homeWidget = const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        } else if (!state.isLoggedIn) {
          homeWidget = LoginScreen(appState: state);
        } else {
          homeWidget = HomeShell(appState: state);
        }

        return MaterialApp(
          navigatorKey: _navKey,
          title: 'InfoWire',
          debugShowCheckedModeBanner: false,
          theme: buildTheme(lightScheme),
          darkTheme: buildTheme(darkScheme),
          themeMode: state.themeMode,
          builder: (context, child) {
            if (_obscureContent && state.isLoggedIn && state.isScreenProtected) {
              return ColoredBox(
                color: Theme.of(context).colorScheme.surface,
                child: const Center(
                  child: Icon(Icons.lock_outline, size: 54),
                ),
              );
            }
            final content = child ?? const SizedBox.shrink();
            if ((state.fontScale - 1.0).abs() < 0.01) return content;
            final mq = MediaQuery.of(context);
            return MediaQuery(
              data: mq.copyWith(textScaler: TextScaler.linear(state.fontScale)),
              child: content,
            );
          },
          home: homeWidget,
        );
      },
    );
  }
}
