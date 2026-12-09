import '../core/utils/month_utils.dart';
import '../data/repositories/income_repository.dart';
import '../data/repositories/savings_repository.dart';
import '../data/repositories/transaction_repository.dart';

/// Arus kas satu periode: uang masuk, uang belanja, dan uang yang disisihkan.
///
/// Setoran tabungan BUKAN pengeluaran: ia tidak masuk grafik belanja atau
/// anggaran, hanya mengurangi sisa uang bebas. Penarikan tabungan
/// (setoran negatif) mengembalikan uang ke sisa.
///
/// Sisa uang berkelanjutan antarbulan: [opening] adalah saldo yang terbawa
/// dari semua periode sebelumnya, dan [closing] adalah saldo akhir periode
/// yang akan terbawa ke periode berikutnya.
class CashFlow {
  const CashFlow({
    required this.income,
    required this.expense,
    required this.saved,
    this.opening = 0,
  });

  static const CashFlow zero = CashFlow(income: 0, expense: 0, saved: 0);

  final double income;
  final double expense;

  /// Setoran bersih ke tabungan (setoran dikurangi penarikan).
  final double saved;

  /// Saldo awal: sisa uang yang terbawa dari periode-periode sebelumnya.
  final double opening;

  /// Hasil bersih periode ini saja: pemasukan - pengeluaran - tabungan.
  double get free => income - expense - saved;

  /// Saldo akhir: saldo awal + hasil bersih periode ini. Terbawa ke
  /// periode berikutnya sebagai saldo awal.
  double get closing => opening + free;

  /// Periode ini lebih banyak keluar daripada masuk.
  bool get isDeficit => free < -0.5;

  /// Saldo akhir (termasuk saldo terbawa) di bawah nol.
  bool get isClosingNegative => closing < -0.5;

  CashFlow withOpening(double value) => CashFlow(
        income: income,
        expense: expense,
        saved: saved,
        opening: value,
      );
  bool get hasData => income != 0 || expense != 0 || saved != 0;

  /// Bagian pemasukan yang dibelanjakan (0 bila tidak ada pemasukan).
  double get spentRatio => income > 0 ? expense / income : 0;
}

/// Arus kas sebuah bulan (untuk grafik tren).
class MonthCashFlow {
  const MonthCashFlow({required this.month, required this.flow});

  /// Tanggal 1 pada bulan tersebut.
  final DateTime month;
  final CashFlow flow;
}

class CashFlowService {
  CashFlowService({
    required IncomeRepository incomes,
    required SavingsRepository savings,
    required TransactionRepository transactions,
  })  : _incomes = incomes,
        _savings = savings,
        _transactions = transactions;

  final IncomeRepository _incomes;
  final SavingsRepository _savings;
  final TransactionRepository _transactions;

  /// Awal pencatatan: semua data sebelum tanggal ini dianggap tidak ada.
  static final DateTime _epoch = DateTime(2000);

  /// Arus kas [start]..[endExclusive], lengkap dengan saldo awal yang
  /// terbawa dari semua data sebelum [start].
  Future<CashFlow> forRange(
    int userId,
    DateTime start,
    DateTime endExclusive,
  ) async {
    final CashFlow flow = await _rawRange(userId, start, endExclusive);
    return flow.withOpening(await openingBalance(userId, start));
  }

  /// Saldo yang terbawa ke [start]: total pemasukan - pengeluaran - tabungan
  /// dari semua data sebelum [start].
  Future<double> openingBalance(int userId, DateTime start) async {
    if (!start.isAfter(_epoch)) return 0;
    return (await _rawRange(userId, _epoch, start)).free;
  }

  Future<CashFlow> _rawRange(
    int userId,
    DateTime start,
    DateTime endExclusive,
  ) async {
    final double income =
        await _incomes.getTotalBetween(userId, start, endExclusive);
    final double expense =
        await _transactions.getTotalBetween(userId, start, endExclusive);
    final double saved =
        await _savings.getNetDepositsBetween(userId, start, endExclusive);
    return CashFlow(income: income, expense: expense, saved: saved);
  }

  /// [count] bulan terakhir sampai bulan [now], terlama lebih dulu.
  Future<List<MonthCashFlow>> lastMonths(
    int userId,
    int count, {
    DateTime? now,
  }) async {
    final DateTime current = now ?? DateTime.now();
    final List<MonthCashFlow> result = <MonthCashFlow>[];
    double? opening;
    for (int i = count - 1; i >= 0; i--) {
      final DateTime month = DateTime(current.year, current.month - i);
      final DateTime start = MonthUtils.startOf(month);
      // Saldo awal bulan pertama dihitung sekali; bulan berikutnya cukup
      // melanjutkan saldo akhir bulan sebelumnya.
      opening ??= await openingBalance(userId, start);
      final CashFlow flow =
          (await _rawRange(userId, start, MonthUtils.endExclusive(month)))
              .withOpening(opening);
      result.add(MonthCashFlow(month: month, flow: flow));
      opening = flow.closing;
    }
    return result;
  }
}
