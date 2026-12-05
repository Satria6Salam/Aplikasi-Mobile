import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:smart_receipt/services/parsing_service.dart';

import 'fixtures/minimarket_receipts.dart';

Map<String, double> items(ParsedReceiptData r) => <String, double>{
      for (final ParsedItem i in r.items) i.name: i.totalPrice,
    };

void main() {
  const ParsingService parser = ParsingService();

  setUpAll(() async {
    await initializeDateFormatting('id_ID');
  });

  group('Struk Indomaret dan Alfamart nyata', () {
    test('Indomaret Baran: barang, total, dan alamat berbahasa Inggris', () {
      final ParsedReceiptData r = parser.parse(indomaretBaran);
      final StoreAddress a = r.address;

      expect(r.merchantName, 'Indomaret');
      expect(r.transactionDate, DateTime(2026, 11, 6));
      expect(r.totalAmount, 33000);
      expect(items(r), <String, double>{
        'AQUA 600ml': 6000,
        'Indomie Goreng': 7000,
        'Susu UHT Cokelat': 7500,
        'Tisu Paseo': 12500,
      });
      expect(a.branchName, 'Baran', reason: 'bukan dikoreksi jadi "Barang"');
      expect(a.street, 'Jalan Raya 1');
      expect(a.houseNumber, '2');
      expect(a.city, 'Kabupaten Malang', reason: '"Malang Regency"');
      expect(a.province, 'Jawa Timur', reason: '"East Java"');
      expect(a.postalCode, '65174');
    });

    test('Alfamart Talangsuko: kecamatan dan kabupaten', () {
      final ParsedReceiptData r = parser.parse(alfamartTalangsuko);
      expect(r.totalAmount, 25000);
      expect(r.items, hasLength(4));
      expect(r.address.branchName, 'Talangsuko');
      expect(r.address.district, 'Turen');
      expect(r.address.city, 'Kabupaten Malang');
    });

    test('Indomaret Gondanglegi: "Kabupaten" terpotong baris, desa mirip kota',
        () {
      final ParsedReceiptData r = parser.parse(indomaretGondanglegi);
      final StoreAddress a = r.address;
      expect(r.totalAmount, 33000);
      expect(items(r)['Mie Sedaap Ayam Bawang'], 3500);
      expect(a.street, 'Jalan Banyulegi II');
      expect(a.houseNumber, '25');
      expect(a.district, 'Gondanglegi');
      expect(a.city, 'Kabupaten Malang', reason: 'bukan "Karawang"');
    });

    test('Alfamart Bululawang: Bakalan bukan Bangkalan', () {
      final ParsedReceiptData r = parser.parse(alfamartBululawang);
      expect(r.totalAmount, 63500);
      expect(items(r)['Telur Ayam 1/2kg'], 16000);
      expect(r.address.village, 'Bakalan');
      expect(r.address.district, 'Bululawang');
      expect(r.address.city, 'Kabupaten Malang');
    });

    test('salah baca OCR (koma, huruf O) tetap menghasilkan angka benar', () {
      final ParsedReceiptData r = parser.parse(indomaretOcrNoisy);
      expect(r.merchantName, 'Indomaret');
      expect(r.totalAmount, 61000);
      expect(items(r), <String, double>{
        'Rinso Deterjen 1kg': 21000,
        'Baygon Aerosol': 26000,
        'Kacang Dua Kelinci': 14000,
      });
    });

    test('baris keterangan struk bukan cabang; ukuran barang tetap utuh', () {
      final ParsedReceiptData r = parser.parse(simulasiBaran);
      expect(r.totalAmount, 26600);
      expect(r.address.branchName, isNot(contains('Simulasi')));
      expect(items(r), <String, double>{
        'Air Mineral 600 ml': 5000,
        'Mi Instan Goreng': 9600,
        'Susu UHT 250 ml': 6500,
        'Sabun Mandi sabun batang': 5500,
      });
    });
  });
}
