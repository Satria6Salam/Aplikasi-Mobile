import 'package:shared_preferences/shared_preferences.dart';

import '../core/utils/formatters.dart';
import '../data/models/transaction_model.dart';
import '../data/repositories/transaction_repository.dart';
import 'notification_service.dart';
import 'reminder_settings.dart';

/// Satu pengingat pengeluaran yang terdeteksi dari pola belanja.
class SpendingAlert {
  const SpendingAlert({
    required this.key,
    required this.title,
    required this.body,
  });

  /// Kunci unik per minggu agar pengingat yang sama tidak dikirim berulang.
  final String key;
  final String title;
  final String body;
}

/// Menganalisis pola belanja 7 hari terakhir dibanding rata-rata 4 minggu
/// sebelumnya, lalu menyusun pengingat yang jelas:
///
/// - total minggu ini jauh di atas kebiasaan;
/// - satu kategori melonjak ("Konsumsi naik 45% dari biasanya");
/// - sering belanja di toko yang sama;
/// - laju bulan ini akan melewati total bulan lalu.
class SpendingAlertAnalyzer {
  const SpendingAlertAnalyzer();

  /// Kenaikan minimal agar dianggap lonjakan (40%).
  static const double riseThreshold = 0.4;

  /// Nilai minimal agar pengingat tidak muncul untuk belanja kecil.
  static const double minAmount = 25000;

  List<SpendingAlert> analyze({
    required List<TransactionModel> history,
    required DateTime now,
    double lastMonthTotal = 0,
  }) {
    final DateTime today = DateTime(now.year, now.month, now.day);
    final DateTime weekStart = today.subtract(const Duration(days: 6));
    final DateTime baseStart = weekStart.subtract(const Duration(days: 28));
    final String week = _weekKey(today);

    final List<TransactionModel> thisWeek = <TransactionModel>[];
    final List<TransactionModel> base = <TransactionModel>[];
    for (final TransactionModel t in history) {
      final DateTime d = DateTime(t.transactionDate.year,
          t.transactionDate.month, t.transactionDate.day);
      if (d.isAfter(today)) continue;
      if (!d.isBefore(weekStart)) {
        thisWeek.add(t);
      } else if (!d.isBefore(baseStart)) {
        base.add(t);
      }
    }

    final List<SpendingAlert> alerts = <SpendingAlert>[];
    double sum(Iterable<TransactionModel> list) => list.fold<double>(
        0, (double s, TransactionModel t) => s + t.totalAmount);

    // Rata-rata mingguan hanya dihitung bila ada riwayat yang cukup.
    final bool hasBase = base.length >= 3;
    final double weekTotal = sum(thisWeek);
    final double baseWeekly = sum(base) / 4;
    if (hasBase && weekTotal >= minAmount && baseWeekly > 0) {
      final double rise = weekTotal / baseWeekly - 1;
      if (rise >= riseThreshold) {
        alerts.add(SpendingAlert(
          key: 'total_$week',
          title: 'Belanja minggu ini lebih tinggi',
          body:
              'Pengeluaran 7 hari terakhir ${AppFormatters.rupiah(weekTotal)}, '
              '${(rise * 100).round()}% di atas rata-rata mingguan Anda '
              '(${AppFormatters.rupiah(baseWeekly)}).',
        ));
      }
    }

    if (hasBase) {
      final Map<String, double> nowCat = _byCategory(thisWeek);
      final Map<String, double> baseCat = _byCategory(base);
      String? worst;
      double worstRise = 0;
      nowCat.forEach((String cat, double amount) {
        final double avg = (baseCat[cat] ?? 0) / 4;
        if (amount < minAmount || avg <= 0) return;
        final double rise = amount / avg - 1;
        if (rise >= riseThreshold && rise > worstRise) {
          worst = cat;
          worstRise = rise;
        }
      });
      final String? cat = worst;
      if (cat != null) {
        alerts.add(SpendingAlert(
          key: 'cat_${cat.toLowerCase()}_$week',
          title: 'Belanja $cat melonjak',
          body:
              'Minggu ini belanja $cat ${AppFormatters.rupiah(nowCat[cat]!)}, '
              '${(worstRise * 100).round()}% lebih banyak dari biasanya.',
        ));
      }
    }

    // Sering belanja di toko yang sama dalam seminggu.
    final Map<String, List<TransactionModel>> byStore =
        <String, List<TransactionModel>>{};
    for (final TransactionModel t in thisWeek) {
      final String name = t.merchantName.trim();
      if (name.isEmpty) continue;
      byStore
          .putIfAbsent(name.toLowerCase(), () => <TransactionModel>[])
          .add(t);
    }
    final List<List<TransactionModel>> frequent = byStore.values
        .where((List<TransactionModel> l) => l.length >= 4)
        .toList()
      ..sort((List<TransactionModel> a, List<TransactionModel> b) =>
          sum(b).compareTo(sum(a)));
    if (frequent.isNotEmpty && sum(frequent.first) >= minAmount) {
      final List<TransactionModel> l = frequent.first;
      alerts.add(SpendingAlert(
        key: 'store_${l.first.merchantName.toLowerCase()}_$week',
        title: 'Sering belanja di ${l.first.merchantName}',
        body:
            '${l.length} kali minggu ini, total ${AppFormatters.rupiah(sum(l))}. '
            'Coba gabungkan belanja agar lebih hemat.',
      ));
    }

    // Laju bulan berjalan dibanding total bulan lalu.
    if (lastMonthTotal > 0 && now.day >= 7) {
      final double monthSoFar = sum(history.where((TransactionModel t) =>
          t.transactionDate.year == now.year &&
          t.transactionDate.month == now.month &&
          !t.transactionDate.isAfter(now)));
      final int days = DateTime(now.year, now.month + 1, 0).day;
      final double projected = monthSoFar / now.day * days;
      if (projected >= lastMonthTotal * 1.2 && monthSoFar >= minAmount) {
        alerts.add(SpendingAlert(
          key: 'pace_${now.year}_${now.month}',
          title: 'Bulan ini berpotensi lebih boros',
          body: 'Dengan laju sekarang, pengeluaran bulan ini sekitar '
              '${AppFormatters.rupiah(projected)}, lebih tinggi dari bulan lalu '
              '(${AppFormatters.rupiah(lastMonthTotal)}).',
        ));
      }
    }
    return alerts;
  }

  Map<String, double> _byCategory(List<TransactionModel> list) {
    final Map<String, double> out = <String, double>{};
    for (final TransactionModel t in list) {
      final String cat = (t.categoryName ?? '').trim();
      if (cat.isEmpty) continue;
      out[cat] = (out[cat] ?? 0) + t.totalAmount;
    }
    return out;
  }

  /// "2026-w48": minggu ke-n dalam tahun (Senin sebagai awal minggu).
  static String _weekKey(DateTime d) {
    final DateTime monday = d.subtract(Duration(days: d.weekday - 1));
    final int week = (monday.difference(DateTime(monday.year)).inDays ~/ 7) + 1;
    return '${monday.year}-w$week';
  }
}

/// Mengirim pengingat pengeluaran sebagai notifikasi, paling banyak dua per
/// pemeriksaan dan masing-masing sekali per minggu.
class SpendingAlertService {
  SpendingAlertService({
    required TransactionRepository transactions,
    required NotificationService notifications,
    SpendingAlertAnalyzer analyzer = const SpendingAlertAnalyzer(),
  })  : _transactions = transactions,
        _notifications = notifications,
        _analyzer = analyzer;

  final TransactionRepository _transactions;
  final NotificationService _notifications;
  final SpendingAlertAnalyzer _analyzer;

  static const int maxPerCheck = 2;

  /// Pengingat yang berlaku sekarang (tanpa mengirim notifikasi).
  Future<List<SpendingAlert>> current(int userId, {DateTime? now}) async {
    final DateTime at = now ?? DateTime.now();
    final DateTime today = DateTime(at.year, at.month, at.day);
    final DateTime from = today.subtract(const Duration(days: 40));
    final DateTime start = DateTime(at.year, at.month).isBefore(from)
        ? DateTime(at.year, at.month)
        : from;
    final List<TransactionModel> history = await _transactions.getBetween(
        userId, start, today.add(const Duration(days: 1)));
    final DateTime lastMonth = DateTime(at.year, at.month - 1);
    final double lastTotal = await _transactions.getTotalBetween(
        userId, lastMonth, DateTime(at.year, at.month));
    return _analyzer.analyze(
        history: history, now: at, lastMonthTotal: lastTotal);
  }

  Future<void> checkAndNotify(int userId, {DateTime? now}) async {
    final ReminderSettings settings = await ReminderSettings.load();
    if (!settings.notificationsEnabled || !settings.spendingAlerts) return;
    final List<SpendingAlert> alerts = await current(userId, now: now);
    if (alerts.isEmpty) return;
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    int sent = 0;
    for (final SpendingAlert a in alerts) {
      if (sent >= maxPerCheck) break;
      final String key = 'spending_alert_${userId}_${a.key}';
      if (prefs.getBool(key) == true) continue;
      await _notifications.showNow(
        id: NotificationService.spendingAlertBaseId + sent,
        title: a.title,
        body: a.body,
      );
      await prefs.setBool(key, true);
      sent++;
    }
  }
}
