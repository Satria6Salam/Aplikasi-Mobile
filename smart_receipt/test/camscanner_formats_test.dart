import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:smart_receipt/services/ml_service.dart';
import 'package:smart_receipt/services/parsing_service.dart';

import 'fixtures/camscanner_receipts.dart';

Map<String, double> items(ParsedReceiptData r) => <String, double>{
      for (final ParsedItem i in r.items) i.name: i.totalPrice,
    };

void main() {
  const ParsingService parser = ParsingService();

  setUpAll(() async {
    await initializeDateFormatting('id_ID');
  });

  group('Format struk dari contoh nyata', () {
    test('Indomaret non-tunai: alamat cabang, bukan kantor pusat', () {
      final ParsedReceiptData r = parser.parse(indomaretNonTunai);
      final StoreAddress a = r.address;

      expect(r.merchantName, 'Indomaret');
      expect(r.totalAmount, 7200, reason: 'bukan DPP atau HARGA JUAL');
      expect(r.transactionDate, DateTime(2026, 12, 3));
      expect(items(r), <String, double>{'Isoplus Botol 350 ml': 7200});
      expect(a.street, 'Jalan Sigura-gura');
      expect(a.district, 'Sukun');
      expect(a.city, 'Kota Malang');
      expect(a.postalCode, '65149',
          reason: 'bukan "49701" dari kode transaksi');
      expect(a.fullAddress, isNot(contains('Jakarta')));
      expect(a.fullAddress, isNot(contains('Menara')));
    });

    test('Indomaret + slip ShopeePay: slip bukan barang, total benar', () {
      final ParsedReceiptData r = parser.parse(indomaretSlipShopeePay);

      expect(r.merchantName, 'Indomaret');
      expect(r.totalAmount, 250200);
      expect(r.transactionDate, DateTime(2026, 11, 9));
      expect(items(r), <String, double>{
        'Pembayaran Shopeepay': 200000,
        "Forte Mix BKS 20'S": 29500,
        'Mie Sedaap Soto': 20700,
      });
      expect(r.address.district, 'Gondanglegi');
      expect(r.address.city, 'Kabupaten Malang');
      expect(r.address.postalCode, '65174');
    });

    test('slip ShopeePay saja: satu barang, total sama dengan tagihan', () {
      final ParsedReceiptData r = parser.parse(indomaretSlipSaja);
      expect(r.totalAmount, 401000);
      expect(items(r), <String, double>{'Pembayaran Shopeepay': 401000});
      expect(r.transactionDate, DateTime(2026, 11, 29));
    });

    test('Alfamart: koma ribuan, diskon, dan tanggal bukan versi aplikasi', () {
      final ParsedReceiptData r = parser.parse(alfamartDiskon);

      expect(r.merchantName, 'Alfamart');
      expect(r.totalAmount, 11900, reason: 'Total Belanja, bukan Total Item');
      expect(r.transactionDate, DateTime(2026, 12, 5),
          reason: '"V.2026.9.2" adalah versi aplikasi kasir, bukan tanggal');
      expect(items(r), <String, double>{
        'Aqua Air 600ml': 11700, // 12.300 dipotong diskon 600
        'KP Branding (M)': 200,
      });
      expect(
          r.items.fold<double>(0, (double s, ParsedItem i) => s + i.totalPrice),
          r.totalAmount);
      expect(r.address.street, 'Jalan Prof. Moch Yamin');
      expect(r.address.houseNumber, '6-8');
      expect(r.address.district, 'Klojen');
      expect(r.address.fullAddress, isNot(contains('Tangerang')));
    });

    test('Alfamart tanpa Total Belanja: pakai Total Item', () {
      final ParsedReceiptData r = parser.parse(alfamartTotalItem);

      expect(r.merchantName, 'Alfamart');
      expect(r.totalAmount, 27200);
      expect(r.transactionDate, DateTime(2026, 11, 12));
      expect(items(r)['Microlax Gel'], 27200);
      expect(r.address.street, 'Jalan Diponegoro');
      expect(r.address.houseNumber, '13');
      expect(r.address.district, 'Gondanglegi');
    });
  });

  group('Pengaman angka', () {
    test('"1 200 200" adalah jumlah x harga x total, bukan Rp1.200.200', () {
      final ParsedReceiptData r = parser.parse(
          'TOKO\nAQUA 1 4,100 4,100\nKANTONG PLASTIK 1 200 200\nTotal Belanja 4,300');
      expect(items(r)['Kantong Plastik'], 200);
    });

    test('ribuan yang terpisah spasi tetap digabung ("32 000")', () {
      final ParsedReceiptData r =
          parser.parse('TOKO\nMinyak Goreng 32 000\nTotal Belanja 32 000');
      expect(r.totalAmount, 32000);
      expect(items(r)['Minyak Goreng'], 32000);
    });

    test('baris slip (Tagihan, Referensi) tidak jadi barang', () {
      final ParsedReceiptData r = parser.parse(
          'INDOMARET\nTagihan : 15.000\nNo. Referensi : SPP3D32\nPEMBAYARAN SHOPEEPAY 1 15000 15.000\nTOTAL BELANJA : 15.000');
      expect(items(r).length, 1);
    });

    test(
        'nomor layanan "1500959" dan NPWP bukan total, "U.2026.9.2" bukan tanggal',
        () {
      // Hasil OCR yang rusak: nama toko hilang, label dan angka terpisah.
      final ParsedReceiptData r = parser.parse('ALFA TOUER 12,\n'
          'IIPJP : 01.336238.9-054.000\n'
          'JL. PROF. HOCH NO.6-8 KLOJEN\n'
          'AQUA AIR 600HL\n'
          '12,300\n'
          '05-12-2026 13: 15: iB U.2026.9.2\n'
          'KR111KÅSARAN:1500959');
      expect(r.merchantName, 'Alfamart',
          reason: 'dikenali dari kantor pusat dan nomor layanan');
      expect(r.transactionDate, DateTime(2026, 12, 5));
      expect(r.totalAmount, 12300);
    });

    test('tanggal paling kiri dipakai bila satu baris memuat dua tanggal', () {
      final ParsedReceiptData r = parser.parse(
          'TOKO\nAQUA 1 3.000 3.000\nTotal Belanja 3.000\nTgl. 05-12-2026 V.2026.9.2');
      expect(r.transactionDate, DateTime(2026, 12, 5));
    });

    test('Indomaret dikenali dari nomor layanan walau logo tak terbaca', () {
      final ParsedReceiptData r = parser.parse('SIGURA-GURA BARAT\n'
          '03.12.26-14:34/4.6.2/F1LL-49701/FIRNA/02\n'
          'ISOPLUS BTL 350 ML 2 3600 7.200\n'
          'TOTAL BELANJA : 7.200\n'
          'SMS/WA0811.1500.280 TELP 1500280');
      expect(r.merchantName, 'Indomaret');
      expect(r.totalAmount, 7200);
    });

    test('Super Indo: nama berakhiran "2 L", baris alamat bukan barang', () {
      final ParsedReceiptData r = parser.parse(superIndoSingosari);
      expect(r.merchantName, 'Super Indo');
      expect(r.totalAmount, 194600);
      expect(items(r), <String, double>{
        'Beras Setra Ramos 5 kg': 74800,
        'Minyak Goreng 2 L': 36800,
        'Telur Ayam 1 kg': 29500,
        'Susu UHT 1 L': 37000,
        'Roti Tawar': 16500,
      });
      expect(
          r.items.fold<double>(0, (double s, ParsedItem i) => s + i.totalPrice),
          194600);
    });

    test('"Jawa Timur 65148" setelah tanggal tidak jadi barang', () {
      final ParsedReceiptData r = parser.parse(superIndoAlamatSesudahTanggal);
      expect(items(r), <String, double>{
        'Beras Setra Ramos 5 kg': 74800,
        'Minyak Goreng 2 L': 36800,
      });
    });

    test('Super Indo: teks OCR persis dari HP', () {
      final ParsedReceiptData r = parser.parse(superIndoDariHp);
      expect(r.merchantName, 'Super Indo');
      expect(r.transactionDate, DateTime(2026, 12, 1));
      expect(r.totalAmount, 194600);
      expect(items(r), <String, double>{
        'Beras Setra Ramos 5 kg': 74800,
        'Minyak Goreng 2 L': 36800,
        'Telur Ayam 1 kg': 29500,
        'Susu UHT 1 L': 37000,
        'Roti Tawar': 16500,
      });
      expect(r.items.where((ParsedItem i) => i.name.contains('Jawa')), isEmpty);
    });

    test('Alfamart: teks OCR persis dari HP, jumlah barang = total', () {
      final ParsedReceiptData r = parser.parse(alfamartDariHp);
      expect(r.merchantName, 'Alfamart');
      expect(r.transactionDate, DateTime(2026, 12, 5));
      expect(r.totalAmount, 11900);
      expect(items(r), <String, double>{
        'Aqua Air 600ml': 11700,
        'KP Branding (M)': 200,
      });
      expect(
          r.items.fold<double>(0, (double s, ParsedItem i) => s + i.totalPrice),
          11900,
          reason: 'tidak ada lagi selisih Rp200 pada pratinjau');
    });

    test('Alfamart OCR rusak: visc dan URIS SOUNDBOX bukan barang', () {
      final ParsedReceiptData r = parser.parse(
        'ALFAMART M. YAMIN MLG / 081294670519\n'
        'AQUA AIR 600ML 3 4,100 12,300\n'
        'visc. -600\n'
        'KP BRANDING (M) T 206 200\n'
        'Total Item 2 12,500\n'
        'Total Disc. 600\n'
        'Total Belanja 11,900\n'
        'URIS SOUNDBOX 11,900\n'
        'Kembalian 0',
      );
      expect(r.totalAmount, 11900);
      expect(items(r).length, 2);
      expect(items(r), <String, double>{
        'Aqua Air 600ml': 11700,
        'KP Branding (M)': 200,
      });
    });

    test('"32 000" tetap digabung bila jumlah barang cocok dengan total', () {
      final ParsedReceiptData r =
          parser.parse('TOKO\nMinyak Goreng 120 000\nTotal Belanja 120.000');
      expect(r.totalAmount, 120000);
      expect(items(r)['Minyak Goreng'], 120000);
    });
  });

  group('Klasifikasi barang minimarket', () {
    final MlService ml = MlService();
    test('nama barang normal tetap menjadi kandidat', () {
      expect(ml.isLikelyPurchaseItem('Aqua Air 600ml'), isTrue);
      expect(ml.isLikelyPurchaseItem('KP Branding (M)'), isTrue);
    });
    test('teks ringkasan dan pembayaran tidak dianggap barang', () {
      for (final String n in <String>[
        'visc. -600',
        'Disc. -600',
        'URIS SOUNDBOX',
        'Total Belanja 11.900',
        'Kembalian 0',
      ]) {
        expect(ml.isLikelyPurchaseItem(n), isFalse, reason: n);
        expect(
            ml.classifyItem(n, merchantName: 'Alfamart').isConfident, isFalse,
            reason: n);
      }
    });
    test('kantong plastik kasir masuk Belanja', () {
      for (final String n in <String>[
        'KP Branding (M)',
        'KP BRANDING (S)',
        'Kantong Plastik'
      ]) {
        expect(ml.classify(n).categoryName, 'Belanja', reason: n);
      }
    });
    test('barang umum tetap benar', () {
      expect(ml.classify('Aqua Air 600ml').categoryName, 'Konsumsi');
      expect(
          ml.classify('Beras Setra Ramos 5 kg').categoryName, 'Bahan Makanan');
      expect(ml.classify('Microlax Gel').categoryName, 'Kesehatan');
    });
  });
}
