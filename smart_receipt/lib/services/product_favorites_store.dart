import 'package:shared_preferences/shared_preferences.dart';

/// Penyimpanan lokal untuk barang favorit di fitur informasi harga.
class ProductFavoritesStore {
  static const String _key = 'product_price_favorites';

  Future<List<String>> load() async {
    final SharedPreferences preferences = await SharedPreferences.getInstance();
    return preferences.getStringList(_key) ?? <String>[];
  }

  Future<void> save(List<String> favorites) async {
    final SharedPreferences preferences = await SharedPreferences.getInstance();
    final bool saved = await preferences.setStringList(_key, favorites);
    if (!saved) throw const ProductFavoritesException();
  }
}

class ProductFavoritesException implements Exception {
  const ProductFavoritesException();
}
