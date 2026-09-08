import 'package:flutter/material.dart';
import 'package:flutter_libserialport/flutter_libserialport.dart';

class ConnectionPanel extends StatefulWidget {
  final VoidCallback onConnectPressed;

  const ConnectionPanel({super.key, required this.onConnectPressed});

  @override
  State<ConnectionPanel> createState() => _ConnectionPanelState();
}

class _ConnectionPanelState extends State<ConnectionPanel> {
  String? _selectedPort;
  final TextEditingController _baudController =
  TextEditingController(text: '9600');

  @override
  Widget build(BuildContext context) {
    final ports = SerialPort.availablePorts;

    return Padding(
      padding: const EdgeInsets.all(12.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('COM Port', style: TextStyle(fontWeight: FontWeight.bold)),
          DropdownButton<String>(
            value: _selectedPort,
            hint: const Text('Select Port'),
            items: ports
                .map((p) => DropdownMenuItem(value: p, child: Text(p)))
                .toList(),
            onChanged: (val) => setState(() => _selectedPort = val),
          ),
          const SizedBox(height: 16),
          const Text('Baud Rate', style: TextStyle(fontWeight: FontWeight.bold)),
          TextField(
            controller: _baudController,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              hintText: '9600',
            ),
          ),
          const SizedBox(height: 24),
          ElevatedButton(
            onPressed: widget.onConnectPressed,
            child: const Text('Connect / Disconnect'),
          ),
        ],
      ),


    );
  }
}
