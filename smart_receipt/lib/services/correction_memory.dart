import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Koreksi yang pernah dibuat pengguna untuk satu nama barang hasil OCR.
class ItemCorrection {
  const ItemCorrection({required this.name, this.categoryId});

  final String name;
  final int? categoryId;

  Map<String, Object?> toJson() =>
      <String, Object?>{'n': name, if (categoryId != null) 'c': categoryId};

  static ItemCorrection? fromJson(Object? json) {
    if (json is! Map) return null;
    final Object? name = json['n'];
    if (name is! String || name.trim().isEmpty) return null;
    final Object? cat = json['c'];
    return ItemCorrection(name: name, categoryId: cat is int ? cat : null);
  }
}

/// Tempat simpan sederhana (kunci-nilai) agar mudah diganti saat pengujian.
abstract class CorrectionStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
}

/// Penyimpanan di perangkat memakai SharedPreferences.
class SharedPrefsCorrectionStore implements CorrectionStore {
  @override
  Future<String?> read(String key) async =>
      (await SharedPreferences.getInstance()).getString(key);

  @override
  Future<void> write(String key, String value) async =>
      (await SharedPreferences.getInstance()).setString(key, value);
}

/// Penyimpanan di memori (untuk pengujian).
class MemoryCorrectionStore implements CorrectionStore {
  final Map<String, String> values = <String, String>{};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;
}

/// Mengingat koreksi pengguna dan menerapkannya lagi pada scan berikutnya:
///
/// - nama barang hasil OCR yang diubah ("Indmie Grg" -> "Indomie Goreng"),
///   diingat per toko karena singkatan tiap toko berbeda;
/// - kategori barang yang diganti pengguna;
/// - nama toko hasil OCR yang dibetulkan ("lndomaret" -> "Indomaret").
///
/// Semua tersimpan di perangkat dan terpisah per pengguna.
class CorrectionMemory {
  CorrectionMemory({CorrectionStore? store})
      : _store = store ?? SharedPrefsCorrectionStore();

  final CorrectionStore _store;

  /// Batas jumlah koreksi barang yang disimpan per pengguna.
  static const int maxItems = 2000;

  static String normalize(String s) => s
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  String _itemsKey(int userId) => 'correction_items_$userId';
  String _merchantsKey(int userId) => 'correction_merchants_$userId';
  static String _itemKey(String merchant, String ocrName) =>
      '${normalize(merchant)}|${normalize(ocrName)}';

  Future<Map<String, Object?>> _load(String key) async {
    try {
      final String? raw = await _store.read(key);
      if (raw == null || raw.isEmpty) return <String, Object?>{};
      final Object? decoded = jsonDecode(raw);
      return decoded is Map
          ? decoded.map((Object? k, Object? v) => MapEntry('$k', v))
          : <String, Object?>{};
    } catch (_) {
      return <String, Object?>{}; // Data rusak tidak boleh menggagalkan scan.
    }
  }

  /// Koreksi barang untuk [ocrName] di toko [merchant]. Bila belum pernah ada
  /// koreksi di toko itu, koreksi dari toko lain untuk nama yang sama dipakai.
  Future<Map<String, ItemCorrection>> lookupItems(
    int userId,
    String merchant,
    Iterable<String> ocrNames,
  ) async {
    final Map<String, Object?> all = await _load(_itemsKey(userId));
    final Map<String, ItemCorrection> out = <String, ItemCorrection>{};
    if (all.isEmpty) return out;
    for (final String name in ocrNames) {
      ItemCorrection? hit =
          ItemCorrection.fromJson(all[_itemKey(merchant, name)]);
      hit ??= ItemCorrection.fromJson(all[_itemKey('', name)]);
      if (hit != null) out[name] = hit;
    }
    return out;
  }

  /// Menyimpan koreksi barang: kunci nama hasil OCR, nilai nama & kategori
  /// pilihan pengguna. Juga disimpan tanpa toko sebagai cadangan umum.
  Future<void> rememberItems(
    int userId,
    String merchant,
    Map<String, ItemCorrection> corrections,
  ) async {
    if (corrections.isEmpty) return;
    final Map<String, Object?> all = await _load(_itemsKey(userId));
    corrections.forEach((String ocrName, ItemCorrection fix) {
      if (normalize(ocrName).isEmpty) return;
      all.remove(_itemKey(merchant, ocrName));
      all[_itemKey(merchant, ocrName)] = fix.toJson();
      all.remove(_itemKey('', ocrName));
      all[_itemKey('', ocrName)] = fix.toJson();
    });
    // Koreksi terlama dibuang bila melebihi batas (urutan sisip terjaga).
    while (all.length > maxItems) {
      all.remove(all.keys.first);
    }
    await _store.write(_itemsKey(userId), jsonEncode(all));
  }

  Future<String?> lookupMerchant(int userId, String ocrMerchant) async {
    final String key = normalize(ocrMerchant);
    if (key.isEmpty) return null;
    final Object? hit = (await _load(_merchantsKey(userId)))[key];
    return hit is String && hit.trim().isNotEmpty ? hit : null;
  }

  Future<void> rememberMerchant(
    int userId,
    String ocrMerchant,
    String corrected,
  ) async {
    final String key = normalize(ocrMerchant);
    if (key.isEmpty || corrected.trim().isEmpty) return;
    if (key == normalize(corrected)) return;
    final Map<String, Object?> all = await _load(_merchantsKey(userId));
    all[key] = corrected.trim();
    await _store.write(_merchantsKey(userId), jsonEncode(all));
  }
}
