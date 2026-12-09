import 'dart:io';
import 'dart:math';
import 'dart:ui' show Rect;

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import 'ocr_space_client.dart';

/// Hasil pembacaan teks dari satu gambar struk.
class OcrResult {
  const OcrResult({
    required this.rawText,
    required this.lineCount,
    this.alternatives = const <String>[],
    this.engine = OcrEngine.mlKit,
  });

  /// Teks mentah; satu baris struk = satu baris teks.
  final String rawText;
  final int lineCount;

  /// Susunan baris lain dari foto yang sama (mis. untuk foto datar), dipilih
  /// bila angkanya lebih cocok daripada [rawText].
  final List<String> alternatives;

  /// Mesin yang menghasilkan teks ini.
  final OcrEngine engine;

  static const int _minAlphanumericCount = 10;

  /// Teks dianggap terbaca bila memuat cukup huruf/angka.
  /// Gambar buram atau gelap umumnya menghasilkan teks kosong atau sangat pendek.
  bool get isReadable {
    final int count = RegExp(r'[A-Za-z0-9]').allMatches(rawText).length;
    return count >= _minAlphanumericCount;
  }
}

/// Mesin pembaca teks.
enum OcrEngine {
  /// OCR.space API (online).
  ocrSpace('OCR.space API'),

  /// Google ML Kit di perangkat (offline).
  mlKit('ML Kit (offline)');

  const OcrEngine(this.label);
  final String label;
}

/// Kesalahan OCR dengan pesan yang aman ditampilkan ke pengguna.
class OcrException implements Exception {
  const OcrException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Layanan OCR: OCR.space API lebih dulu (bila [cloud] diisi), lalu
/// Google ML Kit di perangkat sebagai cadangan saat offline, kuota habis,
/// atau hasil API tidak terbaca.
class OcrService {
  OcrService({TextRecognizer? recognizer, OcrSpaceClient? cloud})
      : _recognizer =
            recognizer ?? TextRecognizer(script: TextRecognitionScript.latin),
        _cloud = cloud;

  final TextRecognizer _recognizer;
  final OcrSpaceClient? _cloud;

  /// Alasan terakhir OCR.space tidak dipakai (null bila berhasil/tidak aktif).
  String? lastCloudError;

  /// Membaca teks dari file gambar (hasil kamera atau galeri).
  Future<OcrResult> recognizeFromFile(String imagePath) async {
    final File file = File(imagePath);
    if (!await file.exists()) {
      throw const OcrException('File gambar tidak ditemukan');
    }

    final OcrSpaceClient? cloud = _cloud;
    if (cloud != null) {
      try {
        final OcrResult result = resultFromFragments(
          await cloud.recognize(imagePath),
          engine: OcrEngine.ocrSpace,
        );
        if (result.isReadable) {
          lastCloudError = null;
          return result;
        }
        lastCloudError = 'Teks dari OCR.space tidak terbaca.';
      } on OcrException catch (e) {
        lastCloudError = e.message;
      } catch (_) {
        lastCloudError = 'OCR.space gagal dipakai.';
      }
    }
    return _recognizeOnDevice(imagePath);
  }

  /// Menyusun potongan teks menjadi hasil OCR (baris struk + susunan datar).
  static OcrResult resultFromFragments(
    List<OcrFragment> fragments, {
    OcrEngine engine = OcrEngine.mlKit,
  }) {
    final List<String> rows = buildReceiptRows(fragments);
    final String flat = buildFlatReceiptRows(fragments).join('\n');
    final String text = rows.join('\n');
    return OcrResult(
      rawText: text,
      lineCount: rows.length,
      alternatives: flat == text ? const <String>[] : <String>[flat],
      engine: engine,
    );
  }

  Future<OcrResult> _recognizeOnDevice(String imagePath) async {
    try {
      final InputImage inputImage = InputImage.fromFilePath(imagePath);
      final RecognizedText recognized =
          await _recognizer.processImage(inputImage);
      final List<OcrFragment> fragments = <OcrFragment>[
        for (final TextBlock block in recognized.blocks)
          for (final TextLine line in block.lines) OcrFragment.fromLine(line),
      ];
      return resultFromFragments(fragments);
    } catch (_) {
      throw const OcrException(
        'Gagal membaca teks dari gambar. Silakan coba lagi.',
      );
    }
  }

  /// Melepas sumber daya ML Kit.
  Future<void> dispose() => _recognizer.close();
}

/// Satu potongan teks hasil OCR beserta posisinya di gambar.
class OcrFragment {
  const OcrFragment({
    required this.text,
    required this.left,
    required this.centerX,
    required this.centerY,
    required this.height,
    this.slope = 0,
  });

  factory OcrFragment.fromLine(TextLine line) {
    final Rect box = line.boundingBox;
    double slope = 0;
    final List<Point<int>> pts = line.cornerPoints;
    if (pts.length >= 2) {
      final int dx = pts[1].x - pts[0].x;
      if (dx.abs() > 0) slope = (pts[1].y - pts[0].y) / dx;
    }
    return OcrFragment(
      text: line.text,
      left: box.left,
      centerX: box.center.dx,
      centerY: box.center.dy,
      height: box.height,
      slope: slope,
    );
  }

  final String text;
  final double left;
  final double centerX;
  final double centerY;
  final double height;

  /// Kemiringan garis teks (dy/dx); 0 bila foto lurus.
  final double slope;
}

/// Menyusun potongan teks menjadi baris struk, tahan foto miring dan kertas
/// yang melengkung.
///
/// ML Kit memecah satu baris struk ("AQUA 600ml", "2 x 3.000", "6.000")
/// menjadi beberapa potongan. Pada foto miring atau struk thermal yang
/// tergulung, potongan di kanan bisa jauh lebih tinggi/rendah daripada
/// potongan kirinya, sehingga pengelompokan "sama tingginya" salah baris.
///
/// Caranya bertahap:
/// 1. Potongan yang jelas segaris (selisih kecil memakai kemiringan halaman)
///    disambung lebih dulu.
/// 2. Dari sambungan yang sudah pasti, aplikasi "belajar" kemiringan nyata di
///    tiap bagian struk (lengkungan kertas membuat kemiringan berbeda di atas,
///    tengah, dan bawah), lalu menyambung potongan yang tersisa memakai
///    kemiringan setempat itu. Langkah ini diulang beberapa kali.
/// 3. Setiap rantai potongan menjadi satu baris, diurutkan dari atas.
List<String> buildReceiptRows(List<OcrFragment> fragments) {
  final List<OcrFragment> all =
      fragments.where((OcrFragment f) => f.text.trim().isNotEmpty).toList();
  if (all.isEmpty) return <String>[];

  double median(List<double> v) {
    if (v.isEmpty) return 0;
    final List<double> s = List<double>.of(v)..sort();
    return s[s.length ~/ 2];
  }

  // Kemiringan halaman. Pada kertas yang melengkung, potongan di sisi kiri
  // dan kanan miring ke arah berlawanan; rata-rata median kedua sisi memberi
  // kemiringan garis lurus dari ujung ke ujung baris.
  final double pageSlope = () {
    final List<double> xs = <double>[for (final OcrFragment f in all) f.centerX]
      ..sort();
    final double midX = xs[xs.length ~/ 2];
    final List<double> leftSide = <double>[];
    final List<double> rightSide = <double>[];
    for (final OcrFragment f in all) {
      if (f.text.trim().length < 3 || f.slope.abs() > 0.5) continue;
      (f.centerX <= midX ? leftSide : rightSide).add(f.slope);
    }
    final double m = leftSide.isEmpty || rightSide.isEmpty
        ? median(<double>[...leftSide, ...rightSide])
        : (median(leftSide) + median(rightSide)) / 2;
    return m.abs() <= 0.5 ? m : 0.0;
  }();
  final double h = () {
    final double m = median(<double>[
      for (final OcrFragment f in all)
        if (f.height > 0) f.height,
    ]);
    return m > 0 ? m : 20.0;
  }();

  final int n = all.length;
  final List<int?> next = List<int?>.filled(n, null);
  final List<int?> prev = List<int?>.filled(n, null);

  /// Kemiringan nyata yang terukur dari sambungan yang sudah pasti.
  final List<({double x, double y, double slope})> learned =
      <({double x, double y, double slope})>[];

  double slopeNear(double x, double y) {
    final List<double> near = <double>[
      for (final ({double x, double y, double slope}) l in learned)
        if ((l.y - y).abs() <= h * 5 && (l.x - x).abs() <= h * 8) l.slope,
    ];
    return near.length >= 2 ? median(near) : pageSlope;
  }

  bool createsLoop(int from, int to) {
    int? cursor = from;
    while (cursor != null) {
      if (cursor == to) return true;
      cursor = prev[cursor];
    }
    return false;
  }

  void link(double toleranceFactor) {
    final List<({int from, int to, double cost})> pairs =
        <({int from, int to, double cost})>[];
    for (int b = 0; b < n; b++) {
      if (prev[b] != null) continue;
      final OcrFragment f = all[b];
      for (int a = 0; a < n; a++) {
        if (a == b || next[a] != null) continue;
        final OcrFragment p = all[a];
        // Potongan kiri harus benar-benar di kiri (bukan satu kolom).
        if (p.centerX >= f.centerX || f.left - p.left < h * 0.5) continue;
        final double dx = f.centerX - p.centerX;
        final double slope =
            slopeNear((p.centerX + f.centerX) / 2, (p.centerY + f.centerY) / 2);
        final double error = (p.centerY + slope * dx - f.centerY).abs();
        final double size = f.height < p.height ? f.height : p.height;
        if (error > toleranceFactor * (size > 0 ? size : h)) continue;
        // Selisih vertikal diutamakan; jarak mendatar memecah seri.
        pairs.add((from: a, to: b, cost: error + dx / (h * 40)));
      }
    }
    pairs.sort((x, y) => x.cost.compareTo(y.cost));
    for (final ({int from, int to, double cost}) pair in pairs) {
      if (next[pair.from] != null || prev[pair.to] != null) continue;
      if (createsLoop(pair.from, pair.to)) continue;
      next[pair.from] = pair.to;
      prev[pair.to] = pair.from;
      final OcrFragment p = all[pair.from];
      final OcrFragment f = all[pair.to];
      learned.add((
        x: (p.centerX + f.centerX) / 2,
        y: (p.centerY + f.centerY) / 2,
        slope: (f.centerY - p.centerY) / (f.centerX - p.centerX),
      ));
    }
  }

  // Mulai dari sambungan paling meyakinkan, lalu longgarkan bertahap sambil
  // memakai kemiringan setempat yang dipelajari.
  link(0.3);
  link(0.45);
  link(0.55);
  link(0.55);

  // Kertas yang melengkung: ujung kiri dan kanan baris bisa sejajar, tetapi
  // potongan di tengah (mis. "2 x 3.000") lebih tinggi/rendah. Potongan yang
  // masih sendirian dan berada di antara ujung sebuah rantai disisipkan ke
  // rantai yang garisnya paling dekat, bila jelas lebih dekat daripada rantai
  // lain.
  List<int> chainOf(int start) {
    final List<int> out = <int>[];
    int? cursor = start;
    while (cursor != null) {
      out.add(cursor);
      cursor = next[cursor];
    }
    return out;
  }

  for (int round = 0; round < 3; round++) {
    final List<List<int>> chains = <List<int>>[
      for (int i = 0; i < n; i++)
        if (prev[i] == null) chainOf(i),
    ];
    bool changed = false;
    for (final List<int> single in chains) {
      if (single.length != 1) continue;
      final int o = single.first;
      final OcrFragment f = all[o];
      double best = double.infinity;
      double second = double.infinity;
      List<int>? target;
      int insertAfter = -1;
      for (final List<int> chain in chains) {
        if (chain.length < 2) continue;
        for (int k = 0; k + 1 < chain.length; k++) {
          final OcrFragment p = all[chain[k]];
          final OcrFragment q = all[chain[k + 1]];
          if (f.centerX <= p.centerX || f.centerX >= q.centerX) continue;
          final double t = (f.centerX - p.centerX) / (q.centerX - p.centerX);
          final double y = p.centerY + (q.centerY - p.centerY) * t;
          final double d = (y - f.centerY).abs();
          if (d < best) {
            second = best;
            best = d;
            target = chain;
            insertAfter = k;
          } else if (d < second) {
            second = d;
          }
        }
      }
      // Angka yang tertinggal di kanan (harga/total) disambung ke ujung rantai
      // yang garisnya, bila diteruskan, paling dekat.
      int? tail;
      final bool spanned =
          target != null && best <= h * 0.9 && second - best >= h * 0.4;
      if (!spanned && RegExp(r'^[\d.,\sRpOo@x-]+$').hasMatch(f.text.trim())) {
        double bestTail = double.infinity;
        double secondTail = double.infinity;
        for (final List<int> chain in chains) {
          if (identical(chain, single)) continue;
          final OcrFragment last = all[chain.last];
          if (last.centerX >= f.centerX || f.left - last.left < h * 0.5) {
            continue;
          }
          final OcrFragment first = all[chain.first];
          final double slope = chain.length >= 2 &&
                  (last.centerX - first.centerX).abs() > h
              ? (last.centerY - first.centerY) / (last.centerX - first.centerX)
              : slopeNear(last.centerX, last.centerY);
          // Ramalan jauh kurang pasti: kolom tepat di kiri lebih dipercaya.
          final double raw =
              (last.centerY + slope * (f.centerX - last.centerX) - f.centerY)
                  .abs();
          if (raw > h * 0.9) continue;
          final double d = raw + (f.centerX - last.centerX) * 0.03;
          if (d < bestTail) {
            secondTail = bestTail;
            bestTail = d;
            tail = chain.last;
          } else if (d < secondTail) {
            secondTail = d;
          }
        }
        if (tail != null &&
            secondTail - bestTail >= h * 0.25 &&
            next[tail] == null) {
          next[tail] = o;
          prev[o] = tail;
          changed = true;
        }
        continue;
      }
      if (target == null || best > h * 0.9 || second - best < h * 0.4) {
        continue;
      }
      final int left = target[insertAfter];
      final int right = target[insertAfter + 1];
      next[left] = o;
      prev[o] = left;
      next[o] = right;
      prev[right] = o;
      changed = true;
    }
    if (!changed) break;
  }

  // Setiap rantai menjadi satu baris; urutan baris dari posisi kepala rantai
  // yang diproyeksikan ke tepi kiri memakai kemiringan setempat.
  final List<({double y, String text})> rows = <({double y, String text})>[];
  for (int start = 0; start < n; start++) {
    if (prev[start] != null) continue;
    final List<String> parts = <String>[];
    int? cursor = start;
    while (cursor != null) {
      parts.add(all[cursor].text.trim());
      cursor = next[cursor];
    }
    final OcrFragment head = all[start];
    rows.add((
      y: head.centerY - slopeNear(head.centerX, head.centerY) * head.centerX,
      text: parts.join(' '),
    ));
  }
  rows.sort((a, b) => a.y.compareTo(b.y));
  return <String>[for (final r in rows) r.text];
}

/// Cara lama (pengelompokan menurut tinggi setelah koreksi kemiringan
/// halaman): paling stabil untuk foto datar; dipakai sebagai pembanding.
///
/// Pada foto yang miring, harga di sisi kanan berada lebih rendah (atau lebih
/// tinggi) daripada nama barang di sisi kiri. Posisi vertikal tiap potongan
/// diproyeksikan dulu mengikuti kemiringan rata-rata (median) halaman, baru
/// kemudian dikelompokkan per baris dan diurutkan dari kiri ke kanan.
List<String> buildFlatReceiptRows(List<OcrFragment> fragments) {
  if (fragments.isEmpty) return <String>[];

  final List<double> slopes = fragments
      .where((OcrFragment f) => f.text.trim().length >= 3)
      .map((OcrFragment f) => f.slope)
      .toList()
    ..sort();
  double slope = slopes.isEmpty ? 0 : slopes[slopes.length ~/ 2];
  if (slope.abs() > 0.5) slope = 0; // Abaikan nilai yang tidak masuk akal.

  double projected(OcrFragment f) => f.centerY - slope * f.centerX;

  final List<OcrFragment> sorted = List<OcrFragment>.of(fragments)
    ..sort(
        (OcrFragment a, OcrFragment b) => projected(a).compareTo(projected(b)));

  final List<List<OcrFragment>> rows = <List<OcrFragment>>[];
  for (final OcrFragment f in sorted) {
    if (rows.isNotEmpty) {
      final List<OcrFragment> current = rows.last;
      double sum = 0;
      for (final OcrFragment item in current) {
        sum += projected(item);
      }
      final double rowCenter = sum / current.length;
      if ((projected(f) - rowCenter).abs() <= f.height * 0.5) {
        current.add(f);
        continue;
      }
    }
    rows.add(<OcrFragment>[f]);
  }

  final List<String> result = <String>[];
  for (final List<OcrFragment> row in rows) {
    row.sort((OcrFragment a, OcrFragment b) => a.left.compareTo(b.left));
    final String text = row
        .map((OcrFragment f) => f.text.trim())
        .where((String t) => t.isNotEmpty)
        .join(' ');
    if (text.isNotEmpty) result.add(text);
  }
  return result;
}
