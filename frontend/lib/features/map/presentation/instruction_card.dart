import 'package:flutter/material.dart';
import '../../../core/theme.dart';
import '../../routing/domain/models.dart';
import '../../routing/domain/nav_action.dart';
import 'action_icon.dart';
import 'transition_sheet.dart';

/// Prominent live instruction. Icon, title and text all change with the next action; the icon shape is never the only cue.
class InstructionCard extends StatelessWidget {
  final Instruction instruction;
  final NavAction action;
  final double? distanceM;
  const InstructionCard({super.key, required this.instruction, required this.action, this.distanceM});

  @override
  Widget build(BuildContext context) {
    final c = actionColor(action.kind);
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 280),
      transitionBuilder: (child, a) => FadeTransition(opacity: a, child: SlideTransition(position: Tween(begin: const Offset(0, -.15), end: Offset.zero).animate(a), child: child)),
      child: Semantics(
        key: ValueKey('${action.kind}|${instruction.text}'),
        liveRegion: true,
        label: '${action.title}. ${instruction.text}',
        child: Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                width: 68,
                height: 68,
                decoration: BoxDecoration(color: c.withOpacity(.14), borderRadius: BorderRadius.circular(18), border: Border.all(color: c, width: 2)),
                child: Center(child: ActionIcon(action.kind, size: 42, unverified: action.unverified)),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(action.title, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900, letterSpacing: 1.5, color: c)),
                  const SizedBox(height: 3),
                  Text(instruction.text, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, height: 1.2)),
                  if (instruction.subText != null) Padding(padding: const EdgeInsets.only(top: 3), child: Text(instruction.subText!, style: Theme.of(context).textTheme.bodyMedium)),
                  if (action.unverified)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(Icons.warning_amber_rounded, size: 16, color: JColors.warn),
                        const SizedBox(width: 4),
                        Text('Not fully verified in OSM data', style: Theme.of(context).textTheme.labelMedium?.copyWith(color: JColors.warn, fontWeight: FontWeight.w700)),
                      ]),
                    ),
                ]),
              ),
              if (distanceM != null && distanceM! > 0)
                Padding(padding: const EdgeInsets.only(left: 8), child: Text('${distanceM!.round()} m', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Heads-up for the next vertical transition, shown before the user reaches it.
class UpcomingTransitionBanner extends StatelessWidget {
  final Transition transition;
  final double distanceM;
  const UpcomingTransitionBanner({super.key, required this.transition, required this.distanceM});

  @override
  Widget build(BuildContext context) {
    final a = actionForTransition(transition);
    final noun = switch (transition.kind) { 'steps' => 'Stairs', 'elevator' => 'Elevator', 'ramp' => 'Ramp', _ => 'Level change' };
    final dir = (transition.kind != 'elevator' && transition.direction != null) ? ' ${transition.direction}' : '';
    return Material(
      color: actionColor(a.kind).withOpacity(.12),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => showTransitionSheet(context, transition),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(children: [
            ActionIcon(a.kind, size: 26, unverified: a.unverified),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('$noun$dir in ${distanceM.round()} m', style: const TextStyle(fontWeight: FontWeight.w800)),
                Text(levelsSummary(transition), style: Theme.of(context).textTheme.bodySmall),
              ]),
            ),
            const Icon(Icons.chevron_right),
          ]),
        ),
      ),
    );
  }
}
