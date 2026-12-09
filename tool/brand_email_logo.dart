// Prepares the public brand logo for the authentication emails, and the two
// previews used to judge it on a light and a dark client.
//
// Run from the repository root:  dart run tool/brand_email_logo.dart
//
// It reads the approved app logo and only resizes it: no recolouring, no
// cropping, no new mark. The previews are written to the scratch output
// directory and are not part of the deployment.
import 'dart:io';

import 'package:image/image.dart' as img;

/// The width an email client is asked to draw, doubled for retina.
const int renderedWidth = 160;
const int exportWidth = renderedWidth * 2;

void main(List<String> args) {
  final source = File('assets/images/app-logo.png');
  if (!source.existsSync()) {
    stderr.writeln('missing ${source.path}');
    exit(1);
  }
  final decoded = img.decodePng(source.readAsBytesSync());
  if (decoded == null) {
    stderr.writeln('not a PNG');
    exit(1);
  }
  stdout.writeln('source: ${decoded.width}x${decoded.height}, '
      'channels ${decoded.numChannels}');

  final resized = img.copyResize(
    decoded,
    width: exportWidth,
    interpolation: img.Interpolation.cubic,
  );

  Directory('brand-assets/public/brand/v1').createSync(recursive: true);
  final out = File('brand-assets/public/brand/v1/broker-wallet-logo.png');
  out.writeAsBytesSync(img.encodePng(resized, level: 9));
  stdout.writeln('wrote ${out.path}: ${resized.width}x${resized.height}, '
      '${out.lengthSync()} bytes');

  // How much of the image is actually transparent: the question is whether
  // the mark relies on the background showing through.
  var transparent = 0;
  var total = 0;
  for (final pixel in resized) {
    total++;
    if (pixel.a < 250) transparent++;
  }
  stdout.writeln('transparent-ish pixels: '
      '${(transparent / total * 100).toStringAsFixed(1)}%');

  // The mark is a two-tone green on transparency, and its darker half sinks
  // into a dark background: on #1a1a1a the right roof slope and the wallet's
  // lower contour all but vanish. An email client's background is not ours to
  // choose, so the email export carries its own opaque light plate - the one
  // the app itself uses behind the mark - and reads the same in every client.
  final plate = img.Image(
    width: resized.width,
    height: resized.height,
    numChannels: 3,
  );
  img.fill(plate, color: img.ColorRgb8(0xF4, 0xF7, 0xF6));
  img.compositeImage(plate, resized);
  final plated =
      File('brand-assets/public/brand/v1/broker-wallet-logo-email.png');
  plated.writeAsBytesSync(img.encodePng(plate, level: 9));
  stdout.writeln('wrote ${plated.path}: ${plate.width}x${plate.height}, '
      '${plated.lengthSync()} bytes, opaque');

  // Previews: the same bytes over the two backgrounds an email client uses.
  const backgrounds = {
    'light': [0xFF, 0xFF, 0xFF],
    'dark': [0x1A, 0x1A, 0x1A],
    'outlook-dark': [0x27, 0x29, 0x2C],
  };
  final previewDir = Directory(args.isNotEmpty ? args.first : 'build/brand');
  previewDir.createSync(recursive: true);
  for (final entry in backgrounds.entries) {
    final canvas = img.Image(
      width: resized.width + 80,
      height: resized.height + 80,
      numChannels: 3,
    );
    img.fill(
      canvas,
      color: img.ColorRgb8(
        entry.value[0],
        entry.value[1],
        entry.value[2],
      ),
    );
    img.compositeImage(canvas, plate, dstX: 40, dstY: 40);
    final file = File('${previewDir.path}/logo-on-${entry.key}.png');
    file.writeAsBytesSync(img.encodePng(canvas));
    stdout.writeln('preview ${file.path}');
  }
}
