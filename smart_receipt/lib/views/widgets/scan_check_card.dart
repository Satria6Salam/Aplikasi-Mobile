import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_decorations.dart';
import '../../core/theme/app_icons.dart';

/// Satu bagian hasil pembacaan struk dan apakah sudah terbaca dengan yakin.
class ScanCheck {
  const ScanCheck(this.label, this.ok, {this.detail});

  final String label;
  final bool ok;

  /// Keterangan singkat (mis. "4 barang" atau "perlu dicek").
  final String? detail;
}

/// Ringkasan hasil scan: bagian yang sudah terbaca (centang hijau) dan yang
/// perlu dicek pengguna (tanda kuning), serta skor keseluruhannya. Membantu
/// pengguna memeriksa hanya bagian yang meragukan, bukan seluruh formulir.
class ScanCheckCard extends StatelessWidget {
  const ScanCheckCard({super.key, required this.checks});

  final List<ScanCheck> checks;

  @override
  Widget build(BuildContext context) {
    final TextTheme textTheme = Theme.of(context).textTheme;
    final int ok = checks.where((ScanCheck c) => c.ok).length;
    final double ratio = checks.isEmpty ? 0 : ok / checks.length;
    final bool allOk = ok == checks.length;
    final Color accent = allOk ? AppColors.emerald : AppColors.warning;

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: AppDecorations.card(radius: AppRadius.cardLarge),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SizedBox(
                width: 44,
                height: 44,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    TweenAnimationBuilder<double>(
                      tween: Tween<double>(begin: 0, end: ratio),
                      duration: const Duration(milliseconds: 700),
                      curve: Curves.easeOutCubic,
                      builder: (BuildContext context, double v, Widget? _) =>
                          CircularProgressIndicator(
                        value: v,
                        strokeWidth: 5,
                        strokeCap: StrokeCap.round,
                        color: accent,
                        backgroundColor: accent.withValues(alpha: 0.15),
                      ),
                    ),
                    Text('$ok/${checks.length}',
                        style: textTheme.labelMedium?.copyWith(
                          color: AppColors.slateDark,
                          fontWeight: FontWeight.w700,
                        )),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Hasil pembacaan', style: textTheme.titleMedium),
                    Text(
                      allOk
                          ? 'Semua bagian terbaca. Cukup periksa sekilas.'
                          : 'Periksa bagian bertanda kuning sebelum menyimpan.',
                      style: textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [for (final ScanCheck c in checks) _Chip(check: c)],
          ),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.check});

  final ScanCheck check;

  @override
  Widget build(BuildContext context) {
    final Color fg = check.ok ? AppColors.emeraldDeep : AppColors.warningDeep;
    final Color bg = check.ok ? AppColors.emeraldTint : AppColors.warningTint;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(check.ok ? AppIcons.check : AppIcons.alertTriangle,
              size: 14, color: fg),
          const SizedBox(width: 6),
          Text(
            check.detail == null
                ? check.label
                : '${check.label} · ${check.detail}',
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: fg,
                  fontWeight: FontWeight.w600,
                ),
          ),
        ],
      ),
    );
  }
}
