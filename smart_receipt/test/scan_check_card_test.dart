import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_receipt/views/widgets/scan_check_card.dart';

void main() {
  testWidgets('menghitung bagian yang terbaca dan menandai yang perlu dicek',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: ScanCheckCard(checks: <ScanCheck>[
            ScanCheck('Toko', true),
            ScanCheck('Total', true),
            ScanCheck('Alamat', false),
          ]),
        ),
      ),
    ));
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('2/3'), findsOneWidget);
    expect(find.textContaining('bertanda kuning'), findsOneWidget);
    expect(find.text('Alamat'), findsOneWidget);
  });

  testWidgets('semua terbaca: pesan cukup periksa sekilas', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: ScanCheckCard(checks: <ScanCheck>[
          ScanCheck('Barang', true, detail: '4'),
        ]),
      ),
    ));
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('1/1'), findsOneWidget);
    expect(find.text('Barang · 4'), findsOneWidget);
    expect(find.textContaining('sekilas'), findsOneWidget);
  });
}
