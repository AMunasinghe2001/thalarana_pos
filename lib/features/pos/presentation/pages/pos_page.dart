import 'package:flutter/material.dart';

/// Starting point for the tablet order-entry experience.
class PosPage extends StatelessWidget {
  const PosPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Thalarana POS'),
      actions: [
        IconButton(
          onPressed: () {},
          icon: const Icon(Icons.print_outlined),
          tooltip: 'Printer',
        ),
      ],
    ),
    body: const Center(
      child: Text(
        'Rice & Koththu POS',
        style: TextStyle(fontSize: 28, fontWeight: FontWeight.w600),
      ),
    ),
  );
}
