import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';

enum _EditorTab { crop, markup }

enum EditorTool {
  select,
  arrow,
  draw,
  rect,
  circle,
  text,
  eraser,
}

enum _CropDragMode {
  none,
  move,
  topLeft,
  topRight,
  bottomLeft,
  bottomRight,
  newRect,
}

class _AnnotationItem {
  final EditorTool type;
  final Color color;
  final double strokeWidth;
  final List<Offset> points;
  final Offset? start;
  final Offset? end;
  final String? text;
  final double textScale;

  const _AnnotationItem({
    required this.type,
    required this.color,
    required this.strokeWidth,
    this.points = const [],
    this.start,
    this.end,
    this.text,
    this.textScale = 1.0,
  });

  Rect getBounds() {
    switch (type) {
      case EditorTool.draw:
        if (points.isEmpty) return Rect.zero;
        double minX = points.first.dx;
        double maxX = points.first.dx;
        double minY = points.first.dy;
        double maxY = points.first.dy;
        for (final p in points) {
          if (p.dx < minX) minX = p.dx;
          if (p.dx > maxX) maxX = p.dx;
          if (p.dy < minY) minY = p.dy;
          if (p.dy > maxY) maxY = p.dy;
        }
        return Rect.fromLTRB(minX, minY, maxX, maxY).inflate(10);
      case EditorTool.arrow:
      case EditorTool.rect:
      case EditorTool.circle:
        if (start == null || end == null) return Rect.zero;
        return Rect.fromPoints(start!, end!).inflate(10);
      case EditorTool.text:
        if (start == null || text == null) return Rect.zero;
        final tp = TextPainter(
          text: TextSpan(
            text: text,
            style: TextStyle(
              fontSize: (16 + strokeWidth) * textScale,
              fontWeight: FontWeight.w800,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        return Rect.fromLTWH(
          start!.dx - 8,
          start!.dy - 5,
          tp.width + 16,
          tp.height + 10,
        );
      case EditorTool.select:
      case EditorTool.eraser:
        return Rect.zero;
    }
  }

  _AnnotationItem translate(Offset delta) {
    return _AnnotationItem(
      type: type,
      color: color,
      strokeWidth: strokeWidth,
      points: points.map((p) => p + delta).toList(),
      start: start != null ? start! + delta : null,
      end: end != null ? end! + delta : null,
      text: text,
      textScale: textScale,
    );
  }

  _AnnotationItem scaleAroundCenter(double factor) {
    final bounds = getBounds();
    if (bounds.isEmpty) return this;
    final center = bounds.center;
    Offset scalePt(Offset p) => center + (p - center) * factor;

    if (type == EditorTool.text) {
      return _AnnotationItem(
        type: type,
        color: color,
        strokeWidth: strokeWidth,
        start: start,
        text: text,
        textScale: (textScale * factor).clamp(0.5, 4.0),
      );
    }
    return _AnnotationItem(
      type: type,
      color: color,
      strokeWidth: strokeWidth,
      points: points.map(scalePt).toList(),
      start: start != null ? scalePt(start!) : null,
      end: end != null ? scalePt(end!) : null,
      text: text,
      textScale: textScale,
    );
  }

  _AnnotationItem copyWith({String? text}) {
    return _AnnotationItem(
      type: type,
      color: color,
      strokeWidth: strokeWidth,
      points: points,
      start: start,
      end: end,
      text: text ?? this.text,
      textScale: textScale,
    );
  }
}

/// Xiaomi-inspired photo editor:
/// - Top bar: Close (X), Undo/Redo, Save
/// - Bottom tabs: "Обрезка" (L-corner crop, aspect ratios, 90° rotate, flip, fine-angle ruler)
///   and "Надпись" (floating dock: select/move/scale, arrow, pen, rect, circle, text, eraser)
class PhotoEditorScreen extends StatefulWidget {
  final File sourceFile;

  const PhotoEditorScreen({super.key, required this.sourceFile});

  @override
  State<PhotoEditorScreen> createState() => _PhotoEditorScreenState();
}

class _PhotoEditorScreenState extends State<PhotoEditorScreen> {
  static const _xiaomiAmber = Color(0xFFFBBF24);
  static const _cardDark = Color(0xFF1C1C1E);
  static const _dockDark = Color(0xFF232326);

  final GlobalKey _repaintKey = GlobalKey();
  final TransformationController _zoomCtrl = TransformationController();

  late File _workingFile;
  _EditorTab _tab = _EditorTab.markup;
  EditorTool _tool = EditorTool.arrow;
  Color _activeColor = const Color(0xFFEF4444);
  double _strokeWidth = 4.5;
  bool _panZoomMode = false;
  bool _isSaving = false;

  // Transform state (crop tab)
  int _quarterTurns = 0;
  bool _flipHorizontal = false;
  double _fineAngleDeg = 0.0; // -45 .. +45
  double? _aspectRatio; // null = free
  Rect _cropNorm = const Rect.fromLTWH(0.0, 0.0, 1.0, 1.0);
  _CropDragMode _cropDragMode = _CropDragMode.none;
  Offset? _cropDragStartNorm;
  Rect? _cropStartRect;

  // Markup objects + Undo/Redo stacks
  List<_AnnotationItem> _items = [];
  final List<List<_AnnotationItem>> _undoStack = [];
  final List<List<_AnnotationItem>> _redoStack = [];
  _AnnotationItem? _draftItem;
  int? _selectedIndex;
  bool _isResizingSelected = false;
  Offset? _lastDragPos;

  static const _palette = [
    Color(0xFFEF4444), // red
    Color(0xFFFBBF24), // amber
    Color(0xFF22C55E), // green
    Color(0xFF38BDF8), // cyan
    Colors.white,
    Colors.black,
  ];

  bool get _hasCropOrTransform =>
      _quarterTurns != 0 ||
      _flipHorizontal ||
      _fineAngleDeg.abs() > 0.2 ||
      _cropNorm != const Rect.fromLTWH(0.0, 0.0, 1.0, 1.0);

  bool get _hasChanges =>
      _items.isNotEmpty ||
      _hasCropOrTransform ||
      _workingFile.path != widget.sourceFile.path;

  @override
  void initState() {
    super.initState();
    _workingFile = widget.sourceFile;
  }

  @override
  void dispose() {
    _zoomCtrl.dispose();
    super.dispose();
  }

  void _pushUndo() {
    _undoStack.add(List<_AnnotationItem>.from(_items));
    _redoStack.clear();
  }

  void _undo() {
    if (_undoStack.isEmpty) return;
    setState(() {
      _redoStack.add(List<_AnnotationItem>.from(_items));
      _items = _undoStack.removeLast();
      _selectedIndex = null;
    });
  }

  void _redo() {
    if (_redoStack.isEmpty) return;
    setState(() {
      _undoStack.add(List<_AnnotationItem>.from(_items));
      _items = _redoStack.removeLast();
      _selectedIndex = null;
    });
  }

  int? _hitTestItem(Offset pos) {
    for (int i = _items.length - 1; i >= 0; i--) {
      if (_items[i].getBounds().inflate(12).contains(pos)) return i;
    }
    return null;
  }

  bool _isOnResizeHandle(Offset pos, Rect bounds) =>
      (pos - bounds.bottomRight).distance <= 24;

  _CropDragMode _detectCropMode(Offset normPos) {
    const hit = 0.08;
    if ((normPos - _cropNorm.topLeft).distance <= hit) {
      return _CropDragMode.topLeft;
    }
    if ((normPos - _cropNorm.topRight).distance <= hit) {
      return _CropDragMode.topRight;
    }
    if ((normPos - _cropNorm.bottomLeft).distance <= hit) {
      return _CropDragMode.bottomLeft;
    }
    if ((normPos - _cropNorm.bottomRight).distance <= hit) {
      return _CropDragMode.bottomRight;
    }
    if (_cropNorm.contains(normPos)) return _CropDragMode.move;
    return _CropDragMode.newRect;
  }

  Future<void> _onTapUp(TapUpDetails details) async {
    if (_tab != _EditorTab.markup || _panZoomMode) return;
    final pos = details.localPosition;

    if (_tool == EditorTool.text) {
      await _addTextAt(pos);
      return;
    }
    if (_tool == EditorTool.eraser) {
      final hit = _hitTestItem(pos);
      if (hit != null) {
        _pushUndo();
        setState(() {
          _items.removeAt(hit);
          _selectedIndex = null;
        });
      }
      return;
    }
    final hit = _hitTestItem(pos);
    if (_tool == EditorTool.select || hit != null) {
      setState(() {
        _selectedIndex = hit;
        if (hit != null) _tool = EditorTool.select;
      });
    }
  }

  void _onPanStart(DragStartDetails details, Size boxSize) {
    if (_panZoomMode) return;
    final pos = details.localPosition;

    if (_tab == _EditorTab.crop) {
      final norm = Offset(
        (pos.dx / boxSize.width).clamp(0.0, 1.0),
        (pos.dy / boxSize.height).clamp(0.0, 1.0),
      );
      _cropDragMode = _detectCropMode(norm);
      _cropDragStartNorm = norm;
      _cropStartRect = _cropNorm;
      return;
    }

    if (_tool == EditorTool.eraser) {
      final hit = _hitTestItem(pos);
      if (hit != null) {
        _pushUndo();
        setState(() {
          _items.removeAt(hit);
          _selectedIndex = null;
        });
      }
      return;
    }

    if (_tool == EditorTool.select) {
      if (_selectedIndex != null && _selectedIndex! < _items.length) {
        final bounds = _items[_selectedIndex!].getBounds();
        if (_isOnResizeHandle(pos, bounds)) {
          _pushUndo();
          _isResizingSelected = true;
          _lastDragPos = pos;
          return;
        }
      }
      final hit = _hitTestItem(pos);
      setState(() => _selectedIndex = hit);
      if (hit != null) {
        _pushUndo();
        _isResizingSelected = false;
        _lastDragPos = pos;
      }
      return;
    }

    if (_tool == EditorTool.draw) {
      setState(() {
        _selectedIndex = null;
        _draftItem = _AnnotationItem(
          type: EditorTool.draw,
          color: _activeColor,
          strokeWidth: _strokeWidth,
          points: [pos],
        );
      });
    } else if (_tool == EditorTool.arrow ||
        _tool == EditorTool.rect ||
        _tool == EditorTool.circle) {
      setState(() {
        _selectedIndex = null;
        _draftItem = _AnnotationItem(
          type: _tool,
          color: _activeColor,
          strokeWidth: _strokeWidth,
          start: pos,
          end: pos,
        );
      });
    }
  }

  void _onPanUpdate(DragUpdateDetails details, Size boxSize) {
    if (_panZoomMode) return;
    final pos = details.localPosition;

    if (_tab == _EditorTab.crop && _cropDragStartNorm != null) {
      final cur = Offset(
        (pos.dx / boxSize.width).clamp(0.0, 1.0),
        (pos.dy / boxSize.height).clamp(0.0, 1.0),
      );
      final base = _cropStartRect ?? _cropNorm;
      final d = cur - _cropDragStartNorm!;
      const minSize = 0.08;

      Rect next = base;
      switch (_cropDragMode) {
        case _CropDragMode.move:
          next = Rect.fromLTWH(
            (base.left + d.dx).clamp(0.0, 1.0 - base.width),
            (base.top + d.dy).clamp(0.0, 1.0 - base.height),
            base.width,
            base.height,
          );
          break;
        case _CropDragMode.topLeft:
          next = Rect.fromLTRB(
            cur.dx.clamp(0.0, base.right - minSize),
            cur.dy.clamp(0.0, base.bottom - minSize),
            base.right,
            base.bottom,
          );
          break;
        case _CropDragMode.topRight:
          next = Rect.fromLTRB(
            base.left,
            cur.dy.clamp(0.0, base.bottom - minSize),
            cur.dx.clamp(base.left + minSize, 1.0),
            base.bottom,
          );
          break;
        case _CropDragMode.bottomLeft:
          next = Rect.fromLTRB(
            cur.dx.clamp(0.0, base.right - minSize),
            base.top,
            base.right,
            cur.dy.clamp(base.top + minSize, 1.0),
          );
          break;
        case _CropDragMode.bottomRight:
          next = Rect.fromLTRB(
            base.left,
            base.top,
            cur.dx.clamp(base.left + minSize, 1.0),
            cur.dy.clamp(base.top + minSize, 1.0),
          );
          break;
        case _CropDragMode.newRect:
          final r = Rect.fromPoints(_cropDragStartNorm!, cur);
          if (r.width > minSize && r.height > minSize) next = r;
          break;
        case _CropDragMode.none:
          break;
      }
      setState(() => _cropNorm = next);
      return;
    }

    if (_tool == EditorTool.eraser) {
      final hit = _hitTestItem(pos);
      if (hit != null) {
        setState(() {
          _items.removeAt(hit);
          _selectedIndex = null;
        });
      }
      return;
    }

    if (_tool == EditorTool.select &&
        _selectedIndex != null &&
        _selectedIndex! < _items.length &&
        _lastDragPos != null) {
      final delta = pos - _lastDragPos!;
      _lastDragPos = pos;
      final item = _items[_selectedIndex!];
      if (_isResizingSelected) {
        final center = item.getBounds().center;
        final prevDist = (pos - delta - center).distance.clamp(12.0, 2000.0);
        final curDist = (pos - center).distance.clamp(12.0, 2000.0);
        final factor = (curDist / prevDist).clamp(0.85, 1.15);
        setState(() => _items[_selectedIndex!] = item.scaleAroundCenter(factor));
      } else {
        setState(() => _items[_selectedIndex!] = item.translate(delta));
      }
      return;
    }

    if (_draftItem == null) return;
    if (_draftItem!.type == EditorTool.draw) {
      setState(() {
        _draftItem = _AnnotationItem(
          type: EditorTool.draw,
          color: _draftItem!.color,
          strokeWidth: _draftItem!.strokeWidth,
          points: [..._draftItem!.points, pos],
        );
      });
    } else {
      setState(() {
        _draftItem = _AnnotationItem(
          type: _draftItem!.type,
          color: _draftItem!.color,
          strokeWidth: _draftItem!.strokeWidth,
          start: _draftItem!.start,
          end: pos,
        );
      });
    }
  }

  void _onPanEnd(DragEndDetails details) {
    if (_tab == _EditorTab.crop) {
      _cropDragMode = _CropDragMode.none;
      _cropDragStartNorm = null;
      _cropStartRect = null;
      return;
    }
    if (_tool == EditorTool.select) {
      _isResizingSelected = false;
      _lastDragPos = null;
      return;
    }
    if (_draftItem != null) {
      final created = _draftItem!;
      final bounds = created.getBounds();
      setState(() {
        _draftItem = null;
        if (bounds.width > 6 || bounds.height > 6) {
          _pushUndo();
          _items.add(created);
          _selectedIndex = _items.length - 1;
        }
      });
    }
  }

  Future<String?> _promptTextDialog({String initial = ''}) async {
    final ctrl = TextEditingController(text: initial);
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(initial.isEmpty ? 'Добавить текст' : 'Изменить текст'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'Например: CAN-H, +12V, Пин 4',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Готово'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    return text;
  }

  Future<void> _addTextAt(Offset pos) async {
    final text = await _promptTextDialog();
    if (text != null && text.isNotEmpty) {
      _pushUndo();
      setState(() {
        _items.add(
          _AnnotationItem(
            type: EditorTool.text,
            color: _activeColor,
            strokeWidth: _strokeWidth,
            start: pos,
            text: text,
          ),
        );
        _selectedIndex = _items.length - 1;
        _tool = EditorTool.select;
      });
    }
  }

  void _setAspectRatio(double? ratio) {
    setState(() {
      _aspectRatio = ratio;
      if (ratio == null) {
        _cropNorm = const Rect.fromLTWH(0.0, 0.0, 1.0, 1.0);
        return;
      }
      double w = 0.88;
      double h = w / ratio;
      if (h > 0.88) {
        h = 0.88;
        w = h * ratio;
      }
      _cropNorm = Rect.fromCenter(
        center: const Offset(0.5, 0.5),
        width: w.clamp(0.15, 1.0),
        height: h.clamp(0.15, 1.0),
      );
    });
  }

  Future<bool> _bakeCropAndTransform() async {
    if (!_hasCropOrTransform) return true;
    setState(() {
      _selectedIndex = null;
      _isSaving = true;
    });
    try {
      _zoomCtrl.value = Matrix4.identity();
      await WidgetsBinding.instance.endOfFrame;
      final boundary = _repaintKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary == null) return false;

      final fullImage = await boundary.toImage(pixelRatio: 2.5);
      final w = fullImage.width.toDouble();
      final h = fullImage.height.toDouble();
      final srcRect = Rect.fromLTWH(
        (_cropNorm.left * w).clamp(0.0, w - 2),
        (_cropNorm.top * h).clamp(0.0, h - 2),
        (_cropNorm.width * w).clamp(2.0, w),
        (_cropNorm.height * h).clamp(2.0, h),
      );
      final outW = srcRect.width.round().clamp(2, 8192);
      final outH = srcRect.height.round().clamp(2, 8192);

      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawImageRect(
        fullImage,
        srcRect,
        Rect.fromLTWH(0, 0, outW.toDouble(), outH.toDouble()),
        Paint()..filterQuality = FilterQuality.high,
      );
      final cropped = await recorder.endRecording().toImage(outW, outH);
      final byteData =
          await cropped.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) return false;

      final dir = await getTemporaryDirectory();
      final outFile = File(
        '${dir.path}/crop_${DateTime.now().millisecondsSinceEpoch}.png',
      );
      await outFile.writeAsBytes(byteData.buffer.asUint8List(), flush: true);
      if (mounted) {
        setState(() {
          _workingFile = outFile;
          _items = [];
          _undoStack.clear();
          _redoStack.clear();
          _selectedIndex = null;
          _quarterTurns = 0;
          _flipHorizontal = false;
          _fineAngleDeg = 0.0;
          _aspectRatio = null;
          _cropNorm = const Rect.fromLTWH(0.0, 0.0, 1.0, 1.0);
        });
      }
      return true;
    } catch (_) {
      return false;
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _switchTab(_EditorTab next) async {
    if (next == _tab) return;
    if (_tab == _EditorTab.crop && _hasCropOrTransform) {
      await _bakeCropAndTransform();
    }
    if (mounted) {
      setState(() {
        _tab = next;
        _panZoomMode = false;
      });
    }
  }

  Future<void> _saveAndClose() async {
    if (_tab == _EditorTab.crop && _hasCropOrTransform) {
      final ok = await _bakeCropAndTransform();
      if (ok && mounted) {
        Navigator.pop(context, _workingFile);
        return;
      }
    }

    if (!_hasChanges) {
      if (mounted) Navigator.pop(context, _workingFile);
      return;
    }

    if (_hasCropOrTransform) {
      final ok = await _bakeCropAndTransform();
      if (ok && mounted) {
        Navigator.pop(context, _workingFile);
        return;
      }
    }

    setState(() {
      _selectedIndex = null;
      _isSaving = true;
    });
    try {
      _zoomCtrl.value = Matrix4.identity();
      await WidgetsBinding.instance.endOfFrame;
      final boundary = _repaintKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary == null) {
        if (mounted) Navigator.pop(context, _workingFile);
        return;
      }
      final image = await boundary.toImage(pixelRatio: 2.5);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) {
        if (mounted) Navigator.pop(context, _workingFile);
        return;
      }
      final dir = await getTemporaryDirectory();
      final outFile = File(
        '${dir.path}/edited_${DateTime.now().millisecondsSinceEpoch}.png',
      );
      await outFile.writeAsBytes(byteData.buffer.asUint8List(), flush: true);
      if (mounted) Navigator.pop(context, outFile);
    } catch (_) {
      if (mounted) Navigator.pop(context, _workingFile);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  void _scaleSelected(double factor) {
    if (_selectedIndex == null || _selectedIndex! >= _items.length) return;
    _pushUndo();
    setState(() {
      _items[_selectedIndex!] =
          _items[_selectedIndex!].scaleAroundCenter(factor);
    });
  }

  void _deleteSelected() {
    if (_selectedIndex == null || _selectedIndex! >= _items.length) return;
    _pushUndo();
    setState(() {
      _items.removeAt(_selectedIndex!);
      _selectedIndex = null;
    });
  }

  Future<void> _editSelectedText() async {
    if (_selectedIndex == null || _selectedIndex! >= _items.length) return;
    final item = _items[_selectedIndex!];
    if (item.type != EditorTool.text) return;
    final next = await _promptTextDialog(initial: item.text ?? '');
    if (next != null && next.isNotEmpty) {
      _pushUndo();
      setState(() => _items[_selectedIndex!] = item.copyWith(text: next));
    }
  }

  @override
  Widget build(BuildContext context) {
    final selectedItem =
        (_selectedIndex != null && _selectedIndex! < _items.length)
            ? _items[_selectedIndex!]
            : null;

    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            // Xiaomi-style minimal top bar: Close | Undo Redo | Save
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Закрыть',
                    icon: const Icon(Icons.close, color: Colors.white, size: 26),
                    onPressed: () => Navigator.pop(context),
                  ),
                  Container(
                    width: 1,
                    height: 20,
                    color: Colors.white24,
                    margin: const EdgeInsets.symmetric(horizontal: 6),
                  ),
                  IconButton(
                    tooltip: 'Отменить',
                    icon: Icon(
                      Icons.undo_rounded,
                      color:
                          _undoStack.isNotEmpty ? Colors.white : Colors.white24,
                    ),
                    onPressed: _undoStack.isNotEmpty ? _undo : null,
                  ),
                  IconButton(
                    tooltip: 'Повторить',
                    icon: Icon(
                      Icons.redo_rounded,
                      color:
                          _redoStack.isNotEmpty ? Colors.white : Colors.white24,
                    ),
                    onPressed: _redoStack.isNotEmpty ? _redo : null,
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: _panZoomMode ? 'Выключить зум' : 'Зум / сдвиг фото',
                    icon: Icon(
                      Icons.zoom_in_rounded,
                      color: _panZoomMode ? _xiaomiAmber : Colors.white70,
                    ),
                    onPressed: () =>
                        setState(() => _panZoomMode = !_panZoomMode),
                  ),
                  TextButton(
                    onPressed: _isSaving ? null : _saveAndClose,
                    child: _isSaving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: _xiaomiAmber,
                            ),
                          )
                        : Text(
                            'Сохранить',
                            style: TextStyle(
                              color:
                                  _hasChanges ? _xiaomiAmber : Colors.white54,
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                  ),
                ],
              ),
            ),

            // Canvas Area
            Expanded(
              child: Center(
                child: InteractiveViewer(
                  transformationController: _zoomCtrl,
                  panEnabled: _panZoomMode,
                  scaleEnabled: _panZoomMode,
                  minScale: 1.0,
                  maxScale: 5.0,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      RepaintBoundary(
                        key: _repaintKey,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            Transform(
                              alignment: Alignment.center,
                              transform: Matrix4.identity()
                                ..scaleByDouble(
                                  _flipHorizontal ? -1.0 : 1.0,
                                  1.0,
                                  1.0,
                                  1.0,
                                )
                                ..rotateZ(_fineAngleDeg * math.pi / 180.0),
                              child: RotatedBox(
                                quarterTurns: _quarterTurns,
                                child: Image.file(
                                  _workingFile,
                                  key: ValueKey(_workingFile.path),
                                  fit: BoxFit.contain,
                                ),
                              ),
                            ),
                            Positioned.fill(
                              child: LayoutBuilder(
                                builder: (ctx, paintConstraints) {
                                  final boxSize = Size(
                                    paintConstraints.maxWidth,
                                    paintConstraints.maxHeight,
                                  );
                                  return GestureDetector(
                                    behavior: HitTestBehavior.translucent,
                                    onTapUp: _panZoomMode ? null : _onTapUp,
                                    onPanStart: _panZoomMode
                                        ? null
                                        : (d) => _onPanStart(d, boxSize),
                                    onPanUpdate: _panZoomMode
                                        ? null
                                        : (d) => _onPanUpdate(d, boxSize),
                                    onPanEnd: _panZoomMode ? null : _onPanEnd,
                                    child: CustomPaint(
                                      size: boxSize,
                                      painter: _EditorCanvasPainter(
                                        items: _items,
                                        draft: _draftItem,
                                        selectedIndex: _selectedIndex,
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (_tab == _EditorTab.crop)
                        Positioned.fill(
                          child: IgnorePointer(
                            child: CustomPaint(
                              painter: _XiaomiCropOverlayPainter(
                                cropRectNorm: _cropNorm,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),

            // Selected object floating quick actions
            if (selectedItem != null && _tab == _EditorTab.markup)
              Container(
                margin: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                decoration: BoxDecoration(
                  color: _dockDark,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Уменьшить',
                      icon: const Icon(Icons.remove_circle_outline,
                          color: Colors.white, size: 20),
                      onPressed: () => _scaleSelected(0.85),
                    ),
                    IconButton(
                      tooltip: 'Увеличить',
                      icon: const Icon(Icons.add_circle_outline,
                          color: Colors.white, size: 20),
                      onPressed: () => _scaleSelected(1.18),
                    ),
                    if (selectedItem.type == EditorTool.text)
                      IconButton(
                        tooltip: 'Изменить текст',
                        icon: const Icon(Icons.edit_outlined,
                            color: _xiaomiAmber, size: 20),
                        onPressed: _editSelectedText,
                      ),
                    IconButton(
                      tooltip: 'Удалить объект',
                      icon: const Icon(Icons.delete_outline,
                          color: Colors.redAccent, size: 20),
                      onPressed: _deleteSelected,
                    ),
                  ],
                ),
              ),

            // Contextual bottom controls per tab
            if (_tab == _EditorTab.crop) _buildCropPanel() else _buildMarkupPanel(),

            // Bottom main tabs ("Обрезка" | "Надпись")
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _BottomTabPill(
                    label: 'Обрезка',
                    selected: _tab == _EditorTab.crop,
                    onTap: () => _switchTab(_EditorTab.crop),
                  ),
                  const SizedBox(width: 14),
                  _BottomTabPill(
                    label: 'Надпись',
                    selected: _tab == _EditorTab.markup,
                    onTap: () => _switchTab(_EditorTab.markup),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCropPanel() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                tooltip: 'Отразить по горизонтали',
                icon: Icon(
                  Icons.flip_rounded,
                  color: _flipHorizontal ? _xiaomiAmber : Colors.white70,
                ),
                onPressed: () =>
                    setState(() => _flipHorizontal = !_flipHorizontal),
              ),
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Colors.white24),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                  ),
                ),
                onPressed: () => setState(() {
                  _quarterTurns = 0;
                  _flipHorizontal = false;
                  _fineAngleDeg = 0.0;
                  _aspectRatio = null;
                  _cropNorm = const Rect.fromLTWH(0.0, 0.0, 1.0, 1.0);
                }),
                child: Text(
                  _fineAngleDeg.abs() > 0.2
                      ? '${_fineAngleDeg.toStringAsFixed(0)}° • Сброс'
                      : 'Сброс',
                  style: const TextStyle(fontSize: 12.5),
                ),
              ),
              IconButton(
                tooltip: 'Повернуть 90°',
                icon: const Icon(
                  Icons.rotate_90_degrees_cw_outlined,
                  color: Colors.white70,
                ),
                onPressed: () =>
                    setState(() => _quarterTurns = (_quarterTurns + 1) % 4),
              ),
            ],
          ),
        ),
        // Fine angle tick ruler (-45..+45)
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragUpdate: (d) {
            setState(() {
              _fineAngleDeg =
                  (_fineAngleDeg - d.delta.dx * 0.22).clamp(-45.0, 45.0);
            });
          },
          child: SizedBox(
            height: 36,
            width: double.infinity,
            child: CustomPaint(
              painter: _AngleRulerPainter(angleDeg: _fineAngleDeg),
            ),
          ),
        ),
        const SizedBox(height: 6),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            children: [
              _XiaomiCardButton(
                icon: Icons.crop_free_rounded,
                label: 'Свободно',
                selected: _aspectRatio == null,
                onTap: () => _setAspectRatio(null),
              ),
              _XiaomiCardButton(
                icon: Icons.crop_square_rounded,
                label: '1 : 1',
                selected: _aspectRatio == 1.0,
                onTap: () => _setAspectRatio(1.0),
              ),
              _XiaomiCardButton(
                icon: Icons.crop_landscape_rounded,
                label: '4 : 3',
                selected: _aspectRatio == 4 / 3,
                onTap: () => _setAspectRatio(4 / 3),
              ),
              _XiaomiCardButton(
                icon: Icons.crop_16_9_rounded,
                label: '16 : 9',
                selected: _aspectRatio == 16 / 9,
                onTap: () => _setAspectRatio(16 / 9),
              ),
              _XiaomiCardButton(
                icon: Icons.crop_portrait_rounded,
                label: '3 : 4',
                selected: _aspectRatio == 3 / 4,
                onTap: () => _setAspectRatio(3 / 4),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
      ],
    );
  }

  Widget _buildMarkupPanel() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_tool != EditorTool.select && _tool != EditorTool.eraser)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
            child: Row(
              children: [
                for (final c in _palette)
                  GestureDetector(
                    onTap: () => setState(() => _activeColor = c),
                    child: Container(
                      width: 24,
                      height: 24,
                      margin: const EdgeInsets.only(right: 8),
                      decoration: BoxDecoration(
                        color: c,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: _activeColor == c
                              ? _xiaomiAmber
                              : Colors.white24,
                          width: _activeColor == c ? 2.5 : 1,
                        ),
                      ),
                    ),
                  ),
                const SizedBox(width: 4),
                Expanded(
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      activeTrackColor: _xiaomiAmber,
                      thumbColor: _xiaomiAmber,
                      inactiveTrackColor: Colors.white24,
                    ),
                    child: Slider(
                      value: _strokeWidth,
                      min: 2,
                      max: 12,
                      onChanged: (v) => setState(() => _strokeWidth = v),
                    ),
                  ),
                ),
              ],
            ),
          ),
        // Floating Xiaomi-style rounded dock
        Container(
          margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(
            color: _dockDark,
            borderRadius: BorderRadius.circular(24),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _DockIconBtn(
                  icon: Icons.open_with_rounded,
                  label: 'Сдвиг',
                  selected: _tool == EditorTool.select,
                  onTap: () => setState(() {
                    _panZoomMode = false;
                    _tool = EditorTool.select;
                  }),
                ),
                _DockIconBtn(
                  icon: Icons.north_east_rounded,
                  label: 'Стрелка',
                  selected: _tool == EditorTool.arrow,
                  onTap: () => setState(() {
                    _panZoomMode = false;
                    _tool = EditorTool.arrow;
                  }),
                ),
                _DockIconBtn(
                  icon: Icons.edit_rounded,
                  label: 'Кисть',
                  selected: _tool == EditorTool.draw,
                  onTap: () => setState(() {
                    _panZoomMode = false;
                    _tool = EditorTool.draw;
                  }),
                ),
                _DockIconBtn(
                  icon: Icons.crop_square_rounded,
                  label: 'Рамка',
                  selected: _tool == EditorTool.rect,
                  onTap: () => setState(() {
                    _panZoomMode = false;
                    _tool = EditorTool.rect;
                  }),
                ),
                _DockIconBtn(
                  icon: Icons.circle_outlined,
                  label: 'Круг',
                  selected: _tool == EditorTool.circle,
                  onTap: () => setState(() {
                    _panZoomMode = false;
                    _tool = EditorTool.circle;
                  }),
                ),
                _DockIconBtn(
                  icon: Icons.title_rounded,
                  label: 'Текст',
                  selected: _tool == EditorTool.text,
                  onTap: () => setState(() {
                    _panZoomMode = false;
                    _tool = EditorTool.text;
                  }),
                ),
                _DockIconBtn(
                  icon: Icons.auto_fix_normal_rounded,
                  label: 'Ластик',
                  selected: _tool == EditorTool.eraser,
                  onTap: () => setState(() {
                    _panZoomMode = false;
                    _tool = EditorTool.eraser;
                  }),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _BottomTabPill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _BottomTabPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? _PhotoEditorScreenState._xiaomiAmber : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.black : Colors.white70,
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

class _XiaomiCardButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _XiaomiCardButton({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 78,
        margin: const EdgeInsets.only(right: 8),
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
        decoration: BoxDecoration(
          color: selected
              ? _PhotoEditorScreenState._xiaomiAmber
              : _PhotoEditorScreenState._cardDark,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 22,
              color: selected ? Colors.black : Colors.white,
            ),
            const SizedBox(height: 5),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: selected ? Colors.black : Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DockIconBtn extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _DockIconBtn({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 4),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: selected
              ? _PhotoEditorScreenState._xiaomiAmber.withValues(alpha: 0.2)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 21,
              color: selected
                  ? _PhotoEditorScreenState._xiaomiAmber
                  : Colors.white70,
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected
                    ? _PhotoEditorScreenState._xiaomiAmber
                    : Colors.white70,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AngleRulerPainter extends CustomPainter {
  final double angleDeg;

  const _AngleRulerPainter({required this.angleDeg});

  @override
  void paint(Canvas canvas, Size size) {
    final centerX = size.width / 2;
    final tickPaint = Paint()
      ..color = Colors.white30
      ..strokeWidth = 1.4;
    final centerPaint = Paint()
      ..color = _PhotoEditorScreenState._xiaomiAmber
      ..strokeWidth = 2.4;

    const spacing = 10.0;
    final offsetPx = -(angleDeg / 2.0) * spacing;
    for (int i = -30; i <= 30; i++) {
      final x = centerX + i * spacing + offsetPx;
      if (x < 16 || x > size.width - 16) continue;
      final isMajor = i % 5 == 0;
      final h = isMajor ? 16.0 : 9.0;
      final top = (size.height - h) / 2;
      canvas.drawLine(
        Offset(x, top),
        Offset(x, top + h),
        i == 0 ? centerPaint : tickPaint,
      );
    }
    canvas.drawLine(
      Offset(centerX, 4),
      Offset(centerX, size.height - 4),
      centerPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _AngleRulerPainter oldDelegate) =>
      oldDelegate.angleDeg != angleDeg;
}

class _XiaomiCropOverlayPainter extends CustomPainter {
  final Rect cropRectNorm;

  const _XiaomiCropOverlayPainter({required this.cropRectNorm});

  @override
  void paint(Canvas canvas, Size size) {
    final r = Rect.fromLTWH(
      cropRectNorm.left * size.width,
      cropRectNorm.top * size.height,
      cropRectNorm.width * size.width,
      cropRectNorm.height * size.height,
    );
    final outer = Path()..addRect(Offset.zero & size);
    final inner = Path()..addRect(r);
    final mask = Path.combine(PathOperation.difference, outer, inner);
    canvas.drawPath(
      mask,
      Paint()..color = Colors.black.withValues(alpha: 0.58),
    );

    // Subtle border + 3x3 rule-of-thirds grid
    final gridPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.32)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.drawRect(r, gridPaint);
    canvas.drawLine(
      Offset(r.left + r.width / 3, r.top),
      Offset(r.left + r.width / 3, r.bottom),
      gridPaint,
    );
    canvas.drawLine(
      Offset(r.left + r.width * 2 / 3, r.top),
      Offset(r.left + r.width * 2 / 3, r.bottom),
      gridPaint,
    );
    canvas.drawLine(
      Offset(r.left, r.top + r.height / 3),
      Offset(r.right, r.top + r.height / 3),
      gridPaint,
    );
    canvas.drawLine(
      Offset(r.left, r.top + r.height * 2 / 3),
      Offset(r.right, r.top + r.height * 2 / 3),
      gridPaint,
    );

    // Xiaomi-style white L-shaped corner brackets
    final bracketPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.square;
    const len = 18.0;
    // Top-left
    canvas.drawLine(r.topLeft, r.topLeft + const Offset(len, 0), bracketPaint);
    canvas.drawLine(r.topLeft, r.topLeft + const Offset(0, len), bracketPaint);
    // Top-right
    canvas.drawLine(r.topRight, r.topRight + const Offset(-len, 0), bracketPaint);
    canvas.drawLine(r.topRight, r.topRight + const Offset(0, len), bracketPaint);
    // Bottom-left
    canvas.drawLine(r.bottomLeft, r.bottomLeft + const Offset(len, 0), bracketPaint);
    canvas.drawLine(r.bottomLeft, r.bottomLeft + const Offset(0, -len), bracketPaint);
    // Bottom-right
    canvas.drawLine(r.bottomRight, r.bottomRight + const Offset(-len, 0), bracketPaint);
    canvas.drawLine(r.bottomRight, r.bottomRight + const Offset(0, -len), bracketPaint);
  }

  @override
  bool shouldRepaint(covariant _XiaomiCropOverlayPainter oldDelegate) =>
      oldDelegate.cropRectNorm != cropRectNorm;
}

class _EditorCanvasPainter extends CustomPainter {
  final List<_AnnotationItem> items;
  final _AnnotationItem? draft;
  final int? selectedIndex;

  const _EditorCanvasPainter({
    required this.items,
    this.draft,
    this.selectedIndex,
  });

  @override
  void paint(Canvas canvas, Size size) {
    for (int i = 0; i < items.length; i++) {
      _drawItem(canvas, items[i]);
      if (i == selectedIndex) {
        final b = items[i].getBounds();
        canvas.drawRect(
          b,
          Paint()
            ..color = _PhotoEditorScreenState._xiaomiAmber
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.8,
        );
        canvas.drawCircle(
          b.bottomRight,
          7,
          Paint()..color = _PhotoEditorScreenState._xiaomiAmber,
        );
      }
    }
    if (draft != null) {
      _drawItem(canvas, draft!);
    }
  }

  void _drawItem(Canvas canvas, _AnnotationItem item) {
    final paint = Paint()
      ..color = item.color
      ..strokeWidth = item.strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    switch (item.type) {
      case EditorTool.draw:
        if (item.points.length < 2) return;
        final path = Path()..moveTo(item.points.first.dx, item.points.first.dy);
        for (int i = 1; i < item.points.length; i++) {
          path.lineTo(item.points[i].dx, item.points[i].dy);
        }
        canvas.drawPath(path, paint);
        break;
      case EditorTool.arrow:
        if (item.start == null || item.end == null) return;
        final p1 = item.start!;
        final p2 = item.end!;
        canvas.drawLine(p1, p2, paint);
        final angle = math.atan2(p2.dy - p1.dy, p2.dx - p1.dx);
        final headLen = 14.0 + item.strokeWidth;
        const spread = 0.45;
        canvas.drawLine(
          p2,
          Offset(
            p2.dx - headLen * math.cos(angle - spread),
            p2.dy - headLen * math.sin(angle - spread),
          ),
          paint,
        );
        canvas.drawLine(
          p2,
          Offset(
            p2.dx - headLen * math.cos(angle + spread),
            p2.dy - headLen * math.sin(angle + spread),
          ),
          paint,
        );
        break;
      case EditorTool.rect:
        if (item.start == null || item.end == null) return;
        canvas.drawRect(Rect.fromPoints(item.start!, item.end!), paint);
        break;
      case EditorTool.circle:
        if (item.start == null || item.end == null) return;
        canvas.drawOval(Rect.fromPoints(item.start!, item.end!), paint);
        break;
      case EditorTool.text:
        if (item.start == null || item.text == null) return;
        final tp = TextPainter(
          text: TextSpan(
            text: item.text,
            style: TextStyle(
              color: item.color,
              fontSize: (16 + item.strokeWidth) * item.textScale,
              fontWeight: FontWeight.w800,
              shadows: const [
                Shadow(color: Colors.black, blurRadius: 4),
              ],
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        final bgRect = Rect.fromLTWH(
          item.start!.dx - 8,
          item.start!.dy - 5,
          tp.width + 16,
          tp.height + 10,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(bgRect, const Radius.circular(8)),
          Paint()..color = Colors.black.withValues(alpha: 0.65),
        );
        tp.paint(canvas, item.start!);
        break;
      case EditorTool.select:
      case EditorTool.eraser:
        break;
    }
  }

  @override
  bool shouldRepaint(covariant _EditorCanvasPainter oldDelegate) => true;
}
