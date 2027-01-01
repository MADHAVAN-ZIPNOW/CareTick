import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Move and zoom a picture inside a circle. Returns the cropped PNG bytes.
class CropScreen extends StatefulWidget {
  const CropScreen({super.key, required this.path});

  final String path;

  @override
  State<CropScreen> createState() => _CropScreenState();
}

class _CropScreenState extends State<CropScreen> {
  final _boundary = GlobalKey();
  final _view = TransformationController();
  Size? _picture;
  double? _side;
  bool _failed = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _measure();
  }

  Future<void> _measure() async {
    try {
      final image = await decodeImageFromList(
        await File(widget.path).readAsBytes(),
      );
      final size = Size(image.width.toDouble(), image.height.toDouble());
      image.dispose();
      if (mounted) setState(() => _picture = size);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    _view.dispose();
    super.dispose();
  }

  Future<void> _use() async {
    setState(() => _saving = true);
    final navigator = Navigator.of(context);
    final boundary =
        _boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 600 / _side!);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    navigator.pop(data!.buffer.asUint8List());
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(
      backgroundColor: Colors.black,
      foregroundColor: Colors.white,
      title: const Text('Crop photo'),
    ),
    body: SafeArea(
      child: Column(
        children: [
          Expanded(child: _failed ? _message() : _cropArea()),
          const Text(
            'Drag to move. Pinch to zoom.',
            style: TextStyle(color: Colors.white70),
          ),
          Padding(
            padding: const EdgeInsets.all(20),
            child: FilledButton(
              onPressed: _picture == null || _saving ? null : _use,
              child: const Text('Use photo'),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _message() => const Center(
    child: Text(
      'This photo cannot be opened.',
      style: TextStyle(color: Colors.white),
    ),
  );

  Widget _cropArea() {
    final picture = _picture;
    if (picture == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return LayoutBuilder(
      builder: (context, box) {
        final side = (box.biggest.shortestSide - 32).clamp(1.0, 600.0);
        // The picture always covers the square, starting from its middle.
        final scale = side / picture.shortestSide;
        final width = picture.width * scale, height = picture.height * scale;
        if (_side != side) {
          _side = side;
          _view.value = Matrix4.translationValues(
            (side - width) / 2,
            (side - height) / 2,
            0,
          );
        }
        return Center(
          child: SizedBox.square(
            dimension: side,
            child: Stack(
              fit: StackFit.expand,
              children: [
                RepaintBoundary(
                  key: _boundary,
                  child: ClipRect(
                    child: InteractiveViewer(
                      transformationController: _view,
                      constrained: false,
                      minScale: 1,
                      maxScale: 5,
                      child: SizedBox(
                        width: width,
                        height: height,
                        child: Image.file(File(widget.path), fit: BoxFit.fill),
                      ),
                    ),
                  ),
                ),
                const IgnorePointer(child: CustomPaint(painter: _CircleMask())),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Dims the corners that the round profile picture will not show.
class _CircleMask extends CustomPainter {
  const _CircleMask();

  @override
  void paint(Canvas canvas, Size size) {
    final square = Offset.zero & size;
    canvas.drawPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(square)
        ..addOval(square),
      Paint()..color = const Color(0x99000000),
    );
    canvas.drawOval(
      square,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
