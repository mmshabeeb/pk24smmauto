import 'dart:js_interop';
import 'package:http/http.dart' as http;
import 'package:web/web.dart' as web;

/// Downloads the rendered poster directly in the browser as PNG or JPG (client-side Canvas conversion for JPG).
Future<void> downloadPoster(String url, String filenameBase, {required String format}) async {
  final res = await http.get(Uri.parse(url));
  if (res.statusCode != 200) {
    throw Exception('Failed to fetch poster (${res.statusCode})');
  }
  final bytes = res.bodyBytes;
  final lower = format.toLowerCase();

  if (lower == 'jpg' || lower == 'jpeg') {
    final blob = web.Blob(
      [bytes.toJS].toJS,
      web.BlobPropertyBag(type: 'image/png'),
    );
    final objectUrl = web.URL.createObjectURL(blob);
    final img = web.HTMLImageElement()..src = objectUrl;
    await img.onLoad.first;

    final canvas = web.HTMLCanvasElement()
      ..width = img.naturalWidth > 0 ? img.naturalWidth : 1080
      ..height = img.naturalHeight > 0 ? img.naturalHeight : 1350;
    final ctx = canvas.context2D;
    ctx.fillStyle = '#140203'.toJS;
    ctx.fillRect(0, 0, canvas.width, canvas.height);
    ctx.drawImage(img, 0, 0);

    final dataUrl = canvas.toDataURL('image/jpeg', 0.94.toJS);
    web.URL.revokeObjectURL(objectUrl);

    final a = web.HTMLAnchorElement()
      ..href = dataUrl
      ..download = '$filenameBase.jpg';
    web.document.body?.append(a);
    a.click();
    a.remove();
    return;
  }

  final blob = web.Blob(
    [bytes.toJS].toJS,
    web.BlobPropertyBag(type: 'image/png'),
  );
  final objectUrl = web.URL.createObjectURL(blob);
  final a = web.HTMLAnchorElement()
    ..href = objectUrl
    ..download = '$filenameBase.png';
  web.document.body?.append(a);
  a.click();
  a.remove();
  web.URL.revokeObjectURL(objectUrl);
}
