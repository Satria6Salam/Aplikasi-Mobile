import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_routes.dart';
import '../../core/theme/app_decorations.dart';
import '../../core/theme/app_icons.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/thousands_separator_formatter.dart';
import '../../data/models/transaction_model.dart';
import '../../services/ocr_service.dart' show OcrEngine;
import '../../viewmodels/scan_viewmodel.dart';
import '../widgets/ai_result_badge.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/custom_button.dart';
import '../widgets/custom_textfield.dart';
import '../widgets/date_input_field.dart';
import '../widgets/empty_state.dart';
import '../widgets/fade_slide_in.dart';
import '../widgets/grouped_items_section.dart';
import '../widgets/item_editor_sheet.dart';
import '../widgets/message_banner.dart';
import '../widgets/raw_text_section.dart';
import '../widgets/receipt_image_card.dart';
import '../widgets/store_location_card.dart';
import '../widgets/scan_check_card.dart';

/// Form Pratinjau & Validasi (UC-04): pengguna memeriksa dan menyunting hasil
/// OCR + AI (merchant, tanggal, total, serta nama, harga, dan kategori tiap barang)
/// sebelum data dikunci ke basis data.
class PreviewScreen extends StatefulWidget {
  const PreviewScreen({super.key});

  @override
  State<PreviewScreen> createState() => _PreviewScreenState();
}

class _PreviewScreenState extends State<PreviewScreen> {
  late final TextEditingController _merchantController;
  late final TextEditingController _amountController;
  late final TextEditingController _notesController;

  @override
  void initState() {
    super.initState();
    final ScanDraft? draft = context.read<ScanViewModel>().draft;
    final double? amount = draft?.totalAmount;
    _merchantController =
        TextEditingController(text: draft?.merchantName ?? '');
    _amountController = TextEditingController(
      text: amount == null ? '' : AppFormatters.amountInput(amount),
    );
    _notesController = TextEditingController(text: draft?.notes ?? '');
  }

  @override
  void dispose() {
    _merchantController.dispose();
    _amountController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  String _qualityMessage(ScanDraft draft) {
    final String issues = draft.qualityNotes.isEmpty
        ? 'Foto kurang jelas'
        : 'Foto kurang jelas (${draft.qualityNotes.join(', ')})';
    return draft.usedEnhancedImage
        ? '$issues. Foto sudah diperjelas otomatis sebelum dibaca; mohon periksa kembali nama barang dan harganya.'
        : '$issues. Mohon periksa kembali nama barang dan harganya, atau foto ulang di tempat yang lebih terang.';
  }

  Future<_AttachChoice?> _askAttach(DuplicateMatch match) {
    return showDialog<_AttachChoice>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('Lengkapi transaksi QRIS?'),
        content: Text(
          '${_duplicateSummary(match)}\n\n'
          'Transaksi ini tercatat dari Scan QRIS dan belum punya rincian barang. '
          'Lengkapi dengan rincian dari struk ini, tanpa membuat transaksi ganda?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Periksa Lagi'),
          ),
          TextButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(_AttachChoice.saveNew),
            child: const Text('Simpan Baru'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(_AttachChoice.attach),
            child: const Text('Lengkapi'),
          ),
        ],
      ),
    );
  }

  Future<void> _attach(ScanViewModel scan, DuplicateMatch match) async {
    final GoRouter router = GoRouter.of(context);
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final bool ok = await scan.attachToTransaction(match);
    if (!mounted || !ok) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          'Transaksi QRIS ${match.transaction.merchantName} dilengkapi dengan '
          'rincian barang dari struk.',
        ),
      ),
    );
    router.go(AppRoutes.dashboard);
  }

  /// Daftar kata yang dikoreksi otomatis, singkat dan tidak menakutkan.
  String _correctionsMessage(List<TextCorrection> corrections) {
    final List<String> shown =
        corrections.take(5).map((TextCorrection c) => c.toString()).toList();
    final int more = corrections.length - shown.length;
    return 'Kata yang dikoreksi otomatis: ${shown.join(', ')}'
        '${more > 0 ? ' dan $more lainnya' : ''}. Periksa kembali bila perlu.';
  }

  String _duplicateSummary(DuplicateMatch match) {
    final TransactionModel t = match.transaction;
    return '${t.merchantName} · ${AppFormatters.longDate(t.transactionDate)} · '
        '${AppFormatters.rupiah(t.totalAmount)}\n'
        '(${match.reasons.join(', ')})';
  }

  void _useItemsTotal(ScanViewModel scan) {
    scan.useItemsTotal();
    final double? total = scan.draft?.totalAmount;
    _amountController.text =
        total == null ? '' : AppFormatters.amountInput(total);
  }

  Future<void> _save() async {
    final ScanViewModel scan = context.read<ScanViewModel>();
    FocusScope.of(context).unfocus();

    // Struk yang sama bisa terpindai dua kali: tanyakan dulu sebelum disimpan.
    final List<DuplicateMatch> duplicates = await scan.checkDuplicates();
    if (!mounted) return;
    if (duplicates.isNotEmpty) {
      final DuplicateMatch first = duplicates.first;
      if (first.canAttachReceipt) {
        // Transaksi QRIS yang sama sudah tercatat tanpa rincian barang:
        // tawarkan melengkapinya, bukan membuat transaksi ganda.
        final _AttachChoice? choice = await _askAttach(first);
        if (choice == null || !mounted) return;
        if (choice == _AttachChoice.attach) {
          await _attach(scan, first);
          return;
        }
      } else {
        final bool proceed = await showConfirmDialog(
          context,
          title: 'Struk ini mungkin sudah tercatat',
          message:
              '${_duplicateSummary(first)}\n\nTetap simpan sebagai transaksi baru?',
          confirmLabel: 'Tetap Simpan',
          cancelLabel: 'Periksa Lagi',
        );
        if (!proceed || !mounted) return;
      }
    }

    final GoRouter router = GoRouter.of(context);
    final bool ok = await scan.saveTransaction();
    if (!mounted || !ok) return;

    if (scan.inBatch) {
      await _continueBatch(scan, justSaved: true);
      return;
    }

    final List<String> planned = scan.lastPlanMatches;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          planned.isEmpty
              ? 'Transaksi berhasil disimpan'
              : 'Transaksi tersimpan. ${planned.length} barang rencana '
                  'sudah dibeli: ${planned.join(', ')}',
        ),
        action: planned.isEmpty
            ? null
            : SnackBarAction(
                label: 'Lihat',
                onPressed: () => router.push(AppRoutes.shoppingPlan),
              ),
      ),
    );
    context.go(AppRoutes.dashboard);
  }

  /// Scan beruntun: buka struk berikutnya; bila habis, tampilkan ringkasan.
  Future<void> _continueBatch(ScanViewModel scan,
      {bool justSaved = false}) async {
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final GoRouter router = GoRouter.of(context);
    final int total = scan.batchTotal;
    while (scan.batchRemaining > 0) {
      await scan.processNextInBatch();
      if (!mounted) return;
      if (scan.status == ScanStatus.ready) {
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(
            content: Text(justSaved
                ? 'Tersimpan. Struk ${scan.batchPosition} dari $total siap ditinjau.'
                : 'Struk ${scan.batchPosition} dari $total siap ditinjau.'),
          ));
        router.pushReplacement(AppRoutes.preview);
        return;
      }
      // Struk tidak terbaca: lanjut ke struk berikutnya.
      messenger.showSnackBar(SnackBar(
        content:
            Text(scan.errorMessage ?? 'Satu struk tidak terbaca, dilewati.'),
      ));
    }
    final int saved = scan.batchSaved;
    scan.cancel();
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text('Selesai: $saved dari $total struk tersimpan.'),
      ));
    router.go(AppRoutes.dashboard);
  }

  Future<void> _skip() async {
    final ScanViewModel scan = context.read<ScanViewModel>();
    if (scan.isBusy) return;
    await scan.skipInBatch();
    if (!mounted) return;
    if (scan.status == ScanStatus.ready) {
      context.pushReplacement(AppRoutes.preview);
    } else {
      await _continueBatch(scan);
    }
  }

  Future<void> _cancel() async {
    final ScanViewModel scan = context.read<ScanViewModel>();
    if (scan.isSaving) return;

    final bool confirmed = await showConfirmDialog(
      context,
      title: 'Batalkan pencatatan?',
      message: 'Data hasil pemindaian belum disimpan dan akan dibuang.',
      confirmLabel: 'Ya, Batalkan',
      cancelLabel: 'Lanjut Mengedit',
      isDestructive: true,
    );
    if (!confirmed || !mounted) return;

    scan.cancel();
    context.go(AppRoutes.dashboard);
  }

  @override
  Widget build(BuildContext context) {
    final ScanViewModel scan = context.watch<ScanViewModel>();
    final ScanDraft? draft = scan.draft;

    if (draft == null) {
      // Setelah tersimpan, tampilkan loading singkat sampai navigasi selesai.
      if (scan.status == ScanStatus.saved) {
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      }
      return Scaffold(
        appBar: AppBar(title: const Text('Pratinjau Transaksi')),
        body: SafeArea(
          child: Center(
            child: EmptyState(
              icon: AppIcons.receipt,
              title: 'Tidak ada data pratinjau',
              message: 'Pindai struk terlebih dahulu untuk melihat hasilnya.',
              actionLabel: 'Kembali ke Dasbor',
              onAction: () => context.go(AppRoutes.dashboard),
            ),
          ),
        ),
      );
    }

    final Map<String, String> errors = scan.formErrors;
    final DateTime? date = draft.transactionDate;
    final String? saveError = scan.errorMessage;
    final int uncertain =
        draft.items.where((DraftItem i) => !i.isConfident).length;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (!didPop) _cancel();
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Pratinjau Transaksi')),
        body: SafeArea(
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: () => FocusScope.of(context).unfocus(),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FadeSlideIn(
                      child: ReceiptImageCard(imagePath: draft.imagePath)),
                  const SizedBox(height: AppSpacing.md),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: AiResultBadge(
                      probability: draft.classification.probability,
                      isConfident: uncertain == 0,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  MessageBanner(
                    message: uncertain == 0
                        ? 'Periksa hasil bacaan di bawah. Anda dapat mengubah nama, harga, dan kategori setiap barang.'
                        : '$uncertain barang bertanda "Perlu dicek" karena AI kurang yakin dengan kategorinya.',
                    type: uncertain == 0
                        ? BannerType.success
                        : BannerType.warning,
                  ),
                  if (scan.duplicates.isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.md),
                    MessageBanner(
                      message:
                          'Struk ini mirip transaksi yang sudah tercatat:\n${_duplicateSummary(scan.duplicates.first)}\nPastikan ini bukan struk yang sama.',
                      type: BannerType.warning,
                    ),
                  ],
                  if (draft.qualityNotes.isNotEmpty ||
                      draft.usedEnhancedImage) ...[
                    const SizedBox(height: AppSpacing.md),
                    MessageBanner(
                      message: _qualityMessage(draft),
                      type: BannerType.warning,
                    ),
                  ],
                  if (scan.qrisContext case final qris?) ...[
                    const SizedBox(height: AppSpacing.md),
                    MessageBanner(
                      message:
                          'Struk ini akan melengkapi QRIS ${qris.merchantName}. Nama toko dan lokasinya diambil dari QRIS.',
                      type: BannerType.success,
                    ),
                  ],
                  if (draft.parsed.breakdownText(AppFormatters.rupiah)
                      case final String breakdown) ...[
                    const SizedBox(height: AppSpacing.md),
                    MessageBanner(
                      message: 'Rincian struk: $breakdown',
                      type: BannerType.success,
                    ),
                  ],
                  if (draft.parsed.corrections.isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.md),
                    MessageBanner(
                      message: _correctionsMessage(draft.parsed.corrections),
                      type: BannerType.warning,
                    ),
                  ],
                  if (saveError != null) ...[
                    const SizedBox(height: AppSpacing.md),
                    MessageBanner(message: saveError),
                  ],
                  if (scan.inBatch) ...[
                    const SizedBox(height: AppSpacing.md),
                    MessageBanner(
                      message:
                          'Struk ${scan.batchPosition} dari ${scan.batchTotal}. '
                          'Setelah disimpan, struk berikutnya langsung dibuka.',
                      type: BannerType.success,
                      actionLabel: 'Lewati struk ini',
                      onAction: _skip,
                    ),
                  ],
                  if (scan.ocrEngine != null) ...[
                    const SizedBox(height: AppSpacing.md),
                    MessageBanner(
                      message: scan.ocrEngine == OcrEngine.ocrSpace
                          ? 'Teks struk dibaca oleh OCR.space API (online).'
                          : 'Teks struk dibaca oleh ML Kit (offline)'
                              '${scan.ocrFallbackReason == null ? '.' : ' karena ${scan.ocrFallbackReason}'}',
                      type: scan.ocrEngine == OcrEngine.ocrSpace
                          ? BannerType.success
                          : BannerType.warning,
                    ),
                  ],
                  if (draft.memoryApplied > 0) ...[
                    const SizedBox(height: AppSpacing.md),
                    MessageBanner(
                      message:
                          '${draft.memoryApplied} koreksi dari scan sebelumnya '
                          'diterapkan otomatis (nama toko, nama barang, atau kategori).',
                      type: BannerType.success,
                    ),
                  ],
                  const SizedBox(height: AppSpacing.md),
                  FadeSlideIn(
                    delay: const Duration(milliseconds: 40),
                    child: ScanCheckCard(
                      checks: <ScanCheck>[
                        ScanCheck('Toko', draft.merchantName.trim().isNotEmpty),
                        ScanCheck('Tanggal', draft.transactionDate != null),
                        ScanCheck('Total', (draft.totalAmount ?? 0) > 0),
                        ScanCheck(
                          'Barang',
                          draft.items.isNotEmpty,
                          detail: draft.items.isEmpty
                              ? 'kosong'
                              : '${draft.items.length}',
                        ),
                        ScanCheck(
                          'Cocok',
                          draft.items.isNotEmpty && !scan.hasTotalMismatch,
                          detail: scan.hasTotalMismatch ? 'selisih' : null,
                        ),
                        if (scan.locationEnabled)
                          ScanCheck(
                              'Alamat', draft.storeAddress.trim().isNotEmpty),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  FadeSlideIn(
                    delay: const Duration(milliseconds: 80),
                    child: Container(
                      padding: const EdgeInsets.all(AppSpacing.lg),
                      decoration:
                          AppDecorations.card(radius: AppRadius.cardLarge),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          CustomTextField(
                            label: 'Nama Toko / Merchant',
                            hint: 'Contoh: Indomaret',
                            controller: _merchantController,
                            prefixIcon: AppIcons.store,
                            textCapitalization: TextCapitalization.words,
                            textInputAction: TextInputAction.next,
                            errorText: errors[ScanViewModel.fieldMerchant],
                            onChanged: scan.updateMerchantName,
                          ),
                          const SizedBox(height: AppSpacing.md),
                          DateInputField(
                            label: 'Tanggal Transaksi (hari, bulan, tahun)',
                            value: date,
                            errorText: errors[ScanViewModel.fieldDate],
                            onChanged: scan.updateTransactionDate,
                          ),
                          const SizedBox(height: AppSpacing.md),
                          CustomTextField(
                            label: 'Total Struk',
                            hint: '0',
                            controller: _amountController,
                            prefixText: 'Rp ',
                            keyboardType: TextInputType.number,
                            textInputAction: TextInputAction.done,
                            inputFormatters: [ThousandsSeparatorFormatter()],
                            errorText: errors[ScanViewModel.fieldAmount],
                            onChanged: scan.updateTotalAmountText,
                          ),
                          if (scan.hasTotalMismatch) ...[
                            const SizedBox(height: AppSpacing.sm),
                            MessageBanner(
                              message:
                                  'Jumlah harga barang ${AppFormatters.rupiah(scan.itemsTotal)} berbeda dari total struk. Bisa jadi ada pajak, diskon, atau biaya lain.',
                              type: BannerType.warning,
                              actionLabel: 'Samakan dengan jumlah barang',
                              onAction: () => _useItemsTotal(scan),
                            ),
                          ],
                          const SizedBox(height: AppSpacing.md),
                          CustomTextField(
                            label: 'Catatan (opsional)',
                            hint: 'Tambahkan catatan',
                            controller: _notesController,
                            maxLines: 2,
                            textInputAction: TextInputAction.newline,
                            keyboardType: TextInputType.multiline,
                            onChanged: scan.updateNotes,
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (scan.locationEnabled) ...[
                    const SizedBox(height: AppSpacing.md),
                    const FadeSlideIn(
                      delay: Duration(milliseconds: 120),
                      child: StoreLocationCard(),
                    ),
                  ],
                  const SizedBox(height: AppSpacing.lg),
                  GroupedItemsSection(
                    groups: scan.groupedItems,
                    itemCount: draft.items.length,
                    errorText: errors[ScanViewModel.fieldItems],
                    onEdit: (DraftItem item) =>
                        showItemEditorSheet(context, item: item),
                    onAdd: () => showItemEditorSheet(context),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  RawTextSection(rawText: draft.rawText),
                  const SizedBox(height: AppSpacing.lg),
                  CustomButton(
                    label: 'Simpan Transaksi',
                    icon: AppIcons.check,
                    isLoading: scan.isSaving,
                    onPressed: _save,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  CustomButton(
                    label: 'Batal',
                    variant: CustomButtonVariant.secondary,
                    onPressed: scan.isSaving ? null : _cancel,
                  ),
                  const SizedBox(height: AppSpacing.md),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Pilihan pengguna saat struk mirip transaksi QRIS tanpa rincian.
enum _AttachChoice { attach, saveNew }
