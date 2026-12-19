import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'eve_sso.dart';
import 'isk.dart';
import 'local_date.dart';

const _cyan = Color(0xff83e7f3);
const _muted = TextStyle(color: Color(0xffb4c5d9), fontSize: 13);

class WalletDay {
  WalletDay(this.date);
  final DateTime date;
  num income = 0, spending = 0;
  int entries = 0;
  bool complete = true;
  WalletEntry? lastBalance;

  void add(WalletEntry entry) {
    entries++;
    final amount = entry.amount;
    if (amount == null) {
      complete = false;
    } else if (amount >= 0) {
      income += amount;
    } else {
      spending -= amount;
    }
    if (entry.balance == null) return;
    final last = lastBalance;
    if (last == null ||
        entry.date.isAfter(last.date) ||
        (entry.date == last.date && entry.id > last.id)) {
      lastBalance = entry;
    }
  }
}

List<WalletDay> walletDays(
  Iterable<WalletEntry> entries, {
  TimeMode mode = TimeMode.eve,
}) {
  final byDay = <DateTime, WalletDay>{};
  for (final row in entries) {
    final time = mode.convert(row.date);
    // Store the calendar date as a key. UTC midnight keeps days evenly spaced
    // on the chart across daylight saving changes.
    final day = DateTime.utc(time.year, time.month, time.day);
    byDay.putIfAbsent(day, () => WalletDay(day)).add(row);
  }
  return byDay.values.toList()..sort((a, b) => a.date.compareTo(b.date));
}

String _date(DateTime date) => date.toIso8601String().substring(0, 10);

class WalletHistory extends StatefulWidget {
  const WalletHistory(this.days, {super.key});
  final List<WalletDay> days;
  @override
  State<WalletHistory> createState() => _WalletHistoryState();
}

class _WalletHistoryState extends State<WalletHistory> {
  WalletDay? selected;
  @override
  Widget build(BuildContext context) {
    final days = widget.days;
    if (days.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: Text('No journal activity in the last 30 days.')),
      );
    }
    final points = days.where((d) => d.lastBalance != null).toList();
    final focus = days.contains(selected)
        ? selected!
        : points.lastOrNull ?? days.last;
    final balance = focus.lastBalance?.balance;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Last 30 days · ${TimeMode.of(context).label}',
                style: _muted,
              ),
              const SizedBox(height: 8),
              Text('Last reported balance · ${_date(focus.date)}'),
              Text(
                balance == null ? 'No balance reported' : formatIsk(balance),
                style: const TextStyle(
                  color: _cyan,
                  fontWeight: FontWeight.w600,
                  fontSize: 20,
                ),
              ),
              if (points.isNotEmpty) ...[
                const SizedBox(height: 10),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final chart = _BalanceChart(points, focus);
                    void select(Offset position) {
                      final closest = points.reduce(
                        (a, b) =>
                            (chart.x(a, constraints.maxWidth) - position.dx)
                                    .abs() <=
                                (chart.x(b, constraints.maxWidth) - position.dx)
                                    .abs()
                            ? a
                            : b,
                      );
                      setState(() => selected = closest);
                    }

                    return GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapUp: (details) => select(details.localPosition),
                      onHorizontalDragUpdate: (details) =>
                          select(details.localPosition),
                      child: CustomPaint(
                        size: Size(constraints.maxWidth, 128),
                        painter: chart,
                      ),
                    );
                  },
                ),
                if (points.length > 1)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(_date(points.first.date), style: _muted),
                      Text(_date(points.last.date), style: _muted),
                    ],
                  )
                else
                  const Text('One day with a reported balance', style: _muted),
              ],
              const SizedBox(height: 12),
              const Text(
                'Select a day to see its balance. Only days with journal activity are listed.',
                style: _muted,
              ),
            ],
          ),
        ),
        for (final day in days.reversed)
          Material(
            color: focus == day ? const Color(0xff182c41) : Colors.transparent,
            child: InkWell(
              onTap: () => setState(() => selected = day),
              child: Container(
                decoration: const BoxDecoration(
                  border: Border(top: BorderSide(color: Color(0xff26374c))),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${_date(day.date)} · ${formatQuantity(day.entries)} ${day.entries == 1 ? "entry" : "entries"}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 4),
                    if (day.complete) ...[
                      Text(
                        'Income  ${formatIsk(day.income)}',
                        style: const TextStyle(color: Color(0xff98dfc3)),
                      ),
                      Text(
                        'Spending  ${formatIsk(day.spending)}',
                        style: const TextStyle(color: Color(0xffffaba5)),
                      ),
                    ] else
                      const Text(
                        'Income and spending unavailable for this day.',
                        style: _muted,
                      ),
                    Text(
                      day.lastBalance == null
                          ? 'Balance unavailable'
                          : 'Balance  ${formatIsk(day.lastBalance!.balance!)}',
                      style: _muted,
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _BalanceChart extends CustomPainter {
  _BalanceChart(this.points, this.focus);
  final List<WalletDay> points;
  final WalletDay focus;

  double x(WalletDay point, double width) {
    final span = points.last.date.difference(points.first.date).inDays;
    if (span == 0) return width / 2;
    return 7 +
        (width - 14) * point.date.difference(points.first.date).inDays / span;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final amounts = points.map((d) => d.lastBalance!.balance!.toDouble());
    final high = amounts.reduce(math.max);
    final low = amounts.reduce(math.min);
    Offset position(WalletDay day) {
      final normalized = high == low
          ? 0.5
          : (high - day.lastBalance!.balance!) / (high - low);
      return Offset(x(day, size.width), 10 + normalized * (size.height - 20));
    }

    final grid = Paint()
      ..color = const Color(0xff26374c)
      ..strokeWidth = 1;
    for (final y in [10.0, size.height / 2, size.height - 10]) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    final line = Path();
    for (final day in points) {
      final p = position(day);
      if (day == points.first) {
        line.moveTo(p.dx, p.dy);
      } else {
        line.lineTo(p.dx, p.dy);
      }
    }
    final fill = Path.from(line)
      ..lineTo(position(points.last).dx, size.height)
      ..lineTo(position(points.first).dx, size.height)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x5583e7f3), Color(0x0083e7f3)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      line,
      Paint()
        ..color = _cyan
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    final dot = Paint()..color = _cyan;
    for (final day in points) {
      final p = position(day);
      canvas.drawCircle(p, day == focus ? 5 : 2.5, dot);
      if (day == focus) {
        canvas.drawCircle(p, 2.5, Paint()..color = Colors.white);
      }
    }
  }

  @override
  bool shouldRepaint(_BalanceChart oldDelegate) =>
      oldDelegate.points != points || oldDelegate.focus != focus;
}
