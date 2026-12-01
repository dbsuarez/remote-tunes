/// The two chart shapes of Insights: upright bars along time, and a ring of shares.
library;

import 'dart:math';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

/// One bar: the mark under it, what touching it says, and its height.
typedef ChartBar = ({String mark, String tip, double value});

/// A step for the number scale that gives about three round marks.
double niceStep(double biggest) {
  if (biggest <= 3) return 1;
  final rough = biggest / 3;
  final tens = pow(10, (log(rough) / ln10).floor()).toDouble();
  for (final f in [1, 2, 5, 10]) {
    if (f * tens >= rough) return f * tens;
  }
  return 10 * tens;
}

class InsightBarChart extends StatelessWidget {
  const InsightBarChart({super.key, required this.bars, required this.summary, this.height = 170});

  final List<ChartBar> bars;

  /// What the chart shows, for screen readers.
  final String summary;
  final double height;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final quiet = theme.colorScheme.onSurfaceVariant;
    final small = TextStyle(fontSize: 10, color: quiet);
    final biggest = bars.fold<double>(0, (m, b) => max(m, b.value));
    final step = niceStep(biggest);
    final top = max(step, (biggest / step).ceil() * step);
    String number(double v) => v >= 1000 ? '${(v / 1000).toStringAsFixed(v % 1000 == 0 ? 0 : 1)}k' : '${v.round()}';
    return Semantics(
      label: summary,
      child: SizedBox(
        height: height,
        child: LayoutBuilder(
          builder: (context, box) {
            const scale = 32.0;
            final room = max(1.0, (box.maxWidth - scale) / max(1, bars.length));
            // As many marks as fit without touching each other.
            final every = max(1, (30 / room).ceil());
            return BarChart(
              BarChartData(
                minY: 0,
                maxY: top,
                alignment: BarChartAlignment.spaceAround,
                borderData: FlBorderData(show: false),
                gridData: FlGridData(
                  drawVerticalLine: false,
                  horizontalInterval: step,
                  getDrawingHorizontalLine: (_) => FlLine(color: quiet.withValues(alpha: 0.15), strokeWidth: 1),
                ),
                titlesData: FlTitlesData(
                  topTitles: const AxisTitles(),
                  rightTitles: const AxisTitles(),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: scale,
                      interval: step,
                      getTitlesWidget: (v, meta) => SideTitleWidget(meta: meta, space: 4, child: Text(number(v), style: small)),
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 22,
                      getTitlesWidget: (v, meta) {
                        final i = v.toInt();
                        // Counted from the newest, so that today is always marked.
                        if (i < 0 || i >= bars.length || (bars.length - 1 - i) % every != 0) {
                          return const SizedBox.shrink();
                        }
                        return SideTitleWidget(meta: meta, space: 4, child: Text(bars[i].mark, style: small));
                      },
                    ),
                  ),
                ),
                barTouchData: BarTouchData(
                  // A finger is wider than a thin bar.
                  touchExtraThreshold: const EdgeInsets.symmetric(horizontal: 4, vertical: 200),
                  touchTooltipData: BarTouchTooltipData(
                    fitInsideHorizontally: true,
                    fitInsideVertically: true,
                    getTooltipColor: (_) => theme.colorScheme.inverseSurface,
                    getTooltipItem: (group, _, __, ___) => BarTooltipItem(
                      bars[group.x].tip,
                      TextStyle(fontSize: 12, color: theme.colorScheme.onInverseSurface),
                    ),
                  ),
                ),
                barGroups: [
                  for (var i = 0; i < bars.length; i++)
                    BarChartGroupData(
                      x: i,
                      barRods: [
                        BarChartRodData(
                          toY: bars[i].value,
                          color: theme.colorScheme.primary,
                          width: (room - 2).clamp(2.0, 22.0),
                          borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                        ),
                      ],
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Checked for color blindness and contrast on a dark background; always in this order.
const ringColors = [Color(0xFF338CED), Color(0xFFE76624), Color(0xFF00A888), Color(0xFFD28E05), Color(0xFFE24D8B)];

/// Everything beyond the five slices.
const ringOtherColor = Color(0xFF7D828C);

typedef RingSlice = ({String name, double value, Color color, String amount, List<int> ids});

/// Which color each of [names] gets: its place in [order] when that is among the first five, so a name
/// keeps its color when the numbers change; the others take what is left.
List<Color> ringColorsFor(List<String> names, List<String> order) {
  final slots = <String, int>{
    for (final n in names)
      if (order.indexOf(n) case final i when i >= 0 && i < ringColors.length) n: i,
  };
  final free = [for (var i = 0; i < ringColors.length; i++) if (!slots.containsValue(i)) i];
  return [for (final n in names) ringColors[slots[n] ?? free.removeAt(0)]];
}

/// A ring with the total in its middle and, under it, a row for each slice (name, amount and share).
class InsightRing extends StatelessWidget {
  const InsightRing({super.key, required this.slices, required this.center, this.onTap});

  final List<RingSlice> slices;
  final String center;

  /// A row was touched (not offered for slices without songs).
  final void Function(RingSlice slice)? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final total = slices.fold<double>(0, (s, x) => s + x.value);
    return Column(
      children: [
        SizedBox(
          height: 160,
          child: Stack(
            alignment: Alignment.center,
            children: [
              ExcludeSemantics(
                child: PieChart(
                  PieChartData(
                    sectionsSpace: 2,
                    centerSpaceRadius: 54,
                    startDegreeOffset: -90,
                    sections: [
                      for (final s in slices) PieChartSectionData(value: s.value, color: s.color, radius: 22, showTitle: false),
                    ],
                  ),
                ),
              ),
              SizedBox(
                width: 96,
                child: Text(center, textAlign: TextAlign.center, style: theme.textTheme.titleSmall),
              ),
            ],
          ),
        ),
        for (final s in slices)
          InkWell(
            key: ValueKey('ring-${s.name}'),
            onTap: onTap == null || s.ids.isEmpty ? null : () => onTap!(s),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Container(width: 12, height: 12, decoration: BoxDecoration(color: s.color, shape: BoxShape.circle)),
                  const SizedBox(width: 10),
                  Expanded(child: Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis)),
                  const SizedBox(width: 8),
                  Text('${s.amount} · ${total == 0 ? 0 : (100 * s.value / total).round()}%',
                      style: theme.textTheme.labelMedium),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
