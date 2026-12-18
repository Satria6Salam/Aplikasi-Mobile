/// Pencarian harga barang umum tanpa bergantung pada lokasi toko.
class PriceLookup {
  const PriceLookup._();

  static const List<String> quickItems = <String>[
    'Beras',
    'Gula',
    'Minyak goreng',
    'Telur',
    'Susu',
    'Mi instan',
    'Air mineral',
  ];

  /// URL pencarian Google Shopping sebagai cadangan saat API tidak tersedia.
  static Uri searchUri(String item) =>
      Uri.https('www.google.com', '/search', <String, String>{
        'tbm': 'shop',
        'q': item.trim(),
      });
}
