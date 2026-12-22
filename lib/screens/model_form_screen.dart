import 'dart:io';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../models/car_model.dart';
import '../services/cloudinary_service.dart';
import '../state/app_state.dart';
import '../utils/normalizer.dart';
import 'photo_editor_screen.dart';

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

  // Main wires
  late final TextEditingController _starterCtrl;
  late final TextEditingController _fuelPumpCtrl;
  late final TextEditingController _ignitionCtrl;
  late final TextEditingController _plusCtrl;
  late final TextEditingController _minusCtrl;

  // CAN wires
  late final TextEditingController _canHCtrl;
  late final TextEditingController _canLCtrl;
  late final TextEditingController _canPlusCtrl;
  late final TextEditingController _canMinusCtrl;

  late final TextEditingController _notesCtrl;
  late final TextEditingController _mainByCtrl;
  late final TextEditingController _canByCtrl;

  // Per-wire photos + multi main photos
  final Map<String, String> _wirePhotos = {};
  String? _uploadingKey;
  final List<String> _photos = [];
  String _mainPhotoUrl = '';
  bool _isUploadingMainPhoto = false;
  bool _isSaving = false;
  int _wireTabIndex = 0;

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

    _canHCtrl = TextEditingController(text: c?.canH.raw ?? '');
    _canLCtrl = TextEditingController(text: c?.canL.raw ?? '');
    _canPlusCtrl = TextEditingController(text: c?.canPlus.raw ?? '');
    _canMinusCtrl = TextEditingController(text: c?.canMinus.raw ?? '');

    if (c != null) {
      _wirePhotos['starter'] = c.starter.photoUrl;
      _wirePhotos['fuelPump'] = c.fuelPump.photoUrl;
      _wirePhotos['ignition'] = c.ignition.photoUrl;
      _wirePhotos['plus'] = c.plus.photoUrl;
      _wirePhotos['minus'] = c.minus.photoUrl;
      _wirePhotos['canH'] = c.canH.photoUrl;
      _wirePhotos['canL'] = c.canL.photoUrl;
      _wirePhotos['canPlus'] = c.canPlus.photoUrl;
      _wirePhotos['canMinus'] = c.canMinus.photoUrl;
    }

    if (c != null) {
      _photos.addAll(c.userPhotos);
      _mainPhotoUrl = c.userPhotos.isNotEmpty ? c.userPhotos.first : '';
    }
    _notesCtrl = TextEditingController(text: c?.notes ?? '');
    _mainByCtrl = TextEditingController(text: c?.mainBy ?? '');
    _canByCtrl = TextEditingController(text: c?.canBy ?? '');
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
    _canHCtrl.dispose();
    _canLCtrl.dispose();
    _canPlusCtrl.dispose();
    _canMinusCtrl.dispose();
    _notesCtrl.dispose();
    _mainByCtrl.dispose();
    _canByCtrl.dispose();
    super.dispose();
  }

  Future<String?> _pickCompressUpload(ImageSource source) async {
    final picked = await _picker.pickImage(
      source: source,
      maxWidth: 1280,
      maxHeight: 1280,
      imageQuality: 85,
    );
    if (picked == null || !mounted) return null;
    final edited = await Navigator.push<File>(
      context,
      MaterialPageRoute(
        builder: (_) => PhotoEditorScreen(sourceFile: File(picked.path)),
      ),
    );
    if (edited == null) return null;
    final cfg = await widget.appState.cacheService.getCloudinaryConfig();
    return _cloudinary.compressAndUpload(
      sourceFile: edited,
      cloudName: cfg.cloudName,
      uploadPreset: cfg.uploadPreset,
    );
  }

  Future<void> _pickMainPhoto(ImageSource source) async {
    setState(() => _isUploadingMainPhoto = true);
    try {
      final url = await _pickCompressUpload(source);
      if (url == null || !mounted) return;
      setState(() {
        if (!_photos.contains(url)) _photos.add(url);
        if (_mainPhotoUrl.isEmpty) _mainPhotoUrl = url;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Фото добавлено')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Ошибка загрузки: $e')),
      );
    } finally {
      if (mounted) setState(() => _isUploadingMainPhoto = false);
    }
  }

  Future<void> _pickWirePhoto(String wireKey) async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.camera_alt_outlined),
              title: const Text('Сделать фото (Камера)'),
              onTap: () => Navigator.pop(ctx, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Выбрать из галереи'),
              onTap: () => Navigator.pop(ctx, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source == null) return;

    setState(() => _uploadingKey = wireKey);
    try {
      final url = await _pickCompressUpload(source);
      if (url == null || !mounted) return;
      setState(() => _wirePhotos[wireKey] = url);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Фото провода загружено')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Ошибка загрузки: $e')),
      );
    } finally {
      if (mounted) setState(() => _uploadingKey = null);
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
      starter: WireField.fromRaw(
        _starterCtrl.text,
        photoUrl: _wirePhotos['starter'] ?? '',
      ),
      fuelPump: WireField.fromRaw(
        _fuelPumpCtrl.text,
        photoUrl: _wirePhotos['fuelPump'] ?? '',
      ),
      ignition: WireField.fromRaw(
        _ignitionCtrl.text,
        photoUrl: _wirePhotos['ignition'] ?? '',
      ),
      plus: WireField.fromRaw(
        _plusCtrl.text,
        photoUrl: _wirePhotos['plus'] ?? '',
      ),
      minus: WireField.fromRaw(
        _minusCtrl.text,
        photoUrl: _wirePhotos['minus'] ?? '',
      ),
      canH: WireField.fromRaw(
        _canHCtrl.text,
        photoUrl: _wirePhotos['canH'] ?? '',
      ),
      canL: WireField.fromRaw(
        _canLCtrl.text,
        photoUrl: _wirePhotos['canL'] ?? '',
      ),
      canPlus: WireField.fromRaw(
        _canPlusCtrl.text,
        photoUrl: _wirePhotos['canPlus'] ?? '',
      ),
      canMinus: WireField.fromRaw(
        _canMinusCtrl.text,
        photoUrl: _wirePhotos['canMinus'] ?? '',
      ),
      side: WireField.fromRaw(_sideCtrl.text),
      starlineSections: widget.existingCar?.starlineSections ?? const [],
      photoUrl: _mainPhotoUrl.trim(),
      photos: List<String>.from(_photos),
      autoPhotoUrl: widget.existingCar?.autoPhotoUrl ?? '',
      notes: _notesCtrl.text.trim(),
      isManuallyEdited: true,
      source: widget.existingCar?.source ?? 'app',
      mainBy: _mainByCtrl.text.trim(),
      canBy: _canByCtrl.text.trim(),
      createdAtMillis: widget.existingCar?.createdAtMillis ??
          DateTime.now().millisecondsSinceEpoch,
      updatedAtMillis: DateTime.now().millisecondsSinceEpoch,
    );

    final res = await widget.appState.saveModelOrPropose(
      car,
      isNew: widget.existingCar == null,
    );
    if (!mounted) return;
    setState(() => _isSaving = false);

    if (res.error != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(res.error!)),
      );
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          res.submittedAsProposal
              ? 'Заявка отправлена администратору на одобрение'
              : 'Сохранено в базе',
        ),
      ),
    );
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.existingCar != null;
    final isModerationMode =
        !((widget.appState.currentUser?.isAdminOrAbove ?? false) ||
            widget.appState.permissions.canDirectEdit);
    final colors = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(isEdit ? 'Редактировать модель' : 'Добавить модель'),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (isModerationMode) ...[
              Container(
                padding: const EdgeInsets.all(12),
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(
                  color: colors.secondaryContainer.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: colors.secondary.withValues(alpha: 0.35),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.info_outline_rounded,
                      color: colors.onSecondaryContainer,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        isEdit
                            ? 'Изменение отправится на проверку администратору и применится в базе после его одобрения.'
                            : 'Новая карточка отправится администратору как заявка и появится в базе после его одобрения.',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: colors.onSecondaryContainer,
                            ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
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
            const SizedBox(height: 16),

            // Category Switcher (Main wires <-> CAN wires)
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<int>(
                segments: const [
                  ButtonSegment(
                    value: 0,
                    icon: Icon(Icons.cable_outlined, size: 18),
                    label: Text('Основные провода'),
                  ),
                  ButtonSegment(
                    value: 1,
                    icon: Icon(Icons.memory_outlined, size: 18),
                    label: Text('Подключение CAN'),
                  ),
                ],
                selected: {_wireTabIndex},
                onSelectionChanged: (s) =>
                    setState(() => _wireTabIndex = s.first),
              ),
            ),
            const SizedBox(height: 12),

            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragEnd: (details) {
                final vx = details.primaryVelocity ?? 0;
                if (vx < -180 && _wireTabIndex == 0) {
                  setState(() => _wireTabIndex = 1);
                } else if (vx > 180 && _wireTabIndex == 1) {
                  setState(() => _wireTabIndex = 0);
                }
              },
              child: _wireTabIndex == 0
                  ? Column(
                      children: [
                        _WireInputField(
                          label: 'Провод стартера',
                          controller: _starterCtrl,
                          photoUrl: _wirePhotos['starter'] ?? '',
                          isUploading: _uploadingKey == 'starter',
                          onPickPhoto: () => _pickWirePhoto('starter'),
                          onRemovePhoto: () =>
                              setState(() => _wirePhotos['starter'] = ''),
                        ),
                        _WireInputField(
                          label: 'Провод бензонасоса',
                          controller: _fuelPumpCtrl,
                          photoUrl: _wirePhotos['fuelPump'] ?? '',
                          isUploading: _uploadingKey == 'fuelPump',
                          onPickPhoto: () => _pickWirePhoto('fuelPump'),
                          onRemovePhoto: () =>
                              setState(() => _wirePhotos['fuelPump'] = ''),
                        ),
                        _WireInputField(
                          label: 'Провод зажигания',
                          controller: _ignitionCtrl,
                          photoUrl: _wirePhotos['ignition'] ?? '',
                          isUploading: _uploadingKey == 'ignition',
                          onPickPhoto: () => _pickWirePhoto('ignition'),
                          onRemovePhoto: () =>
                              setState(() => _wirePhotos['ignition'] = ''),
                        ),
                        _WireInputField(
                          label: 'Провод плюс (+)',
                          controller: _plusCtrl,
                          photoUrl: _wirePhotos['plus'] ?? '',
                          isUploading: _uploadingKey == 'plus',
                          onPickPhoto: () => _pickWirePhoto('plus'),
                          onRemovePhoto: () =>
                              setState(() => _wirePhotos['plus'] = ''),
                        ),
                        _WireInputField(
                          label: 'Провод минус (-)',
                          controller: _minusCtrl,
                          photoUrl: _wirePhotos['minus'] ?? '',
                          isUploading: _uploadingKey == 'minus',
                          onPickPhoto: () => _pickWirePhoto('minus'),
                          onRemovePhoto: () =>
                              setState(() => _wirePhotos['minus'] = ''),
                        ),
                      ],
                    )
                  : Column(
                      children: [
                        _WireInputField(
                          label: 'CAN-H',
                          controller: _canHCtrl,
                          photoUrl: _wirePhotos['canH'] ?? '',
                          isUploading: _uploadingKey == 'canH',
                          onPickPhoto: () => _pickWirePhoto('canH'),
                          onRemovePhoto: () =>
                              setState(() => _wirePhotos['canH'] = ''),
                        ),
                        _WireInputField(
                          label: 'CAN-L',
                          controller: _canLCtrl,
                          photoUrl: _wirePhotos['canL'] ?? '',
                          isUploading: _uploadingKey == 'canL',
                          onPickPhoto: () => _pickWirePhoto('canL'),
                          onRemovePhoto: () =>
                              setState(() => _wirePhotos['canL'] = ''),
                        ),
                        _WireInputField(
                          label: 'CAN Плюс (+)',
                          controller: _canPlusCtrl,
                          photoUrl: _wirePhotos['canPlus'] ?? '',
                          isUploading: _uploadingKey == 'canPlus',
                          onPickPhoto: () => _pickWirePhoto('canPlus'),
                          onRemovePhoto: () =>
                              setState(() => _wirePhotos['canPlus'] = ''),
                        ),
                        _WireInputField(
                          label: 'CAN Минус (-)',
                          controller: _canMinusCtrl,
                          photoUrl: _wirePhotos['canMinus'] ?? '',
                          isUploading: _uploadingKey == 'canMinus',
                          onPickPhoto: () => _pickWirePhoto('canMinus'),
                          onRemovePhoto: () =>
                              setState(() => _wirePhotos['canMinus'] = ''),
                        ),
                      ],
                    ),
            ),

            const SizedBox(height: 8),
            Text(
              'Фотографии автомобиля (${_photos.length})',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: 8),
            if ((widget.appState.currentUser?.isAdminOrAbove ?? false) ||
                widget.appState.permissions.canUploadPhotos)
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _isUploadingMainPhoto
                          ? null
                          : () => _pickMainPhoto(ImageSource.camera),
                      icon: const Icon(Icons.camera_alt_outlined),
                      label: const Text('Камера'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _isUploadingMainPhoto
                          ? null
                          : () => _pickMainPhoto(ImageSource.gallery),
                      icon: const Icon(Icons.photo_library_outlined),
                      label: const Text('Галерея'),
                    ),
                  ),
                ],
              ),
            if (_isUploadingMainPhoto)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: LinearProgressIndicator(),
              ),
            if (_photos.isNotEmpty) ...[
              const SizedBox(height: 10),
              SizedBox(
                height: 150,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _photos.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 10),
                  itemBuilder: (_, idx) {
                    final url = _photos[idx];
                    final isMain = url == _mainPhotoUrl;
                    return Stack(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: CachedNetworkImage(
                            imageUrl: url,
                            height: 150,
                            width: 180,
                            fit: BoxFit.cover,
                          ),
                        ),
                        Positioned(
                          top: 6,
                          left: 6,
                          child: FilledButton.tonalIcon(
                            style: FilledButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              backgroundColor: isMain
                                  ? Colors.amber
                                  : Colors.black54,
                              foregroundColor:
                                  isMain ? Colors.black : Colors.white,
                            ),
                            onPressed: () {
                              setState(() => _mainPhotoUrl = url);
                            },
                            icon: Icon(
                              isMain ? Icons.star : Icons.star_border,
                              size: 16,
                            ),
                            label: Text(
                              isMain ? 'Главное' : 'Сделать главным',
                              style: const TextStyle(fontSize: 11),
                            ),
                          ),
                        ),
                        Positioned(
                          top: 6,
                          right: 6,
                          child: IconButton.filled(
                            visualDensity: VisualDensity.compact,
                            tooltip: 'Удалить фото',
                            onPressed: () {
                              setState(() {
                                _photos.removeAt(idx);
                                if (_mainPhotoUrl == url) {
                                  _mainPhotoUrl = _photos.isNotEmpty
                                      ? _photos.first
                                      : '';
                                }
                              });
                            },
                            icon: const Icon(Icons.close, size: 16),
                          ),
                        ),
                      ],
                    );
                  },
                ),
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
            if (widget.appState.currentUser?.isAdminOrAbove ?? false) ...[
              const SizedBox(height: 12),
              TextFormField(
                controller: _mainByCtrl,
                decoration: const InputDecoration(
                  labelText: 'Автор основных проводов (by ...)',
                  hintText: 'Например: Admin или логин',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _canByCtrl,
                decoration: const InputDecoration(
                  labelText: 'Автор CAN (by ...)',
                  hintText: 'Например: Admin или логин',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ],
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: (_isSaving || _uploadingKey != null) ? null : _save,
              icon: _isSaving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(
                      isModerationMode
                          ? Icons.send_outlined
                          : Icons.save_outlined,
                    ),
              label: Text(
                _isSaving
                    ? 'Сохранение...'
                    : (isModerationMode ? 'Отправить заявку' : 'Сохранить'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WireInputField extends StatelessWidget {
  final String label;
  final TextEditingController controller;
  final String photoUrl;
  final bool isUploading;
  final VoidCallback onPickPhoto;
  final VoidCallback onRemovePhoto;

  const _WireInputField({
    required this.label,
    required this.controller,
    required this.photoUrl,
    required this.isUploading,
    required this.onPickPhoto,
    required this.onRemovePhoto,
  });

  @override
  Widget build(BuildContext context) {
    final hasPhoto = photoUrl.trim().isNotEmpty;
    final colors = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextFormField(
            controller: controller,
            decoration: InputDecoration(
              labelText: label,
              border: const OutlineInputBorder(),
              suffixIcon: isUploading
                  ? const Padding(
                      padding: EdgeInsets.all(12),
                      child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : IconButton(
                      tooltip: hasPhoto ? 'Заменить фото провода' : 'Прикрепить фото провода',
                      onPressed: onPickPhoto,
                      icon: Icon(
                        hasPhoto ? Icons.photo_camera : Icons.add_a_photo_outlined,
                        color: hasPhoto ? colors.primary : null,
                      ),
                    ),
            ),
          ),
          if (hasPhoto) ...[
            const SizedBox(height: 6),
            Stack(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: CachedNetworkImage(
                    imageUrl: photoUrl,
                    height: 110,
                    width: double.infinity,
                    fit: BoxFit.cover,
                  ),
                ),
                Positioned(
                  top: 4,
                  right: 4,
                  child: IconButton.filled(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Удалить фото провода',
                    onPressed: onRemovePhoto,
                    icon: const Icon(Icons.close, size: 16),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
