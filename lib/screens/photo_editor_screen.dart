import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';

enum EditorTool {
  select,
  panZoom,
  draw,
  arrow,
  rect,
  circle,
  text,
  crop,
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
              fontSize: (15 + strokeWidth) * textScale,
              fontWeight: FontWeight.w800,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        return Rect.fromLTWH(
          start!.dx - 6,
          start!.dy - 4,
          tp.width + 12,
          tp.height + 8,
        );
      case EditorTool.select:
      case EditorTool.panZoom:
      case EditorTool.crop:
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

  _AnnotationItem copyWith({
    Color? color,
    double? strokeWidth,
    String? text,
  }) {
    return _AnnotationItem(
      type: type,
      color: color ?? this.color,
      strokeWidth: strokeWidth ?? this.strokeWidth,
      points: points,
      start: start,
      end: end,
      text: text ?? this.text,
      textScale: textScale,
    );
  }
}

/// Photo editor with selectable/movable/scalable objects, zoom/pan, rotate,
/// interactive corner-handle crop, freehand draw, arrows, shapes, and text.
class PhotoEditorScreen extends StatefulWidget {
  final File sourceFile;

  const PhotoEditorScreen({super.key, required this.sourceFile});

  @override
  State<PhotoEditorScreen> createState() => _PhotoEditorScreenState();
}

class _PhotoEditorScreenState extends State<PhotoEditorScreen> {
  final GlobalKey _repaintKey = GlobalKey();
  final TransformationController _zoomCtrl = TransformationController();

  late File _workingFile;
  EditorTool _tool = EditorTool.arrow;
  Color _activeColor = Colors.redAccent;
  double _strokeWidth = 4.5;
  int _quarterTurns = 0;
  bool _isSaving = false;

  final List<_AnnotationItem> _items = [];
  _AnnotationItem? _draftItem;
  int? _selectedIndex;

  // Select/drag/resize state
  bool _isResizingSelected = false;
  Offset? _lastDragPos;

  // Normalized (0..1) crop rectangle
  Rect _cropNorm = const Rect.fromLTWH(0.08, 0.08, 0.84, 0.84);
  _CropDragMode _cropDragMode = _CropDragMode.none;
  Offset? _cropDragStartNorm;
  Rect? _cropStartRect;

  static const _palette = [
    Colors.redAccent,
    Colors.amber,
    Colors.greenAccent,
    Colors.cyanAccent,
    Colors.white,
    Colors.black,
  ];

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

  int? _hitTestItem(Offset pos) {
    for (int i = _items.length - 1; i >= 0; i--) {
      final bounds = _items[i].getBounds().inflate(10);
      if (bounds.contains(pos)) return i;
    }
    return null;
  }

  bool _isOnResizeHandle(Offset pos, Rect bounds) {
    final handle = bounds.bottomRight;
    return (pos - handle).distance <= 22;
  }

  _CropDragMode _detectCropMode(Offset normPos) {
    const handleHit = 0.07;
    if ((normPos - _cropNorm.topLeft).distance <= handleHit) {
      return _CropDragMode.topLeft;
    }
    if ((normPos - _cropNorm.topRight).distance <= handleHit) {
      return _CropDragMode.topRight;
    }
    if ((normPos - _cropNorm.bottomLeft).distance <= handleHit) {
      return _CropDragMode.bottomLeft;
    }
    if ((normPos - _cropNorm.bottomRight).distance <= handleHit) {
      return _CropDragMode.bottomRight;
    }
    if (_cropNorm.contains(normPos)) {
      return _CropDragMode.move;
    }
    return _CropDragMode.newRect;
  }

  Future<void> _onTapUp(TapUpDetails details) async {
    final pos = details.localPosition;
    if (_tool == EditorTool.text) {
      await _addTextAt(pos);
      return;
    }
    final hit = _hitTestItem(pos);
    if (_tool == EditorTool.select) {
      setState(() => _selectedIndex = hit);
    }
  }

  void _onPanStart(DragStartDetails details, Size boxSize) {
    final pos = details.localPosition;

    if (_tool == EditorTool.crop) {
      final norm = Offset(
        (pos.dx / boxSize.width).clamp(0.0, 1.0),
        (pos.dy / boxSize.height).clamp(0.0, 1.0),
      );
      _cropDragMode = _detectCropMode(norm);
      _cropDragStartNorm = norm;
      _cropStartRect = _cropNorm;
      return;
    }

    if (_tool == EditorTool.select) {
      if (_selectedIndex != null && _selectedIndex! < _items.length) {
        final bounds = _items[_selectedIndex!].getBounds();
        if (_isOnResizeHandle(pos, bounds)) {
          _isResizingSelected = true;
          _lastDragPos = pos;
          return;
        }
      }
      final hit = _hitTestItem(pos);
      setState(() => _selectedIndex = hit);
      if (hit != null) {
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
    final pos = details.localPosition;

    if (_tool == EditorTool.crop && _cropDragStartNorm != null) {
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
          final newLeft = (base.left + d.dx).clamp(0.0, 1.0 - base.width);
          final newTop = (base.top + d.dy).clamp(0.0, 1.0 - base.height);
          next = Rect.fromLTWH(newLeft, newTop, base.width, base.height);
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
          if (r.width > minSize && r.height > minSize) {
            next = r;
          }
          break;
        case _CropDragMode.none:
          break;
      }
      setState(() => _cropNorm = next);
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
        final bounds = item.getBounds();
        final center = bounds.center;
        final prevDist = (pos - delta - center).distance.clamp(12.0, 2000.0);
        final curDist = (pos - center).distance.clamp(12.0, 2000.0);
        final factor = (curDist / prevDist).clamp(0.85, 1.15);
        setState(() {
          _items[_selectedIndex!] = item.scaleAroundCenter(factor);
        });
      } else {
        setState(() {
          _items[_selectedIndex!] = item.translate(delta);
        });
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
    if (_tool == EditorTool.crop) {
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
        title: Text(initial.isEmpty ? 'Добавить подпись' : 'Изменить подпись'),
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
            child: const Text('Сохранить'),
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

  Future<bool> _applyCrop() async {
    setState(() => _isSaving = true);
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
        '${dir.path}/cropped_${DateTime.now().millisecondsSinceEpoch}.png',
      );
      await outFile.writeAsBytes(byteData.buffer.asUint8List(), flush: true);
      if (mounted) {
        setState(() {
          _workingFile = outFile;
          _items.clear();
          _selectedIndex = null;
          _quarterTurns = 0;
          _cropNorm = const Rect.fromLTWH(0.08, 0.08, 0.84, 0.84);
          _tool = EditorTool.select;
        });
      }
      return true;
    } catch (_) {
      return false;
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _finishAndExport() async {
    if (_tool == EditorTool.crop) {
      final croppedOk = await _applyCrop();
      if (croppedOk && mounted) {
        Navigator.pop(context, _workingFile);
        return;
      }
    }

    if (_items.isEmpty &&
        _quarterTurns == 0 &&
        _workingFile.path == widget.sourceFile.path) {
      if (mounted) Navigator.pop(context, _workingFile);
      return;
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
    setState(() {
      _items[_selectedIndex!] =
          _items[_selectedIndex!].scaleAroundCenter(factor);
    });
  }

  void _deleteSelected() {
    if (_selectedIndex == null || _selectedIndex! >= _items.length) return;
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
      setState(() {
        _items[_selectedIndex!] = item.copyWith(text: next);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final canPanZoom = _tool == EditorTool.panZoom;
    final selectedItem =
        (_selectedIndex != null && _selectedIndex! < _items.length)
            ? _items[_selectedIndex!]
            : null;

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Редактор фото'),
        actions: [
          IconButton(
            tooltip: 'Повернуть 90°',
            icon: const Icon(Icons.rotate_right_rounded),
            onPressed: () =>
                setState(() => _quarterTurns = (_quarterTurns + 1) % 4),
          ),
          IconButton(
            tooltip: 'Отменить',
            icon: const Icon(Icons.undo_rounded),
            onPressed: _items.isEmpty
                ? null
                : () => setState(() {
                      _items.removeLast();
                      _selectedIndex = null;
                    }),
          ),
          TextButton(
            onPressed: _isSaving ? null : _finishAndExport,
            child: _isSaving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text(
                    'Готово',
                    style: TextStyle(
                      color: Colors.cyanAccent,
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                  ),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: Center(
              child: InteractiveViewer(
                transformationController: _zoomCtrl,
                panEnabled: canPanZoom,
                scaleEnabled: canPanZoom,
                minScale: 1.0,
                maxScale: 5.0,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    return Stack(
                      alignment: Alignment.center,
                      children: [
                        RepaintBoundary(
                          key: _repaintKey,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              RotatedBox(
                                quarterTurns: _quarterTurns,
                                child: Image.file(
                                  _workingFile,
                                  key: ValueKey(_workingFile.path),
                                  fit: BoxFit.contain,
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
                                      onTapUp: canPanZoom ||
                                              _tool == EditorTool.crop
                                          ? null
                                          : _onTapUp,
                                      onPanStart: canPanZoom
                                          ? null
                                          : (d) => _onPanStart(d, boxSize),
                                      onPanUpdate: canPanZoom
                                          ? null
                                          : (d) => _onPanUpdate(d, boxSize),
                                      onPanEnd: canPanZoom ? null : _onPanEnd,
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
                        if (_tool == EditorTool.crop)
                          Positioned.fill(
                            child: IgnorePointer(
                              child: CustomPaint(
                                painter: _CropOverlayPainter(
                                  cropRectNorm: _cropNorm,
                                ),
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
          if (selectedItem != null && _tool != EditorTool.crop)
            Container(
              color: const Color(0xFF0F172A),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                children: [
                  const Text(
                    'Объект:',
                    style: TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                  const SizedBox(width: 6),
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
                          color: Colors.cyanAccent, size: 20),
                      onPressed: _editSelectedText,
                    ),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: _deleteSelected,
                    icon: const Icon(Icons.delete_outline,
                        color: Colors.redAccent, size: 18),
                    label: const Text(
                      'Удалить',
                      style: TextStyle(color: Colors.redAccent),
                    ),
                  ),
                ],
              ),
            ),
          if (_tool == EditorTool.crop)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Тяните углы или рамку для обрезки',
                      style: TextStyle(color: Colors.white70, fontSize: 12.5),
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: _isSaving ? null : _applyCrop,
                    icon: const Icon(Icons.check, size: 18),
                    label: const Text('Обрезать'),
                  ),
                ],
              ),
            ),
          Container(
            color: const Color(0xFF111827),
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_tool != EditorTool.panZoom &&
                    _tool != EditorTool.crop &&
                    _tool != EditorTool.select)
                  Row(
                    children: [
                      for (final c in _palette)
                        GestureDetector(
                          onTap: () => setState(() => _activeColor = c),
                          child: Container(
                            width: 24,
                            height: 24,
                            margin: const EdgeInsets.symmetric(horizontal: 4),
                            decoration: BoxDecoration(
                              color: c,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: _activeColor == c
                                    ? Colors.cyanAccent
                                    : Colors.white24,
                                width: _activeColor == c ? 2.5 : 1,
                              ),
                            ),
                          ),
                        ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Slider(
                          value: _strokeWidth,
                          min: 2,
                          max: 12,
                          onChanged: (v) => setState(() => _strokeWidth = v),
                        ),
                      ),
                    ],
                  ),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _ToolChip(
                        icon: Icons.open_with_rounded,
                        label: 'Объекты',
                        selected: _tool == EditorTool.select,
                        onTap: () => setState(() => _tool = EditorTool.select),
                      ),
                      _ToolChip(
                        icon: Icons.pinch_outlined,
                        label: 'Зум',
                        selected: _tool == EditorTool.panZoom,
                        onTap: () => setState(() => _tool = EditorTool.panZoom),
                      ),
                      _ToolChip(
                        icon: Icons.north_east_rounded,
                        label: 'Стрелка',
                        selected: _tool == EditorTool.arrow,
                        onTap: () => setState(() => _tool = EditorTool.arrow),
                      ),
                      _ToolChip(
                        icon: Icons.brush_outlined,
                        label: 'Рисовать',
                        selected: _tool == EditorTool.draw,
                        onTap: () => setState(() => _tool = EditorTool.draw),
                      ),
                      _ToolChip(
                        icon: Icons.crop_square_rounded,
                        label: 'Рамка',
                        selected: _tool == EditorTool.rect,
                        onTap: () => setState(() => _tool = EditorTool.rect),
                      ),
                      _ToolChip(
                        icon: Icons.circle_outlined,
                        label: 'Круг',
                        selected: _tool == EditorTool.circle,
                        onTap: () => setState(() => _tool = EditorTool.circle),
                      ),
                      _ToolChip(
                        icon: Icons.text_fields_rounded,
                        label: 'Текст',
                        selected: _tool == EditorTool.text,
                        onTap: () => setState(() => _tool = EditorTool.text),
                      ),
                      _ToolChip(
                        icon: Icons.crop_rounded,
                        label: 'Обрезка',
                        selected: _tool == EditorTool.crop,
                        onTap: () => setState(() => _tool = EditorTool.crop),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ToolChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _ToolChip({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ChoiceChip(
        avatar: Icon(
          icon,
          size: 16,
          color: selected ? Colors.black : Colors.white70,
        ),
        label: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            color: selected ? Colors.black : Colors.white,
            fontWeight: FontWeight.w600,
          ),
        ),
        selected: selected,
        selectedColor: Colors.cyanAccent,
        backgroundColor: const Color(0xFF1F2937),
        onSelected: (_) => onTap(),
      ),
    );
  }
}

class _CropOverlayPainter extends CustomPainter {
  final Rect cropRectNorm;

  const _CropOverlayPainter({required this.cropRectNorm});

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
    canvas.drawRect(
      r,
      Paint()
        ..color = Colors.cyanAccent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    final handlePaint = Paint()..color = Colors.cyanAccent;
    for (final pt in [r.topLeft, r.topRight, r.bottomLeft, r.bottomRight]) {
      canvas.drawCircle(pt, 7, handlePaint);
    }
  }

  @override
  bool shouldRepaint(covariant _CropOverlayPainter oldDelegate) =>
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
            ..color = Colors.cyanAccent
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6,
        );
        canvas.drawCircle(
          b.bottomRight,
          7,
          Paint()..color = Colors.cyanAccent,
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
        final a1 = Offset(
          p2.dx - headLen * math.cos(angle - spread),
          p2.dy - headLen * math.sin(angle - spread),
        );
        final a2 = Offset(
          p2.dx - headLen * math.cos(angle + spread),
          p2.dy - headLen * math.sin(angle + spread),
        );
        canvas.drawLine(p2, a1, paint);
        canvas.drawLine(p2, a2, paint);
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
              fontSize: (15 + item.strokeWidth) * item.textScale,
              fontWeight: FontWeight.w800,
              shadows: const [
                Shadow(color: Colors.black, blurRadius: 4),
              ],
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        final bgRect = Rect.fromLTWH(
          item.start!.dx - 6,
          item.start!.dy - 4,
          tp.width + 12,
          tp.height + 8,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(bgRect, const Radius.circular(8)),
          Paint()..color = Colors.black.withValues(alpha: 0.65),
        );
        tp.paint(canvas, item.start!);
        break;
      case EditorTool.select:
      case EditorTool.panZoom:
      case EditorTool.crop:
        break;
    }
  }

  @override
  bool shouldRepaint(covariant _EditorCanvasPainter oldDelegate) => true;
}
