import 'package:flutter/material.dart';
import '../models/pending_change.dart';
import '../state/app_state.dart';
import 'model_detail_screen.dart';

class MyRequestsScreen extends StatefulWidget {
  final AppState appState;

  const MyRequestsScreen({super.key, required this.appState});

  @override
  State<MyRequestsScreen> createState() => _MyRequestsScreenState();
}

class _MyRequestsScreenState extends State<MyRequestsScreen> {
  List<PendingChange> _items = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final login = widget.appState.currentUser?.login ?? '';
    if (login.isEmpty) {
      setState(() => _loading = false);
      return;
    }
    setState(() => _loading = true);
    try {
      final list = await widget.appState.authService.fetchMyPendingChanges(login);
      if (!mounted) return;
      setState(() {
        _items = list;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _formatTime(int millis) {
    if (millis <= 0) return '';
    final dt = DateTime.fromMillisecondsSinceEpoch(millis).toLocal();
    String p(int n) => n.toString().padLeft(2, '0');
    return '${p(dt.day)}.${p(dt.month)}.${dt.year} ${p(dt.hour)}:${p(dt.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.appState.tr('my_requests')),
        actions: [
          IconButton(icon: const Icon(Icons.refresh), onPressed: _load),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _items.isEmpty
              ? const Center(child: Text('Вы ещё не отправляли заявок'))
              : ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: _items.length,
                  itemBuilder: (_, i) {
                    final item = _items[i];
                    final (statusLabel, statusColor, statusIcon) =
                        switch (item.status) {
                      'approved' => (
                          'Одобрено',
                          Colors.green,
                          Icons.check_circle_outline,
                        ),
                      'rejected' => (
                          'Отклонено',
                          Colors.red,
                          Icons.cancel_outlined,
                        ),
                      _ => (
                          'Ожидает',
                          Colors.amber,
                          Icons.hourglass_bottom_outlined,
                        ),
                    };

                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        leading: Icon(statusIcon, color: statusColor),
                        title: Text(
                          item.car.displayTitle,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          '${item.isAdd ? "Добавление" : "Правка"} • $statusLabel • ${_formatTime(item.createdAtMillis)}',
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => ModelDetailScreen(
                                appState: widget.appState,
                                car: item.car,
                                readOnlyPreview: true,
                              ),
                            ),
                          );
                        },
                      ),
                    );
                  },
                ),
    );
  }
}
