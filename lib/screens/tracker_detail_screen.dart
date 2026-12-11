import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../l10n/app_strings.dart';
import '../models/car_model.dart';
import '../models/tracker_guide.dart';
import '../state/app_state.dart';
import '../utils/wire_colors.dart';
import '../widgets/security_watermark.dart';
import '../widgets/wire_capsule.dart';
import 'tracker_form_screen.dart';

class TrackerDetailScreen extends StatelessWidget {
  final AppState appState;
  final TrackerGuide guide;

  const TrackerDetailScreen({
    super.key,
    required this.appState,
    required this.guide,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appState,
      builder: (context, _) {
        final current = appState.trackerGuides.firstWhere(
          (g) => g.id == guide.id,
          orElse: () => guide,
        );

        final isAdmin = appState.currentUser?.isAdminOrAbove ?? false;
        final canEdit = isAdmin || appState.permissions.canEditTrackers;
        final canCopy = isAdmin || appState.permissions.canCopyData;
        final watermarkLogin = appState.currentUser?.login ?? '';

        return Scaffold(
          appBar: AppBar(
            title: Text(current.title),
            actions: [
              if (canEdit)
                IconButton(
                  tooltip: 'Редактировать',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => TrackerFormScreen(
                          appState: appState,
                          existingGuide: current,
                        ),
                      ),
                    );
                  },
                ),
              if (canEdit)
                IconButton(
                  tooltip: 'Удалить',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => _confirmDelete(context, current),
                ),
            ],
          ),
          body: ExcludeSemantics(
            excluding: !canCopy,
            child: SecurityWatermark(
              login: watermarkLogin,
              enabled: appState.effectiveWatermarkEnabled,
              child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (current.hasWires) ...[
                  for (final item in [
                    (label: 'Плюс (+)', icon: Icons.add_circle_outline, field: current.plus),
                    (label: 'Минус (-)', icon: Icons.remove_circle_outline, field: current.minus),
                    (label: 'IGN (Зажигание)', icon: Icons.key_outlined, field: current.ign),
                    (label: 'OUT (Выход / блок.)', icon: Icons.output_rounded, field: current.out),
                  ])
                    if (item.field.hasAnyContent)
                      _TrackerWireTile(
                        title: item.label,
                        icon: item.icon,
                        field: item.field,
                        languageCode: appState.languageCode,
                        showColors: appState.showWireColors,
                        onPhotoTap: (url) =>
                            _openFullScreenPhoto(context, url, item.label),
                      ),
                  const SizedBox(height: 8),
                ],
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              'Инструкция / записи',
                              style: Theme.of(context).textTheme.titleSmall,
                            ),
                            const Spacer(),
                            if (canCopy && current.description.trim().isNotEmpty)
                              TextButton.icon(
                                onPressed: () async {
                                  await Clipboard.setData(
                                    ClipboardData(text: current.description),
                                  );
                                  if (!context.mounted) return;
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('Текст скопирован'),
                                    ),
                                  );
                                },
                                icon: const Icon(Icons.copy_outlined, size: 16),
                                label: const Text('Копировать'),
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        if (canCopy)
                          SelectableText(
                            current.description.trim().isNotEmpty
                                ? current.description
                                : 'Записей пока нет',
                            style: const TextStyle(fontSize: 15, height: 1.45),
                          )
                        else
                          Text(
                            current.description.trim().isNotEmpty
                                ? current.description
                                : 'Записей пока нет',
                            style: const TextStyle(fontSize: 15, height: 1.45),
                          ),
                      ],
                    ),
                  ),
                ),
              if (current.hasPhotos) ...[
                const SizedBox(height: 16),
                Text(
                  'Фотографии (${current.photos.length})',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                for (int i = 0; i < current.photos.length; i++) ...[
                  GestureDetector(
                    onTap: () => _openFullScreenPhoto(
                      context,
                      current.photos[i],
                      '${current.title} (${i + 1}/${current.photos.length})',
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: CachedNetworkImage(
                        imageUrl: current.photos[i],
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
                  const SizedBox(height: 10),
                ],
              ],
            ],
            ),
          ),
          ),
        );
      },
    );
  }

  Future<void> _confirmDelete(BuildContext context, TrackerGuide current) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Удалить инструкцию?'),
        content: Text('«${current.title}» будет удалена из базы.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );

    if (confirmed != true || !context.mounted) return;
    final err = await appState.deleteTrackerGuide(current.id);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(err ?? 'Инструкция удалена')),
    );
    Navigator.pop(context);
  }

  void _openFullScreenPhoto(BuildContext context, String url, String title) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => _TrackerFullScreenPhoto(
          url: url,
          title: title,
          watermarkLogin: appState.currentUser?.login ?? '',
        ),
      ),
    );
  }
}

class _TrackerWireTile extends StatelessWidget {
  final String title;
  final IconData icon;
  final WireField field;
  final String languageCode;
  final bool showColors;
  final ValueChanged<String> onPhotoTap;

  const _TrackerWireTile({
    required this.title,
    required this.icon,
    required this.field,
    required this.languageCode,
    required this.showColors,
    required this.onPhotoTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final spec = showColors ? parseWireColorSpec(field.raw) : null;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 18, color: colors.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                ),
                if (spec != null)
                  WireColorCapsule(spec: spec, width: 46, height: 14),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              field.isNotEmpty
                  ? AppStrings.translateWireText(languageCode, field.raw)
                  : AppStrings.get(languageCode, 'not_specified'),
              style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600),
            ),
            if (field.hasPhoto) ...[
              const SizedBox(height: 8),
              GestureDetector(
                onTap: () => onPhotoTap(field.photoUrl),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: CachedNetworkImage(
                    imageUrl: field.photoUrl,
                    height: 150,
                    width: double.infinity,
                    memCacheWidth: 700,
                    fit: BoxFit.cover,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _TrackerFullScreenPhoto extends StatefulWidget {
  final String url;
  final String title;
  final String watermarkLogin;

  const _TrackerFullScreenPhoto({
    required this.url,
    required this.title,
    this.watermarkLogin = '',
  });

  @override
  State<_TrackerFullScreenPhoto> createState() =>
      _TrackerFullScreenPhotoState();
}

class _TrackerFullScreenPhotoState extends State<_TrackerFullScreenPhoto> {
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
        title: Text(
          widget.title,
          style: const TextStyle(color: Colors.white, fontSize: 16),
        ),
        backgroundColor: Colors.black45,
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      body: SecurityWatermark(
        login: widget.watermarkLogin,
        child: SizedBox.expand(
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
      ),
    );
  }
}
