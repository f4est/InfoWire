import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';

enum _EditorTab { crop, markup }

enum EditorTool {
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

enum _ObjectDragMode {
  none,
  move,
  resizeCorner,
  arrowStart,
  arrowEnd,
}

class _AnnotationItem {
  final EditorTool type;
  final Color color;
  final Color? backgroundColor;
  final double strokeWidth;
  final List<Offset> points;
  final Offset? start;
  final Offset? end;
  final String? text;
  final double textScale;

  const _AnnotationItem({
    required this.type,
    required this.color,
    this.backgroundColor,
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
        return Rect.fromPoints(start!, end!).inflate(12);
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
      case EditorTool.eraser:
        return Rect.zero;
    }
  }

  bool hitTest(Offset pos) {
    if (type == EditorTool.arrow && start != null && end != null) {
      // Distance from point to segment
      final a = start!;
      final b = end!;
      final ab = b - a;
      final lenSq = ab.dx * ab.dx + ab.dy * ab.dy;
      if (lenSq < 1) return (pos - a).distance <= 20;
      final t = (((pos.dx - a.dx) * ab.dx + (pos.dy - a.dy) * ab.dy) / lenSq)
          .clamp(0.0, 1.0);
      final proj = Offset(a.dx + t * ab.dx, a.dy + t * ab.dy);
      return (pos - proj).distance <= 20;
    }
    return getBounds().inflate(12).contains(pos);
  }

  _AnnotationItem translate(Offset delta) {
    return _AnnotationItem(
      type: type,
      color: color,
      backgroundColor: backgroundColor,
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
        backgroundColor: backgroundColor,
        strokeWidth: strokeWidth,
        start: start,
        text: text,
        textScale: (textScale * factor).clamp(0.5, 4.0),
      );
    }
    return _AnnotationItem(
      type: type,
      color: color,
      backgroundColor: backgroundColor,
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
    Color? backgroundColor,
    bool clearBackground = false,
    Offset? start,
    Offset? end,
    String? text,
  }) {
    return _AnnotationItem(
      type: type,
      color: color ?? this.color,
      backgroundColor:
          clearBackground ? null : (backgroundColor ?? this.backgroundColor),
      strokeWidth: strokeWidth,
      points: points,
      start: start ?? this.start,
      end: end ?? this.end,
      text: text ?? this.text,
      textScale: textScale,
    );
  }
}

/// Xiaomi-inspired photo editor with always-on direct object manipulation
/// (drag, resize, rotate arrows by endpoints, edit text & background color),
/// undo/redo, and L-bracket crop + angle ruler.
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
  Color? _activeTextBg = const Color(0xA6000000);
  double _strokeWidth = 4.5;
  bool _panZoomMode = false;
  bool _isSaving = false;

  // Transform state (crop tab)
  int _quarterTurns = 0;
  bool _flipHorizontal = false;
  double _fineAngleDeg = 0.0;
  double? _aspectRatio;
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
  _ObjectDragMode _objDragMode = _ObjectDragMode.none;
  Offset? _lastDragPos;

  static const _palette = [
    Color(0xFFEF4444), // red
    Color(0xFFFBBF24), // amber
    Color(0xFF22C55E), // green
    Color(0xFF38BDF8), // cyan
    Colors.white,
    Colors.black,
  ];

  static const List<Color?> _bgPalette = [
    null, // transparent
    Color(0xA6000000), // dark translucent
    Color(0xE6FFFFFF), // white
    Color(0xD9EF4444), // red
    Color(0xD9FBBF24), // amber
    Color(0xD92563EB), // blue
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
      if (_items[i].hitTest(pos)) return i;
    }
    return null;
  }

  _ObjectDragMode _detectSelectedHandle(Offset pos, _AnnotationItem item) {
    if (item.type == EditorTool.arrow &&
        item.start != null &&
        item.end != null) {
      if ((pos - item.end!).distance <= 24) return _ObjectDragMode.arrowEnd;
      if ((pos - item.start!).distance <= 24) return _ObjectDragMode.arrowStart;
    } else {
      final bounds = item.getBounds();
      if ((pos - bounds.bottomRight).distance <= 24) {
        return _ObjectDragMode.resizeCorner;
      }
    }
    if (item.hitTest(pos)) return _ObjectDragMode.move;
    return _ObjectDragMode.none;
  }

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

    // Always allow tapping an existing object to select it (regardless of active tool)
    final hit = _hitTestItem(pos);
    if (hit != null) {
      setState(() => _selectedIndex = hit);
      return;
    }

    if (_selectedIndex != null) {
      setState(() => _selectedIndex = null);
      return;
    }

    if (_tool == EditorTool.text) {
      await _addTextAt(pos);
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

    // 1) Check selected item handles or body first
    if (_selectedIndex != null && _selectedIndex! < _items.length) {
      final mode = _detectSelectedHandle(pos, _items[_selectedIndex!]);
      if (mode != _ObjectDragMode.none) {
        _pushUndo();
        _objDragMode = mode;
        _lastDragPos = pos;
        return;
      }
    }

    // 2) Check if user started dragging directly on any existing object
    final hit = _hitTestItem(pos);
    if (hit != null) {
      _pushUndo();
      setState(() => _selectedIndex = hit);
      _objDragMode = _detectSelectedHandle(pos, _items[hit]);
      if (_objDragMode == _ObjectDragMode.none) {
        _objDragMode = _ObjectDragMode.move;
      }
      _lastDragPos = pos;
      return;
    }

    // 3) Otherwise draw new object on empty space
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

    if (_objDragMode != _ObjectDragMode.none &&
        _selectedIndex != null &&
        _selectedIndex! < _items.length &&
        _lastDragPos != null) {
      final delta = pos - _lastDragPos!;
      _lastDragPos = pos;
      final item = _items[_selectedIndex!];
      setState(() {
        switch (_objDragMode) {
          case _ObjectDragMode.move:
            _items[_selectedIndex!] = item.translate(delta);
            break;
          case _ObjectDragMode.arrowStart:
            _items[_selectedIndex!] = item.copyWith(start: pos);
            break;
          case _ObjectDragMode.arrowEnd:
            _items[_selectedIndex!] = item.copyWith(end: pos);
            break;
          case _ObjectDragMode.resizeCorner:
            final center = item.getBounds().center;
            final prevDist = (pos - delta - center).distance.clamp(12.0, 2000.0);
            final curDist = (pos - center).distance.clamp(12.0, 2000.0);
            final factor = (curDist / prevDist).clamp(0.85, 1.15);
            _items[_selectedIndex!] = item.scaleAroundCenter(factor);
            break;
          case _ObjectDragMode.none:
            break;
        }
      });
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
    if (_objDragMode != _ObjectDragMode.none) {
      _objDragMode = _ObjectDragMode.none;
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

  Future<({String text, Color color, Color? bg})?> _promptTextDialog({
    String initial = '',
    Color? initialColor,
    Color? initialBg,
  }) async {
    final ctrl = TextEditingController(text: initial);
    Color textColor = initialColor ?? _activeColor;
    Color? bgColor = initialBg ?? _activeTextBg;

    final res = await showDialog<({String text, Color color, Color? bg})>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(initial.isEmpty ? 'Добавить текст' : 'Редактировать текст'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: ctrl,
                autofocus: true,
                decoration: const InputDecoration(
                  hintText: 'Например: CAN-H, +12V, Пин 4',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              const Text('Цвет текста:', style: TextStyle(fontSize: 12.5)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                children: _palette.map((c) {
                  final sel = textColor.toARGB32() == c.toARGB32();
                  return GestureDetector(
                    onTap: () => setLocal(() => textColor = c),
                    child: Container(
                      width: 26,
                      height: 26,
                      decoration: BoxDecoration(
                        color: c,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: sel ? _xiaomiAmber : Colors.grey,
                          width: sel ? 3 : 1,
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
              const Text('Фон текста:', style: TextStyle(fontSize: 12.5)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                children: _bgPalette.map((bg) {
                  final sel = bgColor?.toARGB32() == bg?.toARGB32();
                  return GestureDetector(
                    onTap: () => setLocal(() => bgColor = bg),
                    child: Container(
                      width: 26,
                      height: 26,
                      decoration: BoxDecoration(
                        color: bg ?? Colors.transparent,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: sel ? _xiaomiAmber : Colors.grey,
                          width: sel ? 3 : 1,
                        ),
                      ),
                      child: bg == null
                          ? const Icon(Icons.block, size: 15, color: Colors.grey)
                          : null,
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: () {
                final txt = ctrl.text.trim();
                if (txt.isEmpty) {
                  Navigator.pop(ctx);
                } else {
                  Navigator.pop(ctx, (text: txt, color: textColor, bg: bgColor));
                }
              },
              child: const Text('Готово'),
            ),
          ],
        ),
      ),
    );
    ctrl.dispose();
    return res;
  }

  Future<void> _addTextAt(Offset pos) async {
    final res = await _promptTextDialog();
    if (res != null) {
      _pushUndo();
      setState(() {
        _activeColor = res.color;
        _activeTextBg = res.bg;
        _items.add(
          _AnnotationItem(
            type: EditorTool.text,
            color: res.color,
            backgroundColor: res.bg,
            strokeWidth: _strokeWidth,
            start: pos,
            text: res.text,
          ),
        );
        _selectedIndex = _items.length - 1;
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
    if (_hasCropOrTransform) {
      final ok = await _bakeCropAndTransform();
      if (ok && _items.isEmpty && mounted) {
        Navigator.pop(context, _workingFile);
        return;
      }
    }

    if (!_hasChanges) {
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
    _pushUndo();
    setState(() {
      _items[_selectedIndex!] =
          _items[_selectedIndex!].scaleAroundCenter(factor);
    });
  }

  void _updateSelectedColor(Color color) {
    if (_selectedIndex == null || _selectedIndex! >= _items.length) return;
    _pushUndo();
    setState(() {
      _items[_selectedIndex!] = _items[_selectedIndex!].copyWith(color: color);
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
    final res = await _promptTextDialog(
      initial: item.text ?? '',
      initialColor: item.color,
      initialBg: item.backgroundColor,
    );
    if (res != null) {
      _pushUndo();
      setState(() {
        _items[_selectedIndex!] = item.copyWith(
          text: res.text,
          color: res.color,
          backgroundColor: res.bg,
          clearBackground: res.bg == null,
        );
      });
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
            // Xiaomi-style minimal top bar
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
                        tooltip: 'Текст, цвет и фон',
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

            if (_tab == _EditorTab.crop) _buildCropPanel() else _buildMarkupPanel(selectedItem),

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

  Widget _buildMarkupPanel(_AnnotationItem? selectedItem) {
    final currentColor = selectedItem?.color ?? _activeColor;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_tool != EditorTool.eraser)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
            child: Row(
              children: [
                for (final c in _palette)
                  GestureDetector(
                    onTap: () {
                      setState(() => _activeColor = c);
                      if (selectedItem != null) _updateSelectedColor(c);
                    },
                    child: Container(
                      width: 24,
                      height: 24,
                      margin: const EdgeInsets.only(right: 8),
                      decoration: BoxDecoration(
                        color: c,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: currentColor.toARGB32() == c.toARGB32()
                              ? _xiaomiAmber
                              : Colors.white24,
                          width: currentColor.toARGB32() == c.toARGB32()
                              ? 2.5
                              : 1,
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
        // Floating Xiaomi-style rounded dock (without separate Move button; move/resize is always active!)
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
        margin: const EdgeInsets.symmetric(horizontal: 6),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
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
              size: 22,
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

    final bracketPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.square;
    const len = 18.0;
    canvas.drawLine(r.topLeft, r.topLeft + const Offset(len, 0), bracketPaint);
    canvas.drawLine(r.topLeft, r.topLeft + const Offset(0, len), bracketPaint);
    canvas.drawLine(r.topRight, r.topRight + const Offset(-len, 0), bracketPaint);
    canvas.drawLine(r.topRight, r.topRight + const Offset(0, len), bracketPaint);
    canvas.drawLine(r.bottomLeft, r.bottomLeft + const Offset(len, 0), bracketPaint);
    canvas.drawLine(r.bottomLeft, r.bottomLeft + const Offset(0, -len), bracketPaint);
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
      final item = items[i];
      _drawItem(canvas, item);
      if (i == selectedIndex) {
        if (item.type == EditorTool.arrow &&
            item.start != null &&
            item.end != null) {
          final handlePaint = Paint()..color = _PhotoEditorScreenState._xiaomiAmber;
          final borderPaint = Paint()
            ..color = Colors.black
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2;
          for (final pt in [item.start!, item.end!]) {
            canvas.drawCircle(pt, 8, handlePaint);
            canvas.drawCircle(pt, 8, borderPaint);
          }
        } else {
          final b = item.getBounds();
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
              shadows: item.backgroundColor == null
                  ? const [Shadow(color: Colors.black, blurRadius: 5)]
                  : null,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        if (item.backgroundColor != null) {
          final bgRect = Rect.fromLTWH(
            item.start!.dx - 8,
            item.start!.dy - 5,
            tp.width + 16,
            tp.height + 10,
          );
          canvas.drawRRect(
            RRect.fromRectAndRadius(bgRect, const Radius.circular(8)),
            Paint()..color = item.backgroundColor!,
          );
        }
        tp.paint(canvas, item.start!);
        break;
      case EditorTool.eraser:
        break;
    }
  }

  @override
  bool shouldRepaint(covariant _EditorCanvasPainter oldDelegate) => true;
}
