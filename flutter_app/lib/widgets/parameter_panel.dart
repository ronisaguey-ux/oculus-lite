import 'package:flutter/material.dart';

/// Read-only view of the 50 hand-tuned parameters served by the lite paper API.
/// There is no control that changes a value: tuning is done by editing
/// `config/params.yaml` and restarting the paper API.
class ParameterPanel extends StatelessWidget {
  const ParameterPanel({super.key, required this.parameters});

  final List<Map<String, dynamic>> parameters;

  @override
  Widget build(BuildContext context) {
    if (parameters.isEmpty) {
      return const Center(child: Text('No parameters available'));
    }
    final categories = <String, List<Map<String, dynamic>>>{};
    for (final row in parameters) {
      final category = (row['category'] ?? 'other').toString();
      categories.putIfAbsent(category, () => <Map<String, dynamic>>[]).add(row);
    }
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Padding(
          padding: EdgeInsets.only(bottom: 12),
          child: Text(
            'Hand-tuned only — no evolution or automatic optimisation.',
            style: TextStyle(fontStyle: FontStyle.italic),
          ),
        ),
        for (final entry in categories.entries) ...[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              entry.key.toUpperCase(),
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          for (final row in entry.value)
            ListTile(
              dense: true,
              title: Text((row['name'] ?? '').toString()),
              trailing: Text((row['value'] ?? '').toString()),
            ),
        ],
      ],
    );
  }
}
