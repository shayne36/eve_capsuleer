import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'eve_sso.dart';
import 'skill_groups.dart';

String formatSkillPoints(int value) =>
    '${value.toString().replaceAllMapped(RegExp(r"\d(?=(\d{3})+$)"), (m) => "${m[0]},")} SP';

int skillThreshold(int rank, int level) =>
    level == 0 ? 0 : (250 * rank * math.pow(2, 2.5 * (level - 1))).ceil();

double nextLevelProgress(Skill skill) {
  final rank = skillCatalog[skill.id]?.rank;
  if (rank == null || skill.trained >= 5 || skill.points <= 0) return 0;
  // CCP's cumulative SP formula, rounded up to whole skill points.
  final start = skillThreshold(rank, skill.trained);
  final end = skillThreshold(rank, skill.trained + 1);
  return ((skill.points - start) / (end - start)).clamp(0.0, 1.0);
}

class _LevelSweep extends CustomPainter {
  const _LevelSweep(this.progress);
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final box = Offset.zero & size;
    canvas.clipRRect(RRect.fromRectAndRadius(box, const Radius.circular(1)));
    // Extend the sector past the corners so the fill covers the square.
    canvas.drawArc(
      Rect.fromCircle(center: box.center, radius: size.longestSide),
      -math.pi / 2,
      -2 * math.pi * progress,
      true,
      Paint()..color = Colors.cyanAccent,
    );
  }

  @override
  bool shouldRepaint(_LevelSweep oldDelegate) =>
      oldDelegate.progress != progress;
}

class SkillLevelBoxes extends StatelessWidget {
  const SkillLevelBoxes(
    this.level, {
    this.progress = 0,
    this.target,
    this.training = false,
    this.bright = false,
    super.key,
  });

  final int level;
  final double progress;
  final int? target;
  final bool training;
  final bool bright;

  @override
  Widget build(BuildContext context) {
    final outline = Theme.of(context).colorScheme.onSurfaceVariant;
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      label: [
        'Trained level $level of 5',
        if (progress > 0)
          '${(progress * 100).toStringAsFixed(1)}% toward level ${level + 1}',
        if (training) 'Training level $target now',
      ].join(', '),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < 5; i++)
            Padding(
              padding: EdgeInsets.only(left: i == 0 ? 0 : 3),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: i < level ? Colors.cyanAccent : Colors.transparent,
                  border: Border.all(
                    color: i + 1 == target
                        ? Colors.amberAccent
                        : i < level
                        ? Colors.cyanAccent
                        : outline,
                    width: i + 1 == target ? 1.5 : 1,
                  ),
                  borderRadius: BorderRadius.circular(2),
                ),
                child: SizedBox.square(
                  dimension: 12,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (i == level && progress > 0)
                        Padding(
                          padding: const EdgeInsets.all(1.5),
                          child: CustomPaint(painter: _LevelSweep(progress)),
                        ),
                      if (training && i + 1 == target)
                        AnimatedOpacity(
                          opacity: reducedMotion || bright ? 0.9 : 0.05,
                          duration: reducedMotion
                              ? Duration.zero
                              : const Duration(milliseconds: 380),
                          child: const ColoredBox(color: Colors.amberAccent),
                        ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
