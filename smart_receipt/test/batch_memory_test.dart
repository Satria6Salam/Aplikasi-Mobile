import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:smart_receipt/data/models/transaction_model.dart';
import 'package:smart_receipt/services/correction_memory.dart';
import 'package:smart_receipt/services/ocr_service.dart';
import 'package:smart_receipt/viewmodels/scan_viewmodel.dart';

import 'viewmodels_test.dart'
    show
        FakeImagePickerService,
        FakeOcrService,
        FakeTransactionRepository,
        buildScan,
        ocrOf;

const String struk1 =
    'INDOMARET BARAN\n06/11/2026\nXQZ Krii Ayam 3.500\nRoti Tawar 12.000\nTOTAL 15.500';
const String struk2 =
    'ALFAMART\n07/11/2026\nTeh Botol 4.000\nRoti Tawar 12.000\nTOTAL 16.000';
const String struk3 =
    'INDOMARET BARAN\n08/11/2026\nXQZ Krii Ayam 7.000\nRoti Tawar 12.000\nTOTAL 19.000';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('id_ID');
  });

  group('CorrectionMemory', () {
    test('mengingat koreksi barang per toko, dengan cadangan lintas toko',
        () async {
      final CorrectionMemory m =
          CorrectionMemory(store: MemoryCorrectionStore());
      await m.rememberItems(1, 'Indomaret', <String, ItemCorrection>{
        'XQZ Krii Ayam':
            const ItemCorrection(name: 'Indomie Goreng', categoryId: 7),
      });

      final Map<String, ItemCorrection> same =
          await m.lookupItems(1, 'INDOMARET', <String>['xqz  krii ayam']);
      expect(same['xqz  krii ayam']?.name, 'Indomie Goreng');
      expect(same['xqz  krii ayam']?.categoryId, 7);

      final Map<String, ItemCorrection> other =
          await m.lookupItems(1, 'Alfamart', <String>['XQZ Krii Ayam']);
      expect(other['XQZ Krii Ayam']?.name, 'Indomie Goreng');

      expect(await m.lookupItems(2, 'Indomaret', <String>['XQZ Krii Ayam']),
          isEmpty,
          reason: 'pengguna lain tidak ikut');
    });

    test('nama toko: koreksi diingat, nama yang sama tidak disimpan', () async {
      final CorrectionMemory m =
          CorrectionMemory(store: MemoryCorrectionStore());
      await m.rememberMerchant(1, 'lndomaret', 'Indomaret');
      await m.rememberMerchant(1, 'Alfamart', 'ALFAMART');

      expect(await m.lookupMerchant(1, 'LNDOMARET'), 'Indomaret');
      expect(await m.lookupMerchant(1, 'Alfamart'), isNull);
    });

    test('data rusak di penyimpanan tidak menggagalkan', () async {
      final MemoryCorrectionStore store = MemoryCorrectionStore()
        ..values['correction_items_1'] = '{rusak';
      final CorrectionMemory m = CorrectionMemory(store: store);

      expect(await m.lookupItems(1, 'X', <String>['a']), isEmpty);
    });
  });

  group('ScanViewModel belajar dari koreksi', () {
    test('koreksi nama barang dan toko dipakai lagi pada scan berikutnya',
        () async {
      final CorrectionMemory memory =
          CorrectionMemory(store: MemoryCorrectionStore());
      final FakeTransactionRepository repo = FakeTransactionRepository();
      final FakeOcrService ocr = FakeOcrService(result: ocrOf(struk1));
      final ScanViewModel scan =
          await buildScan(ocr: ocr, txRepo: repo, correctionMemory: memory);

      await scan.processImage(imagePath: '/a.jpg', source: ScanSource.gallery);
      expect(scan.draft!.memoryApplied, 0);
      final DraftItem item = scan.draft!.items.first;
      expect(item.ocrName, 'XQZ Krii Ayam');
      scan.updateMerchantName('Indomaret Baran');
      scan.updateItem(
        item.localId,
        name: 'Indomie Goreng',
        quantity: item.quantity,
        unitPrice: item.unitPrice,
        categoryId: item.categoryId!,
      );
      expect(await scan.saveTransaction(), isTrue);

      ocr.result = ocrOf(struk3);
      await scan.processImage(imagePath: '/b.jpg', source: ScanSource.gallery);

      expect(scan.draft!.items.first.name, 'Indomie Goreng');
      expect(scan.draft!.merchantName, 'Indomaret Baran');
      expect(scan.draft!.memoryApplied, 2);
      expect(scan.draft!.items.last.name, 'Roti Tawar');
    });

    test('tanpa ingatan (null) tidak ada yang berubah', () async {
      final ScanViewModel scan = await buildScan(
        ocr: FakeOcrService(result: ocrOf(struk1)),
        txRepo: FakeTransactionRepository(),
      );
      await scan.processImage(imagePath: '/a.jpg', source: ScanSource.gallery);
      expect(scan.draft!.items.first.name, 'XQZ Krii Ayam');
    });
  });

  group('Pilihan susunan baris OCR', alternativeReadingTests);

  group('Scan banyak struk sekaligus', () {
    test('foto pilihan diproses dan divalidasi satu per satu', () async {
      final FakeTransactionRepository repo = FakeTransactionRepository();
      final FakeOcrService ocr =
          FakeOcrService(resultsByPath: <String, OcrResult>{
        '/1.jpg': ocrOf(struk1),
        '/2.jpg': ocrOf(struk2),
        '/3.jpg': ocrOf(struk3),
      });
      final FakeImagePickerService picker = FakeImagePickerService(
        paths: <String>['/1.jpg', '/2.jpg', '/3.jpg'],
      );
      final ScanViewModel scan = await buildScan(
        ocr: ocr,
        txRepo: repo,
        pickerService: picker,
      );

      await scan.pickBatchAndProcess();
      expect(picker.lastMultiPickLimit, ScanViewModel.maxBatch);
      expect(scan.batchPosition, 1);
      expect(scan.status, ScanStatus.ready);
      expect(ocr.readPaths, <String>['/1.jpg']);

      for (int position = 2; position <= 3; position++) {
        expect(await scan.saveTransaction(), isTrue);
        expect(await scan.processNextReadableInBatch(), isTrue);
        expect(scan.batchPosition, position);
        expect(scan.status, ScanStatus.ready);
        expect(ocr.readPaths, hasLength(position));
      }

      expect(await scan.saveTransaction(), isTrue);
      expect(await scan.processNextReadableInBatch(), isFalse);
      expect(repo.stored, hasLength(3));
      expect(ocr.readPaths, <String>['/1.jpg', '/2.jpg', '/3.jpg']);
    });

    test('struk diproses berurutan; simpan lalu buka berikutnya', () async {
      final FakeTransactionRepository repo = FakeTransactionRepository();
      final FakeOcrService ocr =
          FakeOcrService(resultsByPath: <String, OcrResult>{
        '/1.jpg': ocrOf(struk1),
        '/2.jpg': ocrOf(struk2),
        '/3.jpg': ocrOf(struk3),
      });
      final ScanViewModel scan = await buildScan(ocr: ocr, txRepo: repo);

      await scan.startBatch(<String>['/1.jpg', '/2.jpg', '/3.jpg']);
      expect(scan.inBatch, isTrue);
      expect(scan.batchPosition, 1);
      expect(scan.batchTotal, 3);
      expect(scan.status, ScanStatus.ready);

      expect(await scan.saveTransaction(), isTrue);
      expect(await scan.processNextInBatch(), isTrue);
      expect(scan.batchPosition, 2);
      expect(scan.draft!.merchantName, 'Alfamart');

      // Struk kedua dilewati tanpa disimpan.
      expect(await scan.skipInBatch(), isTrue);
      expect(scan.batchPosition, 3);
      expect(await scan.saveTransaction(), isTrue);

      expect(scan.batchSaved, 2);
      expect(scan.batchRemaining, 0);
      expect(await scan.processNextInBatch(), isFalse);
      expect(scan.inBatch, isFalse);
      expect(repo.stored.map((TransactionModel t) => t.totalAmount),
          <double>[15500, 19000]);
    });

    test('batas maksimal struk per sesi', () async {
      final ScanViewModel scan = await buildScan(
        ocr: FakeOcrService(result: ocrOf(struk1)),
        txRepo: FakeTransactionRepository(),
      );
      await scan.startBatch(List<String>.generate(15, (int i) => '/$i.jpg'));
      expect(scan.batchTotal, ScanViewModel.maxBatch);
      scan.cancel();
      expect(scan.inBatch, isFalse);
    });

    test('struk pertama tidak terbaca otomatis lanjut ke struk berikutnya',
        () async {
      final FakeOcrService ocr = FakeOcrService(
        resultsByPath: <String, OcrResult>{
          '/1.jpg': const OcrResult(rawText: '', lineCount: 0),
          '/2.jpg': ocrOf(struk2),
        },
      );
      final ScanViewModel scan = await buildScan(
        ocr: ocr,
        txRepo: FakeTransactionRepository(),
      );

      await scan.startBatch(<String>['/1.jpg', '/2.jpg']);
      expect(scan.status, ScanStatus.error);
      expect(scan.inBatch, isTrue);

      expect(await scan.processNextReadableInBatch(), isTrue);
      expect(scan.status, ScanStatus.ready);
      expect(scan.draft!.merchantName, 'Alfamart');
      expect(scan.batchPosition, 2);
    });
  });
}

/// Hasil OCR yang susunan barisnya tergeser (harga pindah satu baris) dan
/// susunan alternatif yang benar.
const String shiftedRows =
    'TOKO MAKMUR\n06/11/2026\nRoti Tawar\nSusu UHT 12.000\nGula Pasir 7.500\nTOTAL 15.500 35.000';
const String correctRows =
    'TOKO MAKMUR\n06/11/2026\nRoti Tawar 12.000\nSusu UHT 7.500\nGula Pasir 15.500\nTOTAL 35.000';

void alternativeReadingTests() {
  test('susunan baris alternatif dipilih bila angkanya cocok dengan total',
      () async {
    final ScanViewModel scan = await buildScan(
      ocr: FakeOcrService(
        result: const OcrResult(
          rawText: shiftedRows,
          lineCount: 6,
          alternatives: <String>[correctRows],
        ),
      ),
      txRepo: FakeTransactionRepository(),
    );
    await scan.processImage(imagePath: '/a.jpg', source: ScanSource.gallery);

    expect(scan.draft!.rawText, correctRows);
    expect(scan.draft!.totalAmount, 35000);
    expect(scan.draft!.items.map((DraftItem i) => i.totalPrice),
        <double>[12000, 7500, 15500]);
  });
}
