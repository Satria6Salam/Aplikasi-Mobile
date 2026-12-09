import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../core/utils/month_utils.dart';
import '../data/models/transaction_model.dart';
import '../data/repositories/transaction_repository.dart';
import 'cash_flow_service.dart';

/// Total satu kategori atau satu toko dalam laporan.
class ReportRow {
  const ReportRow(this.name, this.amount, this.count);

  final String name;
  final double amount;
  final int count;
}

/// Data laporan bulanan yang siap dicetak.
class MonthlyReportData {
  const MonthlyReportData({
    required this.month,
    required this.userName,
    required this.transactions,
    required this.categories,
    required this.merchants,
    required this.flow,
    required this.previousExpense,
  });

  final DateTime month;
  final String userName;

  /// Terurut dari tanggal terlama.
  final List<TransactionModel> transactions;

  /// Terurut dari total terbesar.
  final List<ReportRow> categories;
  final List<ReportRow> merchants;
  final CashFlow flow;
  final double previousExpense;

  double get expense => transactions.fold<double>(
      0, (double s, TransactionModel t) => s + t.totalAmount);

  bool get isEmpty => transactions.isEmpty;

  /// Perubahan (%) dibanding bulan lalu; null bila bulan lalu kosong.
  double? get changePercent => previousExpense <= 0
      ? null
      : (expense - previousExpense) / previousExpense * 100;

  double get averagePerTransaction =>
      transactions.isEmpty ? 0 : expense / transactions.length;

  /// Menyusun ringkasan dari daftar transaksi (dipakai juga oleh pengujian).
  static MonthlyReportData fromTransactions({
    required DateTime month,
    required String userName,
    required List<TransactionModel> transactions,
    CashFlow? flow,
    double previousExpense = 0,
  }) {
    final List<TransactionModel> sorted =
        List<TransactionModel>.of(transactions)
          ..sort((TransactionModel a, TransactionModel b) =>
              a.transactionDate.compareTo(b.transactionDate));

    List<ReportRow> group(String Function(TransactionModel) key) {
      final Map<String, ReportRow> rows = <String, ReportRow>{};
      for (final TransactionModel t in sorted) {
        final String k = key(t);
        final ReportRow? old = rows[k];
        rows[k] = ReportRow(
            k, (old?.amount ?? 0) + t.totalAmount, (old?.count ?? 0) + 1);
      }
      return rows.values.toList()
        ..sort((ReportRow a, ReportRow b) => b.amount.compareTo(a.amount));
    }

    final double expense = sorted.fold<double>(
        0, (double s, TransactionModel t) => s + t.totalAmount);
    return MonthlyReportData(
      month: DateTime(month.year, month.month),
      userName: userName,
      transactions: sorted,
      categories: group((TransactionModel t) =>
          (t.categoryName ?? '').trim().isEmpty ? 'Lainnya' : t.categoryName!),
      merchants: group((TransactionModel t) =>
          t.merchantName.trim().isEmpty ? 'Tanpa nama' : t.merchantName.trim()),
      flow: flow ?? CashFlow(income: 0, expense: expense, saved: 0),
      previousExpense: previousExpense,
    );
  }
}

/// Mengumpulkan data laporan bulanan dari basis data.
class MonthlyReportService {
  MonthlyReportService({
    required TransactionRepository transactions,
    CashFlowService? cashFlow,
  })  : _transactions = transactions,
        _cashFlow = cashFlow;

  final TransactionRepository _transactions;
  final CashFlowService? _cashFlow;

  Future<MonthlyReportData> load(
    int userId,
    DateTime month, {
    String userName = '',
  }) async {
    final DateTime start = MonthUtils.startOf(month);
    final DateTime end = MonthUtils.endExclusive(month);
    final List<TransactionModel> items =
        await _transactions.getBetween(userId, start, end);
    final DateTime prev = DateTime(month.year, month.month - 1);
    final double previous = await _transactions.getTotalBetween(
        userId, MonthUtils.startOf(prev), MonthUtils.endExclusive(prev));
    CashFlow? flow;
    try {
      flow = await _cashFlow?.forRange(userId, start, end);
    } catch (_) {
      flow = null; // Laporan tetap dibuat tanpa data pemasukan.
    }
    return MonthlyReportData.fromTransactions(
      month: month,
      userName: userName,
      transactions: items,
      flow: flow,
      previousExpense: previous,
    );
  }
}

/// Mencetak laporan bulanan menjadi PDF A4: ringkasan, arus kas, kategori
/// (dengan batang perbandingan), toko terbanyak, dan daftar transaksi.
class MonthlyReportPdf {
  const MonthlyReportPdf();

  static const PdfColor _green = PdfColor.fromInt(0xFF16855A);
  static const PdfColor _greenDark = PdfColor.fromInt(0xFF0B5238);
  static const PdfColor _mint = PdfColor.fromInt(0xFFE6F5EC);
  static const PdfColor _gray = PdfColor.fromInt(0xFF64748B);
  static const PdfColor _red = PdfColor.fromInt(0xFFDC2626);
  static const PdfColor _line = PdfColor.fromInt(0xFFE2E8F0);

  static final NumberFormat _rupiah =
      NumberFormat.currency(locale: 'id_ID', symbol: 'Rp', decimalDigits: 0);

  static String money(double v) => _rupiah.format(v).replaceAll(' ', ' ');

  static String monthName(DateTime m) =>
      DateFormat('MMMM yyyy', 'id_ID').format(m);

  Future<Uint8List> build(MonthlyReportData data, {DateTime? printedAt}) {
    final pw.Document doc = pw.Document(
      title: 'Laporan Keuangan ${monthName(data.month)}',
      author: 'SmartReceipt',
    );
    final DateTime now = printedAt ?? DateTime.now();

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(36, 36, 36, 40),
        header: (pw.Context c) => c.pageNumber == 1
            ? pw.SizedBox()
            : pw.Padding(
                padding: const pw.EdgeInsets.only(bottom: 8),
                child: pw.Text(
                  'Laporan Keuangan ${monthName(data.month)}',
                  style: const pw.TextStyle(fontSize: 9, color: _gray),
                ),
              ),
        footer: (pw.Context c) => pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: <pw.Widget>[
            pw.Text(
              'Dibuat dengan SmartReceipt · '
              '${DateFormat('d MMM yyyy HH:mm', 'id_ID').format(now)}',
              style: const pw.TextStyle(fontSize: 8, color: _gray),
            ),
            pw.Text('Halaman ${c.pageNumber} dari ${c.pagesCount}',
                style: const pw.TextStyle(fontSize: 8, color: _gray)),
          ],
        ),
        build: (pw.Context c) => <pw.Widget>[
          _title(data),
          pw.SizedBox(height: 16),
          _summary(data),
          pw.SizedBox(height: 16),
          if (data.isEmpty)
            pw.Text('Tidak ada pengeluaran tercatat pada bulan ini.',
                style: const pw.TextStyle(color: _gray))
          else ...<pw.Widget>[
            _sectionTitle('Pengeluaran per Kategori'),
            _barTable(data.categories, data.expense),
            pw.SizedBox(height: 16),
            _sectionTitle('Toko Terbanyak'),
            _barTable(data.merchants.take(5).toList(), data.expense),
            pw.SizedBox(height: 16),
            _sectionTitle('Daftar Transaksi'),
            _transactionTable(data),
          ],
        ],
      ),
    );
    return doc.save();
  }

  pw.Widget _title(MonthlyReportData data) => pw.Container(
        width: double.infinity,
        padding: const pw.EdgeInsets.all(18),
        decoration: const pw.BoxDecoration(
          gradient: pw.LinearGradient(colors: <PdfColor>[_green, _greenDark]),
          borderRadius: pw.BorderRadius.all(pw.Radius.circular(14)),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: <pw.Widget>[
            pw.Text('SmartReceipt',
                style:
                    const pw.TextStyle(color: PdfColors.white, fontSize: 10)),
            pw.SizedBox(height: 4),
            pw.Text('Laporan Keuangan ${monthName(data.month)}',
                style: pw.TextStyle(
                    color: PdfColors.white,
                    fontSize: 20,
                    fontWeight: pw.FontWeight.bold)),
            if (data.userName.trim().isNotEmpty)
              pw.Text(data.userName,
                  style:
                      const pw.TextStyle(color: PdfColors.white, fontSize: 11)),
          ],
        ),
      );

  pw.Widget _summary(MonthlyReportData data) {
    final double? change = data.changePercent;
    final List<(String, String, PdfColor)> boxes = <(String, String, PdfColor)>[
      ('Total pengeluaran', money(data.expense), _greenDark),
      ('Jumlah transaksi', '${data.transactions.length}', _greenDark),
      ('Rata-rata/transaksi', money(data.averagePerTransaction), _greenDark),
      (
        'Dibanding bulan lalu',
        change == null
            ? '-'
            : '${change >= 0 ? 'Naik' : 'Turun'} ${change.abs().round()}%',
        change != null && change > 0 ? _red : _greenDark,
      ),
    ];
    final CashFlow f = data.flow;
    return pw.Column(children: <pw.Widget>[
      pw.Row(children: <pw.Widget>[
        for (int i = 0; i < boxes.length; i++) ...<pw.Widget>[
          if (i > 0) pw.SizedBox(width: 8),
          pw.Expanded(child: _box(boxes[i].$1, boxes[i].$2, boxes[i].$3)),
        ],
      ]),
      if (f.income > 0 || f.saved != 0 || f.opening != 0) ...<pw.Widget>[
        pw.SizedBox(height: 8),
        // Jalur saldo: saldo bulan lalu + pemasukan - pengeluaran - tabungan.
        pw.Row(children: <pw.Widget>[
          pw.Expanded(
              child: _box('Saldo bulan lalu', money(f.opening),
                  f.opening < -0.5 ? _red : _greenDark)),
          pw.SizedBox(width: 8),
          pw.Expanded(child: _box('+ Pemasukan', money(f.income), _greenDark)),
          pw.SizedBox(width: 8),
          pw.Expanded(child: _box('- Ditabung', money(f.saved), _greenDark)),
          pw.SizedBox(width: 8),
          pw.Expanded(
              child: _box('= Saldo akhir', money(f.closing),
                  f.isClosingNegative ? _red : _greenDark)),
        ]),
      ],
    ]);
  }

  pw.Widget _box(String label, String value, PdfColor color) => pw.Container(
        padding: const pw.EdgeInsets.all(10),
        decoration: const pw.BoxDecoration(
          color: _mint,
          borderRadius: pw.BorderRadius.all(pw.Radius.circular(10)),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: <pw.Widget>[
            pw.Text(label,
                style: const pw.TextStyle(fontSize: 8, color: _gray)),
            pw.SizedBox(height: 3),
            pw.Text(value,
                style: pw.TextStyle(
                    fontSize: 12,
                    fontWeight: pw.FontWeight.bold,
                    color: color)),
          ],
        ),
      );

  pw.Widget _sectionTitle(String text) => pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 6),
        child: pw.Text(text,
            style: pw.TextStyle(
                fontSize: 13,
                fontWeight: pw.FontWeight.bold,
                color: _greenDark)),
      );

  pw.Widget _barTable(List<ReportRow> rows, double total) {
    return pw.Column(children: <pw.Widget>[
      for (final ReportRow r in rows)
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 3),
          child: pw.Row(children: <pw.Widget>[
            pw.SizedBox(
              width: 130,
              child: pw.Text('${r.name} (${r.count})',
                  maxLines: 1, style: const pw.TextStyle(fontSize: 9)),
            ),
            pw.Expanded(
              child: pw.Stack(children: <pw.Widget>[
                pw.Container(
                  height: 9,
                  decoration: const pw.BoxDecoration(
                    color: _mint,
                    borderRadius: pw.BorderRadius.all(pw.Radius.circular(5)),
                  ),
                ),
                pw.LayoutBuilder(
                    builder: (pw.Context c, pw.BoxConstraints? box) {
                  final double w = (box?.maxWidth ?? 200) *
                      (total <= 0 ? 0 : (r.amount / total).clamp(0.02, 1.0));
                  return pw.Container(
                    width: w,
                    height: 9,
                    decoration: const pw.BoxDecoration(
                      color: _green,
                      borderRadius: pw.BorderRadius.all(pw.Radius.circular(5)),
                    ),
                  );
                }),
              ]),
            ),
            pw.SizedBox(width: 8),
            pw.SizedBox(
              width: 34,
              child: pw.Text(
                  total <= 0 ? '' : '${(r.amount / total * 100).round()}%',
                  textAlign: pw.TextAlign.right,
                  style: const pw.TextStyle(fontSize: 9, color: _gray)),
            ),
            pw.SizedBox(
              width: 80,
              child: pw.Text(money(r.amount),
                  textAlign: pw.TextAlign.right,
                  style: pw.TextStyle(
                      fontSize: 9, fontWeight: pw.FontWeight.bold)),
            ),
          ]),
        ),
    ]);
  }

  pw.Widget _transactionTable(MonthlyReportData data) {
    final DateFormat day = DateFormat('dd/MM', 'id_ID');
    return pw.TableHelper.fromTextArray(
      headers: <String>['Tanggal', 'Toko', 'Kategori', 'Total'],
      data: <List<String>>[
        for (final TransactionModel t in data.transactions)
          <String>[
            day.format(t.transactionDate),
            t.merchantName,
            t.categoryName ?? '-',
            money(t.totalAmount),
          ],
        <String>['', 'TOTAL', '', money(data.expense)],
      ],
      headerStyle: pw.TextStyle(
          color: PdfColors.white, fontSize: 9, fontWeight: pw.FontWeight.bold),
      headerDecoration: const pw.BoxDecoration(color: _green),
      cellStyle: const pw.TextStyle(fontSize: 9),
      cellAlignments: <int, pw.Alignment>{3: pw.Alignment.centerRight},
      headerAlignments: <int, pw.Alignment>{
        0: pw.Alignment.centerLeft,
        1: pw.Alignment.centerLeft,
        2: pw.Alignment.centerLeft,
        3: pw.Alignment.centerRight,
      },
      columnWidths: <int, pw.TableColumnWidth>{
        0: const pw.FixedColumnWidth(48),
        1: const pw.FlexColumnWidth(3),
        2: const pw.FlexColumnWidth(2),
        3: const pw.FixedColumnWidth(80),
      },
      oddRowDecoration: const pw.BoxDecoration(color: _mint),
      border: const pw.TableBorder(
          horizontalInside: pw.BorderSide(color: _line, width: 0.5)),
    );
  }
}
