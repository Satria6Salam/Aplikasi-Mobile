import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:smart_receipt/services/nearby_store_service.dart';
import 'package:smart_receipt/services/price_lookup.dart';
import 'package:smart_receipt/services/price_search_service.dart';
import 'package:smart_receipt/services/tomtom_places_client.dart';

PriceOffer offer(String title, double? price) =>
    PriceOffer(title: title, source: 'Shopee', price: price);

NearbyStore store(String name, StoreKind kind) => NearbyStore(
      id: 'x',
      name: name,
      kind: kind,
      point: const LatLng(0, 0),
      distanceMeters: 100,
      source: 'TomTom',
    );

void main() {
  group('Alamat TomTom', () {
    test('Gondanglegi: tidak lagi "Kecamatan Malang"', () {
      // Struktur jawaban TomTom yang nyata untuk Gondanglegi.
      final String? a = TomTomPlacesClient.addressOf(<String, Object?>{
        'streetName': 'Jalan Panglima Sudirman',
        'municipality': 'Malang',
        'municipalitySubdivision': 'Gondanglegi',
        'countrySubdivision': 'Jawa Timur',
        'postalCode': '65174',
        'freeformAddress':
            'Jalan Panglima Sudirman, Kelurahan Gondanglegi, Kecamatan Malang, Jawa Timur 65174',
      });
      expect(
          a, 'Jalan Panglima Sudirman, Gondanglegi, Malang, Jawa Timur 65174');
      expect(a, isNot(contains('Kecamatan Malang')));
    });

    test('tanpa kolom terstruktur memakai teks bebas', () {
      expect(
        TomTomPlacesClient.addressOf(
            <String, Object?>{'freeformAddress': 'Jl. Merdeka 1'}),
        'Jl. Merdeka 1',
      );
    });

    test('nama yang sama tidak diulang', () {
      expect(
        TomTomPlacesClient.addressOf(<String, Object?>{
          'municipality': 'Malang',
          'municipalitySubdivision': 'Malang',
          'countrySubdivision': 'Jawa Timur',
        }),
        'Malang, Jawa Timur',
      );
    });
  });

  group('Situs web toko', () {
    test('tautan produk yang tidak berhubungan dibuang', () {
      expect(
        TomTomPlacesClient.trustedWebsite(
            'www.helpmecovid.com/id/p-2171778-7-spesialis-duren-alas-lebakharjo',
            'Spesialis Duren Alas Lebakharjo'),
        isNull,
      );
    });

    test('situs yang memuat nama toko atau media sosial dipertahankan', () {
      expect(
        TomTomPlacesClient.trustedWebsite(
            'https://www.bakmieayu.com', 'Bakmie Ayu'),
        isNotNull,
      );
      expect(
        TomTomPlacesClient.trustedWebsite(
            'https://instagram.com/tokoku', 'Toko Maju Jaya'),
        isNotNull,
      );
      expect(TomTomPlacesClient.trustedWebsite(null, 'X'), isNull);
    });
  });

  group('Harga barang', () {
    test('hanya judul yang memuat kata kunci ("bakso" bukan saus/salmon)', () {
      final List<PriceOffer> r =
          PriceSearchService.refine('Bakso', <PriceOffer>[
        offer('Sayur Segar Udang Rebon', 13000),
        offer('Del Monte Korean BBQ Sauce', 14400),
        offer('Bakso Sapi Jumbo 500g', 32000),
        offer('Baso Urat Frozen', 28000),
        offer('Bakso Ikan Kuah', 25000),
      ]);
      expect(r.map((PriceOffer o) => o.title),
          <String>['Bakso Sapi Jumbo 500g', 'Bakso Ikan Kuah']);
    });

    test('harga yang jauh di luar kewajaran dibuang', () {
      final List<PriceOffer> r =
          PriceSearchService.refine('minyak goreng', <PriceOffer>[
        offer('Minyak Goreng Bimoli 2L', 36000),
        offer('Minyak Goreng Sania 2L', 38000),
        offer('Minyak Goreng Tropical 1L', 20000),
        offer('Minyak Goreng Filma 2L', 37000),
        offer('Minyak Goreng 1 Dus isi 100', 1930367),
        offer('Minyak Goreng Sampel', 800),
      ]);
      final List<double?> prices = r.map((PriceOffer o) => o.price).toList();
      expect(prices, isNot(contains(1930367)));
      expect(prices, isNot(contains(800)));
      expect(prices.length, 4);
    });

    test('hasil sedikit tidak dipotong harganya', () {
      final List<PriceOffer> r =
          PriceSearchService.refine('beras', <PriceOffer>[
        offer('Beras 5kg', 70000),
        offer('Beras Premium', 900000),
      ]);
      expect(r.length, 2);
    });
  });

  group('Jenis toko', () {
    test('rumah makan, kafe, SPBU tidak memakai pembanding harga online', () {
      const StoreKind restoran = StoreKind('Rumah Makan', 'x');
      const StoreKind spbu = StoreKind('SPBU', 'x');
      const StoreKind mini = StoreKind('Minimarket', 'x');
      expect(PriceLookup.supportsOnlineCompare(store('Bakso Ayu', restoran)),
          isFalse);
      expect(PriceLookup.supportsOnlineCompare(store('SPBU 1', spbu)), isFalse);
      expect(
          PriceLookup.supportsOnlineCompare(store('Indomaret', mini)), isTrue);
    });

    test('jenis ditentukan dari nama toko, bukan hanya kategori peta', () {
      String kind(String name,
              [List<String> cats = const <String>['market']]) =>
          StoreKind.fromCategories(cats, const <String>[], name: name).label;

      expect(kind('Spesialis Duren Alas Lebakharjo', <String>['grocer']),
          'Toko Sayur & Buah');
      expect(kind('Bakso Ayu', <String>['market']), 'Rumah Makan');
      expect(kind('Bengkel Abir Joss', <String>['repair facility']), 'Bengkel');
      expect(kind('Kedai Kopi Senja', <String>['shop']), 'Kafe');
      expect(kind('Apotek Sehat', <String>['shop']), 'Apotek');
      expect(
          kind('Toko Sembako Barokah', <String>['market']), 'Toko Kelontong');
      expect(kind('Konter Pulsa Maju', <String>['shop']), 'Toko Ponsel');
    });

    test('jaringan minimarket tetap Minimarket walau nama memuat kata lain',
        () {
      expect(
        StoreKind.fromCategories(
                const <String>['convenience store'], const <String>[],
                name: 'Indomaret Warung Buah')
            .label,
        'Minimarket',
      );
    });
  });
}
