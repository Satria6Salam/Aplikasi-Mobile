import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_receipt/services/nearby_store_service.dart';
import 'package:smart_receipt/services/price_lookup.dart';
import 'package:smart_receipt/services/price_search_service.dart';
import 'package:smart_receipt/services/product_price_search_history_store.dart';
import 'package:smart_receipt/views/location/nearby_stores_screen.dart';
import 'package:smart_receipt/views/price/product_price_info_screen.dart';

NearbyStore store(String name) => NearbyStore(
      id: 'x',
      name: name,
      kind: StoreKind.other,
      point: const LatLng(-8.17, 112.63),
      distanceMeters: 100,
      source: 'TomTom',
    );

void main() {
  setUpAll(() async {
    await initializeDateFormatting('id_ID');
  });

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test('fallback membuka Google Shopping dengan nama barang', () {
    final Uri uri = PriceLookup.searchUri(' minyak goreng ');
    expect(uri.host, 'www.google.com');
    expect(uri.path, '/search');
    expect(uri.queryParameters['tbm'], 'shop');
    expect(uri.queryParameters['q'], 'minyak goreng');
  });

  testWidgets('menu Informasi Harga Barang menampilkan pencarian mandiri',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: ProductPriceInfoScreen()),
    );

    expect(find.text('Informasi Harga Barang'), findsOneWidget);
    expect(find.text('Nama barang'), findsOneWidget);
    expect(find.text('Cari Harga'), findsOneWidget);
    expect(find.text('Minyak goreng'), findsOneWidget);

    await tester.tap(find.text('Cari Harga'));
    await tester.pump();
    expect(find.text('Masukkan nama barang.'), findsOneWidget);
  });

  testWidgets('hasil harga online tampil setelah pencarian',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final PriceSearchService service = PriceSearchService(
      apiKey: 'test-key',
      client: MockClient((http.Request _) async => http.Response(
            jsonEncode(<String, Object>{
              'shopping_results': <Map<String, Object>>[
                <String, Object>{
                  'title': 'Minyak goreng Bimoli 1L',
                  'source': 'Toko Online',
                  'price': 'Rp 30.000',
                  'extracted_price': 30000,
                },
              ],
            }),
            200,
          )),
    );
    await tester.pumpWidget(
      Provider<PriceSearchService?>.value(
        value: service,
        child: const MaterialApp(home: ProductPriceInfoScreen()),
      ),
    );

    await tester.enterText(find.byType(TextField), 'minyak goreng');
    await tester.tap(find.text('Cari Harga'));
    await tester.pumpAndSettle();

    expect(find.text('Minyak goreng Bimoli 1L'), findsOneWidget);
    expect(find.textContaining('30.000'), findsWidgets);
    expect(find.textContaining('/L'), findsOneWidget);
    expect(find.textContaining('Sumber: Google Shopping via SerpApi'),
        findsOneWidget);
    expect(find.textContaining('Waktu pencarian:'), findsOneWidget);
  });

  testWidgets('favorit barang tersimpan dan dimuat kembali',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: ProductPriceInfoScreen()),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Telur');
    await tester.pump();
    await tester.tap(find.text('Simpan Barang Favorit'));
    await tester.pumpAndSettle();

    expect(find.text('Hapus dari Favorit'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(
      const MaterialApp(home: ProductPriceInfoScreen()),
    );
    await tester.pumpAndSettle();

    expect(find.text('Barang favorit'), findsOneWidget);
    expect(find.byTooltip('Hapus favorit Telur'), findsOneWidget);
  });

  test('riwayat menjaga urutan terbaru dan dibatasi sepuluh kueri', () async {
    final ProductPriceSearchHistoryStore store =
        ProductPriceSearchHistoryStore();
    for (int i = 0; i < 12; i++) {
      await store.add('Barang $i');
    }
    await store.add('Barang 8');

    final List<String> history = await store.load();
    expect(history, hasLength(ProductPriceSearchHistoryStore.maxEntries));
    expect(history.first, 'Barang 8');
    expect(history[1], 'Barang 11');
    expect(history, isNot(contains('Barang 0')));
  });

  testWidgets('riwayat menampilkan kembali kueri sebelumnya',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final PriceSearchService service = PriceSearchService(
      apiKey: 'test-key',
      client: MockClient((http.Request _) async => http.Response(
            jsonEncode(<String, Object>{
              'shopping_results': <Map<String, Object>>[
                <String, Object>{
                  'title': 'Telur ayam 10 butir',
                  'source': 'Toko Online',
                  'price': 'Rp 20.000',
                  'extracted_price': 20000,
                },
              ],
            }),
            200,
          )),
    );
    Widget app() => Provider<PriceSearchService?>.value(
          value: service,
          child: const MaterialApp(home: ProductPriceInfoScreen()),
        );

    await tester.pumpWidget(app());
    await tester.enterText(find.byType(TextField), 'Telur ayam');
    await tester.tap(find.text('Cari Harga'));
    await tester.pumpAndSettle();
    expect(find.text('Riwayat pencarian'), findsOneWidget);
    expect(find.text('Telur ayam'), findsWidgets);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(find.text('Telur ayam'), findsOneWidget);
    expect(find.text('Hapus'), findsOneWidget);
  });

  testWidgets('penawaran bisa diurutkan dan difilter berdasarkan penjual',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final PriceSearchService service = PriceSearchService(
      apiKey: 'test-key',
      client: MockClient((http.Request _) async => http.Response(
            jsonEncode(<String, Object>{
              'shopping_results': <Map<String, Object>>[
                <String, Object>{
                  'title': 'Minyak goreng A 1L',
                  'source': 'Toko A',
                  'price': 'Rp 30.000',
                  'extracted_price': 30000,
                },
                <String, Object>{
                  'title': 'Minyak goreng B 1L',
                  'source': 'Toko B',
                  'price': 'Rp 25.000',
                  'extracted_price': 25000,
                },
                <String, Object>{
                  'title': 'Minyak goreng C 1L',
                  'source': 'Toko C',
                },
              ],
            }),
            200,
          )),
    );
    await tester.pumpWidget(
      Provider<PriceSearchService?>.value(
        value: service,
        child: const MaterialApp(home: ProductPriceInfoScreen()),
      ),
    );
    await tester.enterText(find.byType(TextField), 'minyak goreng');
    await tester.tap(find.text('Cari Harga'));
    await tester.pumpAndSettle();

    final Finder offerA = find.byKey(const ValueKey<String>(
      'price-offer-Minyak goreng A 1L',
    ));
    final Finder offerB = find.byKey(const ValueKey<String>(
      'price-offer-Minyak goreng B 1L',
    ));
    final Finder offerC = find.byKey(const ValueKey<String>(
      'price-offer-Minyak goreng C 1L',
    ));
    expect(
        tester.getTopLeft(offerB).dy, lessThan(tester.getTopLeft(offerA).dy));
    expect(
        tester.getTopLeft(offerA).dy, lessThan(tester.getTopLeft(offerC).dy));

    await tester.tap(find.byTooltip('Urutkan penawaran'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Harga tertinggi').last);
    await tester.pumpAndSettle();
    expect(
        tester.getTopLeft(offerA).dy, lessThan(tester.getTopLeft(offerB).dy));

    await tester.tap(find.widgetWithText(FilterChip, 'Toko B'));
    await tester.pumpAndSettle();
    expect(offerB, findsOneWidget);
    expect(offerA, findsNothing);
    expect(offerC, findsNothing);

    await tester.tap(find.widgetWithText(FilterChip, 'Toko B'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilterChip, 'Harga tersedia'));
    await tester.pumpAndSettle();
    expect(offerA, findsOneWidget);
    expect(offerB, findsOneWidget);
    expect(offerC, findsNothing);
  });

  testWidgets('detail toko tidak lagi memuat bagian pencarian harga',
      (WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (BuildContext context) => TextButton(
            onPressed: () => showStoreDetail(context, store('Indomaret')),
            child: const Text('buka'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('buka'));
    await tester.pumpAndSettle();

    expect(find.text('Cek harga barang'), findsNothing);
    expect(find.text('Harga menu & layanan'), findsNothing);
    expect(find.text('Rute di Google Maps'), findsOneWidget);
  });
}
