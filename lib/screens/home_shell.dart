import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../state/app_state.dart';
import 'admin_panel_screen.dart';
import 'brand_model_picker_screen.dart';
import 'catalog_screen.dart';
import 'settings_screen.dart';
import 'tracker_guides_screen.dart';

class HomeShell extends StatefulWidget {
  final AppState appState;

  const HomeShell({super.key, required this.appState});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _selectedIndex = 0;
  final GlobalKey<BrandModelPickerScreenState> _pickerKey = GlobalKey();
  int _pickerTabIndex = -1;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.appState,
      builder: (context, _) {
        final state = widget.appState;
        final user = state.currentUser;
        final perms = state.permissions;
        final isAdmin = user?.isAdminOrAbove ?? false;

        final showCars = isAdmin || perms.canViewCars;
        final showTrackers = isAdmin || perms.canViewTrackers;
        final showAdmin =
            isAdmin || perms.canManageUsers || perms.canApproveChanges;

        final pages = <Widget>[];
        final destinations = <NavigationDestination>[];
        _pickerTabIndex = -1;

        if (showCars) {
          pages.add(CatalogScreen(appState: state));
          destinations.add(
            NavigationDestination(
              icon: const Icon(Icons.directions_car_outlined),
              selectedIcon: const Icon(Icons.directions_car),
              label: state.tr('tab_catalog'),
            ),
          );
          _pickerTabIndex = pages.length;
          pages.add(
            BrandModelPickerScreen(key: _pickerKey, appState: state),
          );
          destinations.add(
            NavigationDestination(
              icon: const Icon(Icons.manage_search_outlined),
              selectedIcon: const Icon(Icons.manage_search),
              label: state.tr('tab_picker'),
            ),
          );
        }

        if (showTrackers) {
          pages.add(TrackerGuidesScreen(appState: state));
          destinations.add(
            NavigationDestination(
              icon: const Icon(Icons.router_outlined),
              selectedIcon: const Icon(Icons.router),
              label: state.tr('tab_trackers'),
            ),
          );
        }

        if (showAdmin) {
          pages.add(AdminPanelScreen(appState: state));
          destinations.add(
            NavigationDestination(
              icon: Badge(
                isLabelVisible: state.pendingCount > 0,
                label: Text('${state.pendingCount}'),
                child: const Icon(Icons.shield_outlined),
              ),
              selectedIcon: Badge(
                isLabelVisible: state.pendingCount > 0,
                label: Text('${state.pendingCount}'),
                child: const Icon(Icons.shield),
              ),
              label: state.tr('tab_admin'),
            ),
          );
        }

        pages.add(SettingsScreen(appState: state));
        final hasUpdate = state.availableUpdate?.hasUpdate ?? false;
        destinations.add(
          NavigationDestination(
            icon: Badge(
              isLabelVisible: hasUpdate,
              child: const Icon(Icons.settings_outlined),
            ),
            selectedIcon: Badge(
              isLabelVisible: hasUpdate,
              child: const Icon(Icons.settings),
            ),
            label: state.tr('tab_settings'),
          ),
        );

        final safeIndex = _selectedIndex.clamp(0, pages.length - 1);

        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            if (safeIndex == _pickerTabIndex &&
                (_pickerKey.currentState?.handleBack() ?? false)) {
              return;
            }
            if (safeIndex != 0) {
              setState(() => _selectedIndex = 0);
              return;
            }
            SystemNavigator.pop();
          },
          child: Scaffold(
            body: Column(
              children: [
                if (state.showUpdateBanner)
                  Material(
                    color: Theme.of(context).colorScheme.primaryContainer,
                    child: SafeArea(
                      bottom: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  Icons.system_update_rounded,
                                  size: 20,
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onPrimaryContainer,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    state.isUpdateReadyToInstall
                                        ? 'Обновление v${state.availableUpdate!.latestVersion} готово'
                                        : state.isDownloadingUpdate
                                            ? 'Загрузка в фоне v${state.availableUpdate!.latestVersion}: ${(state.updateDownloadProgress * 100).round()}%'
                                            : 'Доступна новая версия v${state.availableUpdate!.latestVersion}',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onPrimaryContainer,
                                    ),
                                  ),
                                ),
                                if (!state.isDownloadingUpdate) ...[
                                  FilledButton.tonal(
                                    onPressed: state.startOneTapUpdate,
                                    style: FilledButton.styleFrom(
                                      visualDensity: VisualDensity.compact,
                                    ),
                                    child: Text(
                                      state.isUpdateReadyToInstall
                                          ? 'Установить'
                                          : 'Обновить',
                                    ),
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.close, size: 18),
                                    onPressed: state.dismissUpdateBanner,
                                  ),
                                ],
                              ],
                            ),
                            if (state.isDownloadingUpdate) ...[
                              const SizedBox(height: 6),
                              LinearProgressIndicator(
                                value: state.updateDownloadProgress > 0
                                    ? state.updateDownloadProgress
                                    : null,
                              ),
                            ],
                            if (state.updateError != null) ...[
                              const SizedBox(height: 4),
                              Text(
                                state.updateError!,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: Theme.of(context).colorScheme.error,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                Expanded(
                  child: IndexedStack(
                    index: safeIndex,
                    children: pages,
                  ),
                ),
              ],
            ),
            bottomNavigationBar: NavigationBar(
              selectedIndex: safeIndex,
              onDestinationSelected: (idx) =>
                  setState(() => _selectedIndex = idx),
              destinations: destinations,
            ),
          ),
        );
      },
    );
  }
}
