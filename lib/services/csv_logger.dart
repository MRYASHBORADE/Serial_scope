import 'dart:io';
import 'package:csv/csv.dart';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';

/// A service to log data and save it to a CSV file.
class CsvLogger {
  final List<List<dynamic>> _csvData = [
    ['Timestamp', 'Data1', 'Data2', 'Data3', 'Data4', 'Data5', 'Data6', 'Data7', 'Data8', 'ParsedValue'] // CSV Header
  ];

  final DateFormat _timestampFormat =
  DateFormat('yyyy-MM-dd HH:mm:ss.SSS');

  /// Adds a new row of data to the internal log.
  void addData(DateTime timestamp, String rawData, double? parsedValue) {
    final cleanData = rawData.trim().replaceAll("\"", "");
    final separateValues = cleanData.split(',');
    
    _csvData.add([
      _timestampFormat.format(timestamp),
      ...separateValues,
      parsedValue ?? ''
    ]);
  }

  /// Clears all logged data, leaving only the header.
  void clearData() {
    _csvData.clear();
    _csvData.add(['Timestamp', 'Data1', 'Data2', 'Data3', 'Data4', 'Data5', 'Data6', 'Data7', 'Data8', 'ParsedValue']); // Re-add header
  }

  /// Saves the collected data to a CSV file.
  /// Returns a string message indicating the result (success or error).
  Future<String> saveCsvFile() async {
    try {
      // 1. Get Directory
      //
      // On Android we write to a visible "serial_scope" folder at the
      // root of Internal Storage rather than the app's hidden sandbox
      // folder, so files show up in any file manager. That requires the
      // "All files access" special permission (MANAGE_EXTERNAL_STORAGE) —
      // the regular WRITE_EXTERNAL_STORAGE permission is capped by
      // maxSdkVersion in the manifest and can't be granted on Android 13+.
      Directory directory;
      if (Platform.isAndroid) {
        if (!await Permission.manageExternalStorage.isGranted) {
          final status = await Permission.manageExternalStorage.request();
          if (!status.isGranted) {
            return 'Enable "All files access" for Serial Scope in '
                'Settings > Apps, then try Save again.';
          }
        }
        directory = Directory('/storage/emulated/0/serial_scope');
        if (!await directory.exists()) {
          await directory.create(recursive: true);
        }
      } else {
        // iOS, Linux, macOS, Windows: use a dedicated "serial_scope"
        // subfolder under Documents instead of dropping files loose at
        // the Documents root.
        final docs = await getApplicationDocumentsDirectory();
        directory = Directory('${docs.path}/serial_scope');
        if (!await directory.exists()) {
          await directory.create(recursive: true);
        }
      }

      // 2. Create File
      final String fileName =
          'SerialData_${DateFormat('yyyyMMdd_HHmmss').format(DateTime.now())}.csv';
      final String filePath = '${directory.path}/$fileName';
      final File file = File(filePath);

      // 3. Convert Data to CSV
      String csvString = const ListToCsvConverter().convert(_csvData);

      // 4. Write to File
      await file.writeAsString(csvString);

      debugPrint('Data saved successfully to $filePath');
      return 'Data saved successfully to $filePath';
    } catch (e) {
      debugPrint('Failed to save CSV file: $e');
      return 'Failed to save CSV file: $e';
    }
  }
}