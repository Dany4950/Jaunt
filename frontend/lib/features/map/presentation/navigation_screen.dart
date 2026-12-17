import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import '../../../core/theme.dart';
import '../../routing/data/routing_api.dart';
import '../../routing/domain/levels.dart';
import '../../routing/domain/models.dart';
import '../../routing/domain/nav_action.dart';
import '../../routing/domain/route_geometry.dart';
import 'action_icon.dart';
import 'instruction_card.dart';
import 'level_profile.dart';
import 'level_selector.dart';
import 'route_layers.dart';
import 'transition_sheet.dart';

/// Live navigation over a backend-computed route. Progress, current level and "next transition" all come from POST /navigate/progress.
/// GPS cannot observe climbing stairs, so level changes need position evidence or the user's confirmation.
class NavigationScreen extends StatefulWidget {
  final JauntRoute route;
  final RoutingApi api;
  final List<Transition> verticals;
  const NavigationScreen({super.key, required this.route, required this.api, this.verticals = const []});
  @override
  State<NavigationScreen> createState() => _NavigationScreenState();
}

class _NavigationScreenState extends State<NavigationScreen> {
  final map = MapController();
  StreamSubscription<Position>? sub;
  Timer? flashTimer;
  NavProgress? p;
  LatLng? me, lastPos;
  String? gpsError;
  ApiError? apiError;
  final confirmed = <int>[];
  bool previewing = false, expanded = false, showVert = true;
  double previewFrac = 0;
  double? viewLevel;
  String? flash; // brief "Level reached" notice

  JauntRoute get r => widget.route;

  @override
  void initState() {
    super.initState();
    _startGps();
  }

  Future<void> _startGps() async {
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      final ok = perm != LocationPermission.denied && perm != LocationPermission.deniedForever && await Geolocator.isLocationServiceEnabled();
      if (!ok) throw 'denied';
      sub = Geolocator.getPositionStream(locationSettings: const LocationSettings(accuracy: LocationAccuracy.best, distanceFilter: 3)).listen((pos) {
        if (previewing) return;
        me = LatLng(pos.latitude, pos.longitude);
        map.move(me!, map.camera.zoom);
        _update(me!, pos.heading >= 0 ? pos.heading : null);
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          gpsError = 'Location unavailable. You can still preview the route below.';
          previewing = true; // clearly labelled preview; never presented as live GPS
        });
        _update(r.geometry.first, null);
      }
    }
  }

  Future<void> _update(LatLng pos, double? heading) async {
    lastPos = pos;
    try {
      final prevLevel = p?.level;
      final prog = await widget.api.progress(r.id, pos, heading, confirmed);
      if (!mounted) return;
      setState(() {
        p = prog;
        apiError = null;
      });
      if (prevLevel != null && prog.level != null && prog.level != prevLevel && prog.levelConfidence != 'route_start') {
        flashTimer?.cancel();
        setState(() => flash = 'Level reached: ${levelLabel(prog.level)}');
        flashTimer = Timer(const Duration(seconds: 4), () {
          if (mounted) setState(() => flash = null);
        });
      }
    } on ApiError catch (e) {
      if (mounted) setState(() => apiError = e);
    }
  }

  @override
  void dispose() {
    sub?.cancel();
    flashTimer?.cancel();
    super.dispose();
  }

  String _confidence(String c) => switch (c) {
        'user_confirmed' => 'Confirmed by you',
        'gps_proximity' => 'Inferred from your position',
        'route_start' => 'Assumed at route start',
        _ => '',
      };

  @override
  Widget build(BuildContext context) {
    final instr = p?.instruction ?? r.instructions.first;
    final seg = r.segmentAt(p?.segmentIndex ?? instr.segmentIndex);
    final action = actionForInstruction(instr, segment: seg);
    final nt = p?.nextTransition, ntd = p?.nextTransitionDistance;
    final upcoming = nt != null && ntd != null && ntd <= 150 && instr.transition == null;
    final pending = p?.needsConfirmation;
    final here = previewing ? pointAtFraction(r.geometry, previewFrac) : me;

    return Scaffold(
      body: Stack(children: [
        FlutterMap(
          mapController: map,
          options: MapOptions(initialCenter: r.geometry.first, initialZoom: 18),
          children: [
            TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', userAgentPackageName: 'app.jaunt.nav'),
            PolylineLayer(polylines: routePolylines(r, selected: true, viewLevel: viewLevel)),
            if (showVert) MarkerLayer(markers: transitionMarkers(widget.verticals, viewLevel: viewLevel, dim: true, onTap: (t) => showTransitionSheet(context, t))),
            MarkerLayer(markers: transitionMarkers(r.transitions, onTap: (t) => showTransitionSheet(context, t))),
            MarkerLayer(markers: [
              Marker(point: r.geometry.last, width: 36, height: 36, child: const Icon(Icons.flag, color: Colors.redAccent, size: 32)),
              if (here != null) Marker(point: here, width: 28, height: 28, child: Icon(previewing ? Icons.visibility : Icons.my_location, color: JColors.ground)),
            ]),
          ],
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(children: [
              Row(children: [
                IconButton.filledTonal(icon: const Icon(Icons.arrow_back), tooltip: 'Back', onPressed: () => Navigator.pop(context)),
                const Spacer(),
                FilterChip(label: const Text('Stairs'), avatar: const Icon(Icons.stairs, size: 16), selected: showVert, onSelected: (v) => setState(() => showVert = v)),
                const SizedBox(width: 6),
                FilterChip(label: const Text('Preview'), selected: previewing, onSelected: (v) => setState(() => previewing = v)),
              ]),
              const SizedBox(height: 6),
              InstructionCard(instruction: instr, action: action, distanceM: p?.toNextAction),
              if (upcoming) Padding(padding: const EdgeInsets.only(top: 6), child: UpcomingTransitionBanner(transition: nt, distanceM: ntd)),
              if (flash != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Material(
                    color: JColors.elevated,
                    borderRadius: BorderRadius.circular(14),
                    child: Padding(padding: const EdgeInsets.all(10), child: Row(mainAxisSize: MainAxisSize.min, children: [const ActionIcon(NavActionKind.levelReached, size: 22, color: Colors.white), const SizedBox(width: 8), Text(flash!, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800))])),
                  ),
                ),
              if (gpsError != null) _notice(Icons.location_off, gpsError!),
              if (apiError != null) _notice(Icons.cloud_off, friendlyError(apiError!.code, apiError!.message)),
              if (p?.status == 'off_route') _notice(Icons.alt_route, 'You are off the route (${p!.distanceFromRoute?.round() ?? '?'} m). Go back and request a new route from your position.'),
            ]),
          ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: Padding(padding: const EdgeInsets.only(right: 8), child: LevelSelector(levels: r.levels, selected: viewLevel, onChanged: (v) => setState(() => viewLevel = v))),
        ),
        Align(
          alignment: Alignment.bottomCenter,
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    if (pending != null) _confirmButton(pending),
                    if (previewing) _previewSlider(),
                    Row(children: [
                      Chip(avatar: const Icon(Icons.layers, size: 16), label: Text(p?.levelLabel.isNotEmpty == true ? p!.levelLabel : levelLabel(r.segments.first.startLevel))),
                      const SizedBox(width: 8),
                      Expanded(child: Text(p == null ? '' : _confidence(p!.levelConfidence), style: Theme.of(context).textTheme.labelSmall)),
                      Text('${(p?.remaining ?? r.distance).round()} m left', style: const TextStyle(fontWeight: FontWeight.w800)),
                    ]),
                    RouteLevelProfile(route: r, progressMeters: p == null ? null : p!.progress * r.distance),
                    InkWell(
                      onTap: () => setState(() => expanded = !expanded),
                      child: Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Row(children: [Text(expanded ? 'Hide route details' : 'Route details'), const Spacer(), Icon(expanded ? Icons.expand_more : Icons.expand_less)])),
                    ),
                    if (expanded) _details(context),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ]),
    );
  }

  Widget _notice(IconData i, String t) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Material(borderRadius: BorderRadius.circular(14), color: Theme.of(context).colorScheme.surface, child: ListTile(dense: true, leading: Icon(i), title: Text(t))),
      );

  Widget _confirmButton(int idx) {
    final t = r.segmentAt(idx)?.transition;
    final label = (t != null && t.levelsKnown) ? "I've reached ${levelLabel(t.toLevel)}" : "I've finished the ${t?.kind == 'elevator' ? 'elevator' : 'stairs'}";
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          icon: const Icon(Icons.check),
          label: Text(label),
          onPressed: () {
            confirmed.add(idx);
            if (lastPos != null) _update(lastPos!, null);
          },
        ),
      ),
    );
  }

  Widget _previewSlider() => Column(children: [
        Row(children: [
          const Icon(Icons.visibility, size: 16),
          const SizedBox(width: 6),
          Expanded(child: Text('Route preview: not your location', style: Theme.of(context).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w700))),
        ]),
        Slider(
          value: previewFrac,
          onChanged: (v) => setState(() => previewFrac = v),
          onChangeEnd: (v) {
            final pt = pointAtFraction(r.geometry, v);
            map.move(pt, map.camera.zoom);
            _update(pt, null);
          },
        ),
      ]);

  Widget _details(BuildContext context) => ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * .3),
        child: ListView(shrinkWrap: true, children: [
          for (final i in r.instructions)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              selected: i.segmentIndex == p?.segmentIndex,
              leading: ActionIcon(actionForInstruction(i, segment: r.segmentAt(i.segmentIndex)).kind, size: 24, unverified: actionForInstruction(i, segment: r.segmentAt(i.segmentIndex)).unverified),
              title: Text(i.text),
            ),
          for (final w in r.warnings) ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: const Icon(Icons.info_outline, size: 18), title: Text(w.message)),
        ]),
      );
}
