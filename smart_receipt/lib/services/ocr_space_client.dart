import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;

import 'ocr_service.dart';

/// Klien OCR.space API (https://ocr.space/ocrapi): foto struk dikirim ke
/// server, lalu teks beserta posisi tiap baris dikembalikan.
///
/// Paket gratis: daftar email untuk API key, batas ukuran file 1 MB, sekitar
/// 25.000 permintaan per bulan. Kunci diberikan saat build:
/// `flutter run --dart-define=OCR_SPACE_API_KEY=kunci_anda`.
/// Tanpa kunci, dipakai kunci demo `helloworld` (sangat terbatas).
class OcrSpaceClient {
  OcrSpaceClient({
    http.Client? client,
    String? apiKey,
    this.endpoint = 'https://api.ocr.space/parse/image',
    this.timeout = const Duration(seconds: 30),
  })  : _client = client ?? http.Client(),
        apiKey = apiKey ?? configuredKey;

  /// Kunci dari `--dart-define=OCR_SPACE_API_KEY=...`.
  static const String configuredKey = String.fromEnvironment(
    'OCR_SPACE_API_KEY',
    defaultValue: 'helloworld',
  );

  /// Batas ukuran file paket gratis OCR.space.
  static const int maxUploadBytes = 1024 * 1024;

  final http.Client _client;
  final String apiKey;
  final String endpoint;
  final Duration timeout;

  bool get isDemoKey => apiKey == 'helloworld';

  /// Membaca potongan teks (per baris, dengan posisi) dari [imagePath].
  /// Melempar [OcrException] bila gagal agar pemanggil bisa beralih ke OCR
  /// offline.
  Future<List<OcrFragment>> recognize(String imagePath) async {
    final Uint8List bytes = await File(imagePath).readAsBytes();
    final Uint8List upload = await compute(shrinkForUpload, bytes);

    final http.MultipartRequest request =
        http.MultipartRequest('POST', Uri.parse(endpoint))
          ..headers['apikey'] = apiKey
          ..fields.addAll(<String, String>{
            // Engine 2 mengenali huruf Latin tanpa memilih bahasa dan lebih
            // kuat untuk angka/struk thermal.
            'OCREngine': '2',
            'isOverlayRequired': 'true',
            'detectOrientation': 'true',
            'scale': 'true',
          })
          ..files.add(http.MultipartFile.fromBytes(
            'file',
            upload,
            filename: 'struk.jpg',
          ));

    final http.Response response;
    try {
      response =
          await http.Response.fromStream(await _client.send(request).timeout(timeout));
    } on SocketException {
      throw const OcrException('Tidak ada koneksi internet.');
    } on http.ClientException catch (e) {
      // Paket http membungkus SocketException di dalam ClientException.
      throw OcrException(isOfflineError(e)
          ? 'Tidak ada koneksi internet.'
          : 'Server OCR tidak merespons.');
    } on Exception {
      throw const OcrException('Server OCR tidak merespons.');
    }
    if (response.statusCode != 200) {
      throw OcrException('Server OCR menolak permintaan (${response.statusCode}).');
    }
    return parseResponse(response.body);
  }

  /// Galat jaringan karena HP tidak tersambung ke internet.
  static bool isOfflineError(Object e) {
    final String text = e.toString();
    return text.contains('SocketException') ||
        text.contains('Failed host lookup') ||
        text.contains('Network is unreachable');
  }

  /// Mengurai JSON jawaban OCR.space menjadi potongan teks per baris.
  @visibleForTesting
  static List<OcrFragment> parseResponse(String body) {
    final Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      throw const OcrException('Jawaban server OCR tidak dikenali.');
    }
    if (decoded is! Map<String, Object?>) {
      throw const OcrException('Jawaban server OCR tidak dikenali.');
    }
    if (decoded['IsErroredOnProcessing'] == true) {
      final Object? message = decoded['ErrorMessage'];
      final String text = message is List
          ? message.join(' ')
          : (message?.toString() ?? 'Gagal memproses gambar.');
      throw OcrException('OCR.space: $text');
    }
    final List<Object?> results =
        (decoded['ParsedResults'] as List<Object?>?) ?? const <Object?>[];
    final List<OcrFragment> fragments = <OcrFragment>[];
    for (final Object? result in results) {
      if (result is! Map<String, Object?>) continue;
      final Map<String, Object?>? overlay =
          result['TextOverlay'] as Map<String, Object?>?;
      final List<Object?> lines =
          (overlay?['Lines'] as List<Object?>?) ?? const <Object?>[];
      for (final Object? line in lines) {
        if (line is! Map<String, Object?>) continue;
        final OcrFragment? f = _fragmentOf(line);
        if (f != null) fragments.add(f);
      }
    }
    return fragments;
  }

  static OcrFragment? _fragmentOf(Map<String, Object?> line) {
    final List<Object?> words =
        (line['Words'] as List<Object?>?) ?? const <Object?>[];
    double? left, right, top, bottom;
    final List<String> texts = <String>[];
    for (final Object? w in words) {
      if (w is! Map<String, Object?>) continue;
      final double l = (w['Left'] as num?)?.toDouble() ?? 0;
      final double t = (w['Top'] as num?)?.toDouble() ?? 0;
      final double width = (w['Width'] as num?)?.toDouble() ?? 0;
      final double h = (w['Height'] as num?)?.toDouble() ?? 0;
      left = left == null || l < left ? l : left;
      top = top == null || t < top ? t : top;
      right = right == null || l + width > right ? l + width : right;
      bottom = bottom == null || t + h > bottom ? t + h : bottom;
      final String text = (w['WordText'] as String? ?? '').trim();
      if (text.isNotEmpty) texts.add(text);
    }
    final String text = texts.isNotEmpty
        ? texts.join(' ')
        : (line['LineText'] as String? ?? '').trim();
    if (text.isEmpty || left == null || top == null) return null;
    return OcrFragment(
      text: text,
      left: left,
      centerX: (left + right!) / 2,
      centerY: (top + bottom!) / 2,
      height: bottom - top,
    );
  }

  /// Memperkecil foto agar di bawah 1 MB (batas paket gratis) tanpa membuat
  /// tulisan struk terlalu kecil untuk dibaca.
  @visibleForTesting
  static Uint8List shrinkForUpload(Uint8List bytes) {
    if (bytes.length <= maxUploadBytes * 0.95) return bytes;
    final img.Image? decoded = img.decodeImage(bytes);
    if (decoded == null) return bytes;
    img.Image image = img.bakeOrientation(decoded);
    const int maxSide = 2000;
    if (image.width > maxSide || image.height > maxSide) {
      image = image.width >= image.height
          ? img.copyResize(image, width: maxSide)
          : img.copyResize(image, height: maxSide);
    }
    Uint8List out = Uint8List.fromList(img.encodeJpg(image, quality: 85));
    int quality = 85;
    while (out.length > maxUploadBytes * 0.95) {
      if (quality > 50) {
        quality -= 10;
      } else {
        image = img.copyResize(image, width: (image.width * 0.85).round());
      }
      out = Uint8List.fromList(img.encodeJpg(image, quality: quality));
    }
    return out;
  }
}
