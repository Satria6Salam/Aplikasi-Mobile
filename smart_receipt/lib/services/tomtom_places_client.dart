import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import 'nearby_store_service.dart';
import 'ocr_space_client.dart' show OcrSpaceClient;

/// Klien TomTom Search API, "Nearby Search"
/// (https://developer.tomtom.com/search-api): tempat belanja di sekitar
/// sebuah titik, dari data peta komersial TomTom.
///
/// Paket gratis: 2.500 permintaan per hari, cukup daftar tanpa kartu
/// kredit. Kunci diberikan saat build:
/// `flutter run --dart-define=TOMTOM_API_KEY=kunci_anda`.
/// Tanpa kunci, aplikasi hanya memakai OpenStreetMap (Overpass API).
class TomTomPlacesClient {
  TomTomPlacesClient({
    http.Client? client,
    String? apiKey,
    this.endpoint = 'https://api.tomtom.com/search/2/nearbySearch/.json',
    this.timeout = const Duration(seconds: 20),
  })  : _client = client ?? http.Client(),
        apiKey = apiKey ?? configuredKey;

  /// Kunci dari `--dart-define=TOMTOM_API_KEY=...`.
  static const String configuredKey = String.fromEnvironment('TOMTOM_API_KEY');

  /// Kategori POI TomTom: pasar & swalayan, toko, apotek, SPBU, rumah
  /// makan, kafe, pusat perbelanjaan.
  static const String categorySet = '7332,9361,7326,7311,7315,9376,7373';

  static const String source = 'TomTom';

  final http.Client _client;
  final String apiKey;
  final String endpoint;
  final Duration timeout;

  bool get isConfigured => apiKey.trim().isNotEmpty;

  /// Toko dalam [radiusMeters] dari [center], terdekat lebih dulu.
  Future<List<NearbyStore>> search(
    LatLng center, {
    int radiusMeters = 1000,
    int limit = 100,
  }) async {
    final Uri uri =
        Uri.parse(endpoint).replace(queryParameters: <String, String>{
      'key': apiKey,
      'lat': '${center.latitude}',
      'lon': '${center.longitude}',
      'radius': '$radiusMeters',
      'limit': '${limit.clamp(1, 100)}',
      'categorySet': categorySet,
      'language': 'id-ID',
      'openingHours': 'nextSevenDays',
    });
    final http.Response response;
    try {
      response = await _client.get(uri).timeout(timeout);
    } on SocketException {
      throw const NearbyStoreException('Tidak ada koneksi internet.');
    } on TimeoutException {
      throw const NearbyStoreException('Server TomTom terlalu lama merespons.');
    } on http.ClientException catch (e) {
      throw NearbyStoreException(OcrSpaceClient.isOfflineError(e)
          ? 'Tidak ada koneksi internet.'
          : 'Gagal menghubungi server TomTom.');
    }
    switch (response.statusCode) {
      case 200:
        return parseResponse(utf8.decode(response.bodyBytes), center,
            today: DateTime.now());
      case 401:
      case 403:
        throw const NearbyStoreException('API key TomTom tidak valid.');
      case 429:
        throw const NearbyStoreException(
            'Kuota harian TomTom habis. Coba lagi besok.');
      default:
        throw NearbyStoreException(
            'Server TomTom menolak permintaan (${response.statusCode}).');
    }
  }

  /// Mengurai jawaban Nearby Search menjadi daftar toko terurut jarak.
  @visibleForTesting
  static List<NearbyStore> parseResponse(
    String body,
    LatLng center, {
    required DateTime today,
  }) {
    final Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      throw const NearbyStoreException('Jawaban server TomTom tidak dikenali.');
    }
    if (decoded is! Map<String, Object?> || decoded['results'] is! List) {
      throw const NearbyStoreException('Jawaban server TomTom tidak dikenali.');
    }
    const Distance distance = Distance();
    final List<NearbyStore> stores = <NearbyStore>[];
    for (final Object? r in decoded['results'] as List<Object?>) {
      if (r is! Map<String, Object?>) continue;
      final Map<String, Object?> poi = _map(r['poi']);
      final String name = '${poi['name'] ?? ''}'.trim();
      final Map<String, Object?> pos = _map(r['position']);
      final num? lat = pos['lat'] as num?;
      final num? lon = pos['lon'] as num?;
      if (name.isEmpty || lat == null || lon == null) continue;
      final LatLng point = LatLng(lat.toDouble(), lon.toDouble());

      final List<String> categories = <String>[
        for (final Object? c in _list(poi['categories'])) '$c',
      ];
      final List<String> codes = <String>[
        for (final Object? c in _list(poi['classifications']))
          '${_map(c)['code'] ?? ''}',
      ];
      final List<Object?> brands = _list(poi['brands']);
      final String? brand =
          brands.isEmpty ? null : _text(_map(brands.first)['name']);
      final String? address = addressOf(_map(r['address']));
      final String? website = trustedWebsite(_text(poi['url']), name);

      stores.add(NearbyStore(
        id: 'tomtom/${r['id']}',
        name: name,
        kind: StoreKind.fromCategories(categories, codes, name: name),
        point: point,
        distanceMeters: distance.as(LengthUnit.Meter, center, point),
        brand: brand,
        address: address,
        openingHours: _todayHours(_map(poi['openingHours']), today),
        phone: _text(poi['phone']),
        website: website,
        source: source,
      ));
    }
    stores.sort((NearbyStore a, NearbyStore b) =>
        a.distanceMeters.compareTo(b.distanceMeters));
    return stores;
  }

  /// Alamat dari kolom terstruktur TomTom. Teks bebasnya (`freeformAddress`)
  /// memberi label sendiri yang sering keliru untuk Indonesia, mis. "Kecamatan
  /// Malang" padahal tempatnya Gondanglegi (Kabupaten Malang). Kolom
  /// terstruktur dipakai tanpa label wilayah agar tidak menyesatkan.
  @visibleForTesting
  static String? addressOf(Map<String, Object?> a) {
    final String? street = _text(a['streetName']);
    final String? number = _text(a['streetNumber']);
    final String? area = _text(a['municipalitySubdivision']);
    final String? city = _text(a['municipality']);
    final String? province = _text(a['countrySubdivision']);
    final String? postal = _text(a['postalCode']);
    if (street == null && area == null && city == null) {
      return _text(a['freeformAddress']);
    }
    final List<String> parts = <String>[];
    void add(String? p) {
      if (p == null) return;
      if (parts.any((String x) => x.toLowerCase() == p.toLowerCase())) return;
      parts.add(p);
    }

    add(street == null
        ? null
        : (number == null ? street : '$street No. $number'));
    add(area);
    add(city);
    final String regional = <String>[
      if (province != null) province,
      if (postal != null) postal,
    ].join(' ');
    if (regional.isNotEmpty) parts.add(regional);
    return parts.join(', ');
  }

  /// Situs resmi toko, atau null bila tidak meyakinkan. Data peta kadang
  /// memuat tautan halaman produk atau direktori yang tidak berhubungan
  /// dengan toko; situs hanya dipakai bila domainnya memuat nama toko atau
  /// berasal dari media sosial/pemesanan yang dikenal.
  @visibleForTesting
  static String? trustedWebsite(String? url, String storeName) {
    if (url == null) return null;
    final Uri? uri =
        Uri.tryParse(url.startsWith('http') ? url : 'https://$url');
    final String host =
        (uri?.host ?? '').toLowerCase().replaceFirst('www.', '');
    if (host.isEmpty) return null;
    const List<String> known = <String>[
      'instagram.com',
      'facebook.com',
      'tiktok.com',
      'linktr.ee',
      'wa.me',
      'gofood.link',
      'gofood.co.id',
      'grab.com',
      'shopee.co.id',
      'tokopedia.com',
      'indomaret.co.id',
      'alfamart.co.id',
      'google.com',
      'goo.gl',
      'maps.app.goo.gl',
    ];
    if (known.any((String k) => host == k || host.endsWith('.$k'))) return url;
    final String compact = host.replaceAll(RegExp(r'[^a-z0-9]'), '');
    final List<String> tokens = storeName
        .toLowerCase()
        .split(RegExp(r'[^a-z0-9]+'))
        .where((String t) => t.length >= 4)
        .toList();
    return tokens.any(compact.contains) ? url : null;
  }

  /// Jam buka hari ini dari `openingHours.timeRanges`, mis.
  /// "Hari ini 07:00-22:00", atau "24/7" bila buka sepanjang minggu.
  static String? _todayHours(Map<String, Object?> hours, DateTime today) {
    final List<Object?> ranges = _list(hours['timeRanges']);
    if (ranges.isEmpty) return null;
    final List<String> parts = <String>[];
    for (final Object? range in ranges) {
      final Map<String, Object?> start = _map(_map(range)['startTime']);
      final Map<String, Object?> end = _map(_map(range)['endTime']);
      final DateTime? s = _moment(start);
      final DateTime? e = _moment(end);
      if (s == null || e == null) continue;
      if (e.difference(s).inDays >= 6) return '24/7';
      final DateTime day = DateTime(today.year, today.month, today.day);
      if (DateTime(s.year, s.month, s.day) != day) continue;
      final String endText =
          e.day != s.day && e.hour == 0 && e.minute == 0 ? '24:00' : _hhmm(e);
      parts.add('${_hhmm(s)}-$endText');
    }
    if (parts.isEmpty) return null;
    if (parts.length == 1 && parts.single == '00:00-24:00') return '24/7';
    return 'Hari ini ${parts.join(', ')}';
  }

  static DateTime? _moment(Map<String, Object?> m) {
    final DateTime? date = DateTime.tryParse('${m['date'] ?? ''}');
    if (date == null) return null;
    return DateTime(date.year, date.month, date.day,
        (m['hour'] as num?)?.toInt() ?? 0, (m['minute'] as num?)?.toInt() ?? 0);
  }

  static String _hhmm(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  static Map<String, Object?> _map(Object? v) =>
      v is Map<String, Object?> ? v : const <String, Object?>{};

  static List<Object?> _list(Object? v) => v is List ? v : const <Object?>[];

  static String? _text(Object? v) {
    final String t = '${v ?? ''}'.trim();
    return t.isEmpty ? null : t;
  }
}
