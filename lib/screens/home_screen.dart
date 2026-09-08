import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:serial_scope/screens/settings_screen.dart';
import 'package:serial_scope/services/csv_logger.dart';
import 'package:serial_scope/services/serial_service.dart';
import 'package:serial_scope/widgets/serial_monitor.dart';

enum _ViewMode { monitor, plotter }

class HomeScreen extends StatefulWidget {
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeModeChanged;

  const HomeScreen({
    super.key,
    required this.themeMode,
    required this.onThemeModeChanged,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  // Layout breakpoints
  static const double _wideBreakpoint = 760;
  static const double _extraWideBreakpoint = 1180;

  static const List<int> _baudRates = [
    9600,
    19200,
    38400,
    57600,
    115200,
    230400,
    460800,
    921600,
  ];

  // Services
  final SerialService _serialService = SerialService();
  final CsvLogger _csvLogger = CsvLogger();

  // UI State
  _ViewMode _viewMode = _ViewMode.monitor;
  bool _autoScroll = true;
  final ScrollController _monitorScrollController = ScrollController();
  final TextEditingController _sendTextController = TextEditingController();

  // Data State
  final List<String> _monitorData = [];
  final Map<String, List<ChartData>> _plotSeries = {};
  int _plotDataCounter = 0; // X-axis for plot

  static const List<Color> _seriesColors = [
    Color(0xFF3B82F6), // blue
    Color(0xFFF97316), // orange
    Color(0xFF10B981), // green
    Color(0xFFEF4444), // red
    Color(0xFF8B5CF6), // purple
    Color(0xFFF59E0B), // amber
    Color(0xFF06B6D4), // cyan
    Color(0xFFEC4899), // pink
  ];

  // Current (latest) serial data shown above the tabs
  String? _currentRaw;
  double? _currentParsed;

  // Subscriptions
  StreamSubscription? _dataSubscription;

  @override
  void initState() {
    super.initState();

    _serialService.refreshPorts();
    _serialService.addListener(_onSerialServiceChanged);

    _dataSubscription = _serialService.dataStream.listen(
      _onDataReceived,
      onError: (error) {
        _showSnackBar(error.toString(), true);
      },
    );
  }

  void _onSerialServiceChanged() {
    if (!mounted) return;
    setState(() {});
  }

  void _onDataReceived(SerialData data) {
    setState(() {
      _currentRaw = data.rawData;
      _currentParsed = data.parsedValue;

      _monitorData.add(data.rawData);
      _csvLogger.addData(data.timestamp, data.rawData, data.parsedValue);

      if (data.parsedFields.isNotEmpty) {
        final int x = _plotDataCounter++;
        data.parsedFields.forEach((name, value) {
          final series = _plotSeries.putIfAbsent(name, () => []);
          series.add(ChartData(x, value));
          while (series.length > 200) {
            series.removeAt(0);
          }
        });
      }
    });

    if (_autoScroll) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_monitorScrollController.hasClients) {
          _monitorScrollController
              .jumpTo(_monitorScrollController.position.maxScrollExtent);
        }
      });
    }
  }

  void _toggleAutoScroll() {
    setState(() => _autoScroll = !_autoScroll);
    if (_autoScroll) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_monitorScrollController.hasClients) {
          _monitorScrollController
              .jumpTo(_monitorScrollController.position.maxScrollExtent);
        }
      });
    }
  }

  @override
  void dispose() {
    _dataSubscription?.cancel();
    _serialService.removeListener(_onSerialServiceChanged);
    _serialService.dispose();
    _monitorScrollController.dispose();
    _sendTextController.dispose();
    super.dispose();
  }

  // --- UI Actions ---

  void _toggleConnection() async {
    String message = await _serialService.toggleConnection();
    _showSnackBar(message, message.contains('Failed'));
  }

  void _sendData() {
    _serialService.sendData(_sendTextController.text);
    _sendTextController.clear();
  }

  void _clearData() {
    setState(() {
      _monitorData.clear();
      _plotSeries.clear();
      _plotDataCounter = 0;
      _csvLogger.clearData();
    });
    _showSnackBar('Cleared all data.', false);
  }

  void _saveDataAsCsv() async {
    String result = await _csvLogger.saveCsvFile();
    _showSnackBar(result, result.contains('Failed'));
  }

  void _refreshPorts() async {
    await _serialService.refreshPorts();
    if (!mounted) return;
    _showSnackBar(
        'Refreshed ports. Found ${_serialService.availablePorts.length} ports.',
        false);
  }

  void _handleMenuAction(String action) {
    switch (action) {
      case 'clear':
        _clearData();
        break;
      case 'save':
        _saveDataAsCsv();
        break;
      case 'simulate':
        _simulateFragmentedInput();
        break;
    }
  }

  void _showSnackBar(String message, bool isError) {
    ScaffoldMessenger.of(context).removeCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        backgroundColor: isError ? Colors.red[700] : Colors.green[700],
        duration: const Duration(seconds: 2),
      ),
    );
  }

  // --- Build ---

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SvgPicture.asset(
              'assets/icon.svg',
              width: 28,
              height: 28,
            ),
            const SizedBox(width: 10),
            const Text('Serial Scope'),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Toggle theme',
            icon: Icon(widget.themeMode == ThemeMode.dark
                ? Icons.light_mode_outlined
                : Icons.dark_mode_outlined),
            onPressed: () => widget.onThemeModeChanged(
              widget.themeMode == ThemeMode.dark
                  ? ThemeMode.light
                  : ThemeMode.dark,
            ),
          ),
          IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => SettingsScreen(
                  themeMode: widget.themeMode,
                  onThemeModeChanged: widget.onThemeModeChanged,
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth >= _wideBreakpoint) {
              return _buildWideLayout(
                  constraints.maxWidth >= _extraWideBreakpoint);
            }
            return _buildMobileLayout();
          },
        ),
      ),
    );
  }

  /// Windows / wide-window layout: a fixed side panel for connection
  /// controls, plus a main area. On very wide windows, Monitor and Plotter
  /// are shown side-by-side instead of behind a toggle.
  Widget _buildWideLayout(bool sideBySide) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: 316,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: SingleChildScrollView(
              child: _buildConnectionPanelWide(),
            ),
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(0, 16, 16, 16),
            child: Column(
              children: [
                _buildCurrentDataCard(),
                const SizedBox(height: 12),
                if (!sideBySide) ...[
                  Align(
                    alignment: Alignment.centerLeft,
                    child: _buildViewToggle(),
                  ),
                  const SizedBox(height: 12),
                ],
                Expanded(
                  child: sideBySide
                      ? Row(
                          children: [
                            Expanded(child: _buildMonitorCard()),
                            const SizedBox(width: 16),
                            Expanded(child: _buildPlotterCard()),
                          ],
                        )
                      : _buildActiveView(),
                ),
                const SizedBox(height: 12),
                _buildInputRow(),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// Mobile / narrow-window layout: everything stacked in a single column
  /// with compact, touch-friendly controls.
  Widget _buildMobileLayout() {
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        children: [
          _buildConnectionBarMobile(),
          const SizedBox(height: 10),
          _buildCurrentDataCard(),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: _buildViewToggle(),
          ),
          const SizedBox(height: 10),
          Expanded(child: _buildActiveView()),
          const SizedBox(height: 10),
          _buildInputRow(),
        ],
      ),
    );
  }

  Widget _buildViewToggle() {
    return SegmentedButton<_ViewMode>(
      segments: const [
        ButtonSegment(
          value: _ViewMode.monitor,
          icon: Icon(Icons.terminal_rounded),
          label: Text('Monitor'),
        ),
        ButtonSegment(
          value: _ViewMode.plotter,
          icon: Icon(Icons.show_chart_rounded),
          label: Text('Plotter'),
        ),
      ],
      selected: {_viewMode},
      onSelectionChanged: (selection) =>
          setState(() => _viewMode = selection.first),
    );
  }

  Widget _buildActiveView() {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 200),
      child: _viewMode == _ViewMode.monitor
          ? KeyedSubtree(
              key: const ValueKey('monitor'), child: _buildMonitorCard())
          : KeyedSubtree(
              key: const ValueKey('plotter'), child: _buildPlotterCard()),
    );
  }

  /// Wide side panel with connection controls and secondary actions.
  Widget _buildConnectionPanelWide() {
    final colorScheme = Theme.of(context).colorScheme;
    final bool isConnected = _serialService.isConnected;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _StatusDot(connected: isConnected),
                const SizedBox(width: 8),
                Text(
                  isConnected ? 'Connected' : 'Disconnected',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ],
            ),
            const SizedBox(height: 20),
            _buildPortDropdown(isConnected, dense: false),
            const SizedBox(height: 14),
            _buildBaudDropdown(isConnected, dense: false),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor:
                      isConnected ? Colors.red[600] : Colors.green[600],
                  foregroundColor: Colors.white,
                ),
                icon: Icon(isConnected
                    ? Icons.stop_rounded
                    : Icons.power_settings_new_rounded),
                label: Text(isConnected ? 'Disconnect' : 'Connect'),
                onPressed: _toggleConnection,
              ),
            ),
            const SizedBox(height: 20),
            Divider(color: colorScheme.outlineVariant),
            const SizedBox(height: 12),
            Text(
              'Actions',
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('Refresh'),
                  onPressed: isConnected ? null : _refreshPorts,
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.delete_outline_rounded, size: 18),
                  label: const Text('Clear'),
                  onPressed: _clearData,
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.save_alt_rounded, size: 18),
                  label: const Text('Save CSV'),
                  onPressed: _saveDataAsCsv,
                ),
                if (kDebugMode)
                  OutlinedButton.icon(
                    icon: const Icon(Icons.bug_report_outlined, size: 18),
                    label: const Text('Simulate'),
                    onPressed: _simulateFragmentedInput,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Compact connection bar for narrow / mobile windows.
  Widget _buildConnectionBarMobile() {
    final bool isConnected = _serialService.isConnected;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            Row(
              children: [
                _StatusDot(connected: isConnected),
                const SizedBox(width: 8),
                Expanded(child: _buildPortDropdown(isConnected, dense: true)),
                const SizedBox(width: 8),
                SizedBox(
                    width: 108,
                    child: _buildBaudDropdown(isConnected, dense: true)),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor:
                          isConnected ? Colors.red[600] : Colors.green[600],
                      foregroundColor: Colors.white,
                    ),
                    icon: Icon(isConnected
                        ? Icons.stop_rounded
                        : Icons.power_settings_new_rounded),
                    label: Text(isConnected ? 'Disconnect' : 'Connect'),
                    onPressed: _toggleConnection,
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.outlined(
                  tooltip: 'Refresh ports',
                  icon: const Icon(Icons.refresh_rounded),
                  onPressed: isConnected ? null : _refreshPorts,
                ),
                const SizedBox(width: 4),
                PopupMenuButton<String>(
                  tooltip: 'More actions',
                  icon: const Icon(Icons.more_vert_rounded),
                  onSelected: _handleMenuAction,
                  itemBuilder: (context) => [
                    const PopupMenuItem(
                      value: 'clear',
                      child: ListTile(
                        leading: Icon(Icons.delete_outline_rounded),
                        title: Text('Clear'),
                      ),
                    ),
                    const PopupMenuItem(
                      value: 'save',
                      child: ListTile(
                        leading: Icon(Icons.save_alt_rounded),
                        title: Text('Save CSV'),
                      ),
                    ),
                    if (kDebugMode)
                      const PopupMenuItem(
                        value: 'simulate',
                        child: ListTile(
                          leading: Icon(Icons.bug_report_outlined),
                          title: Text('Simulate Fragments'),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPortDropdown(bool isConnected, {required bool dense}) {
    final ports = _serialService.availablePorts;
    final selected = ports.contains(_serialService.selectedPort)
        ? _serialService.selectedPort
        : null;

    return DropdownButtonFormField<String>(
      isExpanded: true,
      value: selected,
      decoration: InputDecoration(
        labelText: 'Port',
        isDense: dense,
        contentPadding: dense
            ? const EdgeInsets.symmetric(horizontal: 12, vertical: 10)
            : const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      ),
      hint: const Text('Select port'),
      items: ports
          .map((port) => DropdownMenuItem(
                value: port,
                child: Text(port, overflow: TextOverflow.ellipsis),
              ))
          .toList(),
      onChanged: isConnected ? null : (value) => _serialService.setPort(value),
    );
  }

  Widget _buildBaudDropdown(bool isConnected, {required bool dense}) {
    return DropdownButtonFormField<int>(
      isExpanded: true,
      value: _serialService.selectedBaudRate,
      decoration: InputDecoration(
        labelText: 'Baud',
        isDense: dense,
        contentPadding: dense
            ? const EdgeInsets.symmetric(horizontal: 12, vertical: 10)
            : const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      ),
      items: _baudRates
          .map((rate) =>
              DropdownMenuItem(value: rate, child: Text(rate.toString())))
          .toList(),
      onChanged:
          isConnected ? null : (value) => _serialService.setBaudRate(value),
    );
  }

  /// Card showing the most recent raw serial line and its parsed value.
  Widget _buildCurrentDataCard() {
    final colorScheme = Theme.of(context).colorScheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Icon(Icons.terminal_rounded,
                size: 18, color: colorScheme.onSurfaceVariant),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                _currentRaw ?? 'Waiting for data…',
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 13.5,
                  color: _currentRaw == null
                      ? colorScheme.onSurfaceVariant
                      : colorScheme.onSurface,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (_currentParsed != null) ...[
              const SizedBox(width: 12),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  _currentParsed.toString(),
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.bold,
                    fontSize: 13.5,
                    color: colorScheme.onPrimaryContainer,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildMonitorCard() {
    final colorScheme = Theme.of(context).colorScheme;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.terminal_rounded,
                    size: 18, color: colorScheme.primary),
                const SizedBox(width: 8),
                Text('Monitor', style: Theme.of(context).textTheme.titleSmall),
                const Spacer(),
                Text(
                  '${_monitorData.length} lines',
                  style: TextStyle(
                      color: colorScheme.onSurfaceVariant, fontSize: 12),
                ),
                const SizedBox(width: 4),
                IconButton(
                  tooltip: _autoScroll ? 'Auto-scroll on' : 'Auto-scroll off',
                  visualDensity: VisualDensity.compact,
                  style: IconButton.styleFrom(
                    backgroundColor:
                        _autoScroll ? colorScheme.primaryContainer : null,
                    foregroundColor: _autoScroll
                        ? colorScheme.onPrimaryContainer
                        : colorScheme.onSurfaceVariant,
                  ),
                  icon: const Icon(Icons.vertical_align_bottom_rounded, size: 18),
                  onPressed: _toggleAutoScroll,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Expanded(
              child: SerialMonitorWidget(
                lines: _monitorData,
                scrollController: _monitorScrollController,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPlotterCard() {
    final colorScheme = Theme.of(context).colorScheme;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.show_chart_rounded,
                    size: 18, color: colorScheme.primary),
                const SizedBox(width: 8),
                Text('Live Plot', style: Theme.of(context).textTheme.titleSmall),
                const Spacer(),
                Text(
                  _plotSeries.length == 1
                      ? '${_plotSeries.values.first.length} pts'
                      : '${_plotSeries.length} series',
                  style: TextStyle(
                      color: colorScheme.onSurfaceVariant, fontSize: 12),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Expanded(
              child: _plotSeries.isEmpty
                  ? Center(
                      child: Text(
                        'No plotted data yet.',
                        style: TextStyle(color: colorScheme.onSurfaceVariant),
                      ),
                    )
                  : _buildChart(colorScheme),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildChart(ColorScheme colorScheme) {
    final seriesNames = _plotSeries.keys.toList(growable: false);

    double minX = double.infinity, maxX = double.negativeInfinity;
    double minY = double.infinity, maxY = double.negativeInfinity;
    for (final series in _plotSeries.values) {
      for (final point in series) {
        final x = point.x.toDouble();
        if (x < minX) minX = x;
        if (x > maxX) maxX = x;
        if (point.y < minY) minY = point.y;
        if (point.y > maxY) maxY = point.y;
      }
    }
    if (minY == maxY) {
      minY -= 1.0;
      maxY += 1.0;
    }
    final yPadding = (maxY - minY) * 0.1;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (seriesNames.length > 1) ...[
          _buildLegend(seriesNames, colorScheme),
          const SizedBox(height: 8),
        ],
        Expanded(
          child: LineChart(
            LineChartData(
              minX: minX,
              maxX: math.max(maxX, minX + 1),
              minY: minY - yPadding,
              maxY: maxY + yPadding,
              lineTouchData: LineTouchData(
                touchTooltipData: LineTouchTooltipData(
                  getTooltipColor: (_) => colorScheme.inverseSurface,
                  getTooltipItems: (touchedSpots) => touchedSpots
                      .map((s) => LineTooltipItem(
                            seriesNames.length > 1
                                ? '${seriesNames[s.barIndex]}: ${s.y.toStringAsFixed(2)}'
                                : s.y.toStringAsFixed(2),
                            TextStyle(
                              color: colorScheme.onInverseSurface,
                              fontWeight: FontWeight.bold,
                            ),
                          ))
                      .toList(),
                ),
              ),
              gridData: FlGridData(
                show: true,
                drawVerticalLine: false,
                getDrawingHorizontalLine: (value) => FlLine(
                  color: colorScheme.outlineVariant.withOpacity(0.5),
                  strokeWidth: 1,
                ),
              ),
              titlesData: FlTitlesData(
                show: true,
                topTitles:
                    const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                rightTitles:
                    const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                bottomTitles:
                    const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                leftTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 42,
                    getTitlesWidget: (value, meta) => Text(
                      value.toStringAsFixed(1),
                      style: TextStyle(
                          fontSize: 10, color: colorScheme.onSurfaceVariant),
                    ),
                  ),
                ),
              ),
              borderData: FlBorderData(
                show: true,
                border: Border(
                  bottom: BorderSide(color: colorScheme.outlineVariant),
                  left: BorderSide(color: colorScheme.outlineVariant),
                ),
              ),
              lineBarsData: [
                for (int i = 0; i < seriesNames.length; i++)
                  LineChartBarData(
                    spots: _plotSeries[seriesNames[i]]!
                        .map((d) => FlSpot(d.x.toDouble(), d.y))
                        .toList(growable: false),
                    isCurved: true,
                    curveSmoothness: 0.15,
                    preventCurveOverShooting: true,
                    color: _seriesColors[i % _seriesColors.length],
                    barWidth: 2.5,
                    dotData: const FlDotData(show: false),
                    belowBarData: seriesNames.length == 1
                        ? BarAreaData(
                            show: true,
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                _seriesColors[0].withOpacity(0.28),
                                _seriesColors[0].withOpacity(0.0),
                              ],
                            ),
                          )
                        : BarAreaData(show: false),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// Legend shown above the chart when more than one field is being plotted.
  Widget _buildLegend(List<String> seriesNames, ColorScheme colorScheme) {
    return Wrap(
      spacing: 12,
      runSpacing: 4,
      children: [
        for (int i = 0; i < seriesNames.length; i++)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: _seriesColors[i % _seriesColors.length],
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 4),
              Text(
                seriesNames[i],
                style:
                    TextStyle(fontSize: 11, color: colorScheme.onSurfaceVariant),
              ),
            ],
          ),
      ],
    );
  }

  Widget _buildInputRow() {
    final bool isConnected = _serialService.isConnected;
    return Row(
      children: [
        Expanded(
          child: TextField(
            controller: _sendTextController,
            enabled: isConnected,
            decoration: InputDecoration(
              hintText: isConnected
                  ? 'Type message to send (appends newline)...'
                  : 'Connect to a port to send data',
              prefixIcon: const Icon(Icons.keyboard_rounded, size: 20),
            ),
            onSubmitted: (_) => _sendData(),
          ),
        ),
        const SizedBox(width: 10),
        FilledButton.icon(
          icon: const Icon(Icons.send_rounded, size: 18),
          label: const Text('Send'),
          onPressed: isConnected ? _sendData : null,
        ),
      ],
    );
  }

  /// Debug helper: simulate fragmented serial input to test reassembly logic.
  void _simulateFragmentedInput() {
    final chunk1 = Uint8List.fromList('A'.codeUnits);
    final chunk2 = Uint8List.fromList('DC: 10\n'.codeUnits);

    _serialService.debugInjectChunk(chunk1);
    Future.delayed(const Duration(milliseconds: 20), () {
      _serialService.debugInjectChunk(chunk2);
    });
  }
}

/// Small colored dot indicating connection status.
class _StatusDot extends StatelessWidget {
  final bool connected;
  const _StatusDot({required this.connected});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 10,
      height: 10,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: connected ? Colors.green : Theme.of(context).colorScheme.outline,
        boxShadow: connected
            ? [
                BoxShadow(
                  color: Colors.green.withOpacity(0.5),
                  blurRadius: 6,
                  spreadRadius: 1,
                ),
              ]
            : null,
      ),
    );
  }
}

/// Data class for chart points
class ChartData {
  ChartData(this.x, this.y);
  final int x;
  final double y;
}
