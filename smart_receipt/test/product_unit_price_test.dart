import 'package:flutter_test/flutter_test.dart';
import 'package:smart_receipt/services/product_unit_price.dart';

void main() {
  group('Harga per satuan', () {
    test('menormalisasi satuan isi ke kilogram', () {
      final ProductUnitPrice? result =
          ProductUnitPrice.fromTitle('Beras premium 5 kg', 75000);

      expect(result?.amount, 15000);
      expect(result?.unit, 'kg');
    });

    test('menggabungkan kemasan multipack lalu menormalisasi ke liter', () {
      final ProductUnitPrice? result =
          ProductUnitPrice.fromTitle('Minyak goreng 2 x 500 ml', 24000);

      expect(result?.amount, 24000);
      expect(result?.unit, 'L');
    });

    test('mengenali singkatan gram dan angka desimal lokal', () {
      final ProductUnitPrice? grams =
          ProductUnitPrice.fromTitle('Tepung terigu 250 gr', 12500);
      final ProductUnitPrice? decimal =
          ProductUnitPrice.fromTitle('Beras 1,5 kg', 30000);

      expect(grams?.amount, 50000);
      expect(decimal?.amount, 20000);
    });

    test('menghitung harga per buah dan mengabaikan ukuran tak dikenal', () {
      final ProductUnitPrice? count =
          ProductUnitPrice.fromTitle('Telur ayam 10 butir', 20000);
      final ProductUnitPrice? unknown =
          ProductUnitPrice.fromTitle('Minyak goreng refill', 18000);

      expect(count?.amount, 2000);
      expect(count?.unit, 'pcs');
      expect(unknown, isNull);
    });
  });
}
