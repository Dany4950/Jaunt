import 'package:flutter/material.dart';
import '../../../core/theme.dart';
import '../../routing/domain/models.dart';
import '../../routing/domain/nav_action.dart';
import 'action_icon.dart';

void showTransitionSheet(BuildContext context, Transition t) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * .8),
      child: TransitionCard(t),
    ),
  );
}

/// Every value shown here comes from the API response; absent values are stated as such.
class TransitionCard extends StatelessWidget {
  final Transition t;
  const TransitionCard(this.t, {super.key});

  @override
  Widget build(BuildContext context) {
    final action = actionForTransition(t);
    final tt = Theme.of(context).textTheme;
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
      children: [
        Row(children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(color: actionColor(action.kind).withOpacity(.14), borderRadius: BorderRadius.circular(16)),
            child: Center(child: ActionIcon(t.kind == 'steps' ? NavActionKind.stairsUp : action.kind, size: 34, color: JColors.forTransition(t.kind))),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(kindTitle(t.kind), style: tt.labelLarge?.copyWith(letterSpacing: 1.4, fontWeight: FontWeight.w800, color: JColors.forTransition(t.kind))),
              if (t.flights != null && t.flights! > 1) Text('${t.flights} connected flights', style: tt.bodySmall),
            ]),
          ),
        ]),
        const SizedBox(height: 16),
        Text(levelsSummary(t), style: tt.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 12),
        if (t.kind != 'elevator') _row(context, 'Direction', directionLabel(t.direction)),
        if (t.kind == 'steps') _row(context, 'Steps', t.stepCount?.toString() ?? 'Not stated in OSM'),
        _row(context, 'Status', statusLabel(t.status), color: _statusColor(t.status), icon: _statusIcon(t.status)),
        Padding(padding: const EdgeInsets.only(top: 6, bottom: 4), child: Text(statusExplanation(t.status), style: tt.bodySmall)),
        if (t.notes.isNotEmpty)
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('Data notes'),
            children: [
              for (final n in t.notes)
                ListTile(dense: true, contentPadding: EdgeInsets.zero, title: Text(n.message), subtitle: Text(n.code, style: tt.labelSmall)),
            ],
          ),
      ],
    );
  }

  Widget _row(BuildContext context, String k, String v, {Color? color, IconData? icon}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(children: [
          SizedBox(width: 96, child: Text(k, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Theme.of(context).hintColor))),
          if (icon != null) ...[Icon(icon, size: 18, color: color), const SizedBox(width: 6)],
          Expanded(child: Text(v, style: TextStyle(fontWeight: FontWeight.w700, color: color))),
        ]),
      );

  Color _statusColor(VerificationStatus s) => switch (s) {
        VerificationStatus.verified => JColors.elevated,
        VerificationStatus.incompleteMetadata => JColors.stairs,
        VerificationStatus.conflictingMetadata => JColors.warn,
      };

  IconData _statusIcon(VerificationStatus s) => switch (s) {
        VerificationStatus.verified => Icons.check_circle,
        VerificationStatus.incompleteMetadata => Icons.info,
        VerificationStatus.conflictingMetadata => Icons.warning_amber_rounded,
      };
}
