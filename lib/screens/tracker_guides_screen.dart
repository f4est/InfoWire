import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../state/app_state.dart';
import '../utils/normalizer.dart';
import 'tracker_detail_screen.dart';
import 'tracker_form_screen.dart';

class TrackerGuidesScreen extends StatefulWidget {
  final AppState appState;

  const TrackerGuidesScreen({super.key, required this.appState});

  @override
  State<TrackerGuidesScreen> createState() => _TrackerGuidesScreenState();
}

class _TrackerGuidesScreenState extends State<TrackerGuidesScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.appState,
      builder: (context, _) {
        final state = widget.appState;
        final normQuery = normalizeText(_query);
        final guides = state.trackerGuides
            .where((g) => g.matchesQuery(normQuery))
            .toList();
        final colors = Theme.of(context).colorScheme;

        return Scaffold(
          appBar: AppBar(
            title: const Text('Инструкции трекеров'),
            actions: [
              IconButton(
                tooltip: 'Обновить',
                icon: const Icon(Icons.sync),
                onPressed: state.isSyncing ? null : () => state.syncNow(),
              ),
            ],
          ),
          body: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (v) => setState(() => _query = v),
                  decoration: InputDecoration(
                    hintText: 'Поиск трекера или команды...',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _query.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _query = '');
                            },
                          )
                        : null,
                    isDense: true,
                    filled: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: () => state.syncNow(),
                  child: guides.isEmpty
                      ? ListView(
                          children: const [
                            SizedBox(height: 120),
                            Center(
                              child: Text(
                                'Инструкций пока нет.\nНажмите «Добавить», чтобы создать первую запись.',
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ],
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.only(bottom: 92),
                          itemCount: guides.length,
                          itemBuilder: (context, index) {
                            final guide = guides[index];
                            return Card(
                              margin: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 5,
                              ),
                              elevation: 0,
                              color: colors.surfaceContainerLow,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(14),
                                onTap: () {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => TrackerDetailScreen(
                                        appState: state,
                                        guide: guide,
                                      ),
                                    ),
                                  );
                                },
                                child: Padding(
                                  padding: const EdgeInsets.all(10),
                                  child: Row(
                                    children: [
                                      _GuideThumb(
                                        photoUrl: guide.hasPhotos
                                            ? guide.photos.first
                                            : '',
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              guide.title,
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .titleSmall
                                                  ?.copyWith(
                                                    fontWeight: FontWeight.w700,
                                                    fontSize: 15,
                                                  ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                            if (guide.description
                                                .trim()
                                                .isNotEmpty) ...[
                                              const SizedBox(height: 4),
                                              Text(
                                                guide.description.trim(),
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .bodySmall
                                                    ?.copyWith(
                                                      color: colors
                                                          .onSurfaceVariant,
                                                    ),
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ],
                                            if (guide.photos.length > 1) ...[
                                              const SizedBox(height: 4),
                                              Text(
                                                'Фото: ${guide.photos.length}',
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .labelSmall
                                                    ?.copyWith(
                                                      color: colors.primary,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                    ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                      Icon(
                                        Icons.chevron_right,
                                        color: colors.onSurfaceVariant,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ),
            ],
          ),
          floatingActionButton: ((state.currentUser?.isAdminOrAbove ?? false) ||
                  state.permissions.canEditTrackers)
              ? FloatingActionButton.extended(
                  heroTag: 'add_tracker_fab',
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => TrackerFormScreen(appState: state),
                      ),
                    );
                  },
                  icon: const Icon(Icons.add),
                  label: const Text('Добавить'),
                )
              : null,
        );
      },
    );
  }
}

class _GuideThumb extends StatelessWidget {
  final String photoUrl;

  const _GuideThumb({required this.photoUrl});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    if (photoUrl.isEmpty) {
      return Container(
        width: 64,
        height: 64,
        decoration: BoxDecoration(
          color: colors.primaryContainer.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(
          Icons.router_outlined,
          size: 28,
          color: colors.onPrimaryContainer,
        ),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: CachedNetworkImage(
        imageUrl: photoUrl,
        width: 64,
        height: 64,
        fit: BoxFit.cover,
        placeholder: (_, _) => Container(
          width: 64,
          height: 64,
          color: colors.surfaceContainerHighest,
        ),
        errorWidget: (_, _, _) => Container(
          width: 64,
          height: 64,
          color: colors.surfaceContainerHighest,
          child: Icon(
            Icons.router_outlined,
            color: colors.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}
