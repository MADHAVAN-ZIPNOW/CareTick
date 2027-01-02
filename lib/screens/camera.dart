import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';

/// The camera stays open: one tap for every page, then Done. Nothing to adjust
/// between pages; the edges are trimmed later, when the page is read.
class CameraScreen extends StatefulWidget {
  const CameraScreen({super.key});

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen>
    with WidgetsBindingObserver {
  CameraController? _camera;
  final _photos = <String>[];
  bool _busy = false;
  bool _torch = false;
  String _error = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _open();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _camera?.dispose();
    super.dispose();
  }

  /// The camera is given back while the app is in the background.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      final camera = _camera;
      setState(() => _camera = null);
      camera?.dispose();
    } else if (state == AppLifecycleState.resumed && _camera == null) {
      _open();
    }
  }

  Future<void> _open() async {
    try {
      final all = await availableCameras();
      final camera = CameraController(
        all.firstWhere(
          (c) => c.lensDirection == CameraLensDirection.back,
          orElse: () => all.first,
        ),
        ResolutionPreset.veryHigh,
        enableAudio: false,
      );
      await camera.initialize();
      await camera.setFlashMode(_torch ? FlashMode.torch : FlashMode.off);
      if (!mounted) return await camera.dispose();
      setState(() {
        _camera = camera;
        _error = '';
      });
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'The camera did not open. Allow the camera for CareTick in the '
              'phone settings.',
        );
      }
    }
  }

  Future<void> _take() async {
    final camera = _camera;
    if (camera == null || _busy) return;
    setState(() => _busy = true);
    try {
      final photo = await camera.takePicture();
      _photos.add(photo.path);
    } catch (_) {
      // The next tap tries again.
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _light() async {
    _torch = !_torch;
    await _camera?.setFlashMode(_torch ? FlashMode.torch : FlashMode.off);
    if (mounted) setState(() {});
  }

  void _done() => Navigator.of(context).pop(_photos);

  @override
  Widget build(BuildContext context) {
    final camera = _camera;
    return PopScope(
      // Going back keeps the pages already taken.
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _done();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          title: Text('${_photos.length} pages'),
          actions: [
            IconButton(
              tooltip: 'Light',
              onPressed: _light,
              icon: Icon(_torch ? Icons.flash_on : Icons.flash_off),
            ),
          ],
        ),
        body: Center(
          key: const Key('view'),
          child: camera == null
              ? Text(
                  _error,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white),
                )
              // A blink shows that the page was taken.
              : Opacity(opacity: _busy ? 0.4 : 1, child: CameraPreview(camera)),
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 14),
            // A fixed height, or the buttons would take the whole screen and
            // hide the camera view.
            child: SizedBox(
              height: 80,
              child: Row(
                children: [
                  SizedBox(
                    width: 90,
                    height: 72,
                    child: _photos.isEmpty
                        ? null
                        : Align(
                            alignment: Alignment.centerLeft,
                            child: Image.file(
                              File(_photos.last),
                              width: 54,
                              height: 72,
                              fit: BoxFit.cover,
                              cacheWidth: 160,
                            ),
                          ),
                  ),
                  Expanded(
                    child: Center(
                      child: GestureDetector(
                        onTap: _take,
                        child: Semantics(
                          button: true,
                          label: 'Take photo',
                          child: Container(
                            width: 76,
                            height: 76,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: _busy ? Colors.grey : Colors.white,
                              border: Border.all(color: Colors.teal, width: 5),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 90,
                    child: FilledButton(
                      onPressed: _photos.isEmpty ? null : _done,
                      child: const Text('Done'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
