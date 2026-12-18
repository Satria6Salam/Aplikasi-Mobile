/// Harga ternormalisasi untuk satu kilogram, liter, atau buah.
class ProductUnitPrice {
  const ProductUnitPrice({required this.amount, required this.unit});

  final double amount;
  final String unit;

  static final RegExp _packSize = RegExp(
    r'(?:(\d+(?:[.,]\d+)?)\s*[x×]\s*)?'
    r'(\d+(?:[.,]\d+)?)\s*'
    r'(kg|kilograms?|g|grams?|gr|gm|ml|milliliters?|millilitres?|'
    r'l|liters?|litres?|pcs?|pieces?|buah|butir)\b',
    caseSensitive: false,
  );

  static ProductUnitPrice? fromTitle(String title, double? price) {
    if (price == null || price <= 0) return null;
    final RegExpMatch? match = _packSize.firstMatch(title);
    if (match == null) return null;

    final double? packCount =
        match.group(1) == null ? 1 : _parseNumber(match.group(1)!);
    final double? quantity = _parseNumber(match.group(2)!);
    if (packCount == null ||
        quantity == null ||
        packCount <= 0 ||
        quantity <= 0) {
      return null;
    }

    final String sourceUnit = match.group(3)!.toLowerCase();
    final double standardQuantity;
    final String standardUnit;
    if (sourceUnit == 'kg' || sourceUnit.startsWith('kilogram')) {
      standardQuantity = quantity;
      standardUnit = 'kg';
    } else if (sourceUnit == 'g' ||
        sourceUnit == 'gr' ||
        sourceUnit == 'gm' ||
        sourceUnit.startsWith('gram')) {
      standardQuantity = quantity / 1000;
      standardUnit = 'kg';
    } else if (sourceUnit == 'l' ||
        sourceUnit.startsWith('liter') ||
        sourceUnit.startsWith('litre')) {
      standardQuantity = quantity;
      standardUnit = 'L';
    } else if (sourceUnit == 'ml' ||
        sourceUnit.startsWith('milliliter') ||
        sourceUnit.startsWith('millilitre')) {
      standardQuantity = quantity / 1000;
      standardUnit = 'L';
    } else {
      standardQuantity = quantity;
      standardUnit = 'pcs';
    }

    final double total = standardQuantity * packCount;
    if (!total.isFinite || total <= 0) return null;
    return ProductUnitPrice(amount: price / total, unit: standardUnit);
  }

  static double? _parseNumber(String raw) {
    final int comma = raw.lastIndexOf(',');
    final int dot = raw.lastIndexOf('.');
    if (comma >= 0 && dot >= 0) {
      final bool commaIsDecimal = comma > dot;
      final String normalized = commaIsDecimal
          ? raw.replaceAll('.', '').replaceFirst(',', '.')
          : raw.replaceAll(',', '');
      return double.tryParse(normalized);
    }
    if (comma >= 0 || dot >= 0) {
      final int separator = comma >= 0 ? comma : dot;
      final int decimalDigits = raw.length - separator - 1;
      if (decimalDigits == 3) {
        return double.tryParse(raw.replaceAll(',', '').replaceAll('.', ''));
      }
      return double.tryParse(raw.replaceAll(',', '.'));
    }
    return double.tryParse(raw);
  }
}
