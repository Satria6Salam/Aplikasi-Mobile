import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'ocr_space_client.dart' show OcrSpaceClient;

/// Kesalahan pencarian harga dengan pesan yang aman ditampilkan.
class PriceSearchException implements Exception {
  const PriceSearchException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Satu penawaran harga dari Google Shopping.
class PriceOffer {
  const PriceOffer({
    required this.title,
    required this.source,
    this.price,
    this.priceLabel,
    this.link,
    this.thumbnail,
  });

  final String title;

  /// Penjual, mis. "Klik Indomaret", "Alfagift", "Tokopedia".
  final String source;

  /// Harga dalam Rupiah bila terbaca.
  final double? price;

  /// Harga seperti yang ditulis Google, mis. "Rp 36.500".
  final String? priceLabel;
  final Uri? link;
  final String? thumbnail;

  /// Penawaran dari jaringan toko yang sama, mis. "Indomaret" pada
  /// "Klik Indomaret".
  bool isFromChain(String? chain) {
    if (chain == null || chain.trim().isEmpty) return false;
    final String s = source.toLowerCase();
    return switch (chain.toLowerCase()) {
      'indomaret' => s.contains('indomaret'),
      'alfamart' => s.contains('alfagift') || s.contains('alfamart'),
      final String c => s.contains(c),
    };
  }
}

/// Pembanding harga lewat SerpApi, mesin "Google Shopping"
/// (https://serpapi.com/google-shopping-api): harga barang dari berbagai
/// penjual, termasuk katalog online Indomaret dan Alfamart.
///
/// Paket gratis: 250 pencarian per bulan, daftar tanpa kartu kredit. Kunci
/// diberikan saat build: `--dart-define=SERPAPI_API_KEY=kunci_anda`.
/// Hasil disimpan sementara selama aplikasi berjalan agar kuota hemat.
class PriceSearchService {
  PriceSearchService({
    http.Client? client,
    String? apiKey,
    this.endpoint = 'https://serpapi.com/search.json',
    this.timeout = const Duration(seconds: 30),
  })  : _client = client ?? http.Client(),
        apiKey = apiKey ?? configuredKey;

  /// Kunci dari `--dart-define=SERPAPI_API_KEY=...`.
  static const String configuredKey = String.fromEnvironment('SERPAPI_API_KEY');

  final http.Client _client;
  final String apiKey;
  final String endpoint;
  final Duration timeout;
  final Map<String, List<PriceOffer>> _cache = <String, List<PriceOffer>>{};
  final Map<String, DateTime> _cacheTimes = <String, DateTime>{};

  bool get isConfigured => apiKey.trim().isNotEmpty;

  /// Waktu hasil [item] terakhir diambil dari sumber online.
  DateTime? fetchedAt(String item) => _cacheTimes[queryFor(item).toLowerCase()];

  /// Kata kunci pencarian: nama barang saja. Katalog Indomaret/Alfagift
  /// tidak terdaftar di Google Shopping (hasilnya dari Shopee, Lazada,
  /// Tokopedia), jadi menambah nama jaringan hanya mengacaukan hasil.
  static String queryFor(String item) => item.trim();

  /// Penawaran harga [item], termurah lebih dulu. [chain] ("Indomaret",
  /// "Alfamart") menaruh penawaran dari jaringan itu paling atas.
  Future<List<PriceOffer>> search(String item, {String? chain}) async {
    final String query = queryFor(item);
    if (query.isEmpty) return const <PriceOffer>[];
    final String key = query.toLowerCase();
    final List<PriceOffer>? cached = _cache[key];
    if (cached != null) return sortOffers(cached, chain: chain);

    final Uri uri =
        Uri.parse(endpoint).replace(queryParameters: <String, String>{
      'engine': 'google_shopping',
      'q': query,
      'gl': 'id',
      'hl': 'id',
      'google_domain': 'google.co.id',
      'api_key': apiKey,
    });
    final http.Response response;
    try {
      response = await _client.get(uri).timeout(timeout);
    } on SocketException {
      throw const PriceSearchException('Tidak ada koneksi internet.');
    } on TimeoutException {
      throw const PriceSearchException('Server harga terlalu lama merespons.');
    } on http.ClientException catch (e) {
      throw PriceSearchException(OcrSpaceClient.isOfflineError(e)
          ? 'Tidak ada koneksi internet.'
          : 'Gagal menghubungi server harga.');
    }
    final List<PriceOffer> offers = refine(query,
        parseResponse(utf8.decode(response.bodyBytes), response.statusCode));
    _cache[key] = offers;
    _cacheTimes[key] = DateTime.now();
    return sortOffers(offers, chain: chain);
  }

  /// Kata sambung dan kata iklan yang tidak menentukan jenis barang.
  static const Set<String> _fillerWords = <String>{
    'harga',
    'murah',
    'beli',
    'jual',
    'promo',
    'dan',
    'yang',
    'untuk',
    'dengan',
  };

  /// Menyaring hasil Google Shopping agar sesuai barang yang dicari:
  /// 1. judul harus memuat setidaknya separuh kata kuncinya (pencarian
  ///    "bakso" tidak boleh menampilkan saus atau salmon; "minyak goreng"
  ///    tetap cocok dengan "Minyak Bimoli 2 L");
  /// 2. harga yang jauh di luar kewajaran (kelipatan puluhan dari harga
  ///    tengah, mis. paket grosir atau salah ketik penjual) dibuang.
  @visibleForTesting
  static List<PriceOffer> refine(String query, List<PriceOffer> offers) {
    final List<String> words = query
        .toLowerCase()
        .split(RegExp(r'[^a-z0-9]+'))
        .where((String w) => w.length >= 3 && !_fillerWords.contains(w))
        .toList();
    List<PriceOffer> kept = offers;
    if (words.isNotEmpty) {
      final int need = (words.length / 2).ceil();
      kept = offers.where((PriceOffer o) {
        final String t = o.title.toLowerCase();
        return words.where(t.contains).length >= need;
      }).toList();
    }
    final List<double> prices = <double>[
      for (final PriceOffer o in kept)
        if (o.price != null && o.price! > 0) o.price!,
    ]..sort();
    if (prices.length < 5) return kept;
    final double median = prices[prices.length ~/ 2];
    return kept.where((PriceOffer o) {
      final double? p = o.price;
      return p == null || (p <= median * 5 && p >= median / 6);
    }).toList();
  }

  /// Penawaran dari [chain] lebih dulu, lalu termurah; tanpa harga di akhir.
  static List<PriceOffer> sortOffers(List<PriceOffer> offers, {String? chain}) {
    int rank(PriceOffer o) => o.isFromChain(chain) ? 0 : 1;
    return List<PriceOffer>.of(offers)
      ..sort((PriceOffer a, PriceOffer b) {
        final int byChain = rank(a).compareTo(rank(b));
        if (byChain != 0) return byChain;
        return (a.price ?? double.infinity)
            .compareTo(b.price ?? double.infinity);
      });
  }

  /// Mengurai jawaban SerpApi Google Shopping.
  @visibleForTesting
  static List<PriceOffer> parseResponse(String body, [int status = 200]) {
    final Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      throw const PriceSearchException('Jawaban server harga tidak dikenali.');
    }
    if (decoded is! Map<String, Object?>) {
      throw const PriceSearchException('Jawaban server harga tidak dikenali.');
    }
    final String? error = decoded['error'] as String?;
    if (error != null) {
      final String e = error.toLowerCase();
      if (e.contains("hasn't returned any results") ||
          e.contains('no results')) {
        return const <PriceOffer>[];
      }
      if (e.contains('invalid api key') || status == 401) {
        throw const PriceSearchException('API key SerpApi tidak valid.');
      }
      if (e.contains('run out of searches') || status == 429) {
        throw const PriceSearchException(
            'Kuota pencarian harga bulan ini habis.');
      }
      throw PriceSearchException('Server harga: $error');
    }
    if (status != 200) {
      throw PriceSearchException('Server harga menolak permintaan ($status).');
    }

    final List<PriceOffer> offers = <PriceOffer>[];
    for (final String field in <String>[
      'shopping_results',
      'inline_shopping_results',
    ]) {
      final Object? list = decoded[field];
      if (list is! List) continue;
      for (final Object? r in list) {
        if (r is! Map<String, Object?>) continue;
        final String title = '${r['title'] ?? ''}'.trim();
        if (title.isEmpty) continue;
        final String? link = (r['product_link'] ?? r['link']) as String?;
        offers.add(PriceOffer(
          title: title,
          source: '${r['source'] ?? 'Penjual online'}'.trim(),
          price: (r['extracted_price'] as num?)?.toDouble() ??
              parseRupiah('${r['price'] ?? ''}'),
          priceLabel: r['price'] as String?,
          link: link == null ? null : Uri.tryParse(link),
          thumbnail: r['thumbnail'] as String?,
        ));
      }
    }
    return offers;
  }

  /// "Rp 36.500" / "Rp36.500,00" -> 36500.
  static double? parseRupiah(String text) {
    final RegExpMatch? m =
        RegExp(r'(\d{1,3}(?:\.\d{3})+|\d+)(?:,\d+)?').firstMatch(text);
    if (m == null) return null;
    return double.tryParse(m.group(1)!.replaceAll('.', ''));
  }
}
