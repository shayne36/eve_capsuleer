import 'package:material_ui/material_ui.dart';

enum TimeMode {
  local('Local time'),
  eve('EVE time (UTC)');

  const TimeMode(this.label);
  final String label;

  static TimeMode of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TimeScope>()?.mode ??
      TimeMode.local;

  DateTime convert(DateTime value) =>
      this == eve ? value.toUtc() : value.toLocal();

  String _pad(int n) => n.toString().padLeft(2, '0');

  String clock(DateTime value, {bool seconds = false}) {
    final d = convert(value);
    return '${_pad(d.hour)}:${_pad(d.minute)}${seconds ? ':${_pad(d.second)}' : ''}';
  }

  String timestamp(DateTime value) {
    final d = convert(value);
    return '${d.year}-${_pad(d.month)}-${_pad(d.day)}  ${clock(d)}${this == eve ? ' UTC' : ''}';
  }

  String calendar(DateTime value) {
    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final d = convert(value);
    return '${days[d.weekday - 1]} ${d.day} ${months[d.month - 1]}';
  }

  String completion(DateTime value) =>
      '${calendar(value)} ${convert(value).year} ${clock(value, seconds: true)}${this == eve ? ' UTC' : ''}';

  String schedule(DateTime value) =>
      '${calendar(value)} ${clock(value)}${this == eve ? ' UTC' : ''}';
}

class TimeScope extends InheritedWidget {
  const TimeScope({
    required this.mode,
    required this.change,
    required super.child,
    this.busy = false,
    this.error,
    super.key,
  });
  final TimeMode mode;
  final ValueChanged<TimeMode> change;
  final bool busy;
  final String? error;

  @override
  bool updateShouldNotify(TimeScope oldWidget) =>
      mode != oldWidget.mode ||
      busy != oldWidget.busy ||
      error != oldWidget.error;
}
