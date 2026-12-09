import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:smart_receipt/services/nearby_store_service.dart';
import 'package:smart_receipt/services/price_lookup.dart';
import 'package:smart_receipt/views/location/nearby_stores_screen.dart';

NearbyStore store(String name,
        {String? brand, String? address, StoreKind kind = StoreKind.other}) =>
    NearbyStore(
      id: 'x',
      name: name,
      kind: kind,
      point: const LatLng(-8.17, 112.63),
      distanceMeters: 100,
      brand: brand,
      address: address,
    );

void main() {
  group('PriceLookup: sumber harga sesuai toko', () {
    test('Indomaret membuka katalog resmi Klik Indomaret', () {
      final NearbyStore s = store('Indomaret Turen 2');
      expect(PriceLookup.sourceFor(s), PriceSourceKind.klikIndomaret);
      final Uri uri = PriceLookup.searchUri(s, ' minyak goreng ');
      expect(uri.host, 'www.klikindomaret.com');
      expect(uri.path, '/search');
      expect(uri.queryParameters['key'], 'minyak goreng');
    });

    test('Alfamart/Alfamidi lewat Google khusus situs Alfagift', () {
      for (final NearbyStore s in <NearbyStore>[
        store('Alfamart Gondanglegi'),
        store('Toko Sumber Rejeki', brand: 'Alfamidi'),
      ]) {
        expect(PriceLookup.sourceFor(s), PriceSourceKind.alfagift);
        final Uri uri = PriceLookup.searchUri(s, 'gula');
        expect(uri.host, 'www.google.com');
        expect(uri.queryParameters['q'], 'harga gula site:alfagift.id');
      }
    });

    test('toko lain: Google dengan nama toko dan daerahnya', () {
      final NearbyStore s =
          store('Isna Mart', address: 'Jalan Raya Turen, Turen, Malang');
      expect(PriceLookup.sourceFor(s), PriceSourceKind.google);
      expect(PriceLookup.searchUri(s, 'telur').queryParameters['q'],
          'harga telur Isna Mart Turen');
      expect(
          PriceLookup.mapsUri(s).queryParameters['query'], 'Isna Mart, Turen');
    });

    test('tanpa alamat: cukup nama toko', () {
      final NearbyStore s = store('Toko Berkah');
      expect(PriceLookup.searchUri(s, 'beras').queryParameters['q'],
          'harga beras Toko Berkah');
      expect(PriceLookup.mapsUri(s).queryParameters['query'], 'Toko Berkah');
    });

    test('barang cepat menyesuaikan jenis toko', () {
      expect(
          PriceLookup.quickItems(store('Apotek K24',
              kind:
                  StoreKind.fromCategories(<String>['pharmacy'], <String>[]))),
          contains('Paracetamol'));
      expect(PriceLookup.quickItems(store('Isna Mart')), contains('Beras'));
    });
  });

  testWidgets('detail toko menampilkan bagian cek harga',
      (WidgetTester t) async {
    await t.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (BuildContext context) => TextButton(
            onPressed: () => showStoreDetail(
                context,
                store('Indomaret Turen 2',
                    address: 'Jalan Raya Turen, Turen, Malang')),
            child: const Text('buka'),
          ),
        ),
      ),
    ));
    await t.tap(find.text('buka'));
    await t.pumpAndSettle();
    expect(find.text('Cek harga barang'), findsOneWidget);
    expect(find.text('Sumber: Katalog resmi Klik Indomaret'), findsOneWidget);
    expect(find.text('Minyak goreng'), findsOneWidget);

    await t.ensureVisible(find.text('Cari'));
    await t.tap(find.text('Cari'));
    await t.pump();
    expect(find.text('Ketik nama barang dulu.'), findsOneWidget);
  });
}
