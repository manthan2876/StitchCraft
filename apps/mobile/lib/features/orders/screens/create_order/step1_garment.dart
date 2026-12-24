import 'package:flutter/material.dart';
import 'package:stitchcraft/core/widgets/neo_card.dart';
import 'package:stitchcraft/core/widgets/wizard_progress.dart';

class GarmentSelectionScreen extends StatefulWidget {
  const GarmentSelectionScreen({super.key});

  @override
  State<GarmentSelectionScreen> createState() => _GarmentSelectionScreenState();
}

class _GarmentSelectionScreenState extends State<GarmentSelectionScreen> {
  String _category = 'Men';

  static const List<String> _menGarments = ['Shirt', 'Pant', 'Safari', 'Kurta'];
  static const List<String> _womenGarments = [
    'Blouse',
    'Kurti',
    'Salwar',
    'Lehenga',
  ];
  static const List<String> _kidsGarments = [
    'School Uniform',
    'Baba Suit',
    'Frock',
  ];

  List<String> get _garments => switch (_category) {
    'Women' => _womenGarments,
    'Kids' => _kidsGarments,
    _ => _menGarments,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        title: const Text('New order · 2 of 5 · Garment'),
        bottom: const WizardProgress(currentStep: 2),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'Men', label: Text('Men')),
                ButtonSegment(value: 'Women', label: Text('Women')),
                ButtonSegment(value: 'Kids', label: Text('Kids')),
              ],
              selected: {_category},
              onSelectionChanged: (values) {
                setState(() => _category = values.first);
              },
            ),
          ),
          Expanded(child: _buildGarmentGrid(_garments)),
        ],
      ),
    );
  }

  Widget _buildGarmentGrid(List<String> items) {
    final theme = Theme.of(context);
    return GridView.builder(
      padding: const EdgeInsets.all(16),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        childAspectRatio: 0.8,
        crossAxisSpacing: 16,
        mainAxisSpacing: 16,
      ),
      itemCount: items.length,
      itemBuilder: (context, index) {
        return NeoCard(
          onTap: () {
            final arguments = ModalRoute.of(context)?.settings.arguments;
            final wizardData = arguments is Map<String, dynamic>
                ? Map<String, dynamic>.from(arguments)
                : <String, dynamic>{};
            wizardData['garmentType'] = items[index];
            Navigator.pushNamed(
              context,
              '/create_order_step3',
              arguments: wizardData,
            );
          },
          padding: EdgeInsets.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.grey[200],
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(12),
                    ),
                  ),
                  child: Center(
                    child: Icon(Icons.image, size: 50, color: Colors.grey[400]),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(12.0),
                child: Text(
                  items[index],
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
