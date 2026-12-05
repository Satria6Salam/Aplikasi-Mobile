import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:smart_receipt/services/item_name_normalizer.dart';
import 'package:smart_receipt/services/parsing_service.dart';

List<String> names(ParsedReceiptData r) =>
    r.items.map((ParsedItem i) => i.name).toList();

void main() {
  const ParsingService parser = ParsingService();
  const ItemNameNormalizer normalizer = ItemNameNormalizer();

  setUpAll(() async {
    await initializeDateFormatting('id_ID');
  });

  group('Nama barang dirapikan', () {
    test('huruf besar jadi awal besar; satuan dan singkatan merek terjaga', () {
      expect(normalizer.normalize('INDOMIE GORENG 85G'), 'Indomie Goreng 85g');
      expect(normalizer.normalize('SUSU UHT 250ML'), 'Susu UHT 250ml');
      expect(normalizer.normalize('MINYAK GORENG 2L'), 'Minyak Goreng 2L');
      expect(normalizer.normalize('MILO 3IN1'), 'Milo 3IN1');
    });

    test('singkatan struk minimarket diperluas', () {
      expect(normalizer.normalize('MIE SDP GRG'), 'Mie Sedaap Goreng');
      expect(normalizer.normalize('POCARI SWT 500ML'), 'Pocari Sweat 500ml');
      expect(normalizer.normalize('TLR AYM NEGERI'), 'Telur Ayam Negeri');
      expect(normalizer.normalize('SUSU UHT CKLT'), 'Susu UHT Cokelat');
    });

    test('huruf O pada angka ukuran dibetulkan', () {
      expect(normalizer.normalize('Teh Pucuk 35Oml'), 'Teh Pucuk 350ml');
      expect(normalizer.normalize('Kopi 1O0g'), 'Kopi 100g');
    });

    test('nama huruf kecil atau campuran tidak diubah', () {
      expect(normalizer.normalize('beras 5kg'), 'beras 5kg');
      expect(normalizer.normalize('Telur Ayam 1kg'), 'Telur Ayam 1kg');
      expect(normalizer.normalize('Roti sari roti coklat'),
          'Roti sari roti coklat');
    });

    test('kata biasa huruf kecil tidak dianggap singkatan', () {
      expect(normalizer.normalize('kecap manis str'), 'kecap manis str');
    });

    test('hasil penguraian struk memakai nama yang sudah dirapikan', () {
      final ParsedReceiptData r = parser.parse(
          'INDOMARET\n03/11/2026\nMIE SDP GRG 1 3.500\nPOCARI SWT 500ML 1 7.500\nTOTAL 11.000');
      expect(names(r), <String>['Mie Sedaap Goreng', 'Pocari Sweat 500ml']);
    });
  });

  group('Alamat tanpa koma atau dengan kota menempel', () {
    test('"Jl Raya Dau No 3 Dau Malang"', () {
      final StoreAddressView a = StoreAddressView(parser.parse(
          'INDOMARET\nJl Raya Dau No 3 Dau Malang\n03/11/2026\nRoti 5.000\nTOTAL 5.000'));
      expect(a.street, 'Jalan Raya Dau Dau');
      expect(a.houseNumber, '3');
      expect(a.city, 'Malang');
    });

    test('kota di ujung baris jalan dipisahkan dari nama jalan', () {
      final StoreAddressView a = StoreAddressView(parser.parse(
          'TOKO BERKAH\nJalan Sutomo 15 Surabaya\n04/11/2026\nBeras 5kg 65.000\nTOTAL 65.000'));
      expect(a.street, 'Jalan Sutomo 15');
      expect(a.city, 'Surabaya');
    });

    test('kecamatan diikuti kota', () {
      final StoreAddressView a = StoreAddressView(parser.parse(
          'Indomaret\nJl. Gatot Subroto No.45 Rt.03/Rw.02 Kel. Cipete Kec. Cilandak Jakarta Selatan 12410\n05/11/2026\nBimoli 2L 38.000\nTOTAL 38.000'));
      expect(a.district, 'Cilandak');
      expect(a.city, 'Jakarta Selatan');
      expect(a.postalCode, '12410');
      expect(a.rtRw, 'RT 03/RW 02');
    });

    test('alamat lengkap bergaya biasa tidak berubah', () {
      final StoreAddressView a = StoreAddressView(parser.parse(
          'ALFAMART\nJl. Ahmad Yani No. 7, Kel. Sukun, Kec. Sukun,\nKota Malang 65147\n02/11/2026\nMilo 2.500\nTOTAL 2.500'));
      expect(a.street, 'Jalan Ahmad Yani');
      expect(a.village, 'Sukun');
      expect(a.district, 'Sukun');
      expect(a.city, 'Kota Malang');
    });
  });
}

/// Ringkasan alamat hasil penguraian, agar tes mudah dibaca.
class StoreAddressView {
  StoreAddressView(ParsedReceiptData r)
      : street = r.address.street,
        houseNumber = r.address.houseNumber,
        village = r.address.village,
        district = r.address.district,
        city = r.address.city,
        postalCode = r.address.postalCode,
        rtRw = r.address.rtRw;

  final String? street;
  final String? houseNumber;
  final String? village;
  final String? district;
  final String? city;
  final String? postalCode;
  final String? rtRw;
}
