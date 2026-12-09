import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import 'package:smart_receipt/services/nearby_store_service.dart';
import 'package:smart_receipt/services/price_search_service.dart';
import 'package:smart_receipt/views/location/nearby_stores_screen.dart';

Map<String, Object?> offer(String title, String source, num price) =>
    <String, Object?>{
      'title': title,
      'source': source,
      'price': 'Rp ${price.toString()}',
      'extracted_price': price,
      'product_link': 'https://example.test/${source.hashCode}',
    };

String shopping(List<Map<String, Object?>> results) =>
    jsonEncode(<String, Object?>{'shopping_results': results});

void main() {
  group('SerpApi Google Shopping: membaca jawaban', () {
    test('penawaran dari jaringan toko lebih dulu, lalu termurah', () {
      final List<PriceOffer> parsed = PriceSearchService.parseResponse(
        shopping(<Map<String, Object?>>[
          offer('Bimoli 2 L', 'Tokopedia', 35000),
          offer('Bimoli 2 L', 'Alfagift', 37900),
          offer('Bimoli 2 L', 'Klik Indomaret', 36500),
          <String, Object?>{'title': 'Tanpa harga', 'source': 'Toko X'},
        ]),
      );
      final List<PriceOffer> sorted =
          PriceSearchService.sortOffers(parsed, chain: 'Indomaret');
      expect(sorted.map((PriceOffer o) => o.source).toList(), <String>[
        'Klik Indomaret',
        'Tokopedia',
        'Alfagift',
        'Toko X',
      ]);
      expect(sorted.first.isFromChain('Indomaret'), isTrue);
      expect(parsed[1].isFromChain('Alfamart'), isTrue);
    });

    test('harga tanpa extracted_price dibaca dari teks Rupiah', () {
      expect(PriceSearchService.parseRupiah('Rp 36.500'), 36500);
      expect(PriceSearchService.parseRupiah('Rp1.250.000,00'), 1250000);
      expect(PriceSearchService.parseRupiah('gratis'), isNull);
    });

    test('galat API menjadi pesan yang jelas', () {
      expect(
        () => PriceSearchService.parseResponse(
            jsonEncode(<String, String>{'error': 'Invalid API key.'}), 401),
        throwsA(isA<PriceSearchException>().having(
            (PriceSearchException e) => e.message,
            'message',
            'API key SerpApi tidak valid.')),
      );
      expect(
        () => PriceSearchService.parseResponse(
            jsonEncode(<String, String>{
              'error': 'Your account has run out of searches.'
            }),
            429),
        throwsA(isA<PriceSearchException>().having(
            (PriceSearchException e) => e.message,
            'message',
            contains('habis'))),
      );
      expect(
        PriceSearchService.parseResponse(jsonEncode(<String, String>{
          'error': "Google hasn't returned any results for this query."
        })),
        isEmpty,
      );
    });

    test('kata kunci cukup nama barang', () {
      expect(PriceSearchService.queryFor(' gula '), 'gula');
    });
  });

  test('mengirim kunci & wilayah Indonesia; hasil disimpan agar kuota hemat',
      () async {
    final List<Uri> calls = <Uri>[];
    final PriceSearchService service = PriceSearchService(
      apiKey: 'kunci-uji',
      client: MockClient((http.Request r) async {
        calls.add(r.url);
        return http.Response(
            shopping(
                <Map<String, Object?>>[offer('Gula 1 kg', 'Alfagift', 17900)]),
            200);
      }),
    );
    await service.search('gula', chain: 'Alfamart');
    final List<PriceOffer> again =
        await service.search('Gula', chain: 'Alfamart');
    expect(calls, hasLength(1));
    expect(calls.single.queryParameters['engine'], 'google_shopping');
    expect(calls.single.queryParameters['api_key'], 'kunci-uji');
    expect(calls.single.queryParameters['gl'], 'id');
    expect(calls.single.queryParameters['q'], 'gula');
    expect(again.single.price, 17900);
  });

  testWidgets('detail toko menampilkan perbandingan harga di aplikasi',
      (WidgetTester t) async {
    await t.binding.setSurfaceSize(const Size(360, 900));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final PriceSearchService service = PriceSearchService(
      apiKey: 'kunci-uji',
      client: MockClient((http.Request r) async => http.Response(
          shopping(<Map<String, Object?>>[
            offer('Minyak Bimoli 2 L', 'Tokopedia', 35000),
            offer('Minyak Bimoli 2 L', 'Klik Indomaret', 36500),
          ]),
          200)),
    );
    await t.pumpWidget(Provider<PriceSearchService?>.value(
      value: service,
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (BuildContext context) => TextButton(
              onPressed: () => showStoreDetail(
                context,
                const NearbyStore(
                  id: 'x',
                  name: 'Indomaret Turen 2',
                  kind: StoreKind.other,
                  point: LatLng(-8.17, 112.63),
                  distanceMeters: 100,
                ),
              ),
              child: const Text('buka'),
            ),
          ),
        ),
      ),
    ));
    await t.tap(find.text('buka'));
    await t.pumpAndSettle();
    expect(find.text('Sumber: Google Shopping (SerpApi API)'), findsOneWidget);

    await t.ensureVisible(find.text('Minyak goreng'));
    await t.tap(find.text('Minyak goreng'));
    await t.pumpAndSettle();
    expect(find.textContaining('Termurah'), findsOneWidget);
    expect(find.text('Jaringan toko ini'), findsOneWidget);
    expect(find.text('Klik Indomaret'), findsOneWidget);
    expect(find.text('Tokopedia'), findsOneWidget);
  });
}
