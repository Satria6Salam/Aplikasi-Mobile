import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:smart_receipt/services/device_location_service.dart';
import 'package:smart_receipt/services/nearby_store_service.dart';
import 'package:smart_receipt/services/tomtom_places_client.dart';
import 'package:smart_receipt/viewmodels/nearby_stores_viewmodel.dart';

const LatLng here = LatLng(-8.1700, 112.6300);

String overpass(List<Map<String, Object?>> elements) =>
    jsonEncode(<String, Object?>{'elements': elements});

Map<String, Object?> node(
        int id, double lat, double lon, Map<String, String> tags) =>
    <String, Object?>{
      'type': 'node',
      'id': id,
      'lat': lat,
      'lon': lon,
      'tags': tags,
    };

Map<String, Object?> tomtomPoi(
  String id,
  String name,
  double lat,
  double lon, {
  List<String> categories = const <String>['convenience store'],
  String code = 'SHOP',
  Map<String, Object?>? extra,
  Map<String, Object?>? openingHours,
}) =>
    <String, Object?>{
      'type': 'POI',
      'id': id,
      'poi': <String, Object?>{
        'name': name,
        'categories': categories,
        'classifications': <Object?>[
          <String, Object?>{'code': code},
        ],
        if (openingHours != null) 'openingHours': openingHours,
        ...?extra,
      },
      'address': <String, Object?>{
        'freeformAddress': 'Jalan Raya Turen, Turen, Malang',
      },
      'position': <String, Object?>{'lat': lat, 'lon': lon},
    };

String tomtom(List<Map<String, Object?>> results) =>
    jsonEncode(<String, Object?>{'results': results});

class FakeDevice extends DeviceLocationService {
  const FakeDevice(this.result);

  final DeviceLocationResult result;

  @override
  Future<DeviceLocationResult> current({bool request = true}) async => result;
}

void main() {
  group('Overpass API: mengurai toko', () {
    test('urut dari yang terdekat, lengkap dengan jenis dan penjelasan', () {
      final List<NearbyStore> stores = NearbyStoreService.parseResponse(
        overpass(<Map<String, Object?>>[
          node(1, -8.1850, 112.6300, <String, String>{
            'shop': 'supermarket',
            'name': 'Superindo',
          }),
          node(2, -8.1710, 112.6300, <String, String>{
            'shop': 'convenience',
            'name': 'Indomaret Gondanglegi',
            'brand': 'Indomaret',
            'opening_hours': '24/7',
            'addr:street': 'Jalan Raya Gondanglegi',
            'addr:housenumber': '12',
            'addr:city': 'Kabupaten Malang',
          }),
          // Bangunan (way) memakai titik tengah "center".
          <String, Object?>{
            'type': 'way',
            'id': 3,
            'center': <String, Object?>{'lat': -8.1750, 'lon': 112.6300},
            'tags': <String, String>{
              'amenity': 'marketplace',
              'name': 'Pasar Gondanglegi',
            },
          },
          node(4, -8.1701, 112.6300, <String, String>{'shop': 'convenience'}),
        ]),
        here,
      );

      expect(
          stores.map((NearbyStore s) => s.name).toList(),
          <String>[
            'Indomaret Gondanglegi',
            'Pasar Gondanglegi',
            'Superindo',
          ],
          reason: 'toko tanpa nama dilewati; urut jarak');

      final NearbyStore indomaret = stores.first;
      expect(indomaret.kind.label, 'Minimarket');
      expect(indomaret.kind.description, contains('kebutuhan sehari-hari'));
      expect(indomaret.distanceLabel, '111 m');
      expect(indomaret.isOpen24h, isTrue);
      expect(indomaret.openingHoursLabel, 'Buka 24 jam');
      expect(
          indomaret.address, 'Jalan Raya Gondanglegi No. 12, Kabupaten Malang');
      expect(indomaret.directionsUri.toString(),
          contains('destination=-8.171%2C112.63'));

      expect(stores[1].kind.label, 'Pasar');
      expect(stores[2].distanceLabel, '1,7 km');
    });

    test('jam buka diterjemahkan ke hari Indonesia', () {
      const NearbyStore s = NearbyStore(
        id: 'node/1',
        name: 'Alfamart',
        kind: StoreKind.other,
        point: here,
        distanceMeters: 10,
        openingHours: 'Mo-Sa 07:00-22:00; Su off',
      );
      expect(s.openingHoursLabel, 'Sen-Sab 07:00-22:00, Min tutup');
    });

    test('kueri mencari toko bernama di sekitar posisi', () {
      final String q = NearbyStoreService.buildQuery(here, 500, 60);
      expect(q, contains('around:500,-8.17,112.63'));
      expect(q, contains('["shop"]["name"]'));
      expect(q, contains('marketplace'));
    });
  });

  group('TomTom Search API', () {
    test('mengurai POI: jenis, jaringan, alamat, jam buka hari ini', () {
      final DateTime today = DateTime(2026, 12, 5);
      final List<NearbyStore> stores = TomTomPlacesClient.parseResponse(
        tomtom(<Map<String, Object?>>[
          tomtomPoi('b', 'Apotek Kimia Farma', -8.1720, 112.63,
              categories: <String>['pharmacy'], code: 'PHARMACY'),
          tomtomPoi('a', 'Indomaret Turen 2', -8.1710, 112.63,
              extra: <String, Object?>{
                'brands': <Object?>[
                  <String, Object?>{'name': 'Indomaret'},
                ],
                'phone': '+62 341 123456',
              },
              openingHours: <String, Object?>{
                'timeRanges': <Object?>[
                  <String, Object?>{
                    'startTime': <String, Object?>{
                      'date': '2026-12-05',
                      'hour': 7,
                      'minute': 0
                    },
                    'endTime': <String, Object?>{
                      'date': '2026-12-05',
                      'hour': 22,
                      'minute': 0
                    },
                  },
                ],
              }),
          tomtomPoi('c', 'Pasar Turen', -8.1800, 112.63,
              categories: <String>['market'], code: 'MARKET'),
          tomtomPoi('d', 'SPBU 54.651.36', -8.1750, 112.63,
              categories: <String>['petrol station'], code: 'PETROL_STATION'),
        ]),
        here,
        today: today,
      );
      expect(stores.map((NearbyStore s) => s.name).toList(), <String>[
        'Indomaret Turen 2',
        'Apotek Kimia Farma',
        'SPBU 54.651.36',
        'Pasar Turen',
      ]);
      final NearbyStore indomaret = stores.first;
      expect(indomaret.kind.label, 'Minimarket');
      expect(indomaret.brand, 'Indomaret');
      expect(indomaret.address, 'Jalan Raya Turen, Turen, Malang');
      expect(indomaret.openingHoursLabel, 'Hari ini 07:00-22:00');
      expect(indomaret.phone, '+62 341 123456');
      expect(indomaret.source, 'TomTom');
      expect(stores[1].kind.label, 'Apotek');
      expect(stores[2].kind.label, 'SPBU');
      expect(stores[3].kind.label, 'Pasar');
    });

    test('kunci API dikirim beserta posisi, radius, dan kategori', () async {
      late Uri sent;
      final TomTomPlacesClient client = TomTomPlacesClient(
        apiKey: 'kunci-uji',
        client: MockClient((http.Request r) async {
          sent = r.url;
          return http.Response(tomtom(const <Map<String, Object?>>[]), 200);
        }),
      );
      expect(await client.search(here, radiusMeters: 2000), isEmpty);
      expect(sent.host, 'api.tomtom.com');
      expect(sent.queryParameters['key'], 'kunci-uji');
      expect(sent.queryParameters['radius'], '2000');
      expect(sent.queryParameters['lat'], '-8.17');
      expect(sent.queryParameters['categorySet'], contains('7332'));
    });

    test('TomTom gagal (kunci salah): cadangan OpenStreetMap dipakai',
        () async {
      final List<String> hosts = <String>[];
      final http.Client mock = MockClient((http.Request r) async {
        hosts.add(r.url.host);
        if (r.url.host == 'api.tomtom.com') {
          return http.Response('{"errorText":"Developer Inactive"}', 403);
        }
        return http.Response(
            overpass(<Map<String, Object?>>[
              node(1, -8.1705, 112.63,
                  <String, String>{'shop': 'convenience', 'name': 'Alfamart'}),
            ]),
            200);
      });
      final NearbyStoreService service = NearbyStoreService(
        client: mock,
        endpoints: <String>['https://osm.test/api'],
        tomtom: TomTomPlacesClient(apiKey: 'salah', client: mock),
      );
      final List<NearbyStore> found = await service.search(here);
      expect(hosts, <String>['api.tomtom.com', 'osm.test']);
      expect(found.single.source, 'OpenStreetMap');
    });

    test('tanpa API key: langsung OpenStreetMap', () async {
      final List<String> hosts = <String>[];
      final http.Client mock = MockClient((http.Request r) async {
        hosts.add(r.url.host);
        return http.Response(overpass(const <Map<String, Object?>>[]), 200);
      });
      final NearbyStoreService service = NearbyStoreService(
        client: mock,
        endpoints: <String>['https://osm.test/api'],
        tomtom: TomTomPlacesClient(apiKey: '', client: mock),
      );
      await service.search(here);
      expect(hosts, <String>['osm.test']);
    });
  });

  group('NearbyStoreService ke server', () {
    test('server pertama sibuk: beralih ke server cadangan', () async {
      final List<String> hosts = <String>[];
      final NearbyStoreService service = NearbyStoreService(
        endpoints: <String>['https://a.test/api', 'https://b.test/api'],
        client: MockClient((http.Request r) async {
          hosts.add(r.url.host);
          expect(r.headers['User-Agent'], NearbyStoreService.userAgent);
          if (r.url.host == 'a.test') return http.Response('busy', 429);
          return http.Response(
              overpass(<Map<String, Object?>>[
                node(1, -8.1705, 112.6300, <String, String>{
                  'shop': 'convenience',
                  'name': 'Alfamart'
                }),
              ]),
              200);
        }),
      );
      final List<NearbyStore> found = await service.search(here);
      expect(hosts, <String>['a.test', 'b.test']);
      expect(found.single.name, 'Alfamart');
    });

    test('server rusak menjawab 200 berisi HTML/galat: coba server lain',
        () async {
      final List<String> hosts = <String>[];
      final NearbyStoreService service = NearbyStoreService(
        endpoints: <String>[
          'https://a.test/api',
          'https://b.test/api',
          'https://c.test/api',
        ],
        client: MockClient((http.Request r) async {
          hosts.add(r.url.host);
          return switch (r.url.host) {
            'a.test' => http.Response(
                '<html><p>Error: runtime error: open64</p></html>', 200),
            'b.test' => http.Response(
                jsonEncode(<String, Object?>{
                  'elements': <Object?>[],
                  'remark': 'runtime error: Query timed out',
                }),
                200),
            _ => http.Response(
                overpass(<Map<String, Object?>>[
                  node(1, -8.1705, 112.63, <String, String>{
                    'shop': 'convenience',
                    'name': 'Alfamart'
                  }),
                ]),
                200),
          };
        }),
      );
      final List<NearbyStore> found = await service.search(here);
      expect(hosts, <String>['a.test', 'b.test', 'c.test']);
      expect(found.single.name, 'Alfamart');
    });

    test('tanpa internet (dibungkus ClientException): pesan jelas', () async {
      final NearbyStoreService service = NearbyStoreService(
        client: MockClient((http.Request _) async => throw http.ClientException(
            'SocketException: Connection failed (OS Error: Network is unreachable)')),
      );
      await expectLater(
        service.search(here),
        throwsA(isA<NearbyStoreException>().having(
            (NearbyStoreException e) => e.message,
            'message',
            'Tidak ada koneksi internet.')),
      );
    });

    test('tanpa internet: pesan jelas', () async {
      final NearbyStoreService service = NearbyStoreService(
        client: MockClient(
            (http.Request _) async => throw const SocketException('offline')),
      );
      await expectLater(
        service.search(here),
        throwsA(isA<NearbyStoreException>().having(
            (NearbyStoreException e) => e.message,
            'message',
            'Tidak ada koneksi internet.')),
      );
    });
  });

  group('NearbyStoresViewModel', () {
    NearbyStoreService serviceWith(
      DeviceLocationResult gps,
      List<Map<String, Object?>> elements, {
      List<int>? radii,
    }) =>
        NearbyStoreService(
          device: FakeDevice(gps),
          client: MockClient((http.Request r) async {
            final String q = Uri.decodeQueryComponent(r.body);
            final RegExpMatch m = RegExp(r'around:(\d+)').firstMatch(q)!;
            radii?.add(int.parse(m.group(1)!));
            return http.Response(overpass(elements), 200);
          }),
        );

    test('membaca GPS lalu menampilkan toko; filter jenis', () async {
      final NearbyStoresViewModel vm = NearbyStoresViewModel(
        service: serviceWith(
          const DeviceLocationResult(
              LocationAccess.granted, DevicePosition(here, 12)),
          <Map<String, Object?>>[
            node(1, -8.1705, 112.63,
                <String, String>{'shop': 'convenience', 'name': 'Alfamart'}),
            node(2, -8.1708, 112.63,
                <String, String>{'shop': 'convenience', 'name': 'Indomaret'}),
            node(3, -8.1720, 112.63,
                <String, String>{'amenity': 'pharmacy', 'name': 'Apotek K24'}),
          ],
        ),
      );
      await vm.load();

      expect(vm.status, NearbyStatus.ready);
      expect(vm.stores, hasLength(3));
      expect(vm.kinds, <String>['Minimarket', 'Apotek']);
      vm.setKindFilter('Apotek');
      expect(vm.stores.single.name, 'Apotek K24');
      vm.setKindFilter('Apotek');
      expect(vm.stores, hasLength(3), reason: 'ketuk lagi = hapus filter');
    });

    test('tidak ada toko: radius diperluas otomatis sampai ketemu', () async {
      final List<int> radii = <int>[];
      final NearbyStoresViewModel vm = NearbyStoresViewModel(
        service: NearbyStoreService(
          device: const FakeDevice(DeviceLocationResult(
              LocationAccess.granted, DevicePosition(here, 12))),
          client: MockClient((http.Request r) async {
            final String q = Uri.decodeQueryComponent(r.body);
            final int radius =
                int.parse(RegExp(r'around:(\d+)').firstMatch(q)!.group(1)!);
            radii.add(radius);
            return http.Response(
                overpass(<Map<String, Object?>>[
                  if (radius >= 5000)
                    node(1, -8.2000, 112.63, <String, String>{
                      'shop': 'convenience',
                      'name': 'Indomaret Turen 2',
                    }),
                ]),
                200);
          }),
        ),
      );
      await vm.load();
      expect(radii, <int>[1000, 2000, 5000]);
      expect(vm.radius, 5000);
      expect(vm.expandedFrom, 1000);
      expect(vm.stores.single.name, 'Indomaret Turen 2');
    });

    test('radius dipilih sendiri: tidak diperluas, hasil kosong apa adanya',
        () async {
      final List<int> radii = <int>[];
      final NearbyStoresViewModel vm = NearbyStoresViewModel(
        service: serviceWith(
          const DeviceLocationResult(
              LocationAccess.granted, DevicePosition(here, 12)),
          const <Map<String, Object?>>[],
          radii: radii,
        ),
      );
      await vm.load();
      expect(radii, <int>[1000, 2000, 5000, 10000],
          reason: 'saat dibuka diperluas sampai radius terbesar');
      expect(vm.expandedFrom, isNull, reason: 'tetap kosong');
      radii.clear();
      await vm.setRadius(2000);
      expect(radii, <int>[2000]);
      expect(vm.stores, isEmpty);
      expect(vm.status, NearbyStatus.ready);
    });

    test('GPS mati: pesan dan tombol ke pengaturan', () async {
      final NearbyStoresViewModel vm = NearbyStoresViewModel(
        service: serviceWith(
          const DeviceLocationResult(LocationAccess.serviceDisabled),
          const <Map<String, Object?>>[],
        ),
      );
      await vm.load();
      expect(vm.status, NearbyStatus.failed);
      expect(vm.message, contains('GPS sedang mati'));
      expect(vm.needsLocationSettings, isTrue);
    });
  });
}
