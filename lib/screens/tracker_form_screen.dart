import 'dart:io';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../models/tracker_guide.dart';
import '../services/cloudinary_service.dart';
import '../state/app_state.dart';
import 'photo_editor_screen.dart';

class TrackerFormScreen extends StatefulWidget {
  final AppState appState;
  final TrackerGuide? existingGuide;

  const TrackerFormScreen({
    super.key,
    required this.appState,
    this.existingGuide,
  });

  @override
  State<TrackerFormScreen> createState() => _TrackerFormScreenState();
}

class _TrackerFormScreenState extends State<TrackerFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _picker = ImagePicker();
  final _cloudinary = CloudinaryService();

  late final TextEditingController _titleCtrl;
  late final TextEditingController _descCtrl;
  late final List<String> _photos;

  bool _isUploadingPhoto = false;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    final g = widget.existingGuide;
    _titleCtrl = TextEditingController(text: g?.title ?? '');
    _descCtrl = TextEditingController(text: g?.description ?? '');
    _photos = List<String>.from(g?.photos ?? const []);
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickAndUploadPhoto(ImageSource source) async {
    final picked = await _picker.pickImage(
      source: source,
      maxWidth: 1280,
      maxHeight: 1280,
      imageQuality: 85,
    );
    if (picked == null || !mounted) return;
    final edited = await Navigator.push<File>(
      context,
      MaterialPageRoute(
        builder: (_) => PhotoEditorScreen(sourceFile: File(picked.path)),
      ),
    );
    if (edited == null) return;

    setState(() => _isUploadingPhoto = true);
    try {
      final cfg = await widget.appState.cacheService.getCloudinaryConfig();
      final url = await _cloudinary.compressAndUpload(
        sourceFile: edited,
        cloudName: cfg.cloudName,
        uploadPreset: cfg.uploadPreset,
      );
      if (!mounted) return;
      setState(() => _photos.add(url));
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Фото сжато и добавлено')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Ошибка загрузки: $e')),
      );
    } finally {
      if (mounted) setState(() => _isUploadingPhoto = false);
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isSaving = true);
    final now = DateTime.now().millisecondsSinceEpoch;
    final guide = TrackerGuide(
      id: widget.existingGuide?.id ?? 'trk_$now',
      title: _titleCtrl.text.trim(),
      description: _descCtrl.text.trim(),
      photos: List<String>.from(_photos),
      createdAtMillis: widget.existingGuide?.createdAtMillis ?? now,
      updatedAtMillis: now,
    );

    final err = await widget.appState.saveTrackerGuide(guide);
    if (!mounted) return;
    setState(() => _isSaving = false);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(err ?? 'Сохранено в Firestore')),
    );
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.existingGuide != null;

    return Scaffold(
      appBar: AppBar(
        title: Text(isEdit ? 'Редактировать инструкцию' : 'Новая инструкция'),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(
              controller: _titleCtrl,
              decoration: const InputDecoration(
                labelText: 'Название трекера / темы *',
                hintText: 'Например: StarLine M17, Teltonika FMB920',
                border: OutlineInputBorder(),
              ),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'Укажите название' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _descCtrl,
              maxLines: 8,
              minLines: 4,
              decoration: const InputDecoration(
                labelText: 'Инструкция, SMS-команды, распиновка',
                alignLabelWithHint: true,
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Фотографии (${_photos.length})',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _isUploadingPhoto
                        ? null
                        : () => _pickAndUploadPhoto(ImageSource.camera),
                    icon: const Icon(Icons.camera_alt_outlined),
                    label: const Text('Камера'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _isUploadingPhoto
                        ? null
                        : () => _pickAndUploadPhoto(ImageSource.gallery),
                    icon: const Icon(Icons.photo_library_outlined),
                    label: const Text('Галерея'),
                  ),
                ),
              ],
            ),
            if (_isUploadingPhoto)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: LinearProgressIndicator(),
              ),
            if (_photos.isNotEmpty) ...[
              const SizedBox(height: 10),
              for (int i = 0; i < _photos.length; i++) ...[
                Stack(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: CachedNetworkImage(
                        imageUrl: _photos[i],
                        height: 160,
                        width: double.infinity,
                        fit: BoxFit.cover,
                      ),
                    ),
                    Positioned(
                      top: 6,
                      right: 6,
                      child: IconButton.filled(
                        tooltip: 'Удалить фото',
                        onPressed: () => setState(() => _photos.removeAt(i)),
                        icon: const Icon(Icons.close, size: 18),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
              ],
            ],
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: (_isSaving || _isUploadingPhoto) ? null : _save,
              icon: _isSaving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.save_outlined),
              label: Text(_isSaving ? 'Сохранение...' : 'Сохранить'),
            ),
          ],
        ),
      ),
    );
  }
}
