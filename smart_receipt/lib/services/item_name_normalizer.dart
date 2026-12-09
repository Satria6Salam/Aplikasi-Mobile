/// Merapikan nama barang hasil struk agar enak dibaca dan konsisten:
///
/// - angka ukuran yang terbaca huruf O ("35Oml" -> "350ml");
/// - singkatan baku struk minimarket diperluas ("MIE SDP GRG" ->
///   "Mie Sedaap Goreng");
/// - nama yang seluruhnya huruf besar diubah ke huruf awal besar, dengan satuan
///   dan singkatan merek tetap benar ("600ML" -> "600ml", "UHT" tetap).
///
/// Perluasan memakai kamus yang konservatif: hanya singkatan yang hampir pasti
/// satu arti pada struk belanja. Kata yang tidak dikenal dibiarkan apa adanya.
class ItemNameNormalizer {
  const ItemNameNormalizer();

  static const Map<String, String> _abbreviations = <String, String>{
    'grg': 'Goreng',
    'gor': 'Goreng',
    'sdp': 'Sedaap',
    'swt': 'Sweat',
    'cklt': 'Cokelat',
    'ckl': 'Cokelat',
    'coklt': 'Cokelat',
    'spcy': 'Spicy',
    'spcl': 'Special',
    'btl': 'Botol',
    'mnyk': 'Minyak',
    'tlr': 'Telur',
    'aym': 'Ayam',
    'brs': 'Beras',
    'kcp': 'Kecap',
    'smbl': 'Sambal',
    'shmp': 'Shampoo',
    'snslk': 'Sunsilk',
    'pth': 'Putih',
    'htm': 'Hitam',
    'spry': 'Spray',
    'wfr': 'Wafer',
    'clsc': 'Classic',
    'actv': 'Active',
    'kntl': 'Kental',
    'srdn': 'Sardines',
    'wngi': 'Wangi',
    'tpg': 'Tepung',
    'gla': 'Gula',
    'pck': 'Pucuk',
    'hrm': 'Harum',
    'apl': 'Apel',
    'jrk': 'Jeruk',
    'mdn': 'Madu',
    'str': 'Stroberi',
    'bbq': 'BBQ',
  };

  /// Singkatan merek/jenis yang tetap huruf besar.
  static const Set<String> _keepUpper = <String>{
    'UHT', 'BBQ', 'ABC', 'AA', 'AAA', 'PC', 'TV', 'LED', 'USB', 'XL', 'UD', //
    'PT', 'CV', 'MSG', 'NU', 'KFC', 'LG',
  };

  static final RegExp _hasLetters = RegExp(r'[A-Za-z]');
  static final RegExp _hasLower = RegExp(r'[a-z]');

  /// Angka diikuti huruf O sebelum angka lain atau satuan: "35Oml", "1O00".
  static final RegExp _digitO = RegExp(
    r'(?<=\d)[Oo]+(?=\d|(?:ml|gr|g|kg|l|cc|mg|pcs|s)\b)',
    caseSensitive: false,
  );

  String normalize(String name) {
    String s = name.trim();
    if (s.isEmpty) return s;
    s = s.replaceAllMapped(
      _digitO,
      (Match m) => '0' * m.group(0)!.length,
    );

    final bool allCaps = _hasLetters.hasMatch(s) && !_hasLower.hasMatch(s);
    final List<String> words =
        s.split(RegExp(r'\s+')).where((String w) => w.isNotEmpty).toList();
    final List<String> out = <String>[];
    for (final String word in words) {
      out.add(_word(word, allCaps));
    }
    return out.join(' ');
  }

  String _word(String word, bool allCaps) {
    final String key = word.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
    final bool isPureWord = RegExp(r'^[A-Za-z]+$').hasMatch(word);
    if (isPureWord) {
      final String? full = _abbreviations[key];
      if (full != null) {
        // Hanya diperluas bila ditulis HURUF BESAR (gaya struk) atau seluruh
        // nama huruf besar; kata huruf kecil bisa jadi kata biasa.
        if (allCaps || word == word.toUpperCase()) return full;
      }
      if (_keepUpper.contains(word.toUpperCase()) &&
          word == word.toUpperCase()) {
        return word.toUpperCase();
      }
    }
    if (!allCaps) return word;

    // Angka dengan satuan: "600ML" -> "600ml", "2L" -> "2L", "5KG" -> "5kg".
    final RegExpMatch? size =
        RegExp(r'^(\d+(?:[.,]\d+)?)([A-Za-z]{1,3})$').firstMatch(word);
    if (size != null) {
      final String unit = size.group(2)!.toLowerCase();
      return '${size.group(1)}${unit == 'l' ? 'L' : unit}';
    }
    // Satuan yang berdiri sendiri setelah angka: "350 ML" -> "350 ml".
    if (RegExp(r'^(?:ml|gr|gram|kg|mg|cc|ltr|lt)$', caseSensitive: false)
        .hasMatch(word)) {
      return word.toLowerCase();
    }
    if (RegExp(r'\d').hasMatch(word)) return word; // "3IN1", "250" apa adanya
    if (word.length <= 2) return word; // "TB", "KG" tanpa angka: apa adanya
    // Tanpa huruf hidup dan pendek: kode atau singkatan merek ("PPG", "MSG").
    if (word.length <= 4 && !RegExp(r'[AEIOUaeiou]').hasMatch(word)) {
      return word;
    }
    return '${word[0]}${word.substring(1).toLowerCase()}';
  }
}
