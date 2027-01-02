import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'models.dart';
import 'theme.dart';

// An A4 page, in PDF points.
const _width = 595.0, _height = 842.0, _margin = 56.0;
const _scale = 2.0; // drawn at twice the size, so the print is sharp

/// Draws the chat onto A4 pages with the phone's own text engine, which writes
/// Tamil correctly, in a serif letter.
Future<List<ui.Image>> drawChatPages(List<ChatTurn> turns) async {
  final pages = <ui.Image>[];
  late ui.PictureRecorder recorder;
  late Canvas canvas;
  var y = 0.0;

  void open() {
    recorder = ui.PictureRecorder();
    canvas = Canvas(recorder)..scale(_scale);
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, _width, _height),
      Paint()..color = Colors.white,
    );
    y = _margin;
  }

  Future<void> close() async {
    final picture = recorder.endRecording();
    pages.add(
      await picture.toImage(
        (_width * _scale).round(),
        (_height * _scale).round(),
      ),
    );
    picture.dispose();
  }

  TextPainter lay(String text, double size, FontWeight weight, double width) =>
      TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontFamily: 'serif',
            fontSize: size,
            fontWeight: weight,
            height: 1.5,
            color: const Color(0xFF16181D),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: width);

  /// Writes the text, carrying on to new pages between two lines.
  Future<void> write(
    String text,
    double size, [
    FontWeight weight = FontWeight.w400,
  ]) async {
    final painter = lay(text, size, weight, _width - 2 * _margin);
    var top = 0.0;
    var end = 0.0;
    for (final line in painter.computeLineMetrics()) {
      final next = end + line.height;
      if (y + next - top > _height - _margin && y > _margin) {
        _slice(canvas, painter, y, top, end);
        await close();
        open();
        top = end;
      }
      end = next;
    }
    _slice(canvas, painter, y, top, painter.height);
    y += painter.height - top;
    painter.dispose();
  }

  open();
  canvas.save();
  canvas.translate(_margin, y);
  paintLogo(canvas, const Size.square(34));
  canvas.restore();
  final name = lay('CareTick', 24, FontWeight.w700, 300);
  name.paint(canvas, Offset(_margin + 44, y - 1));
  name.dispose();
  y += 52;
  for (final turn in turns) {
    y += 14;
    // A question is not left alone at the foot of a page.
    if (y > _height - _margin - 80) {
      await close();
      open();
    }
    await write(turn.question, 18, FontWeight.w700);
    y += 6;
    await write(turn.answer, 11.5);
  }
  await close();
  return pages;
}

/// The part of the text from [top] to [end], placed at [y] on the page.
void _slice(
  Canvas canvas,
  TextPainter painter,
  double y,
  double top,
  double end,
) {
  canvas.save();
  canvas.clipRect(Rect.fromLTWH(0, y, _width, end - top));
  painter.paint(canvas, Offset(_margin, y - top));
  canvas.restore();
}

/// A PDF with one picture on each page.
Future<Uint8List> pdfOf(List<ui.Image> pages) async {
  final out = BytesBuilder();
  final offsets = <int>[];
  void text(String s) => out.add(latin1.encode(s));
  void object(String head, [List<int>? stream]) {
    offsets.add(out.length);
    text('${offsets.length} 0 obj\n');
    if (stream == null) {
      text('$head\nendobj\n');
    } else {
      text('<<$head/Length ${stream.length}>>\nstream\n');
      out.add(stream);
      text('\nendstream\nendobj\n');
    }
  }

  text('%PDF-1.4\n');
  object('<</Type/Catalog/Pages 2 0 R>>');
  object(
    '<</Type/Pages/Count ${pages.length}/Kids['
    '${[for (var i = 0; i < pages.length; i++) '${3 + 3 * i} 0 R'].join(' ')}'
    ']>>',
  );
  for (var i = 0; i < pages.length; i++) {
    final image = pages[i];
    final data = await image.toByteData();
    final rgba = data!.buffer.asUint8List();
    final rgb = Uint8List(image.width * image.height * 3);
    for (var from = 0, to = 0; to < rgb.length; from += 4, to += 3) {
      rgb[to] = rgba[from];
      rgb[to + 1] = rgba[from + 1];
      rgb[to + 2] = rgba[from + 2];
    }
    object(
      '<</Type/Page/Parent 2 0 R/MediaBox[0 0 $_width $_height]'
      '/Contents ${4 + 3 * i} 0 R'
      '/Resources<</XObject<</P ${5 + 3 * i} 0 R>>>>>>',
    );
    object('', latin1.encode('q $_width 0 0 $_height 0 0 cm /P Do Q'));
    object(
      '/Type/XObject/Subtype/Image/Width ${image.width}'
      '/Height ${image.height}/ColorSpace/DeviceRGB/BitsPerComponent 8'
      '/Filter/FlateDecode',
      zlib.encode(rgb),
    );
  }
  final table = out.length;
  text('xref\n0 ${offsets.length + 1}\n0000000000 65535 f \n');
  for (final at in offsets) {
    text('${at.toString().padLeft(10, '0')} 00000 n \n');
  }
  text(
    'trailer\n<</Size ${offsets.length + 1}/Root 1 0 R>>\n'
    'startxref\n$table\n%%EOF\n',
  );
  return out.toBytes();
}

/// Makes the PDF of one chat and opens the share sheet.
Future<void> shareChat(BuildContext context, List<ChatTurn> turns) async {
  final messenger = ScaffoldMessenger.of(context);
  if (turns.isEmpty) {
    messenger.showSnackBar(
      const SnackBar(content: Text('Nothing to share yet. Ask something.')),
    );
    return;
  }
  try {
    final pages = await drawChatPages(turns);
    final bytes = await pdfOf(pages);
    for (final page in pages) {
      page.dispose();
    }
    final d = turns.last.at ?? DateTime.now();
    final file = await File(
      '${(await getTemporaryDirectory()).path}/CareTick_chat_'
      '${d.year}-${d.month}-${d.day}_${d.hour}-${d.minute}.pdf',
    ).writeAsBytes(bytes);
    await SharePlus.instance.share(
      ShareParams(files: [XFile(file.path, mimeType: 'application/pdf')]),
    );
  } catch (_) {
    messenger.showSnackBar(
      const SnackBar(content: Text('Could not share. Please try again.')),
    );
  }
}
