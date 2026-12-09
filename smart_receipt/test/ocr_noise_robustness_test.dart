import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:smart_receipt/services/parsing_service.dart';

import 'fixtures/camscanner_receipts.dart';
import 'fixtures/minimarket_receipts.dart';

/// Uji ketahanan: struk bersih disisipi salah-baca OCR yang lazim, lalu
/// hasil parsing dibandingkan dengan hasil dari teks bersih.
const Map<String, String> _receipts = <String, String>{
  'indomaretNonTunai': indomaretNonTunai,
  'alfamartDiskon': alfamartDiskon,
  'alfamartTotalItem': alfamartTotalItem,
  'superIndoSingosari': superIndoSingosari,
  'superIndoDariHp': superIndoDariHp,
  'alfamartDariHp': alfamartDariHp,
  'indomaretBaran': indomaretBaran,
  'alfamartTalangsuko': alfamartTalangsuko,
  'indomaretGondanglegi': indomaretGondanglegi,
  'alfamartBululawang': alfamartBululawang,
};

typedef _Noise = String Function(String line, Random rnd);

/// Harga/angka: huruf mirip angka menggantikan angka.
String _digitSwap(String line, Random rnd) {
  const Map<String, String> swap = <String, String>{
    '0': 'O',
    '1': 'l',
    '5': 'S',
    '8': 'B',
  };
  return line.replaceAllMapped(RegExp(r'\d[\d.,]{3,}'), (Match m) {
    if (rnd.nextDouble() > 0.35) return m.group(0)!;
    final List<String> ch = m.group(0)!.split('');
    final List<int> idx = <int>[
      for (int i = 0; i < ch.length; i++)
        if (swap.containsKey(ch[i])) i,
    ];
    if (idx.isEmpty) return m.group(0)!;
    final int i = idx[rnd.nextInt(idx.length)];
    ch[i] = swap[ch[i]]!;
    return ch.join();
  });
}

/// Pemisah ribuan terbaca koma, spasi, atau hilang.
String _separator(String line, Random rnd) {
  return line.replaceAllMapped(RegExp(r'(\d)\.(\d{3})(?!\d)'), (Match m) {
    final double r = rnd.nextDouble();
    if (r < 0.5) return m.group(0)!;
    if (r < 0.7) return '${m.group(1)},${m.group(2)}';
    if (r < 0.85) return '${m.group(1)} ${m.group(2)}';
    return '${m.group(1)}${m.group(2)}';
  });
}

/// Spasi antar-kolom hilang atau berganda.
String _spacing(String line, Random rnd) {
  if (rnd.nextDouble() > 0.4) return line;
  return line.replaceAll(RegExp(r' {1}'), rnd.nextBool() ? '  ' : ' ');
}

/// Huruf terbaca mirip: I->l, O->0 pada kata, rn->m.
String _wordNoise(String line, Random rnd) {
  if (rnd.nextDouble() > 0.3) return line;
  return line
      .replaceFirst('I', 'l')
      .replaceFirst(RegExp(r'(?<=[A-Za-z])o(?=[A-Za-z])'), '0');
}

String _apply(String text, Random rnd, List<_Noise> noises) {
  return text.split('\n').map((String line) {
    String out = line;
    for (final _Noise n in noises) {
      out = n(out, rnd);
    }
    return out;
  }).join('\n');
}

String _sig(ParsedReceiptData r) =>
    '${r.totalAmount}|${r.transactionDate}|'
    '${r.items.map((ParsedItem i) => i.totalPrice).toList()}';

void main() {
  const ParsingService parser = ParsingService();

  setUpAll(() async {
    await initializeDateFormatting('id_ID');
  });

  final Map<String, List<_Noise>> scenarios = <String, List<_Noise>>{
    'tukar angka-huruf': <_Noise>[_digitSwap],
    'pemisah ribuan': <_Noise>[_separator],
    'spasi': <_Noise>[_spacing],
    'huruf kata': <_Noise>[_wordNoise],
    'gabungan': <_Noise>[_digitSwap, _separator, _spacing, _wordNoise],
  };

  scenarios.forEach((String name, List<_Noise> noises) {
    test('ketahanan: $name', () {
      const int rounds = 60;
      int total = 0;
      int sameTotal = 0;
      int sameItems = 0;
      final List<String> bad = <String>[];
      _receipts.forEach((String id, String clean) {
        final ParsedReceiptData base = parser.parse(clean);
        for (int seed = 0; seed < rounds; seed++) {
          final String noisy = _apply(clean, Random(seed * 31 + 7), noises);
          final ParsedReceiptData r = parser.parse(noisy);
          total++;
          if (r.totalAmount == base.totalAmount) sameTotal++;
          final bool items = r.items.length == base.items.length &&
              _sig(r) == _sig(base);
          if (items) {
            sameItems++;
          } else if (bad.length < 6) {
            bad.add('$id seed $seed\n$noisy\n=> ${_sig(r)}\n'
                '   (bersih) ${_sig(base)}');
          }
        }
      });
      // ignore: avoid_print
      print('[$name] total benar ${(100 * sameTotal / total).toStringAsFixed(1)}%'
          ' | seluruh isi benar ${(100 * sameItems / total).toStringAsFixed(1)}%');
      for (final String b in bad) {
        // ignore: avoid_print
        print('--- GAGAL ---\n$b');
      }
      expect(sameTotal / total, greaterThanOrEqualTo(0.99));
      expect(sameItems / total, greaterThanOrEqualTo(0.98));
    });
  });
}
