import 'dart:math' as math;

import 'dart:async';

import 'package:flutter/material.dart';

import 'animated_card.dart';
import 'chart_style.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_routes.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_decorations.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/utils/dashboard_period.dart';
import '../../core/utils/formatters.dart';
import '../../services/cash_flow_service.dart';
import '../../viewmodels/auth_viewmodel.dart';
import '../../viewmodels/cash_flow_viewmodel.dart';
import '../../viewmodels/dashboard_viewmodel.dart';
import 'price_line_chart.dart';

/// Memuat arus kas untuk periode yang sedang dilihat di Dasbor dan
/// membagikannya ke [CashFlowBalanceCard] dan [CashFlowTrendCard].
///
/// Memuat ulang sendiri saat periode atau total pengeluaran di Dasbor berubah
/// (mis. setelah memindai struk).
class CashFlowScope extends StatefulWidget {
  const CashFlowScope({super.key, required this.child});

  final Widget child;

  @override
  State<CashFlowScope> createState() => _CashFlowScopeState();
}

class _CashFlowScopeState extends State<CashFlowScope> {
  late final CashFlowViewModel _vm = CashFlowViewModel(
    authViewModel: context.read<AuthViewModel>(),
    service: context.read<CashFlowService>(),
  );
  String? _loadedKey;

  @override
  void dispose() {
    _vm.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final DashboardViewModel dash = context.watch<DashboardViewModel>();
    final DashboardPeriod period = dash.period;
    final String key =
        '${period.mode.name}-${period.anchor.toIso8601String()}-${dash.total}-${dash.transactionCount}';

    // Muat ulang setelah frame ini selesai (tidak boleh saat build).
    if (!dash.isLoading && key != _loadedKey) {
      _loadedKey = key;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_vm.load(period));
      });
    }
    return ChangeNotifierProvider<CashFlowViewModel>.value(
      value: _vm,
      child: widget.child,
    );
  }
}

/// Kartu "Pemasukan & Sisa Uang": saldo yang terbawa dari periode lalu,
/// uang masuk, uang keluar, dan uang yang ditabung, lalu saldo akhir yang
/// terbawa ke periode berikutnya. Disusun sebagai rekap bertahap agar jalur
/// "saldo lalu + pemasukan − pengeluaran − tabungan = saldo akhir" terbaca.
class CashFlowBalanceCard extends StatelessWidget {
  const CashFlowBalanceCard({super.key});

  Future<void> _open(BuildContext context, String route) async {
    final CashFlowViewModel vm = context.read<CashFlowViewModel>();
    await context.push(route);
    await vm.reload();
  }

  @override
  Widget build(BuildContext context) {
    final CashFlowViewModel vm = context.watch<CashFlowViewModel>();
    final DashboardPeriod period = context.watch<DashboardViewModel>().period;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final CashFlow flow = vm.flow;
    final bool noIncome = flow.income <= 0;

    return AnimatedCard(
      radius: AppRadius.cardLarge,
      padding: const EdgeInsets.all(AppSpacing.lg),
      phase: 0.23,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(AppIcons.wallet, size: 20, color: AppColors.emerald),
              const SizedBox(width: 8),
              Expanded(
                child:
                    Text('Pemasukan & Sisa Uang', style: textTheme.titleMedium),
              ),
              if (vm.isLoading)
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
          const SizedBox(height: 2),
          Text(AppFormatters.period(period), style: textTheme.bodySmall),
          const SizedBox(height: AppSpacing.md),
          _ClosingBalance(flow: flow, period: period),
          const SizedBox(height: AppSpacing.md),
          _Recap(flow: flow, period: period),
          if (noIncome) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              flow.opening.abs() > 0.5
                  ? 'Belum ada pemasukan pada periode ini. Saldo di atas berasal dari sisa periode sebelumnya.'
                  : 'Belum ada pemasukan pada periode ini. Catat pemasukan agar sisa uang Anda bisa dihitung.',
              style: textTheme.bodySmall,
            ),
          ] else ...[
            const SizedBox(height: AppSpacing.md),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: flow.spentRatio.clamp(0.0, 1.0),
                minHeight: 8,
                backgroundColor: AppColors.border,
                valueColor: AlwaysStoppedAnimation<Color>(
                  flow.spentRatio > 1 ? AppColors.error : AppColors.emerald,
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Dibelanjakan ${AppFormatters.percent(flow.spentRatio)} dari pemasukan',
              style: textTheme.bodySmall,
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _open(context, AppRoutes.incomes),
                  icon: Icon(AppIcons.plus, size: 18),
                  label: const Text('Pemasukan'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _open(context, AppRoutes.savings),
                  icon: Icon(AppIcons.piggyBank, size: 18),
                  label: const Text('Tabungan'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Grafik 6 bulan pemasukan dan pengeluaran. Tidak tampil bila belum ada data.
class CashFlowTrendCard extends StatelessWidget {
  const CashFlowTrendCard({super.key});

  @override
  Widget build(BuildContext context) {
    final CashFlowViewModel vm = context.watch<CashFlowViewModel>();
    if (!vm.trend.any((MonthCashFlow m) => m.flow.hasData)) {
      return const SizedBox.shrink();
    }
    final TextTheme textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.lg),
      child: AnimatedCard(
        radius: AppRadius.cardLarge,
        padding: const EdgeInsets.all(AppSpacing.lg),
        phase: 0.46,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Pemasukan vs Pengeluaran', style: textTheme.titleMedium),
            const SizedBox(height: 2),
            Text('6 bulan terakhir', style: textTheme.bodySmall),
            const SizedBox(height: AppSpacing.md),
            CashFlowChart(months: vm.trend),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _Legend(color: AppColors.emerald, label: 'Pemasukan'),
                const SizedBox(width: 16),
                _Legend(color: AppColors.error, label: 'Pengeluaran'),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            Text('Jalur saldo', style: textTheme.titleSmall),
            const SizedBox(height: 2),
            Text(
              'Saldo akhir tiap bulan terbawa menjadi saldo awal bulan berikutnya.',
              style: textTheme.bodySmall,
            ),
            const SizedBox(height: AppSpacing.sm),
            _BalancePath(months: vm.trend),
          ],
        ),
      ),
    );
  }
}

/// Label saldo terbawa sesuai jenis periode.
String _openingLabel(DashboardPeriod period) {
  switch (period.mode) {
    case PeriodMode.day:
      return 'Saldo hari sebelumnya';
    case PeriodMode.month:
      return 'Saldo bulan lalu';
    case PeriodMode.year:
      return 'Saldo tahun lalu';
  }
}

/// Saldo akhir periode, ditonjolkan; merah bila minus.
class _ClosingBalance extends StatelessWidget {
  const _ClosingBalance({required this.flow, required this.period});

  final CashFlow flow;
  final DashboardPeriod period;

  @override
  Widget build(BuildContext context) {
    final TextTheme textTheme = Theme.of(context).textTheme;
    final bool negative = flow.isClosingNegative;
    final String next = switch (period.mode) {
      PeriodMode.day => 'hari berikutnya',
      PeriodMode.month => 'bulan berikutnya',
      PeriodMode.year => 'tahun berikutnya',
    };
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: negative ? AppColors.errorTint : AppColors.emeraldTint,
        borderRadius: BorderRadius.circular(AppRadius.card),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('Saldo akhir', style: textTheme.bodySmall),
              if (negative) ...[
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppColors.error,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    'Minus',
                    style: textTheme.labelSmall?.copyWith(
                        color: AppColors.white, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              AppFormatters.rupiah(flow.closing),
              style: AppTextStyles.amount(
                size: 26,
                color: negative ? AppColors.error : AppColors.emeraldDeep,
              ),
            ),
          ),
          Text('Terbawa ke $next', style: textTheme.bodySmall),
        ],
      ),
    );
  }
}

/// Rekap bertahap: saldo lalu + pemasukan − pengeluaran − tabungan
/// = saldo akhir, plus hasil bersih periode ini.
class _Recap extends StatelessWidget {
  const _Recap({required this.flow, required this.period});

  final CashFlow flow;
  final DashboardPeriod period;

  @override
  Widget build(BuildContext context) {
    final TextTheme textTheme = Theme.of(context).textTheme;
    // Setoran negatif = penarikan tabungan, yang menambah saldo.
    final bool withdrew = flow.saved < -0.5;
    final double net = flow.free;
    return Column(
      children: [
        _RecapLine(
          sign: '',
          label: _openingLabel(period),
          value: flow.opening,
          color: flow.opening < -0.5 ? AppColors.error : AppColors.coolGray,
        ),
        _RecapLine(
          sign: '+',
          label: 'Pemasukan',
          value: flow.income,
          color: AppColors.emeraldDeep,
        ),
        _RecapLine(
          sign: '−',
          label: 'Pengeluaran',
          value: flow.expense,
          color: AppColors.error,
        ),
        _RecapLine(
          sign: withdrew ? '+' : '−',
          label: withdrew ? 'Ditarik dari tabungan' : 'Ditabung',
          value: flow.saved.abs(),
          color: AppColors.warningDeep,
        ),
        const Divider(height: AppSpacing.md),
        _RecapLine(
          sign: '=',
          label: 'Saldo akhir',
          value: flow.closing,
          color: flow.isClosingNegative ? AppColors.error : AppColors.emeraldDeep,
          bold: true,
        ),
        const SizedBox(height: 4),
        Align(
          alignment: Alignment.centerLeft,
          child: Text(
            'Hasil periode ini: ${net >= 0 ? '+' : '−'}${AppFormatters.rupiah(net.abs())}'
            '${flow.isDeficit ? ' (lebih banyak keluar daripada masuk)' : ''}',
            style: textTheme.bodySmall?.copyWith(
              color: flow.isDeficit ? AppColors.error : null,
            ),
          ),
        ),
      ],
    );
  }
}

class _RecapLine extends StatelessWidget {
  const _RecapLine({
    required this.sign,
    required this.label,
    required this.value,
    required this.color,
    this.bold = false,
  });

  final String sign;
  final String label;
  final double value;
  final Color color;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    final TextTheme textTheme = Theme.of(context).textTheme;
    final FontWeight weight = bold ? FontWeight.w700 : FontWeight.w500;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          SizedBox(
            width: 18,
            child: Text(
              sign,
              style: textTheme.bodyMedium
                  ?.copyWith(color: color, fontWeight: FontWeight.w700),
            ),
          ),
          Expanded(
            child: Text(
              label,
              style: textTheme.bodyMedium?.copyWith(fontWeight: weight),
            ),
          ),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(
                AppFormatters.rupiah(value),
                style: AppTextStyles.amount(
                  size: bold ? 16 : 14,
                  color: color,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Jalur saldo per bulan: saldo awal → saldo akhir, dengan perubahan bersih.
class _BalancePath extends StatelessWidget {
  const _BalancePath({required this.months});

  final List<MonthCashFlow> months;

  @override
  Widget build(BuildContext context) {
    final TextTheme textTheme = Theme.of(context).textTheme;
    final List<MonthCashFlow> shown = months
        .where((MonthCashFlow m) =>
            m.flow.hasData || m.flow.opening.abs() > 0.5)
        .toList();
    if (shown.isEmpty) return const SizedBox.shrink();
    return Column(
      children: [
        for (final MonthCashFlow m in shown)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                SizedBox(
                  width: 64,
                  child: Text(
                    '${AppFormatters.monthShort(m.month.month)} ${m.month.year}',
                    style: textTheme.labelSmall,
                  ),
                ),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '${AppFormatters.rupiah(m.flow.opening)} → '
                      '${AppFormatters.rupiah(m.flow.closing)}',
                      style: AppTextStyles.amount(
                        size: 13,
                        color: m.flow.isClosingNegative
                            ? AppColors.error
                            : AppColors.emeraldDeep,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${m.flow.free >= 0 ? '+' : '−'}'
                  '${PriceLineChart.compact(m.flow.free.abs())}',
                  style: textTheme.labelSmall?.copyWith(
                    color: m.flow.isDeficit
                        ? AppColors.error
                        : AppColors.emeraldDeep,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(label, style: Theme.of(context).textTheme.labelSmall),
      ],
    );
  }
}

/// Grafik batang berdampingan: pemasukan (hijau) dan pengeluaran (merah)
/// per bulan. Batang tumbuh dengan animasi saat pertama tampil.
class CashFlowChart extends StatelessWidget {
  const CashFlowChart({super.key, required this.months, this.height = 150});

  final List<MonthCashFlow> months;
  final double height;

  @override
  Widget build(BuildContext context) {
    final TextStyle labelStyle =
        Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: AppColors.coolGray,
                  fontSize: 10,
                ) ??
            const TextStyle(fontSize: 10, color: AppColors.coolGray);
    final String signature = months
        .map((MonthCashFlow m) =>
            '${m.flow.income.round()}/${m.flow.expense.round()}')
        .join('-');
    return SizedBox(
      height: height,
      width: double.infinity,
      child: TweenAnimationBuilder<double>(
        key: ValueKey<String>(signature),
        tween: Tween<double>(begin: 0, end: 1),
        duration: const Duration(milliseconds: 900),
        curve: Curves.easeOutCubic,
        builder: (BuildContext context, double progress, Widget? child) {
          return CustomPaint(
            painter: _CashFlowChartPainter(
              months: months,
              labelStyle: labelStyle,
              progress: progress,
            ),
          );
        },
      ),
    );
  }
}

class _CashFlowChartPainter extends CustomPainter {
  _CashFlowChartPainter({
    required this.months,
    required this.labelStyle,
    required this.progress,
  });

  final List<MonthCashFlow> months;
  final TextStyle labelStyle;
  final double progress;

  static const double _left = 40;
  static const double _bottom = 20;
  static const double _top = 6;

  TextPainter _text(String text) => TextPainter(
        text: TextSpan(text: text, style: labelStyle),
        textDirection: TextDirection.ltr,
      )..layout();

  @override
  void paint(Canvas canvas, Size size) {
    if (months.isEmpty) return;
    final Rect area =
        Rect.fromLTRB(_left, _top, size.width - 4, size.height - _bottom);

    double maxValue = 0;
    for (final MonthCashFlow m in months) {
      if (m.flow.income > maxValue) maxValue = m.flow.income;
      if (m.flow.expense > maxValue) maxValue = m.flow.expense;
    }
    if (maxValue <= 0) maxValue = 1;

    final Paint grid = Paint()
      ..color = const Color(0x2616855A)
      ..strokeWidth = 1;
    for (int i = 0; i <= 2; i++) {
      final double y = area.top + area.height * i / 2;
      paintDashedLine(
          canvas, Offset(area.left, y), Offset(area.right, y), grid);
      final TextPainter label =
          _text(PriceLineChart.compact(maxValue * (1 - i / 2)));
      label.paint(
          canvas, Offset(area.left - label.width - 6, y - label.height / 2));
    }

    final double slot = area.width / months.length;
    final double barWidth = (slot * 0.28).clamp(4.0, 18.0);
    final double radius = barWidth / 2;
    for (int i = 0; i < months.length; i++) {
      final double center = area.left + slot * (i + 0.5);
      void bar(double value, double dx, List<Color> colors) {
        if (value <= 0) return;
        final double h =
            math.max(radius, area.height * (value / maxValue) * progress);
        final Rect rect =
            Rect.fromLTWH(center + dx, area.bottom - h, barWidth, h);
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            rect,
            topLeft: Radius.circular(radius),
            topRight: Radius.circular(radius),
          ),
          Paint()..shader = ChartGradients.vertical(colors).createShader(rect),
        );
      }

      bar(months[i].flow.income, -barWidth - 1.5, ChartGradients.income);
      bar(months[i].flow.expense, 1.5, ChartGradients.expense);

      final TextPainter name =
          _text(AppFormatters.monthShort(months[i].month.month));
      name.paint(canvas,
          Offset(center - name.width / 2, size.height - name.height - 2));
    }
  }

  @override
  bool shouldRepaint(covariant _CashFlowChartPainter old) =>
      old.months != months ||
      old.labelStyle != labelStyle ||
      old.progress != progress;
}
