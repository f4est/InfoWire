import 'dart:io';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../models/car_model.dart';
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
  late final TextEditingController _plusCtrl;
  late final TextEditingController _minusCtrl;
  late final TextEditingController _ignCtrl;
  late final TextEditingController _outCtrl;
  final Map<String, String> _wirePhotos = {};
  late final List<String> _photos;

  bool _isUploadingPhoto = false;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    final g = widget.existingGuide;
    _titleCtrl = TextEditingController(text: g?.title ?? '');
    _descCtrl = TextEditingController(text: g?.description ?? '');
    _plusCtrl = TextEditingController(text: g?.plus.raw ?? '');
    _minusCtrl = TextEditingController(text: g?.minus.raw ?? '');
    _ignCtrl = TextEditingController(text: g?.ign.raw ?? '');
    _outCtrl = TextEditingController(text: g?.out.raw ?? '');
    if (g != null) {
      _wirePhotos['plus'] = g.plus.photoUrl;
      _wirePhotos['minus'] = g.minus.photoUrl;
      _wirePhotos['ign'] = g.ign.photoUrl;
      _wirePhotos['out'] = g.out.photoUrl;
    }
    _photos = List<String>.from(g?.photos ?? const []);
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _descCtrl.dispose();
    _plusCtrl.dispose();
    _minusCtrl.dispose();
    _ignCtrl.dispose();
    _outCtrl.dispose();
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

  Future<void> _pickWirePhoto(String wireKey) async {
    final picked = await _picker.pickImage(
      source: ImageSource.gallery,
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
      setState(() => _wirePhotos[wireKey] = url);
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
      plus: WireField.fromRaw(
        _plusCtrl.text,
        photoUrl: _wirePhotos['plus'] ?? '',
      ),
      minus: WireField.fromRaw(
        _minusCtrl.text,
        photoUrl: _wirePhotos['minus'] ?? '',
      ),
      ign: WireField.fromRaw(
        _ignCtrl.text,
        photoUrl: _wirePhotos['ign'] ?? '',
      ),
      out: WireField.fromRaw(
        _outCtrl.text,
        photoUrl: _wirePhotos['out'] ?? '',
      ),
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
              maxLines: 6,
              minLines: 3,
              decoration: const InputDecoration(
                labelText: 'Инструкция, SMS-команды, описание',
                alignLabelWithHint: true,
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Распиновка (цвет и провод)',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: 8),
            for (final w in [
              (key: 'plus', label: 'Плюс (+)', ctrl: _plusCtrl),
              (key: 'minus', label: 'Минус (-)', ctrl: _minusCtrl),
              (key: 'ign', label: 'IGN (Зажигание)', ctrl: _ignCtrl),
              (key: 'out', label: 'OUT (Выход / блок.)', ctrl: _outCtrl),
            ]) ...[
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: w.ctrl,
                      decoration: InputDecoration(
                        labelText: w.label,
                        hintText: 'Например: Красный (пин 1)',
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton.outlined(
                    tooltip: 'Фото распиновки',
                    onPressed:
                        _isUploadingPhoto ? null : () => _pickWirePhoto(w.key),
                    icon: Icon(
                      (_wirePhotos[w.key] ?? '').isNotEmpty
                          ? Icons.photo_camera
                          : Icons.add_a_photo_outlined,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
            ],
            const SizedBox(height: 8),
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
