import 'package:flutter_test/flutter_test.dart';
import 'package:smart_receipt/services/store_address_extractor.dart';

/// Kepala struk minimarket nyata (Kabupaten Malang) yang dulu salah dibaca.
void main() {
  const StoreAddressExtractor extractor = StoreAddressExtractor();

  StoreAddress read(String text, String merchant) =>
      extractor.extract(text, merchantName: merchant);

  test('tanpa "Kec.": urutan dusun, desa, kecamatan, kota dipakai', () {
    final StoreAddress a = read(
      'INDOMARET - BARAN\n'
          'Jl. Rayal RT.02 RW.02, No. 02, Baran,\n'
          'Urek Urek, Gondanglegi, Malang Regency,\n'
          'East Java 65174\n'
          'Tanggal : 03-11-2026 09:14\n',
      'Indomaret',
    );
    expect(a.branchName, 'Baran');
    expect(a.village, 'Urek Urek');
    expect(a.district, 'Gondanglegi');
    expect(a.city, 'Kabupaten Malang');
    expect(a.postalCode, '65174');
  });

  test('desa adalah potongan tepat sebelum kecamatan, bukan dusun', () {
    final StoreAddress a = read(
      'Indomaret\n'
          'Indomaret Gondanglegi\n'
          'Jl. Banyulegi II No.25, Krajan,\n'
          'Ketawang, Kec. Gondanglegi, Kabupaten\n'
          'Malang, Jawa Timur 65174\n'
          'Tgl. : 06-11-2026 16:10\n',
      'Indomaret',
    );
    expect(a.village, 'Ketawang');
    expect(a.district, 'Gondanglegi');
    expect(a.city, 'Kabupaten Malang', reason: 'bukan Karawang');
  });

  test('kata kunci terpotong spasi OCR tetap dikenali', () {
    final StoreAddress a = read(
      'ALFAMART - BAKALAN\n'
          'Jalan Raya, Dusun Bakalan 01,\n'
          'Bakal an, Kec. Bululawang, Kabupat en Malang.\n'
          'Jawa Timur 65171\n'
          'Tanggal : 19-11-2026 18:47\n',
      'Alfamart',
    );
    expect(a.city, 'Kabupaten Malang', reason: 'bukan Kota Malang');
    expect(a.district, 'Bululawang');
    expect(a.branchName, 'Bakalan');
  });

  test('desa tanpa kata kunci di depan kecamatan berlabel', () {
    final StoreAddress a = read(
      'Alfamart\n'
          'Alfamart Talangsuko\n'
          'J1. Raya Talang Suko Rw No.Rt 01, Padi,\n'
          'Talangsuko, Kec. Turen, Kabupaten Malang,\n'
          'Jawa Timur 65175\n'
          'Tgl. 06-11-2026 15:20\n',
      'Alfamart',
    );
    expect(a.village, 'Talangsuko');
    expect(a.district, 'Turen');
  });
}
