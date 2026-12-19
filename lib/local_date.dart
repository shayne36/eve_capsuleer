String localDateTime(DateTime date) {
  final local = date.toLocal();
  String pad(int value) => value.toString().padLeft(2, '0');
  return '${local.year}-${pad(local.month)}-${pad(local.day)}  ${pad(local.hour)}:${pad(local.minute)}';
}
