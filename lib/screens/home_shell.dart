import 'package:flutter/material.dart';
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

        if (showCars) {
          pages.add(CatalogScreen(appState: state));
          destinations.add(
            const NavigationDestination(
              icon: Icon(Icons.directions_car_outlined),
              selectedIcon: Icon(Icons.directions_car),
              label: 'Каталог',
            ),
          );
          pages.add(BrandModelPickerScreen(appState: state));
          destinations.add(
            const NavigationDestination(
              icon: Icon(Icons.manage_search_outlined),
              selectedIcon: Icon(Icons.manage_search),
              label: 'Подбор',
            ),
          );
        }

        if (showTrackers) {
          pages.add(TrackerGuidesScreen(appState: state));
          destinations.add(
            const NavigationDestination(
              icon: Icon(Icons.router_outlined),
              selectedIcon: Icon(Icons.router),
              label: 'Трекеры',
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
              label: 'Админ',
            ),
          );
        }

        pages.add(SettingsScreen(appState: state));
        destinations.add(
          const NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings),
            label: 'Настройки',
          ),
        );

        final safeIndex = _selectedIndex.clamp(0, pages.length - 1);

        return Scaffold(
          body: IndexedStack(
            index: safeIndex,
            children: pages,
          ),
          bottomNavigationBar: NavigationBar(
            selectedIndex: safeIndex,
            onDestinationSelected: (idx) =>
                setState(() => _selectedIndex = idx),
            destinations: destinations,
          ),
        );
      },
    );
  }
}
