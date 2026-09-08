import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';

class ChartWidget extends StatelessWidget {
  final List<double> values;

  const ChartWidget({super.key, required this.values});

  @override
  Widget build(BuildContext context) {
    final displayValues =
    values.length > 50 ? values.sublist(values.length - 50) : values;

    return Padding(
      padding: const EdgeInsets.all(16.0),
      child: LineChart(
        LineChartData(
          titlesData: FlTitlesData(show: false),
          gridData: const FlGridData(show: true),
          borderData: FlBorderData(show: true),
          lineBarsData: [
            LineChartBarData(
              isCurved: true,
              spots: displayValues
                  .asMap()
                  .entries
                  .map((e) => FlSpot(e.key.toDouble(), e.value))
                  .toList(),
              dotData: const FlDotData(show: false),
            ),
          ],
        ),
      ),
    );
  }
}
