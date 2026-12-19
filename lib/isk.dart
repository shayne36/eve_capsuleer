String _groupDigits(String digits) =>
    digits.replaceAllMapped(RegExp(r'\d(?=(\d{3})+$)'), (m) => '${m[0]},');

String formatQuantity(int quantity) => _groupDigits(quantity.toString());

String formatIsk(num amount) {
  final parts = amount.toStringAsFixed(2).split('.');
  final whole = _groupDigits(parts.first);
  return '$whole.${parts.last} ISK';
}
