import 'package:shared_preferences/shared_preferences.dart';

/// Riwayat kueri terbaru pada layar informasi harga barang.
class ProductPriceSearchHistoryStore {
  static const String _key = 'product_price_search_history';
  static const int maxEntries = 10;

  Future<List<String>> load() async {
    final SharedPreferences preferences = await SharedPreferences.getInstance();
    return preferences.getStringList(_key) ?? <String>[];
  }

  Future<List<String>> add(String query) async {
    final String normalized = query.trim();
    if (normalized.isEmpty) return load();

    final List<String> history = await load()
      ..removeWhere(
        (String entry) => entry.toLowerCase() == normalized.toLowerCase(),
      );
    history.insert(0, normalized);
    if (history.length > maxEntries) {
      history.removeRange(maxEntries, history.length);
    }

    final SharedPreferences preferences = await SharedPreferences.getInstance();
    final bool saved = await preferences.setStringList(_key, history);
    if (!saved) throw const ProductPriceSearchHistoryException();
    return history;
  }

  Future<void> clear() async {
    final SharedPreferences preferences = await SharedPreferences.getInstance();
    final bool saved = await preferences.remove(_key);
    if (!saved && preferences.containsKey(_key)) {
      throw const ProductPriceSearchHistoryException();
    }
  }
}

class ProductPriceSearchHistoryException implements Exception {
  const ProductPriceSearchHistoryException();
}
