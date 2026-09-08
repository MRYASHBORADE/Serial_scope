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
    // 1. Request Permission
    if (Platform.isAndroid || Platform.isIOS) {
      var status = await Permission.storage.request();
      if (status.isDenied) {
        return 'Storage permission denied.';
      }
    }

    try {
      // 2. Get Directory
      Directory? directory;
      if (Platform.isAndroid) {
        directory = await getExternalStorageDirectory();
      } else {
        // iOS, Linux, macOS, Windows
        directory = await getApplicationDocumentsDirectory();
      }

      if (directory == null) {
        return 'Could not find a directory to save the file.';
      }

      // 3. Create File
      final String fileName =
          'SerialData_${DateFormat('yyyyMMdd_HHmmss').format(DateTime.now())}.csv';
      final String filePath = '${directory.path}/$fileName';
      final File file = File(filePath);

      // 4. Convert Data to CSV
      String csvString = const ListToCsvConverter().convert(_csvData);

      // 5. Write to File
      await file.writeAsString(csvString);

      debugPrint('Data saved successfully to $filePath');
      return 'Data saved successfully to $filePath';
    } catch (e) {
      debugPrint('Failed to save CSV file: $e');
      return 'Failed to save CSV file: $e';
    }
  }
}