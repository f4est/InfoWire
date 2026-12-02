import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../models/car_model.dart';
import '../state/app_state.dart';
import '../utils/wire_colors.dart';
import 'model_form_screen.dart';

class ModelDetailScreen extends StatelessWidget {
  final AppState appState;
  final CarModel car;

  const ModelDetailScreen({
    super.key,
    required this.appState,
    required this.car,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appState,
      builder: (context, _) {
        // Always reflect latest version from state after edits
        final current = appState.allModels.firstWhere(
          (m) => m.docId == car.docId,
          orElse: () => car,
        );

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
                        appState: appState,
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
              if (current.side.isNotEmpty)
                Card(
                  color: Theme.of(context).colorScheme.primaryContainer,
                  child: ListTile(
                    leading: const Icon(Icons.place_outlined),
                    title: const Text('Сторона / расположение'),
                    subtitle: Text(
                      current.side.raw,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              _WireCard(
                title: 'Провод стартера',
                icon: Icons.bolt_outlined,
                field: current.starter,
              ),
              _WireCard(
                title: 'Провод бензонасоса',
                icon: Icons.local_gas_station_outlined,
                field: current.fuelPump,
              ),
              _WireCard(
                title: 'Провод зажигания',
                icon: Icons.key_outlined,
                field: current.ignition,
              ),
              _WireCard(
                title: 'Провод плюс (+)',
                icon: Icons.add_circle_outline,
                field: current.plus,
              ),
              _WireCard(
                title: 'Провод минус (-)',
                icon: Icons.remove_circle_outline,
                field: current.minus,
              ),
              if (current.hasPhoto) ...[
                const SizedBox(height: 12),
                Text(
                  'Фото',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                GestureDetector(
                  onTap: () => _openFullScreenPhoto(context, current.photoUrl),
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
    final err = await appState.deleteModel(current.docId);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(err ?? 'Модель удалена')),
    );
    Navigator.pop(context);
  }

  void _openFullScreenPhoto(BuildContext context, String url) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => _FullScreenPhotoViewer(url: url),
      ),
    );
  }
}

class _FullScreenPhotoViewer extends StatefulWidget {
  final String url;

  const _FullScreenPhotoViewer({required this.url});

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

  const _WireCard({
    required this.title,
    required this.icon,
    required this.field,
  });

  @override
  Widget build(BuildContext context) {
    final wireColors = detectWireColors(field.raw);

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 18),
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
                        color: Theme.of(context).colorScheme.outline,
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
                color: field.isNotEmpty ? null : Colors.grey,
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
          ],
        ),
      ),
    );
  }
}
