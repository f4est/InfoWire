import 'dart:io';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../models/car_model.dart';
import '../services/cloudinary_service.dart';
import '../state/app_state.dart';
import '../utils/normalizer.dart';

class ModelFormScreen extends StatefulWidget {
  final AppState appState;
  final CarModel? existingCar;

  const ModelFormScreen({
    super.key,
    required this.appState,
    this.existingCar,
  });

  @override
  State<ModelFormScreen> createState() => _ModelFormScreenState();
}

class _ModelFormScreenState extends State<ModelFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _cloudinary = CloudinaryService();
  final _picker = ImagePicker();

  late final TextEditingController _brandCtrl;
  late final TextEditingController _modelCtrl;
  late final TextEditingController _yearCtrl;
  late final TextEditingController _sideCtrl;
  late final TextEditingController _starterCtrl;
  late final TextEditingController _fuelPumpCtrl;
  late final TextEditingController _ignitionCtrl;
  late final TextEditingController _plusCtrl;
  late final TextEditingController _minusCtrl;
  late final TextEditingController _notesCtrl;

  String _photoUrl = '';
  bool _isUploadingPhoto = false;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    final c = widget.existingCar;
    _brandCtrl = TextEditingController(text: c?.brand ?? '');
    _modelCtrl = TextEditingController(text: c?.model ?? '');
    _yearCtrl = TextEditingController(text: c?.year ?? '');
    _sideCtrl = TextEditingController(text: c?.side.raw ?? '');
    _starterCtrl = TextEditingController(text: c?.starter.raw ?? '');
    _fuelPumpCtrl = TextEditingController(text: c?.fuelPump.raw ?? '');
    _ignitionCtrl = TextEditingController(text: c?.ignition.raw ?? '');
    _plusCtrl = TextEditingController(text: c?.plus.raw ?? '');
    _minusCtrl = TextEditingController(text: c?.minus.raw ?? '');
    _photoUrl = c?.photoUrl ?? '';
    _notesCtrl = TextEditingController(text: c?.notes ?? '');
  }

  @override
  void dispose() {
    _brandCtrl.dispose();
    _modelCtrl.dispose();
    _yearCtrl.dispose();
    _sideCtrl.dispose();
    _starterCtrl.dispose();
    _fuelPumpCtrl.dispose();
    _ignitionCtrl.dispose();
    _plusCtrl.dispose();
    _minusCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickAndUploadPhoto(ImageSource source) async {
    final picked = await _picker.pickImage(source: source);
    if (picked == null) return;

    setState(() => _isUploadingPhoto = true);
    try {
      final cfg = await widget.appState.cacheService.getCloudinaryConfig();
      final url = await _cloudinary.compressAndUpload(
        sourceFile: File(picked.path),
        cloudName: cfg.cloudName,
        uploadPreset: cfg.uploadPreset,
      );
      if (!mounted) return;
      _photoUrl = url;
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Фото сжато и загружено')),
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
    final brand = _brandCtrl.text.trim();
    final model = _modelCtrl.text.trim();
    final year = _yearCtrl.text.trim();
    final keyInfo = buildDocKeyAndId(brand, model, year);

    final car = CarModel(
      docId: widget.existingCar?.docId ?? keyInfo.docId,
      normalizedKey: keyInfo.key,
      brand: brand,
      brandNormalized: keyInfo.normBrand,
      model: model,
      modelNormalized: keyInfo.normModel,
      modelRaw: widget.existingCar?.modelRaw ?? '$model $year'.trim(),
      year: year,
      yearNormalized: keyInfo.normYear,
      starter: WireField.fromRaw(_starterCtrl.text),
      fuelPump: WireField.fromRaw(_fuelPumpCtrl.text),
      ignition: WireField.fromRaw(_ignitionCtrl.text),
      plus: WireField.fromRaw(_plusCtrl.text),
      minus: WireField.fromRaw(_minusCtrl.text),
      side: WireField.fromRaw(_sideCtrl.text),
      photoUrl: _photoUrl.trim(),
      notes: _notesCtrl.text.trim(),
      isManuallyEdited: true,
      source: widget.existingCar?.source ?? 'app',
      createdAtMillis: widget.existingCar?.createdAtMillis ??
          DateTime.now().millisecondsSinceEpoch,
      updatedAtMillis: DateTime.now().millisecondsSinceEpoch,
    );

    final err = await widget.appState.saveModel(car);
    if (!mounted) return;
    setState(() => _isSaving = false);

    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Сохранено локально. $err')),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Сохранено в Firestore')),
      );
    }
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.existingCar != null;

    return Scaffold(
      appBar: AppBar(
        title: Text(isEdit ? 'Редактировать модель' : 'Добавить модель'),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(
              controller: _brandCtrl,
              decoration: const InputDecoration(
                labelText: 'Марка (Машина) *',
                border: OutlineInputBorder(),
              ),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'Укажите марку' : null,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  flex: 2,
                  child: TextFormField(
                    controller: _modelCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Модель *',
                      border: OutlineInputBorder(),
                    ),
                    validator: (v) => (v == null || v.trim().isEmpty)
                        ? 'Укажите модель'
                        : null,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextFormField(
                    controller: _yearCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Год',
                      hintText: '2019-',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _sideCtrl,
              decoration: const InputDecoration(
                labelText: 'Сторона / расположение',
                hintText: 'Например: за блоком предохранителей',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                'левый порог',
                'правый порог',
                'за блоком предохранителей',
                'на замке зажигания',
              ]
                  .map(
                    (preset) => ActionChip(
                      label: Text(preset),
                      onPressed: () => setState(() => _sideCtrl.text = preset),
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _starterCtrl,
              decoration: const InputDecoration(
                labelText: 'Провод стартера',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _fuelPumpCtrl,
              decoration: const InputDecoration(
                labelText: 'Провод бензонасоса',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _ignitionCtrl,
              decoration: const InputDecoration(
                labelText: 'Провод зажигания',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _plusCtrl,
              decoration: const InputDecoration(
                labelText: 'Провод плюс (+)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _minusCtrl,
              decoration: const InputDecoration(
                labelText: 'Провод минус (-)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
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
            if (_photoUrl.trim().isNotEmpty) ...[
              const SizedBox(height: 10),
              Stack(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: CachedNetworkImage(
                      imageUrl: _photoUrl,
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
                      onPressed: () => setState(() => _photoUrl = ''),
                      icon: const Icon(Icons.close, size: 18),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            TextFormField(
              controller: _notesCtrl,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Заметки',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _isSaving ? null : _save,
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
