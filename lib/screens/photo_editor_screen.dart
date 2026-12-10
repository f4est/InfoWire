import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';

enum EditorTool {
  panZoom,
  draw,
  arrow,
  rect,
  circle,
  text,
  crop,
}

class _AnnotationItem {
  final EditorTool type;
  final Color color;
  final double strokeWidth;
  final List<Offset> points;
  final Offset? start;
  final Offset? end;
  final String? text;

  const _AnnotationItem({
    required this.type,
    required this.color,
    required this.strokeWidth,
    this.points = const [],
    this.start,
    this.end,
    this.text,
  });
}

/// Pure-Flutter photo editor supporting zoom/pan, rotate, crop, freehand draw,
/// arrows, rectangles, circles, and text labels before uploading.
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

  // Normalized (0..1) crop rectangle
  Rect _cropNorm = const Rect.fromLTWH(0.08, 0.08, 0.84, 0.84);
  Offset? _cropDragStart;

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

  Future<void> _onPanStart(DragStartDetails details, Size boxSize) async {
    final pos = details.localPosition;
    if (_tool == EditorTool.crop) {
      _cropDragStart = Offset(
        (pos.dx / boxSize.width).clamp(0.0, 1.0),
        (pos.dy / boxSize.height).clamp(0.0, 1.0),
      );
      return;
    }
    if (_tool == EditorTool.draw) {
      setState(() {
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
    if (_tool == EditorTool.crop && _cropDragStart != null) {
      final cur = Offset(
        (pos.dx / boxSize.width).clamp(0.0, 1.0),
        (pos.dy / boxSize.height).clamp(0.0, 1.0),
      );
      final rect = Rect.fromPoints(_cropDragStart!, cur);
      if (rect.width > 0.05 && rect.height > 0.05) {
        setState(() => _cropNorm = rect);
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
      _cropDragStart = null;
      return;
    }
    if (_draftItem != null) {
      setState(() {
        _items.add(_draftItem!);
        _draftItem = null;
      });
    }
  }

  Future<void> _addTextAt(Offset pos) async {
    final ctrl = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Добавить подпись'),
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
            child: const Text('Добавить'),
          ),
        ],
      ),
    );
    ctrl.dispose();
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
      });
    }
  }

  Future<void> _applyCrop() async {
    setState(() => _isSaving = true);
    try {
      final boundary = _repaintKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary == null) return;
      final fullImage = await boundary.toImage(pixelRatio: 2.5);
      final w = fullImage.width.toDouble();
      final h = fullImage.height.toDouble();
      final srcRect = Rect.fromLTWH(
        _cropNorm.left * w,
        _cropNorm.top * h,
        _cropNorm.width * w,
        _cropNorm.height * h,
      );

      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawImageRect(
        fullImage,
        srcRect,
        Rect.fromLTWH(0, 0, srcRect.width, srcRect.height),
        Paint(),
      );
      final cropped = await recorder
          .endRecording()
          .toImage(srcRect.width.round(), srcRect.height.round());
      final byteData =
          await cropped.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) return;

      final dir = await getTemporaryDirectory();
      final outFile = File(
        '${dir.path}/cropped_${DateTime.now().millisecondsSinceEpoch}.png',
      );
      await outFile.writeAsBytes(byteData.buffer.asUint8List());
      setState(() {
        _workingFile = outFile;
        _items.clear();
        _quarterTurns = 0;
        _cropNorm = const Rect.fromLTWH(0.08, 0.08, 0.84, 0.84);
        _tool = EditorTool.arrow;
      });
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _finishAndExport() async {
    if (_items.isEmpty && _quarterTurns == 0 && _workingFile == widget.sourceFile) {
      Navigator.pop(context, _workingFile);
      return;
    }
    setState(() => _isSaving = true);
    try {
      _zoomCtrl.value = Matrix4.identity();
      await Future<void>.delayed(const Duration(milliseconds: 30));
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
      await outFile.writeAsBytes(byteData.buffer.asUint8List());
      if (mounted) Navigator.pop(context, outFile);
    } catch (_) {
      if (mounted) Navigator.pop(context, _workingFile);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final canPanZoom = _tool == EditorTool.panZoom;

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
            onPressed: () => setState(() => _quarterTurns = (_quarterTurns + 1) % 4),
          ),
          IconButton(
            tooltip: 'Отменить',
            icon: const Icon(Icons.undo_rounded),
            onPressed: _items.isEmpty
                ? null
                : () => setState(() => _items.removeLast()),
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
                    return RepaintBoundary(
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
                                  onTapUp: _tool == EditorTool.text
                                      ? (d) => _addTextAt(d.localPosition)
                                      : null,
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
                                      cropRectNorm: _tool == EditorTool.crop
                                          ? _cropNorm
                                          : null,
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
          if (_tool == EditorTool.crop)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Выделите область пальцем на фото',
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
                if (_tool != EditorTool.panZoom && _tool != EditorTool.crop)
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

class _EditorCanvasPainter extends CustomPainter {
  final List<_AnnotationItem> items;
  final _AnnotationItem? draft;
  final Rect? cropRectNorm;

  const _EditorCanvasPainter({
    required this.items,
    this.draft,
    this.cropRectNorm,
  });

  @override
  void paint(Canvas canvas, Size size) {
    for (final item in items) {
      _drawItem(canvas, item);
    }
    if (draft != null) {
      _drawItem(canvas, draft!);
    }
    if (cropRectNorm != null) {
      final r = Rect.fromLTWH(
        cropRectNorm!.left * size.width,
        cropRectNorm!.top * size.height,
        cropRectNorm!.width * size.width,
        cropRectNorm!.height * size.height,
      );
      final outer = Path()..addRect(Offset.zero & size);
      final inner = Path()..addRect(r);
      final mask = Path.combine(PathOperation.difference, outer, inner);
      canvas.drawPath(
        mask,
        Paint()..color = Colors.black.withValues(alpha: 0.55),
      );
      canvas.drawRect(
        r,
        Paint()
          ..color = Colors.cyanAccent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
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
              fontSize: 15 + item.strokeWidth,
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
      case EditorTool.panZoom:
      case EditorTool.crop:
        break;
    }
  }

  @override
  bool shouldRepaint(covariant _EditorCanvasPainter oldDelegate) => true;
}
