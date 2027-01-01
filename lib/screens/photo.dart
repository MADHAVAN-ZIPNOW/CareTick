import 'dart:io';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

/// A chart photo full screen, with zoom and share.
class PhotoScreen extends StatelessWidget {
  const PhotoScreen({
    super.key,
    required this.path,
    this.title = 'Chart photo',
  });

  final String path;
  final String title;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(title),
      actions: [
        IconButton(
          tooltip: 'Share photo',
          icon: const Icon(Icons.share_outlined),
          onPressed: () =>
              SharePlus.instance.share(ShareParams(files: [XFile(path)])),
        ),
      ],
    ),
    body: InteractiveViewer(
      maxScale: 6,
      child: Center(child: Image.file(File(path))),
    ),
  );
}
