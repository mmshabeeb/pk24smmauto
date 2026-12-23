import 'dart:js_interop';
import 'package:http/http.dart' as http;
import 'package:web/web.dart' as web;

/// Downloads the rendered poster in the browser at the selected pixel dimensions & format (PNG or JPG).
/// When dimensions differ from the native 1080x1350 poster, paints a matching PK24 crimson backdrop
/// and fits the poster proportionally (contain) so no headline, logo, or face is ever cropped or stretched.
Future<void> downloadPoster(
  String url,
  String filenameBase, {
  required String format,
  required int targetWidth,
  required int targetHeight,
}) async {
  final res = await http.get(Uri.parse(url));
  if (res.statusCode != 200) {
    throw Exception('Failed to fetch poster (${res.statusCode})');
  }
  final bytes = res.bodyBytes;
  final lower = format.toLowerCase();
  final isJpg = lower == 'jpg' || lower == 'jpeg';

  final blob = web.Blob(
    [bytes.toJS].toJS,
    web.BlobPropertyBag(type: 'image/png'),
  );
  final objectUrl = web.URL.createObjectURL(blob);
  final img = web.HTMLImageElement()..src = objectUrl;
  await img.onLoad.first;

  final srcW = img.naturalWidth > 0 ? img.naturalWidth : 1080;
  final srcH = img.naturalHeight > 0 ? img.naturalHeight : 1350;

  // Fast direct download when exact native PNG is selected
  if (!isJpg && targetWidth == srcW && targetHeight == srcH) {
    final a = web.HTMLAnchorElement()
      ..href = objectUrl
      ..download = '$filenameBase-${targetWidth}x$targetHeight.png';
    web.document.body?.append(a);
    a.click();
    a.remove();
    web.URL.revokeObjectURL(objectUrl);
    return;
  }

  final canvas = web.HTMLCanvasElement()
    ..width = targetWidth
    ..height = targetHeight;
  final ctx = canvas.context2D;

  // Fill with matching PK24 crimson-obsidian gradient so landscape/square exports look intentional
  final grad = ctx.createRadialGradient(
    targetWidth * 0.25,
    targetHeight * 0.2,
    0,
    targetWidth * 0.5,
    targetHeight * 0.5,
    targetWidth > targetHeight ? targetWidth.toDouble() : targetHeight.toDouble(),
  );
  grad.addColorStop(0, '#52090F');
  grad.addColorStop(0.5, '#2B0407');
  grad.addColorStop(1, '#0C0102');
  ctx.fillStyle = grad;
  ctx.fillRect(0, 0, targetWidth, targetHeight);

  // Fit poster proportionally (contain) inside target dimensions
  final scaleW = targetWidth / srcW;
  final scaleH = targetHeight / srcH;
  final fit = scaleW < scaleH ? scaleW : scaleH;
  final drawW = srcW * fit;
  final drawH = srcH * fit;
  final drawX = (targetWidth - drawW) / 2;
  final drawY = (targetHeight - drawH) / 2;

  ctx.drawImage(img, drawX, drawY, drawW, drawH);
  web.URL.revokeObjectURL(objectUrl);

  final mime = isJpg ? 'image/jpeg' : 'image/png';
  final ext = isJpg ? 'jpg' : 'png';
  final dataUrl = isJpg ? canvas.toDataURL(mime, 0.94.toJS) : canvas.toDataURL(mime);

  final a = web.HTMLAnchorElement()
    ..href = dataUrl
    ..download = '$filenameBase-${targetWidth}x$targetHeight.$ext';
  web.document.body?.append(a);
  a.click();
  a.remove();
}
