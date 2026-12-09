import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:smart_receipt/services/ocr_service.dart';
import 'package:smart_receipt/services/ocr_space_client.dart';

Map<String, Object?> word(String text, double left, double top) =>
    <String, Object?>{
      'WordText': text,
      'Left': left,
      'Top': top,
      'Height': 20,
      'Width': text.length * 10.0,
    };

String responseWith(List<List<Map<String, Object?>>> lines) => jsonEncode(
      <String, Object?>{
        'OCRExitCode': 1,
        'IsErroredOnProcessing': false,
        'ParsedResults': <Object?>[
          <String, Object?>{
            'FileParseExitCode': 1,
            'TextOverlay': <String, Object?>{
              'Lines': <Object?>[
                for (final List<Map<String, Object?>> words in lines)
                  <String, Object?>{'Words': words},
              ],
            },
          },
        ],
      },
    );

void main() {
  group('OCR.space: membaca jawaban API', () {
    test('kata per baris digabung dan posisi dipakai untuk menyusun struk', () {
      final List<OcrFragment> f = OcrSpaceClient.parseResponse(responseWith(
        <List<Map<String, Object?>>>[
          <Map<String, Object?>>[word('INDOMARET', 10, 10)],
          <Map<String, Object?>>[word('AQUA', 10, 60), word('600ML', 60, 60)],
          <Map<String, Object?>>[word('3.500', 300, 61)],
          <Map<String, Object?>>[
            word('TOTAL', 10, 110),
            word('3.500', 300, 110)
          ],
        ],
      ));
      expect(f.map((OcrFragment x) => x.text).toList(),
          <String>['INDOMARET', 'AQUA 600ML', '3.500', 'TOTAL 3.500']);

      final OcrResult r =
          OcrService.resultFromFragments(f, engine: OcrEngine.ocrSpace);
      expect(r.rawText.split('\n'),
          <String>['INDOMARET', 'AQUA 600ML 3.500', 'TOTAL 3.500'],
          reason: 'nama dan harga di tinggi yang sama menjadi satu baris');
      expect(r.engine, OcrEngine.ocrSpace);
    });

    test('pesan galat API diteruskan sebagai OcrException', () {
      final String body = jsonEncode(<String, Object?>{
        'IsErroredOnProcessing': true,
        'ErrorMessage': <String>['File failed validation.', 'Max 1024 KB.'],
      });
      expect(
        () => OcrSpaceClient.parseResponse(body),
        throwsA(isA<OcrException>().having(
            (OcrException e) => e.message, 'message', contains('Max 1024 KB'))),
      );
    });

    test('jawaban bukan JSON ditolak dengan pesan yang jelas', () {
      expect(() => OcrSpaceClient.parseResponse('<html>'),
          throwsA(isA<OcrException>()));
    });
  });

  test('foto besar diperkecil di bawah 1 MB (batas paket gratis)', () {
    // Derau acak: tidak bisa dikompres, sehingga file pasti di atas 1 MB.
    final math.Random random = math.Random(7);
    final img.Image big = img.Image(width: 1500, height: 2000);
    for (final img.Pixel p in big) {
      p
        ..r = random.nextInt(256)
        ..g = random.nextInt(256)
        ..b = random.nextInt(256);
    }
    final Uint8List bytes = Uint8List.fromList(img.encodePng(big));
    expect(bytes.length, greaterThan(OcrSpaceClient.maxUploadBytes));

    final Uint8List out = OcrSpaceClient.shrinkForUpload(bytes);
    expect(out.length, lessThanOrEqualTo(OcrSpaceClient.maxUploadBytes));
    expect(img.decodeImage(out), isNotNull);
  });

  group('OcrService memakai OCR.space lalu cadangan ML Kit', () {
    late Directory dir;
    late String photo;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('ocr_space_test');
      photo = '${dir.path}/struk.jpg';
      await File(photo)
          .writeAsBytes(img.encodeJpg(img.Image(width: 40, height: 40)));
    });

    tearDown(() => dir.delete(recursive: true));

    test('mengirim foto dengan API key dan memakai hasilnya', () async {
      late http.BaseRequest sent;
      final OcrSpaceClient client = OcrSpaceClient(
        apiKey: 'kunci-uji',
        client: MockClient.streaming(
            (http.BaseRequest request, http.ByteStream body) async {
          sent = request;
          return http.StreamedResponse(
            Stream<List<int>>.value(utf8.encode(responseWith(
              <List<Map<String, Object?>>>[
                <Map<String, Object?>>[word('ALFAMART', 10, 10)],
                <Map<String, Object?>>[
                  word('TOTAL', 10, 60),
                  word('12.000', 200, 60)
                ],
              ],
            ))),
            200,
          );
        }),
      );

      final List<OcrFragment> f = await client.recognize(photo);
      expect(sent.headers['apikey'], 'kunci-uji');
      expect(f.map((OcrFragment x) => x.text), contains('ALFAMART'));
    });

    test('tanpa internet: galat ditangkap dan alasan dicatat', () async {
      final OcrSpaceClient client = OcrSpaceClient(
        client: MockClient(
            (http.Request _) async => throw const SocketException('offline')),
      );
      await expectLater(
        client.recognize(photo),
        throwsA(isA<OcrException>().having((OcrException e) => e.message,
            'message', 'Tidak ada koneksi internet.')),
      );
    });
  });
}
