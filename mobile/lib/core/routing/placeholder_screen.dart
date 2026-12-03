import 'package:material_ui/material_ui.dart';

import '../widgets/states.dart';

/// Temporary tab body used while a feature is being built.
class PlaceholderScreen extends StatelessWidget {
  const PlaceholderScreen({super.key, required this.title});
  final String title;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: const EmptyState(icon: Icons.construction_rounded, title: 'Coming up next'),
    );
  }
}
