import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:smart_receipt/services/ocr_service.dart';
import 'package:smart_receipt/services/parsing_service.dart';
import 'package:smart_receipt/services/receipt_selector.dart';

import 'fixtures/minimarket_receipts.dart';

/// Meniru hasil ML Kit dari FOTO struk: tiap baris dipecah jadi potongan
/// (nama, harga satuan, total), foto diputar, kertas melengkung, kemiringan
/// yang dilaporkan berisik, ukuran huruf bervariasi, dan urutan acak.
List<OcrFragment> photo(String text,
    {double angleDeg = 0, double bend = 0, int seed = 1, double noise = 0}) {
  final rnd = Random(seed);
  final out = <OcrFragment>[];
  final lines = text.split('\n');
  final a = angleDeg * pi / 180;
  const w = 480.0, cx = 240.0;
  for (int i = 0; i < lines.length; i++) {
    final y0 = 40.0 + i * 30;
    final m = RegExp(
            r'^(.*?[A-Za-z].*?)\s+((?:\d+\s*x\s*)?[\d.,O]+(?:\s+[\d.,O]+)*)$')
        .firstMatch(lines[i]);
    final parts = <(String, double)>[];
    if (m != null) {
      parts.add((m.group(1)!, 20));
      final nums = m.group(2)!.split(RegExp(r'\s+(?=\d[\d.,O]*$)'));
      // harga satuan di tengah, total di kanan
      if (nums.length == 2) {
        parts.add((nums[0], 250));
        parts.add((nums[1], 400));
      } else {
        parts.add((nums[0], 400));
      }
    } else {
      parts.add((lines[i], 20));
    }
    for (final (t, x0) in parts) {
      final wdt = t.length * 9.0;
      final xc = x0 + wdt / 2;
      // lengkung kertas + rotasi
      final yb = y0 + bend * pow((xc - cx) / w, 2) * 100;
      final slopeBend = bend * 2 * (xc - cx) / (w * w) * 100;
      final xr = xc * cos(a) - yb * sin(a);
      final yr = xc * sin(a) + yb * cos(a);
      var s = tan(a) + slopeBend + (rnd.nextDouble() * 2 - 1) * noise;
      // Angka pendek: kemiringannya sering tidak terbaca.
      if (noise > 0 && t.length <= 6 && rnd.nextBool()) {
        s = 0;
      }
      final hh = 20 * (0.85 + rnd.nextDouble() * 0.3);
      out.add(OcrFragment(
          text: t,
          left: xr - wdt / 2,
          centerX: xr,
          centerY: yr + rnd.nextDouble() * 3,
          height: hh,
          slope: s));
    }
  }
  out.shuffle(rnd);
  return out;
}

const Map<String, String> receipts = <String, String>{
  'Indomaret Baran': indomaretBaran,
  'Alfamart Talangsuko': alfamartTalangsuko,
  'Indomaret Gondanglegi': indomaretGondanglegi,
  'Alfamart Bululawang': alfamartBululawang,
  'Indomaret (OCR berisik)': indomaretOcrNoisy,
  'Struk 3 kolom': simulasiBaran,
};

String signature(ParsedReceiptData r) =>
    '${r.totalAmount}|${r.items.map((ParsedItem i) => '${i.name}=${i.totalPrice}').join(',')}';

void main() {
  const ParsingService parser = ParsingService();

  setUpAll(() async {
    await initializeDateFormatting('id_ID');
  });

  /// Seperti aplikasi: baris disusun dengan dua cara, lalu dipilih yang
  /// angkanya paling cocok.
  ParsedReceiptData read(List<OcrFragment> fragments) {
    const ReceiptSelector selector = ReceiptSelector();
    final String nl = String.fromCharCode(10);
    final ParsedReceiptData curved =
        parser.parse(buildReceiptRows(fragments).join(nl));
    final ParsedReceiptData flat =
        parser.parse(buildFlatReceiptRows(fragments).join(nl));
    final String text = 'x' * 300;
    return selector.score(ReceiptReading(rawText: text, parsed: flat)) >
            selector.score(ReceiptReading(rawText: text, parsed: curved))
        ? flat
        : curved;
  }

  group('Foto struk: baris tetap utuh walau foto miring atau kertas melengkung',
      () {
    final List<({double angle, double bend, double noise})> cases =
        <({double angle, double bend, double noise})>[
      for (final double angle in <double>[0, 5, -8, 12])
        for (final double bend in <double>[0, 0.3, 0.5])
          (angle: angle, bend: bend, noise: 0),
      for (final double angle in <double>[0, 5, -8, 12])
        (angle: angle, bend: 0, noise: 0.03),
    ];
    receipts.forEach((String name, String text) {
      test(name, () {
        final String expected = signature(parser.parse(text));
        for (int seed = 0; seed < 5; seed++) {
          for (final ({double angle, double bend, double noise}) c in cases) {
            final ParsedReceiptData r = read(photo(text,
                angleDeg: c.angle, bend: c.bend, noise: c.noise, seed: seed));
            expect(signature(r), expected,
                reason: 'miring ${c.angle}°, lengkung ${c.bend}, '
                    'derau ${c.noise}, seed $seed');
          }
        }
      });
    });
  });

  test('pembanding: cara lama gagal pada kertas melengkung', () {
    final String expected = signature(parser.parse(alfamartTalangsuko));
    final List<OcrFragment> f = photo(alfamartTalangsuko, bend: 0.5, seed: 1);
    final String nl = String.fromCharCode(10);
    expect(signature(parser.parse(buildFlatReceiptRows(f).join(nl))),
        isNot(expected));
    expect(signature(read(f)), expected);
  });
}
