import 'package:flutter/material.dart';

/// Displays a virtualized, terminal-style list of received serial lines.
///
/// This is a pure presentational widget: the caller owns the data (so a
/// single source of truth is shared with the plotter/CSV logger) and the
/// scroll controller (so auto-scroll-to-bottom can be driven externally).
class SerialMonitorWidget extends StatelessWidget {
  final List<String> lines;
  final ScrollController scrollController;

  const SerialMonitorWidget({
    super.key,
    required this.lines,
    required this.scrollController,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    if (lines.isEmpty) {
      return Center(
        child: Text(
          'No data received yet.\nConnect to a port to start monitoring.',
          textAlign: TextAlign.center,
          style: TextStyle(color: colorScheme.onSurfaceVariant),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(10),
      ),
      clipBehavior: Clip.antiAlias,
      child: ListView.builder(
        controller: scrollController,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        itemCount: lines.length,
        itemExtent: 20,
        itemBuilder: (context, index) {
          return Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: '${(index + 1).toString().padLeft(5)}  ',
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 12,
                    color: colorScheme.outline,
                  ),
                ),
                TextSpan(
                  text: lines[index],
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 13,
                    color: colorScheme.onSurface,
                  ),
                ),
              ],
            ),
            overflow: TextOverflow.ellipsis,
          );
        },
      ),
    );
  }
}
