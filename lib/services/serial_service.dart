import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter_libserialport/flutter_libserialport.dart';
import 'package:usb_serial/usb_serial.dart';

/// A data class to hold received serial data and its timestamp.
class SerialData {
  final String rawData;
  final double? parsedValue;
  final Map<String, double> parsedFields;
  final DateTime timestamp;

  SerialData({
    required this.rawData,
    this.parsedValue,
    this.parsedFields = const {},
    required this.timestamp,
  });
}

/// A service to manage serial port communication.
///
/// This class handles discovering, connecting to, and communicating with
/// serial ports. It uses [ChangeNotifier] to notify listeners about
/// connection state changes and a [Stream] to broadcast received data.
///
/// On desktop (Windows/Linux/macOS) this talks to the OS serial port
/// directly via [flutter_libserialport]. On Android, apps are sandboxed by
/// SELinux from reading `/dev/tty*` nodes directly, so this instead goes
/// through Android's USB Host API via [usb_serial], which handles the
/// system USB-permission prompt itself.
class SerialService with ChangeNotifier {
  final bool _isAndroid = Platform.isAndroid;

  // --- Desktop backend (flutter_libserialport) ---
  SerialPort? _serialPort;
  SerialPortReader? _serialReader;
  StreamSubscription<Uint8List>? _portSubscription;

  // --- Android backend (usb_serial / USB Host API) ---
  UsbPort? _usbPort;
  StreamSubscription<Uint8List>? _usbSubscription;
  final Map<String, UsbDevice> _androidDevicesByLabel = {};

  // Buffer used to accumulate incoming bytes until full lines are received.
  String _receiveBuffer = '';

  List<String> _availablePorts = [];
  bool _isConnected = false;
  String? _selectedPort;
  int _selectedBaudRate = 115200;

  // StreamController to broadcast received data.
  final StreamController<SerialData> _dataStreamController =
  StreamController.broadcast();

  // --- Public Getters ---

  /// Stream of [SerialData] received from the port.
  Stream<SerialData> get dataStream => _dataStreamController.stream;

  /// List of available serial port / USB device names.
  List<String> get availablePorts => _availablePorts;

  /// Whether the service is currently connected to a port.
  bool get isConnected => _isConnected;

  /// The currently selected port name.
  String? get selectedPort => _selectedPort;

  /// The currently selected baud rate.
  int get selectedBaudRate => _selectedBaudRate;

  // --- Public Methods ---

  /// Updates the selected port.
  void setPort(String? port) {
    _selectedPort = port;
    notifyListeners();
  }

  /// Updates the selected baud rate.
  void setBaudRate(int? rate) {
    if (rate != null) {
      _selectedBaudRate = rate;
      notifyListeners();
    }
  }

  /// Refreshes the list of available serial ports / USB devices.
  Future<void> refreshPorts() async {
    if (_isAndroid) {
      final devices = await UsbSerial.listDevices();
      _androidDevicesByLabel.clear();
      for (final device in devices) {
        _androidDevicesByLabel[_labelForAndroidDevice(device)] = device;
      }
      _availablePorts = _androidDevicesByLabel.keys.toList();
    } else {
      _availablePorts = SerialPort.availablePorts;
    }

    if (!_availablePorts.contains(_selectedPort)) {
      _selectedPort = null;
    }
    if (_availablePorts.isNotEmpty && _selectedPort == null) {
      _selectedPort = _availablePorts.first;
    }
    notifyListeners();
    debugPrint('Refreshed ports. Found ${_availablePorts.length} ports.');
  }

  String _labelForAndroidDevice(UsbDevice device) {
    final vid = device.vid?.toRadixString(16).padLeft(4, '0') ?? '????';
    final pid = device.pid?.toRadixString(16).padLeft(4, '0') ?? '????';
    final name = device.productName?.trim();
    return '${(name == null || name.isEmpty) ? "USB Serial" : name} ($vid:$pid)';
  }

  /// Toggles the serial port connection.
  /// Returns a message string indicating success or failure.
  Future<String> toggleConnection() async {
    if (_isConnected) {
      return _disconnectPort();
    } else {
      if (_selectedPort == null) {
        return 'No port selected!';
      }
      return _isAndroid ? _connectAndroidPort() : _connectPort();
    }
  }

  /// Sends string data to the connected serial port.
  void sendData(String text) {
    if (!_isConnected || text.isEmpty) return;
    try {
      // Append a newline character, common for serial communication
      final dataToSend = Uint8List.fromList(utf8.encode("$text\n"));
      if (_isAndroid) {
        _usbPort?.write(dataToSend);
      } else {
        _serialPort!.write(dataToSend);
      }
    } catch (e) {
      debugPrint('Failed to send data: $e');
      _dataStreamController.addError('Failed to send data: $e');
    }
  }

  @override
  void dispose() {
    _disconnectPort();
    _dataStreamController.close();
    super.dispose();
  }

  // --- Private Methods: Desktop backend ---

  Future<String> _connectPort() async {
    if (_selectedPort == null) return "No port selected";
    try {
      _serialPort = SerialPort(_selectedPort!);
      if (!_serialPort!.openReadWrite()) {
        final error = SerialPort.lastError?.message ?? "Unknown error";
        _serialPort?.dispose();
        _serialPort = null;
        return 'Failed to open port: $error';
      }

      final config = SerialPortConfig()
        ..baudRate = selectedBaudRate
        ..bits = 8
        ..stopBits = 1
        ..parity = 0
        ..setFlowControl(SerialPortFlowControl.none)
        // Explicitly assert DTR/RTS. Without this, libserialport leaves
        // these pins untouched on open (there is no OS default), so a
        // board that has never had a terminal attached since power-up
        // never sees the "terminal present" signal and stays silent
        // until something else (e.g. the Arduino Serial Monitor) opens
        // the port first and asserts DTR for us.
        ..dtr = SerialPortDtr.on
        ..rts = SerialPortRts.on;

      _serialPort!.config = config;

      // Give the board a moment to finish its DTR-triggered reset/boot
      // before we start reading, so we don't race the bootloader.
      await Future.delayed(const Duration(milliseconds: 300));

      _isConnected = true;
      notifyListeners();
      debugPrint('Connected to $_selectedPort at $_selectedBaudRate baud--');

      //Listen for incoming data using a SerialPortReader
      _serialReader = SerialPortReader(_serialPort!);
      // Cancel any previous subscription and subscribe the new reader stream.
      _portSubscription?.cancel();
      _portSubscription = _serialReader!.stream.listen(
        (Uint8List data) {
          // Forward raw chunk into the processor which will assemble
          // complete lines, parse numeric values and emit SerialData events.
          _onDataReceived(data);
        },
        onError: (error) {
          debugPrint('Serial read error: $error');
          _dataStreamController.addError(error);
        },
        onDone: () => debugPrint('Serial reader stream closed'),
        cancelOnError: false,
      );
      return "";
    } catch (e) {
      debugPrint('Failed to connect: $e');
      await _disconnectPort();
      return 'Failed to connect: $e';
    }
  }

  // --- Private Methods: Android backend ---

  Future<String> _connectAndroidPort() async {
    final device = _androidDevicesByLabel[_selectedPort];
    if (device == null) return 'Selected device not found. Try refreshing.';

    try {
      final port = await device.create();
      if (port == null) {
        return 'Failed to open port: no driver for this device';
      }
      if (!await port.open()) {
        return 'Failed to open port: permission denied or device busy';
      }

      await port.setDTR(true);
      await port.setRTS(true);
      await port.setPortParameters(
        _selectedBaudRate,
        UsbPort.DATABITS_8,
        UsbPort.STOPBITS_1,
        UsbPort.PARITY_NONE,
      );

      _usbPort = port;
      _isConnected = true;
      notifyListeners();
      debugPrint(
          'Connected to $_selectedPort at $_selectedBaudRate baud (USB)');

      _usbSubscription?.cancel();
      _usbSubscription = port.inputStream?.listen(
        (Uint8List data) {
          _onDataReceived(data);
        },
        onError: (error) {
          debugPrint('USB serial read error: $error');
          _dataStreamController.addError(error);
        },
        cancelOnError: false,
      );
      return "";
    } catch (e) {
      debugPrint('Failed to connect: $e');
      await _disconnectPort();
      return 'Failed to connect: $e';
    }
  }

  // --- Private Methods: Shared ---

  Future<String> _disconnectPort() async {
    // Emit any partial data left in the buffer before closing (avoid data loss)
    flushReceiveBuffer();

    if (_isAndroid) {
      await _usbSubscription?.cancel();
      _usbSubscription = null;
      await _usbPort?.close();
      _usbPort = null;
    } else {
      await _portSubscription?.cancel();
      _portSubscription = null;
      _serialReader?.close();
      _serialReader = null;
      _serialPort?.close();
      _serialPort?.dispose();
      _serialPort = null;
    }

    if (_isConnected) {
      _isConnected = false;
      notifyListeners();
      debugPrint('Disconnected from port.');
    }
    return 'Disconnected.';
  }

  /// Force-emit the current receive buffer as a single line (useful when a
  /// device disconnects or when messages don't end with newline). This will
  /// attempt to parse a numeric value from the buffer and push it to the
  /// data stream, then clear the buffer.
  void flushReceiveBuffer() {
    final String buf = _receiveBuffer.trim();
    if (buf.isEmpty) {
      _receiveBuffer = '';
      return;
    }

    final Map<String, double> fields = _parseFields(buf);

    _dataStreamController.add(SerialData(
      rawData: buf,
      parsedValue: fields.values.isNotEmpty ? fields.values.first : null,
      parsedFields: fields,
      timestamp: DateTime.now(),
    ));

    _receiveBuffer = '';
  }

  /// Parses a line of serial data into named numeric fields for plotting.
  ///
  /// Supports three line formats:
  /// - JSON objects, e.g. `{"temp": 30.1, "pressure": 100.0}` — each numeric
  ///   key becomes a named field.
  /// - Comma-separated values, e.g. `62759,30.10,100.00,IDLE` — each numeric
  ///   column becomes a field named `ch0`, `ch1`, ... (non-numeric columns,
  ///   like trailing status strings, are skipped for plotting).
  /// - A single free-form line with one embedded number, e.g. `DC: 10` — the
  ///   first number found becomes a field named `value`.
  Map<String, double> _parseFields(String line) {
    final String trimmed = line.trim();
    if (trimmed.isEmpty) return const {};

    if (trimmed.startsWith('{')) {
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is Map) {
          final Map<String, double> fields = {};
          decoded.forEach((key, value) {
            if (value is num) fields[key.toString()] = value.toDouble();
          });
          if (fields.isNotEmpty) return fields;
        }
      } catch (e) {
        // Not valid JSON; fall through to other formats.
      }
    }

    if (trimmed.contains(',')) {
      final parts = trimmed.split(',');
      final Map<String, double> fields = {};
      for (int i = 0; i < parts.length; i++) {
        if (i == 1) continue; // ch1 is a running counter/timestamp, not sensor data
        final double? value = double.tryParse(parts[i].trim());
        if (value != null) fields['ch$i'] = value;
      }
      if (fields.isNotEmpty) return fields;
    }

    final RegExp numRegExp = RegExp(r"[-+]?[0-9]*\.?[0-9]+");
    final Match? match = numRegExp.firstMatch(trimmed);
    if (match != null) {
      final double? value = double.tryParse(match.group(0)!);
      if (value != null) return {'value': value};
    }

    return const {};
  }

  /// Handles incoming data from the serial port
  void _onDataReceived(Uint8List data) {
    // Decode incoming chunk
    String chunk = utf8.decode(data, allowMalformed: true);

    // Append to the receive buffer
    _receiveBuffer += chunk;

    // Protect against unbounded buffer growth
    const int maxBufferSize = 8192;
    if (_receiveBuffer.length > maxBufferSize) {
      // Keep only the tail part of the buffer
      _receiveBuffer = _receiveBuffer.substring(_receiveBuffer.length - maxBufferSize);
    }

    // Split on any sequence of CR/LF characters. This produces all lines; the
    // last element may be a partial fragment if the buffer does not end with a newline.
    final parts = _receiveBuffer.split(RegExp(r'[\r\n]+'));
    final bool endsWithNewline = _receiveBuffer.endsWith('\n') || _receiveBuffer.endsWith('\r');

    final int completeLinesCount = endsWithNewline ? parts.length : (parts.length - 1);

    for (int i = 0; i < completeLinesCount; i++) {
      final String line = parts[i].trim();
      if (line.isEmpty) continue; // skip empty lines

      final Map<String, double> fields = _parseFields(line);

      _dataStreamController.add(SerialData(
        rawData: line,
        parsedValue: fields.values.isNotEmpty ? fields.values.first : null,
        parsedFields: fields,
        timestamp: DateTime.now(),
      ));
    }

    // Keep the last partial fragment (or empty string if buffer ended with newline)
    _receiveBuffer = endsWithNewline ? '' : parts.isNotEmpty ? parts.last : '';
  }

  /// Debug helper: inject a raw chunk as if it was received from the serial port.
  ///
  /// Call this from tests or from a debug UI to simulate fragmented incoming data.
  void debugInjectChunk(Uint8List chunk) {
    _onDataReceived(chunk);
  }
}
