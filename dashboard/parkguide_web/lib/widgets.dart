import 'package:material_ui/material_ui.dart';

/// Card with a title, used to frame every block on both pages.
class SectionCard extends StatelessWidget {
  final String title;
  final Widget child;
  final Widget? trailing;
  const SectionCard({super.key, required this.title, required this.child, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.all(8),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
            if (trailing != null) trailing!,
          ]),
          const SizedBox(height: 12),
          child,
        ]),
      ),
    );
  }
}

/// Big number + label.
class KpiCard extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color? color;
  const KpiCard({super.key, required this.label, required this.value, required this.icon, this.color});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 180,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, color: color ?? Theme.of(context).colorScheme.primary),
            const SizedBox(height: 8),
            Text(value, style: Theme.of(context).textTheme.headlineSmall),
            Text(label, style: Theme.of(context).textTheme.bodySmall),
          ]),
        ),
      ),
    );
  }
}

/// One parking bay on the live map: green = free, red = occupied.
class BayTile extends StatelessWidget {
  final String name;
  final bool occupied;
  const BayTile({super.key, required this.name, required this.occupied});

  @override
  Widget build(BuildContext context) {
    final c = occupied ? Colors.red : Colors.green;
    return Container(
      width: 110,
      height: 150,
      margin: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.12),
        border: Border.all(color: c, width: 2),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Icon(occupied ? Icons.directions_car : Icons.check_circle_outline, color: c, size: 40),
        const SizedBox(height: 8),
        Text(name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
        Text(occupied ? 'Occupied' : 'Free', style: TextStyle(color: c)),
      ]),
    );
  }
}

Color alertColor(String level) {
  switch (level) {
    case 'critical':
      return Colors.red;
    case 'warning':
      return Colors.orange;
    default:
      return Colors.blue;
  }
}
