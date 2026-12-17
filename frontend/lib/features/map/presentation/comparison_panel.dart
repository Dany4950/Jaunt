import 'package:flutter/material.dart';
import '../../../core/theme.dart';
import '../../routing/domain/models.dart';
import '../../routing/domain/nav_action.dart';
import '../../routing/domain/profile_layout.dart';
import 'action_icon.dart';

/// Shortest (standard 2D) vs elevation-aware, side by side. Every number is an API value. A failed mode shows ITS OWN error:
/// nothing is silently substituted.
class ComparisonPanel extends StatelessWidget {
  final CompareResult result;
  final bool stepFree;
  final String selected; // standard_2d | elevation_aware
  final ValueChanged<String> onSelect;
  const ComparisonPanel({super.key, required this.result, required this.stepFree, required this.selected, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    final s = result.standard, a = result.aware;
    final tt = Theme.of(context).textTheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: _RouteCard(title: 'Shortest route', subtitle: 'Standard 2D', route: s, error: result.standardError, on: selected == 'standard_2d', onTap: s == null ? null : () => onSelect('standard_2d'))),
        const SizedBox(width: 8),
        Expanded(
            child: _RouteCard(
                title: stepFree ? 'Step-free route' : 'Elevation-aware route',
                subtitle: stepFree ? 'Avoids stairs' : 'Weighs stairs, ramps, elevators',
                route: a,
                error: result.awareError,
                on: selected == 'elevation_aware',
                onTap: a == null ? null : () => onSelect('elevation_aware'))),
      ]),
      if (s != null && a != null) ..._difference(context, RouteComparison.of(s, a), tt, stepFree ? 'Step-free route' : 'Elevation-aware route'),
      for (final e in result.explanation) Padding(padding: const EdgeInsets.only(top: 6), child: Text(e, style: tt.bodySmall)),
    ]);
  }

  List<Widget> _difference(BuildContext context, RouteComparison c, TextTheme tt, String awareName) {
    String signed(double v, String unit) => '${v >= 0 ? '+' : '−'}${v.abs().round()} $unit';
    final mins = (c.durationDifferenceS / 60).round();
    return [
      const SizedBox(height: 10),
      Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: Theme.of(context).colorScheme.surfaceContainerHighest.withOpacity(.5), borderRadius: BorderRadius.circular(12)),
        child: Row(children: [
          const Icon(Icons.compare_arrows, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              c.distanceDifferenceM.abs() < 0.5
                  ? 'Same distance. Both modes chose equivalent routes.'
                  : '$awareName vs shortest route: ${signed(c.distanceDifferenceM, 'm')}${mins == 0 ? '' : ', ${mins >= 0 ? '+' : '−'}${mins.abs()} min'}. The shortest route is not necessarily step-free.',
              style: tt.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
        ]),
      ),
    ];
  }
}

class _RouteCard extends StatelessWidget {
  final String title, subtitle;
  final JauntRoute? route;
  final ApiError? error;
  final bool on;
  final VoidCallback? onTap;
  const _RouteCard({required this.title, required this.subtitle, required this.route, required this.error, required this.on, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final r = route;
    return Semantics(
      button: onTap != null,
      selected: on,
      label: '$title${r != null ? ', ${r.distance.round()} metres' : ', unavailable'}',
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: on ? JColors.ink : Theme.of(context).dividerColor, width: on ? 2.5 : 1),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [Expanded(child: Text(title, style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w800))), if (on) const Icon(Icons.check_circle, size: 18)]),
            Text(subtitle, style: tt.labelSmall),
            const SizedBox(height: 8),
            if (r == null && error != null) ...[
              Row(children: [
                const Icon(Icons.block, size: 18, color: JColors.warn),
                const SizedBox(width: 6),
                Expanded(child: Text(friendlyError(error!.code, error!.message), style: tt.bodySmall?.copyWith(fontWeight: FontWeight.w600))),
              ]),
              Theme(
                data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  dense: true,
                  title: Text('Details', style: tt.labelSmall),
                  children: [Align(alignment: Alignment.centerLeft, child: Text('${error!.code}: ${error!.message}', style: tt.labelSmall))],
                ),
              ),
            ] else if (r != null) ...[
              Text('${r.distance.round()} m', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
              Text('${(r.durationS / 60).ceil()} min walk', style: tt.bodySmall),
              const SizedBox(height: 8),
              if (r.transitions.isEmpty) Text('No stairs, ramps or elevators', style: tt.bodySmall?.copyWith(fontWeight: FontWeight.w600)),
              for (final t in r.transitions) _TransitionRow(t),
            ],
          ]),
        ),
      ),
    );
  }
}

class _TransitionRow extends StatelessWidget {
  final Transition t;
  const _TransitionRow(this.t);

  @override
  Widget build(BuildContext context) {
    final a = actionForTransition(t);
    final label = switch (t.kind) {
      'steps' => (t.flights != null && t.flights! > 1 ? 'Stairs · ${t.flights} flights' : 'Stairs') + (t.direction != null ? ' ${t.direction}' : ''),
      'elevator' => 'Elevator',
      'ramp' => 'Ramp',
      _ => 'Level change',
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(children: [
        ActionIcon(a.kind, size: 22, unverified: a.unverified),
        const SizedBox(width: 8),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
            Text('${levelsSummary(t)}${t.status == VerificationStatus.verified ? '' : ' · ${statusLabel(t.status).toLowerCase()}'}', style: Theme.of(context).textTheme.labelSmall),
          ]),
        ),
      ]),
    );
  }
}
