import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../models/car_model.dart';
import '../state/app_state.dart';
import '../utils/wire_colors.dart';
import 'model_form_screen.dart';

class ModelDetailScreen extends StatefulWidget {
  final AppState appState;
  final CarModel car;

  const ModelDetailScreen({
    super.key,
    required this.appState,
    required this.car,
  });

  @override
  State<ModelDetailScreen> createState() => _ModelDetailScreenState();
}

class _ModelDetailScreenState extends State<ModelDetailScreen> {
  // 0 = Основные провода, 1 = Подключение CAN
  int _wireTabIndex = 0;

  void _switchWireTab(int nextIndex) {
    if (nextIndex == _wireTabIndex || nextIndex < 0 || nextIndex > 1) return;
    setState(() => _wireTabIndex = nextIndex);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.appState,
      builder: (context, _) {
        final current = widget.appState.allModels.firstWhere(
          (m) => m.docId == widget.car.docId,
          orElse: () => widget.car,
        );
        final colors = Theme.of(context).colorScheme;

        return Scaffold(
          appBar: AppBar(
            title: Text(current.displayTitle),
            actions: [
              IconButton(
                tooltip: 'Редактировать',
                icon: const Icon(Icons.edit_outlined),
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ModelFormScreen(
                        appState: widget.appState,
                        existingCar: current,
                      ),
                    ),
                  );
                },
              ),
              IconButton(
                tooltip: 'Удалить',
                icon: const Icon(Icons.delete_outline),
                onPressed: () => _confirmDelete(context, current),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (current.side.isNotEmpty) ...[
                Card(
                  color: colors.primaryContainer,
                  child: ListTile(
                    leading: Icon(
                      Icons.place_outlined,
                      color: colors.onPrimaryContainer,
                    ),
                    title: Text(
                      'Сторона / расположение',
                      style: TextStyle(
                        fontSize: 13,
                        color: colors.onPrimaryContainer.withValues(alpha: 0.8),
                      ),
                    ),
                    subtitle: Text(
                      current.side.raw,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: colors.onPrimaryContainer,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
              ],

              // Swipeable wires block (Main <-> CAN) without paging the whole screen
              _WireCategorySwitcher(
                selectedIndex: _wireTabIndex,
                hasCanData: current.hasCanData,
                onChanged: _switchWireTab,
              ),
              const SizedBox(height: 10),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onHorizontalDragEnd: (details) {
                  final vx = details.primaryVelocity ?? 0;
                  if (vx < -180 && _wireTabIndex == 0) {
                    _switchWireTab(1);
                  } else if (vx > 180 && _wireTabIndex == 1) {
                    _switchWireTab(0);
                  }
                },
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 240),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, animation) {
                    final isEnteringCan =
                        child.key == const ValueKey<int>(1);
                    final beginOffset = (_wireTabIndex == 1)
                        ? (isEnteringCan
                            ? const Offset(0.14, 0)
                            : const Offset(-0.14, 0))
                        : (!isEnteringCan
                            ? const Offset(-0.14, 0)
                            : const Offset(0.14, 0));
                    return FadeTransition(
                      opacity: animation,
                      child: SlideTransition(
                        position: Tween<Offset>(
                          begin: beginOffset,
                          end: Offset.zero,
                        ).animate(animation),
                        child: child,
                      ),
                    );
                  },
                  child: _wireTabIndex == 0
                      ? Column(
                          key: const ValueKey<int>(0),
                          children: [
                            _WireCard(
                              title: 'Провод стартера',
                              icon: Icons.bolt_outlined,
                              field: current.starter,
                              onPhotoTap: (url, title) =>
                                  _openFullScreenPhoto(context, url, title: title),
                            ),
                            _WireCard(
                              title: 'Провод бензонасоса',
                              icon: Icons.local_gas_station_outlined,
                              field: current.fuelPump,
                              onPhotoTap: (url, title) =>
                                  _openFullScreenPhoto(context, url, title: title),
                            ),
                            _WireCard(
                              title: 'Провод зажигания',
                              icon: Icons.key_outlined,
                              field: current.ignition,
                              onPhotoTap: (url, title) =>
                                  _openFullScreenPhoto(context, url, title: title),
                            ),
                            _WireCard(
                              title: 'Провод плюс (+)',
                              icon: Icons.add_circle_outline,
                              field: current.plus,
                              onPhotoTap: (url, title) =>
                                  _openFullScreenPhoto(context, url, title: title),
                            ),
                            _WireCard(
                              title: 'Провод минус (-)',
                              icon: Icons.remove_circle_outline,
                              field: current.minus,
                              onPhotoTap: (url, title) =>
                                  _openFullScreenPhoto(context, url, title: title),
                            ),
                          ],
                        )
                      : Column(
                          key: const ValueKey<int>(1),
                          children: [
                            _WireCard(
                              title: 'CAN-H',
                              icon: Icons.hub_outlined,
                              field: current.canH,
                              onPhotoTap: (url, title) =>
                                  _openFullScreenPhoto(context, url, title: title),
                            ),
                            _WireCard(
                              title: 'CAN-L',
                              icon: Icons.account_tree_outlined,
                              field: current.canL,
                              onPhotoTap: (url, title) =>
                                  _openFullScreenPhoto(context, url, title: title),
                            ),
                            _WireCard(
                              title: 'CAN Плюс (+)',
                              icon: Icons.add_circle_outline,
                              field: current.canPlus,
                              onPhotoTap: (url, title) =>
                                  _openFullScreenPhoto(context, url, title: title),
                            ),
                            _WireCard(
                              title: 'CAN Минус (-)',
                              icon: Icons.remove_circle_outline,
                              field: current.canMinus,
                              onPhotoTap: (url, title) =>
                                  _openFullScreenPhoto(context, url, title: title),
                            ),
                          ],
                        ),
                ),
              ),

              if (current.hasMainPhoto) ...[
                const SizedBox(height: 12),
                Text(
                  'Общее фото авто',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                GestureDetector(
                  onTap: () => _openFullScreenPhoto(
                    context,
                    current.photoUrl,
                    title: current.displayTitle,
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: CachedNetworkImage(
                      imageUrl: current.photoUrl,
                      height: 220,
                      width: double.infinity,
                      fit: BoxFit.cover,
                      placeholder: (_, _) => const SizedBox(
                        height: 220,
                        child: Center(child: CircularProgressIndicator()),
                      ),
                      errorWidget: (_, _, _) => const SizedBox(
                        height: 120,
                        child: Center(child: Text('Не удалось загрузить фото')),
                      ),
                    ),
                  ),
                ),
              ],
              if (current.notes.trim().isNotEmpty) ...[
                const SizedBox(height: 16),
                Text(
                  'Заметки',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 6),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(current.notes),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Future<void> _confirmDelete(BuildContext context, CarModel current) async {
    final pinCtrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Удалить модель?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('«${current.displayTitle}» будет удалена из базы.'),
            const SizedBox(height: 12),
            TextField(
              controller: pinCtrl,
              obscureText: true,
              keyboardType: TextInputType.number,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Код подтверждения',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () {
              if (pinCtrl.text.trim() == '2525') {
                Navigator.pop(ctx, true);
              } else {
                ScaffoldMessenger.of(ctx).showSnackBar(
                  const SnackBar(content: Text('Неверный код')),
                );
              }
            },
            child: const Text('Удалить'),
          ),
        ],
      ),
    );
    pinCtrl.dispose();

    if (confirmed != true || !context.mounted) return;
    final err = await widget.appState.deleteModel(current.docId);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(err ?? 'Модель удалена')),
    );
    Navigator.pop(context);
  }

  void _openFullScreenPhoto(
    BuildContext context,
    String url, {
    String? title,
  }) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => _FullScreenPhotoViewer(url: url, title: title),
      ),
    );
  }
}

class _WireCategorySwitcher extends StatelessWidget {
  final int selectedIndex;
  final bool hasCanData;
  final ValueChanged<int> onChanged;

  const _WireCategorySwitcher({
    required this.selectedIndex,
    required this.hasCanData,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Expanded(
            child: _SwitcherPill(
              label: 'Основные провода',
              icon: Icons.cable_outlined,
              selected: selectedIndex == 0,
              onTap: () => onChanged(0),
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: _SwitcherPill(
              label: 'Подключение CAN',
              icon: Icons.memory_outlined,
              selected: selectedIndex == 1,
              showDot: hasCanData,
              onTap: () => onChanged(1),
            ),
          ),
        ],
      ),
    );
  }
}

class _SwitcherPill extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final bool showDot;
  final VoidCallback onTap;

  const _SwitcherPill({
    required this.label,
    required this.icon,
    required this.selected,
    this.showDot = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 10),
        decoration: BoxDecoration(
          color: selected ? colors.surfaceContainerLow : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 16,
              color: selected ? colors.primary : colors.onSurfaceVariant,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? colors.onSurface : colors.onSurfaceVariant,
                ),
              ),
            ),
            if (showDot) ...[
              const SizedBox(width: 5),
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: colors.primary,
                  shape: BoxShape.circle,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _FullScreenPhotoViewer extends StatefulWidget {
  final String url;
  final String? title;

  const _FullScreenPhotoViewer({required this.url, this.title});

  @override
  State<_FullScreenPhotoViewer> createState() => _FullScreenPhotoViewerState();
}

class _FullScreenPhotoViewerState extends State<_FullScreenPhotoViewer> {
  final TransformationController _transformCtrl = TransformationController();

  @override
  void dispose() {
    _transformCtrl.dispose();
    super.dispose();
  }

  void _toggleZoom(TapDownDetails details) {
    if (_transformCtrl.value != Matrix4.identity()) {
      _transformCtrl.value = Matrix4.identity();
      return;
    }
    final pos = details.localPosition;
    const scale = 2.5;
    _transformCtrl.value = Matrix4.identity()
      ..translateByDouble(-pos.dx * (scale - 1), -pos.dy * (scale - 1), 0.0, 1.0)
      ..scaleByDouble(scale, scale, 1.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: widget.title != null
            ? Text(
                widget.title!,
                style: const TextStyle(color: Colors.white, fontSize: 16),
              )
            : null,
        backgroundColor: Colors.black45,
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      body: SizedBox.expand(
        child: GestureDetector(
          onDoubleTapDown: _toggleZoom,
          onDoubleTap: () {},
          child: InteractiveViewer(
            transformationController: _transformCtrl,
            minScale: 0.8,
            maxScale: 6.0,
            boundaryMargin: const EdgeInsets.all(double.infinity),
            clipBehavior: Clip.none,
            child: SizedBox.expand(
              child: CachedNetworkImage(
                imageUrl: widget.url,
                fit: BoxFit.contain,
                placeholder: (_, _) => const Center(
                  child: CircularProgressIndicator(color: Colors.white),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WireCard extends StatelessWidget {
  final String title;
  final IconData icon;
  final WireField field;
  final void Function(String url, String title) onPhotoTap;

  const _WireCard({
    required this.title,
    required this.icon,
    required this.field,
    required this.onPhotoTap,
  });

  @override
  Widget build(BuildContext context) {
    final wireColors = detectWireColors(field.raw);
    final colors = Theme.of(context).colorScheme;

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.45)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 18, color: colors.primary),
                const SizedBox(width: 8),
                Text(title, style: Theme.of(context).textTheme.labelLarge),
                const Spacer(),
                for (final c in wireColors)
                  Container(
                    width: 12,
                    height: 12,
                    margin: const EdgeInsets.only(left: 4),
                    decoration: BoxDecoration(
                      color: c,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: colors.outline,
                        width: 0.8,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              field.isNotEmpty ? field.raw : 'Не указано',
              style: TextStyle(
                fontSize: 16,
                fontWeight: field.isNotEmpty ? FontWeight.w500 : FontWeight.normal,
                color: field.isNotEmpty ? null : colors.onSurfaceVariant,
              ),
            ),
            if (field.variants.length > 1) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: field.variants
                    .map(
                      (v) => Chip(
                        label: Text(v, style: const TextStyle(fontSize: 12)),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    )
                    .toList(),
              ),
            ],
            if (field.hasPhoto) ...[
              const SizedBox(height: 10),
              GestureDetector(
                onTap: () => onPhotoTap(field.photoUrl, title),
                child: Stack(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: CachedNetworkImage(
                        imageUrl: field.photoUrl,
                        height: 150,
                        width: double.infinity,
                        fit: BoxFit.cover,
                        placeholder: (_, _) => Container(
                          height: 150,
                          color: colors.surfaceContainerHighest,
                          child: const Center(
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        ),
                        errorWidget: (_, _, _) => Container(
                          height: 90,
                          color: colors.surfaceContainerHighest,
                          child: const Center(
                            child: Text('Не удалось загрузить фото провода'),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      right: 8,
                      bottom: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black54,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.zoom_in, size: 15, color: Colors.white),
                            SizedBox(width: 4),
                            Text(
                              'Увеличить',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
