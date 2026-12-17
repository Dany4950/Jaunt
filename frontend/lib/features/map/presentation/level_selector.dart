import 'package:flutter/material.dart';
import '../../../core/theme.dart';
import '../../routing/domain/levels.dart';

/// Floating level selector. Shows ONLY the levels it is given (derived from the route or area data).
/// Selecting a level fades paths on other levels; "All" shows everything.
class LevelSelector extends StatelessWidget {
  final List<double> levels;
  final double? selected;
  final ValueChanged<double?> onChanged;
  const LevelSelector({super.key, required this.levels, required this.selected, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    if (levels.length < 2) return const SizedBox.shrink(); // nothing to choose between
    final desc = levels.reversed.toList(); // highest level on top
    return Material(
      elevation: 4,
      borderRadius: BorderRadius.circular(20),
      color: Theme.of(context).colorScheme.surface,
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          _Chip(label: 'All', dot: null, on: selected == null, semantics: 'Show all levels', onTap: () => onChanged(null)),
          for (final l in desc)
            _Chip(
              label: levelChip(l),
              dot: JColors.forLevelKind(levelKindFor(level: l, levelSource: 'osm_tags')),
              on: selected == l,
              semantics: 'Show ${levelLabel(l)}',
              onTap: () => onChanged(l),
            ),
        ]),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  final String label, semantics;
  final Color? dot;
  final bool on;
  final VoidCallback onTap;
  const _Chip({required this.label, required this.dot, required this.on, required this.semantics, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = dot ?? JColors.ink;
    return Semantics(
      button: true,
      selected: on,
      label: semantics,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          width: 60,
          height: 46, // >= 44 touch target
          margin: const EdgeInsets.symmetric(vertical: 2),
          decoration: BoxDecoration(
            color: on ? c.withOpacity(.16) : Colors.transparent,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: on ? c : Colors.transparent, width: 2),
          ),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            if (dot != null) Container(width: 18, height: 4, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(2))),
            const SizedBox(height: 3),
            Text(label, style: TextStyle(fontSize: 13, fontWeight: on ? FontWeight.w800 : FontWeight.w600)),
          ]),
        ),
      ),
    );
  }
}
