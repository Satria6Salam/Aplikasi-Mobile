import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:smart_receipt/data/models/transaction_model.dart';
import 'package:smart_receipt/services/cash_flow_service.dart';
import 'package:smart_receipt/services/monthly_report.dart';
import 'package:smart_receipt/services/spending_alert_service.dart';

int _id = 0;

TransactionModel tx(
  DateTime date,
  double amount, {
  String merchant = 'Indomaret',
  String category = 'Konsumsi',
}) =>
    TransactionModel(
      id: ++_id,
      userId: 1,
      merchantName: merchant,
      transactionDate: date,
      totalAmount: amount,
      categoryId: 1,
      categoryName: category,
      createdAt: date,
      updatedAt: date,
    );

void main() {
  setUpAll(() async {
    await initializeDateFormatting('id_ID');
  });

  // Kamis, 26 November 2026.
  final DateTime now = DateTime(2026, 11, 26, 19);
  const SpendingAlertAnalyzer analyzer = SpendingAlertAnalyzer();

  /// Empat minggu sebelumnya: 100 rb per minggu untuk Konsumsi.
  List<TransactionModel> baseline() => <TransactionModel>[
        for (int w = 1; w <= 4; w++)
          tx(now.subtract(Duration(days: 7 * w + 2)), 100000,
              merchant: 'Warung $w'),
      ];

  group('Pengingat pengeluaran', () {
    test('belanja minggu ini melonjak: total dan kategori diberi tahu', () {
      final List<SpendingAlert> alerts = analyzer.analyze(
        now: now,
        history: <TransactionModel>[
          ...baseline(),
          tx(now.subtract(const Duration(days: 1)), 90000, merchant: 'A'),
          tx(now.subtract(const Duration(days: 2)), 80000, merchant: 'B'),
        ],
      );

      final List<String> titles =
          alerts.map((SpendingAlert a) => a.title).toList();
      expect(titles, contains('Belanja minggu ini lebih tinggi'));
      expect(titles, contains('Belanja Konsumsi melonjak'));
      expect(alerts.first.body, contains('70%'));
    });

    test('belanja normal: tidak ada pengingat', () {
      final List<SpendingAlert> alerts = analyzer.analyze(
        now: now,
        history: <TransactionModel>[
          ...baseline(),
          tx(now.subtract(const Duration(days: 1)), 95000),
        ],
      );
      expect(alerts, isEmpty);
    });

    test('riwayat terlalu sedikit: tidak menebak kenaikan', () {
      final List<SpendingAlert> alerts = analyzer.analyze(
        now: now,
        history: <TransactionModel>[
          tx(now.subtract(const Duration(days: 20)), 10000),
          tx(now.subtract(const Duration(days: 1)), 500000),
        ],
      );
      expect(alerts, isEmpty);
    });

    test('sering belanja di toko yang sama', () {
      final List<SpendingAlert> alerts = analyzer.analyze(
        now: now,
        history: <TransactionModel>[
          for (int d = 0; d < 4; d++)
            tx(now.subtract(Duration(days: d)), 15000, merchant: 'Alfamart'),
        ],
      );
      expect(alerts.single.title, 'Sering belanja di Alfamart');
      expect(alerts.single.body, contains('4 kali'));
    });

    test('laju bulan ini melewati bulan lalu', () {
      final List<SpendingAlert> alerts = analyzer.analyze(
        now: now,
        lastMonthTotal: 300000,
        history: <TransactionModel>[
          tx(DateTime(2026, 11, 3), 200000, merchant: 'X'),
          tx(DateTime(2026, 11, 10), 200000, merchant: 'Y'),
        ],
      );
      expect(alerts.map((SpendingAlert a) => a.key), contains('pace_2026_11'));
    });

    test('kunci berbeda tiap minggu agar dikirim sekali per minggu', () {
      List<String> keys(DateTime at) => analyzer
          .analyze(
            now: at,
            history: <TransactionModel>[
              for (int d = 0; d < 4; d++)
                tx(at.subtract(Duration(days: d)), 15000, merchant: 'Alfamart'),
            ],
          )
          .map((SpendingAlert a) => a.key)
          .toList();
      expect(keys(now), isNot(equals(keys(now.add(const Duration(days: 7))))));
    });
  });

  group('Laporan PDF bulanan', () {
    final List<TransactionModel> november = <TransactionModel>[
      tx(DateTime(2026, 11, 6), 33000),
      tx(DateTime(2026, 11, 2), 25000,
          merchant: 'Alfamart', category: 'Bahan Makanan'),
      tx(DateTime(2026, 11, 6), 61000, category: 'Kebutuhan Rumah'),
    ];

    test('ringkasan: total, urutan, kategori, toko, dan perubahan', () {
      final MonthlyReportData d = MonthlyReportData.fromTransactions(
        month: DateTime(2026, 11, 15),
        userName: 'Demo',
        transactions: november,
        previousExpense: 100000,
        flow: const CashFlow(income: 3500000, expense: 119000, saved: 500000),
      );

      expect(d.month, DateTime(2026, 11));
      expect(d.expense, 119000);
      expect(d.transactions.first.transactionDate, DateTime(2026, 11, 2));
      expect(d.categories.first.name, 'Kebutuhan Rumah');
      expect(d.merchants.first.name, 'Indomaret');
      expect(d.merchants.first.count, 2);
      expect(d.changePercent!.round(), 19);
      expect(d.flow.free, 2881000);
    });

    test('PDF terbentuk dan memuat judul bulan', () async {
      final MonthlyReportData d = MonthlyReportData.fromTransactions(
        month: DateTime(2026, 11),
        userName: 'Demo',
        transactions: november,
      );
      final Uint8List bytes = await const MonthlyReportPdf()
          .build(d, printedAt: DateTime(2026, 12, 1));

      expect(latin1.decode(bytes.sublist(0, 5)), '%PDF-');
      expect(bytes.length, greaterThan(2000));
      expect(MonthlyReportPdf.monthName(d.month), 'November 2026');
      expect(MonthlyReportPdf.money(33000), 'Rp33.000');
    });

    test('bulan tanpa transaksi tetap menghasilkan PDF', () async {
      final MonthlyReportData d = MonthlyReportData.fromTransactions(
        month: DateTime(2026, 10),
        userName: '',
        transactions: const <TransactionModel>[],
      );
      expect(d.isEmpty, isTrue);
      expect(d.changePercent, isNull);
      final Uint8List bytes = await const MonthlyReportPdf().build(d);
      expect(latin1.decode(bytes.sublist(0, 5)), '%PDF-');
    });

    test('laporan panjang terbagi beberapa halaman tanpa galat', () async {
      final MonthlyReportData d = MonthlyReportData.fromTransactions(
        month: DateTime(2026, 11),
        userName: 'Demo',
        transactions: <TransactionModel>[
          for (int i = 0; i < 120; i++)
            tx(DateTime(2026, 11, 1 + i % 28), 10000.0 + i,
                merchant: 'Toko ${i % 9}'),
        ],
      );
      final Uint8List bytes = await const MonthlyReportPdf().build(d);
      expect(bytes.length, greaterThan(5000));
    });
  });
}
