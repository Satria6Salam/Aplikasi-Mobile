import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import 'device_location_service.dart';
import 'ocr_space_client.dart' show OcrSpaceClient;
import 'tomtom_places_client.dart';

/// Kesalahan pencarian toko dengan pesan yang aman ditampilkan.
class NearbyStoreException implements Exception {
  const NearbyStoreException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Jenis toko beserta penjelasannya untuk pengguna.
class StoreKind {
  const StoreKind(this.label, this.description);

  final String label;
  final String description;

  static const StoreKind other = StoreKind(
    'Toko',
    'Tempat belanja di sekitar Anda.',
  );

  /// Jenis dari tag OpenStreetMap `shop` / `amenity`.
  static StoreKind of(Map<String, String> tags) {
    final String? shop = tags['shop'];
    final String? amenity = tags['amenity'];
    return _shops[shop] ?? _amenities[amenity] ?? other;
  }

  /// Jenis dari kategori TomTom (mis. "convenience store", "pharmacy")
  /// dan kode klasifikasinya (mis. "SHOP", "PETROL_STATION").
  static StoreKind fromCategories(
    List<String> categories,
    List<String> codes, {
    String name = '',
  }) {
    final String text = categories.join(' ').toLowerCase();
    final String n = name.toLowerCase();
    bool has(List<String> words) => words.any(text.contains);
    if (has(<String>['convenience']) ||
        RegExp(r'indomaret|alfamart|alfamidi|circle k|lawson').hasMatch(n)) {
      return _shops['convenience']!;
    }
    final StoreKind? byName = _fromName(n);
    if (byName != null) return byName;
    if (has(<String>['supermarket', 'hypermarket'])) {
      return _shops['supermarket']!;
    }
    if (has(<String>['department store'])) return _shops['department_store']!;
    if (has(<String>['shopping center', 'shopping centre', 'mall']) ||
        codes.contains('SHOPPING_CENTER')) {
      return _shops['mall']!;
    }
    if (has(<String>['pharmac', 'drugstore', 'chemist']) ||
        codes.contains('PHARMACY')) {
      return _amenities['pharmacy']!;
    }
    if (has(<String>['petrol', 'fuel', 'gas station']) ||
        codes.contains('PETROL_STATION')) {
      return _amenities['fuel']!;
    }
    if (has(<String>['bakery', 'bakeries', 'baker'])) return _shops['bakery']!;
    if (has(<String>['fast food'])) return _amenities['fast_food']!;
    if (has(<String>['café', 'cafe', 'coffee']) || codes.contains('CAFE_PUB')) {
      return _amenities['cafe']!;
    }
    if (has(<String>['restaurant']) || codes.contains('RESTAURANT')) {
      return _amenities['restaurant']!;
    }
    if (has(<String>['mobile phone'])) return _shops['mobile_phone']!;
    if (has(<String>['electronic', 'computer'])) return _shops['electronics']!;
    if (has(<String>['clothing', 'fashion', 'shoe'])) return _shops['clothes']!;
    if (has(<String>['hardware', 'construction', 'diy'])) {
      return _shops['hardware']!;
    }
    if (has(<String>['stationer', 'book'])) return _shops['stationery']!;
    if (has(<String>['fruit', 'vegetable', 'greengrocer'])) {
      return _shops['greengrocer']!;
    }
    if (has(<String>['butcher', 'meat'])) return _shops['butcher']!;
    if (has(<String>['market']) || codes.contains('MARKET')) {
      return _amenities['marketplace']!;
    }
    if (has(<String>['grocer', 'food', 'general store', 'delicatessen'])) {
      return _shops['general']!;
    }
    if (has(<String>['newsagent', 'tobacco'])) return _shops['kiosk']!;
    if (has(<String>['beauty', 'hairdresser', 'barber'])) {
      return _services['beauty']!;
    }
    if (has(<String>['laundry', 'dry clean'])) return _services['laundry']!;
    if (has(<String>['tailor'])) return _services['tailor']!;
    if (has(<String>['florist'])) return _services['florist']!;
    if (has(<String>['toys'])) return _services['toys']!;
    return other;
  }

  /// Jenis dari nama toko. Nama biasanya lebih jujur daripada kategori data
  /// peta, yang sering memasukkan semua warung ke "toko kelontong"
  /// ("Spesialis Duren" bukan toko kelontong, "Bengkel" bukan toko).
  /// Urutan menentukan: pola yang lebih khusus ada di atas.
  static final List<(RegExp, String, String)> _nameRules =
      <(RegExp, String, String)>[
    (
      RegExp(
          r'\b(?:bengkel|tambal ban|servis|service motor|cuci (?:motor|mobil)|variasi)\b'),
      'services',
      'workshop'
    ),
    (
      RegExp(r'\b(?:apotek|apotik|farmasi|pharmacy)\b'),
      'amenities',
      'pharmacy'
    ),
    (RegExp(r'\b(?:laundry|londri)\b'), 'services', 'laundry'),
    (RegExp(r'\b(?:salon|barber|barbershop|cukur)\b'), 'services', 'beauty'),
    (RegExp(r'\b(?:kopi|coffee|cafe|kafe|warkop)\b'), 'amenities', 'cafe'),
    (
      RegExp(
          r'\b(?:bakso|baso|mie ayam|mi ayam|bakmi|bakmie|soto|rawon|pecel|penyetan|geprek|sate|nasi|warteg|depot|rumah makan|resto|restoran|ayam goreng|seafood|pizza|burger|gado|lalapan|kuliner|katering|catering)\b'),
      'amenities',
      'restaurant'
    ),
    (RegExp(r'\b(?:roti|bakery|kue|donat|cake)\b'), 'shops', 'bakery'),
    (
      RegExp(r'\b(?:buah|durian|duren|sayur|sayuran)\b'),
      'shops',
      'greengrocer'
    ),
    (
      RegExp(r'\b(?:daging|ayam potong|frozen food|ikan segar)\b'),
      'shops',
      'butcher'
    ),
    (
      RegExp(r'\b(?:fotokopi|fotocopy|photocopy|atk|alat tulis|percetakan)\b'),
      'shops',
      'stationery'
    ),
    (
      RegExp(r'\b(?:pulsa|konter|counter|cell|ponsel|handphone)\b'),
      'shops',
      'mobile_phone'
    ),
    (RegExp(r'\b(?:bangunan|material|besi)\b|\btb\.'), 'shops', 'hardware'),
    (
      RegExp(
          r'\b(?:butik|fashion|distro|hijab|busana|konveksi|baju|pakaian)\b'),
      'shops',
      'clothes'
    ),
    (
      RegExp(r'\b(?:toserba|swalayan|grosir|supermarket)\b'),
      'shops',
      'supermarket'
    ),
    (RegExp(r'\bkios\b'), 'shops', 'kiosk'),
    (RegExp(r'\b(?:kelontong|sembako|warung)\b'), 'shops', 'general'),
  ];

  static StoreKind? _fromName(String n) {
    for (final (RegExp pattern, String group, String key) in _nameRules) {
      if (!pattern.hasMatch(n)) continue;
      return switch (group) {
        'services' => _services[key],
        'amenities' => _amenities[key],
        _ => _shops[key],
      };
    }
    return null;
  }

  static const Map<String, StoreKind> _services = <String, StoreKind>{
    'workshop':
        StoreKind('Bengkel', 'Servis, tambal ban, dan suku cadang kendaraan.'),
    'beauty': StoreKind('Salon & Kecantikan',
        'Potong rambut, perawatan wajah, dan produk kecantikan.'),
    'laundry': StoreKind('Laundry', 'Jasa cuci dan setrika pakaian kiloan.'),
    'tailor': StoreKind('Penjahit', 'Jahit dan permak pakaian.'),
    'florist':
        StoreKind('Toko Bunga', 'Bunga segar, buket, dan karangan bunga.'),
    'toys': StoreKind('Toko Mainan', 'Mainan dan permainan anak.'),
  };

  static const Map<String, StoreKind> _shops = <String, StoreKind>{
    'convenience': StoreKind('Minimarket',
        'Toko swalayan kecil untuk kebutuhan sehari-hari: makanan ringan, minuman, sabun, dan pulsa.'),
    'supermarket': StoreKind('Supermarket',
        'Swalayan besar dengan bahan makanan segar, kebutuhan rumah tangga, dan harga grosir.'),
    'department_store': StoreKind('Toserba',
        'Toko serba ada: pakaian, perlengkapan rumah, dan kebutuhan lain dalam satu gedung.'),
    'mall': StoreKind('Mal', 'Pusat perbelanjaan dengan banyak toko.'),
    'general': StoreKind('Toko Kelontong',
        'Toko kebutuhan pokok sehari-hari, biasanya milik warga sekitar.'),
    'kiosk':
        StoreKind('Kios', 'Kios kecil: minuman, rokok, dan makanan ringan.'),
    'variety_store': StoreKind('Toko Serba Ada',
        'Aneka barang murah: perabot, alat tulis, dan perlengkapan rumah.'),
    'bakery': StoreKind('Toko Roti', 'Roti, kue, dan jajanan.'),
    'greengrocer': StoreKind('Toko Sayur & Buah', 'Sayur dan buah segar.'),
    'butcher': StoreKind('Toko Daging', 'Daging dan ayam segar.'),
    'chemist': StoreKind(
        'Toko Kosmetik & Obat', 'Perawatan diri, kosmetik, dan obat bebas.'),
    'clothes': StoreKind('Toko Pakaian', 'Pakaian dan aksesori.'),
    'electronics':
        StoreKind('Toko Elektronik', 'Perangkat dan aksesori elektronik.'),
    'mobile_phone': StoreKind('Toko Ponsel', 'Ponsel, pulsa, dan aksesori.'),
    'hardware': StoreKind('Toko Bangunan', 'Alat dan bahan bangunan.'),
    'stationery':
        StoreKind('Toko Alat Tulis', 'Alat tulis, fotokopi, dan cetak.'),
  };

  static const Map<String, StoreKind> _amenities = <String, StoreKind>{
    'marketplace': StoreKind('Pasar',
        'Pasar tradisional: bahan makanan segar dengan harga yang bisa ditawar.'),
    'pharmacy':
        StoreKind('Apotek', 'Obat resep, obat bebas, dan alat kesehatan.'),
    'cafe': StoreKind('Kafe', 'Kopi, minuman, dan makanan ringan.'),
    'restaurant':
        StoreKind('Rumah Makan', 'Makanan berat untuk makan di tempat.'),
    'fast_food':
        StoreKind('Makanan Cepat Saji', 'Makanan siap saji dan bawa pulang.'),
    'fuel': StoreKind('SPBU', 'Stasiun pengisian bahan bakar.'),
  };
}

/// Satu toko di sekitar pengguna.
class NearbyStore {
  const NearbyStore({
    required this.id,
    required this.name,
    required this.kind,
    required this.point,
    required this.distanceMeters,
    this.brand,
    this.address,
    this.openingHours,
    this.phone,
    this.website,
    this.source = 'OpenStreetMap',
  });

  /// ID OpenStreetMap ("node/123").
  final String id;
  final String name;
  final StoreKind kind;
  final LatLng point;
  final double distanceMeters;
  final String? brand;
  final String? address;

  /// Jam buka sesuai OpenStreetMap, mis. "Mo-Su 07:00-22:00" atau "24/7".
  final String? openingHours;
  final String? phone;
  final String? website;

  /// Sumber data: "TomTom" atau "OpenStreetMap".
  final String source;

  bool get isOpen24h => openingHours?.trim() == '24/7';

  /// Jarak yang enak dibaca: "120 m" atau "1,4 km".
  String get distanceLabel => distanceMeters < 1000
      ? '${distanceMeters.round()} m'
      : '${(distanceMeters / 1000).toStringAsFixed(1).replaceAll('.', ',')} km';

  /// Jam buka dalam bahasa Indonesia (singkatan hari diterjemahkan).
  String? get openingHoursLabel {
    final String? raw = openingHours?.trim();
    if (raw == null || raw.isEmpty) return null;
    if (raw == '24/7') return 'Buka 24 jam';
    const Map<String, String> days = <String, String>{
      'Mo': 'Sen',
      'Tu': 'Sel',
      'We': 'Rab',
      'Th': 'Kam',
      'Fr': 'Jum',
      'Sa': 'Sab',
      'Su': 'Min',
      'PH': 'Libur',
      'off': 'tutup',
    };
    String text = raw;
    days.forEach((String en, String id) {
      text = text.replaceAll(RegExp('\\b$en\\b'), id);
    });
    return text.replaceAll(';', ',');
  }

  /// Tautan rute Google Maps ke toko ini.
  Uri get directionsUri =>
      Uri.https('www.google.com', '/maps/dir/', <String, String>{
        'api': '1',
        'destination': '${point.latitude},${point.longitude}',
      });
}

/// Pencari toko di sekitar posisi HP. Sumber utama TomTom Search API (bila
/// API key diisi); cadangannya Overpass API (OpenStreetMap), gratis tanpa
/// API key.
class NearbyStoreService {
  NearbyStoreService({
    http.Client? client,
    DeviceLocationService device = const DeviceLocationService(),
    List<String>? endpoints,
    TomTomPlacesClient? tomtom,
    this.timeout = const Duration(seconds: 30),
  })  : _client = client ?? http.Client(),
        _tomtom = tomtom,
        _device = device,
        _endpoints = endpoints ??
            const <String>[
              'https://overpass.private.coffee/api/interpreter',
              'https://overpass-api.de/api/interpreter',
              'https://maps.mail.ru/osm/tools/overpass/api/interpreter',
            ];

  static const String userAgent = 'SmartReceipt/1.0 (aplikasi tugas kuliah)';
  static const Distance _distance = Distance();

  final http.Client _client;
  final TomTomPlacesClient? _tomtom;
  final DeviceLocationService _device;
  final List<String> _endpoints;
  final Duration timeout;

  /// Posisi HP sekarang (meminta izin lokasi bila perlu).
  Future<DeviceLocationResult> currentPosition() => _device.current();

  Future<bool> openLocationSettings() => _device.openSettings();

  /// Toko dalam [radiusMeters] dari [center], terdekat lebih dulu.
  Future<List<NearbyStore>> search(
    LatLng center, {
    int radiusMeters = 1000,
    int limit = 60,
  }) async {
    final TomTomPlacesClient? tomtom = _tomtom;
    if (tomtom == null || !tomtom.isConfigured) {
      return _searchOsm(center, radiusMeters, limit);
    }
    try {
      return await tomtom.search(center, radiusMeters: radiusMeters);
    } on NearbyStoreException catch (e) {
      if (e.message == _offline) rethrow;
      // TomTom gagal (kunci salah, kuota habis, server bermasalah):
      // pakai OpenStreetMap sebagai cadangan.
      debugPrint('[NearbyStore] TomTom gagal: ${e.message}; pakai OSM.');
      try {
        return await _searchOsm(center, radiusMeters, limit);
      } on NearbyStoreException {
        throw NearbyStoreException(
            '${e.message} Server cadangan OpenStreetMap juga gagal.');
      }
    }
  }

  static const String _offline = 'Tidak ada koneksi internet.';

  /// Pencarian di OpenStreetMap lewat Overpass API.
  Future<List<NearbyStore>> _searchOsm(
    LatLng center,
    int radiusMeters,
    int limit,
  ) async {
    final String query = buildQuery(center, radiusMeters, limit);
    NearbyStoreException? lastError;
    // Server Overpass kadang penuh: coba server cadangan.
    for (final String endpoint in _endpoints) {
      try {
        final http.Response response = await _client.post(
          Uri.parse(endpoint),
          headers: <String, String>{'User-Agent': userAgent},
          body: <String, String>{'data': query},
        ).timeout(timeout);
        if (response.statusCode == 200) {
          // Server yang rusak kadang menjawab 200 berisi halaman galat:
          // anggap gagal dan coba server berikutnya.
          return parseResponse(utf8.decode(response.bodyBytes), center);
        }
        lastError = NearbyStoreException(
            response.statusCode == 429 || response.statusCode >= 500
                ? 'Server peta sedang sibuk. Coba lagi sebentar.'
                : 'Server peta menolak permintaan (${response.statusCode}).');
      } on SocketException {
        throw const NearbyStoreException('Tidak ada koneksi internet.');
      } on TimeoutException {
        lastError =
            const NearbyStoreException('Server peta terlalu lama merespons.');
      } on NearbyStoreException catch (e) {
        lastError = e;
      } on http.ClientException catch (e) {
        if (OcrSpaceClient.isOfflineError(e)) {
          throw const NearbyStoreException('Tidak ada koneksi internet.');
        }
        lastError =
            const NearbyStoreException('Gagal menghubungi server peta.');
      } on Exception {
        lastError =
            const NearbyStoreException('Gagal menghubungi server peta.');
      }
    }
    throw lastError ??
        const NearbyStoreException('Gagal menghubungi server peta.');
  }

  /// Kueri Overpass QL: tempat belanja di sekitar [center].
  @visibleForTesting
  static String buildQuery(LatLng center, int radiusMeters, int limit) {
    final String around =
        'around:$radiusMeters,${center.latitude},${center.longitude}';
    return '[out:json][timeout:25];\n'
        '(\n'
        '  nwr($around)["shop"]["name"];\n'
        '  nwr($around)["amenity"~"^(marketplace|pharmacy|cafe|restaurant|fast_food|fuel)\$"]["name"];\n'
        ');\n'
        'out center tags $limit;';
  }

  /// Mengurai jawaban Overpass menjadi daftar toko terurut jarak.
  @visibleForTesting
  static List<NearbyStore> parseResponse(String body, LatLng center) {
    final Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      throw const NearbyStoreException('Jawaban server peta tidak dikenali.');
    }
    if (decoded is! Map<String, Object?>) {
      throw const NearbyStoreException('Jawaban server peta tidak dikenali.');
    }
    final List<Object?>? rawElements = decoded['elements'] as List<Object?>?;
    final String remark = '${decoded['remark'] ?? ''}';
    if (rawElements == null ||
        (rawElements.isEmpty && remark.toLowerCase().contains('error'))) {
      // Mis. "runtime error: Query timed out": hasil kosong bukan berarti
      // tidak ada toko.
      throw const NearbyStoreException('Server peta sedang bermasalah.');
    }
    final List<Object?> elements = rawElements;
    final List<NearbyStore> stores = <NearbyStore>[];
    final Set<String> seen = <String>{};
    for (final Object? e in elements) {
      if (e is! Map<String, Object?>) continue;
      final Map<String, String> tags = <String, String>{
        for (final MapEntry<String, Object?> t
            in ((e['tags'] as Map<String, Object?>?) ??
                    const <String, Object?>{})
                .entries)
          t.key: '${t.value}',
      };
      final String name = (tags['name'] ?? '').trim();
      if (name.isEmpty) continue;
      final Map<String, Object?>? c = e['center'] as Map<String, Object?>?;
      final num? lat = (e['lat'] ?? c?['lat']) as num?;
      final num? lon = (e['lon'] ?? c?['lon']) as num?;
      if (lat == null || lon == null) continue;
      final LatLng point = LatLng(lat.toDouble(), lon.toDouble());
      final String id = '${e['type']}/${e['id']}';
      if (!seen.add(id)) continue;
      stores.add(NearbyStore(
        id: id,
        name: name,
        kind: StoreKind.of(tags),
        point: point,
        distanceMeters: _distance.as(LengthUnit.Meter, center, point),
        brand: tags['brand'],
        address: _addressOf(tags),
        openingHours: tags['opening_hours'],
        phone: tags['phone'] ?? tags['contact:phone'],
        website: tags['website'] ?? tags['contact:website'],
      ));
    }
    stores.sort((NearbyStore a, NearbyStore b) =>
        a.distanceMeters.compareTo(b.distanceMeters));
    return stores;
  }

  static String? _addressOf(Map<String, String> tags) {
    final String? full = tags['addr:full'];
    if (full != null && full.trim().isNotEmpty) return full.trim();
    final String? street = tags['addr:street'];
    final String? no = tags['addr:housenumber'];
    final List<String> parts = <String>[
      if (street != null) no == null ? street : '$street No. $no',
      for (final String key in <String>[
        'addr:village',
        'addr:subdistrict',
        'addr:district',
        'addr:city',
      ])
        if ((tags[key] ?? '').trim().isNotEmpty) tags[key]!.trim(),
    ];
    return parts.isEmpty ? null : parts.join(', ');
  }
}
