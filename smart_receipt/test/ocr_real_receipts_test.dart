import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:smart_receipt/services/parsing_service.dart';

/// Teks hasil OCR.space dari foto struk restoran/kafe/bakery sungguhan
/// (dataset CORD, CC-BY 4.0), sebagian dipersingkat. Struk dipotong tanpa kop
/// toko, jadi baris pertama sudah berupa barang.
typedef _Case = ({String text, double total, List<double> items});

const Map<String, _Case> _cases = <String, _Case>{
  'barang tanpa kop, kaki struk berisi kata "Cash"': (
    text: '1 BANABERRY FRESH CREAM CAK 230,000\nTOTAL 230,000\n230,000\n'
        'CASH\nCHANGE',
    total: 230000,
    items: <double>[230000],
  ),
  'kaki "1 Items," bukan nama toko': (
    text: 'Chicken HCC. 1Pcs 15.000\nSub Total 15,000\nP.Rest 10 % 1.500\n'
        'Total 16,500\nCash 50, 000\nKembali 33,500\n1 Items,',
    total: 16500,
    items: <double>[15000],
  ),
  'tiga barang, service dan VAT': (
    text: 'SAMGYOPSAL 2 194,000\nSUL LUNG TANG 75,000\nMAKOLI 100,000\n'
        'Sub Total 369,000\nService 18,450\nVAT 38,745\nDiscount\n'
        'TOTAL 426,195',
    total: 426195,
    items: <double>[75000, 100000, 194000],
  ),
  'total rusak dipulihkan dari tunai dikurangi kembalian': (
    text: '2 TWIST DONUT 18.000\n1 BANANA DONUT 11,000\n'
        '1 CREAMCHEESE BREAD 13,000\n1 FRANKFRUT SAUSAGE ROLL 12,000\n'
        'TOTAL 5< ,000\nCASH 104,000\nCHANGE 50,000',
    total: 54000,
    items: <double>[11000, 12000, 13000, 18000],
  ),
  'harga ada di baris berikutnya, spasi sebelum ribuan': (
    text: '1 Lemon Tea (L) 25. 000\nExtra Jelly Lychee 5. 000\n'
        'TOTAL 30.000\nCASH 30.000\nCHANGED',
    total: 30000,
    items: <double>[5000, 25000],
  ),
  '"SUBTTL" bukan barang': (
    text: 'SALMON PESTO 85,500\nSALMON PESTO 85,500\nSUBTTL 171,000\n'
        'SVC CHG 6% 10,260\nPB1 10% 18,126\nTOTAL 199,386',
    total: 199386,
    items: <double>[85500, 85500],
  ),
  '"CHANGED 20. 000" bukan barang': (
    text: '1 Combo 1 30. 000\nTOTAL\nCASH 50. 000\nCHANGED 20. 000',
    total: 30000,
    items: <double>[30000],
  ),
  'spasi sebelum koma ribuan': (
    text: '1 APPLE CINNAMON PASTRY 22,000\n2 ROYAL CHEESE TART 32,000\n'
        'TOTAL 54 ,000\nCARD 54 ,000',
    total: 54000,
    items: <double>[22000, 32000],
  ),
  'titik dua sebagai pemisah ribuan': (
    text: 'PILLOA DORIA 36:364\nSUBTOTAL 36,364\nTAX 3,636\nTOTAL 40,000',
    total: 40000,
    items: <double>[36364],
  ),
  'subtotal kategori (FOOD, BEVERAGES) bukan barang': (
    text: '2 NASI GORENG 60,000\n3 ES TEH 30,000\nFOOD 60,000\n'
        'BEVERAGES 30,000\nSUBTOTAL 90,000\nTOTAL 90,000',
    total: 90000,
    items: <double>[30000, 60000],
  ),
  'tanpa baris total, subtotal dipakai': (
    text: 'Cuka Apel Tetes 1\n198000 198000\nSub Total 198000\n'
        'Tunai 200200\nKembalian 22000',
    total: 198000,
    items: <double>[198000],
  ),
};

void main() {
  const ParsingService parser = ParsingService();

  setUpAll(() async {
    await initializeDateFormatting('id_ID');
  });

  _cases.forEach((String name, _Case c) {
    test(name, () {
      final ParsedReceiptData r = parser.parse(c.text);
      expect(r.totalAmount, c.total);
      expect(
        <double>[for (final ParsedItem i in r.items) i.totalPrice]..sort(),
        c.items,
      );
    });
  });
}
