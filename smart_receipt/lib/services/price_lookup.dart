import 'nearby_store_service.dart';

/// Tempat mencari harga barang untuk sebuah toko.
enum PriceSourceKind {
  /// Katalog resmi Indomaret (klikindomaret.com).
  klikIndomaret,

  /// Katalog resmi Alfamart (alfagift.id), lewat pencarian Google.
  alfagift,

  /// Pencarian Google umum: nama barang + nama toko + daerah.
  google,
}

/// Mencari harga barang di toko tertentu dengan membuka sumber yang paling
/// tepat: katalog resmi jaringan minimarket, atau Google untuk toko lain.
/// Tanpa API key dan tanpa scraping: aplikasi hanya membuka halaman.
class PriceLookup {
  const PriceLookup._();

  static final RegExp _indomaret = RegExp(r'indomaret', caseSensitive: false);
  static final RegExp _alfa = RegExp(
      r'alfamart|alfamidi|alfa\s*express|dan\+dan',
      caseSensitive: false);

  /// Sumber harga untuk [store], dilihat dari nama dan jaringannya.
  static PriceSourceKind sourceFor(NearbyStore store) {
    final String text = '${store.name} ${store.brand ?? ''}';
    if (_indomaret.hasMatch(text)) return PriceSourceKind.klikIndomaret;
    if (_alfa.hasMatch(text)) return PriceSourceKind.alfagift;
    return PriceSourceKind.google;
  }

  /// Nama jaringan untuk menyaring penawaran harga: "Indomaret",
  /// "Alfamart", atau null untuk toko lain.
  static String? chainOf(NearbyStore store) => switch (sourceFor(store)) {
        PriceSourceKind.klikIndomaret => 'Indomaret',
        PriceSourceKind.alfagift => 'Alfamart',
        PriceSourceKind.google => null,
      };

  /// Keterangan sumber untuk ditampilkan.
  static String sourceLabel(PriceSourceKind kind) => switch (kind) {
        PriceSourceKind.klikIndomaret => 'Katalog resmi Klik Indomaret',
        PriceSourceKind.alfagift => 'Katalog resmi Alfagift (Alfamart)',
        PriceSourceKind.google => 'Pencarian Google',
      };

  /// Tautan pencarian harga [item] untuk [store].
  static Uri searchUri(NearbyStore store, String item) {
    final String q = item.trim();
    switch (sourceFor(store)) {
      case PriceSourceKind.klikIndomaret:
        return Uri.https('www.klikindomaret.com', '/search', <String, String>{
          'key': q,
        });
      case PriceSourceKind.alfagift:
        return _google('harga $q site:alfagift.id');
      case PriceSourceKind.google:
        final String? area = areaOf(store);
        return _google(<String>[
          'harga $q',
          store.name,
          if (area != null) area,
        ].join(' '));
    }
  }

  /// Halaman toko di Google Maps: foto, ulasan, dan menu dari pengunjung.
  static Uri mapsUri(NearbyStore store) {
    final String? area = areaOf(store);
    return Uri.https('www.google.com', '/maps/search/', <String, String>{
      'api': '1',
      'query': area == null ? store.name : '${store.name}, $area',
    });
  }

  /// Daerah toko dari alamatnya (bagian setelah nama jalan), mis.
  /// "Jalan Raya Turen, Turen, Malang" -> "Turen".
  static String? areaOf(NearbyStore store) {
    final List<String> parts = (store.address ?? '')
        .split(',')
        .map((String p) => p.trim())
        .where((String p) => p.isNotEmpty)
        .toList();
    if (parts.length >= 2) return parts[1];
    return null;
  }

  /// Jenis tempat yang menjual barang kemasan sehingga harganya bisa
  /// dibandingkan dengan penjual online. Rumah makan, kafe, SPBU, dan jasa
  /// menjual menu atau layanan, bukan barang di Google Shopping.
  static bool supportsOnlineCompare(NearbyStore store) {
    const Set<String> noCompare = <String>{
      'Kafe',
      'Rumah Makan',
      'Makanan Cepat Saji',
      'Toko Roti',
      'SPBU',
      'Salon & Kecantikan',
      'Laundry',
      'Penjahit',
      'Toko Bunga',
      'Bengkel',
    };
    return !noCompare.contains(store.kind.label);
  }

  /// Barang yang sering dicari, sesuai jenis toko.
  static List<String> quickItems(NearbyStore store) {
    switch (store.kind.label) {
      case 'Apotek':
      case 'Toko Kosmetik & Obat':
        return const <String>[
          'Paracetamol',
          'Vitamin C',
          'Minyak kayu putih',
          'Masker'
        ];
      case 'Kafe':
      case 'Rumah Makan':
      case 'Makanan Cepat Saji':
      case 'Toko Roti':
        return const <String>['Menu', 'Kopi', 'Nasi', 'Paket hemat'];
      case 'SPBU':
        return const <String>['Pertalite', 'Pertamax', 'Solar'];
      case 'Toko Bangunan':
        return const <String>['Semen', 'Cat tembok', 'Paku', 'Pipa PVC'];
      case 'Toko Ponsel':
      case 'Toko Elektronik':
        return const <String>['Pulsa', 'Kuota internet', 'Charger', 'Earphone'];
      default:
        return const <String>[
          'Beras',
          'Gula',
          'Minyak goreng',
          'Telur',
          'Susu',
          'Mi instan',
          'Air mineral',
        ];
    }
  }

  static Uri _google(String query) =>
      Uri.https('www.google.com', '/search', <String, String>{'q': query});
}
