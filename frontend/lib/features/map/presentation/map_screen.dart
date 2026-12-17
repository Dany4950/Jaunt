import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../../../core/jaunt_logo.dart';
import '../../../core/theme.dart';
import '../../routing/data/routing_api.dart';
import '../../routing/domain/levels.dart';
import '../../routing/domain/models.dart';
import '../../routing/domain/nav_action.dart';
import 'action_icon.dart';
import 'comparison_panel.dart';
import 'level_profile.dart';
import 'level_selector.dart';
import 'navigation_screen.dart';
import 'route_layers.dart';
import 'transition_sheet.dart';

class MapScreen extends StatefulWidget {
  const MapScreen({super.key});
  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  final api = RoutingApi();
  final map = MapController();

  List<AreaInfo> areas = [];
  AreaInfo? area;
  String? dataStatus;
  List<GraphEdge> network = [];
  List<Transition> verticals = [];
  bool showNet = false, showVert = true;
  double? viewLevel; // level currently emphasised on the map (null = all)

  LatLng? o, d;
  double? oLevel, dLevel; // intended level of each point; sent to the API as origin_level / destination_level
  bool pickingOrigin = true;

  String mode = 'compare'; // standard_2d | elevation_aware | compare
  bool stepFree = false, loading = false;
  JauntRoute? standard, aware;
  ApiError? stdErr, awareErr, topErr;
  List<String> explanation = [];
  String selected = 'elevation_aware';

  JauntRoute? get _sel => selected == 'standard_2d' ? standard : aware;
  bool get _hasResult => standard != null || aware != null || stdErr != null || awareErr != null;

  /// Levels offered by the selector: those on the current route(s) if any, otherwise those present in the loaded area.
  List<double> get _selectorLevels {
    final s = <double>{...?standard?.levels, ...?aware?.levels};
    if (s.isNotEmpty) return (s.toList()..sort());
    return area?.levels ?? const [];
  }

  @override
  void initState() {
    super.initState();
    _boot();
  }

  Future<void> _boot() async {
    try {
      final h = await api.health();
      final a = await api.areas();
      if (!mounted) return;
      setState(() {
        dataStatus = h['data_status'] as String?;
        areas = a;
        topErr = null;
      });
      if (a.isNotEmpty) _openArea(a.first);
    } on ApiError catch (e) {
      if (mounted) setState(() => topErr = e);
    }
  }

  void _openArea(AreaInfo a) {
    setState(() {
      area = a;
      viewLevel = null;
      network = [];
      verticals = [];
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => map.move(a.center, 16));
    api.graph(a.id).then((n) {
      if (mounted) setState(() => network = n);
    }).catchError((_) {});
    api.transitions(a.id).then((v) {
      if (mounted) setState(() => verticals = v);
    }).catchError((_) {});
  }

  void _tap(LatLng p) {
    setState(() {
      if (pickingOrigin) {
        o = p;
        oLevel = viewLevel; // the level shown on the selector is the level the user means
        pickingOrigin = false;
      } else {
        d = p;
        dLevel = viewLevel;
      }
      standard = aware = null;
      stdErr = awareErr = topErr = null;
      explanation = [];
    });
  }

  Future<void> _go() async {
    final from = o, to = d;
    if (from == null || to == null) return;
    setState(() {
      loading = true;
      topErr = null;
      standard = aware = null;
      stdErr = awareErr = null;
      explanation = [];
    });
    try {
      if (mode == 'compare') {
        final c = await api.compare(from, to, stepFree: stepFree, originLevel: oLevel, destLevel: dLevel);
        setState(() {
          standard = c.standard;
          aware = c.aware;
          stdErr = c.standardError;
          awareErr = c.awareError;
          explanation = c.explanation;
          selected = c.aware != null ? 'elevation_aware' : 'standard_2d';
        });
      } else {
        final r = await api.route(from, to, mode, stepFree: stepFree, originLevel: oLevel, destLevel: dLevel);
        setState(() {
          if (mode == 'standard_2d') {
            standard = r;
            selected = 'standard_2d';
          } else {
            aware = r;
            selected = 'elevation_aware';
          }
        });
      }
      if (viewLevel != null && !_selectorLevels.contains(viewLevel)) viewLevel = null;
    } on ApiError catch (e) {
      setState(() => topErr = e);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sel = _sel;
    final other = selected == 'standard_2d' ? aware : standard;
    return Scaffold(
      body: Stack(children: [
        FlutterMap(
          mapController: map,
          options: MapOptions(initialCenter: const LatLng(40.7447, -74.0068), initialZoom: 15, onTap: (_, p) => _tap(p)),
          children: [
            TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', userAgentPackageName: 'app.jaunt.nav'),
            if (area != null)
              PolygonLayer(polygons: [Polygon(points: area!.outline, color: Colors.transparent, borderColor: JColors.ground.withOpacity(.5), borderStrokeWidth: 2)]),
            if (showNet) PolylineLayer(polylines: networkPolylines(network, viewLevel: viewLevel)),
            if (mode == 'compare' && other != null) PolylineLayer(polylines: routePolylines(other, selected: false, viewLevel: viewLevel)),
            if (sel != null) PolylineLayer(polylines: routePolylines(sel, selected: true, viewLevel: viewLevel)),
            if (showVert)
              MarkerLayer(markers: transitionMarkers(verticals, viewLevel: viewLevel, dim: sel != null, onTap: (t) => showTransitionSheet(context, t))),
            if (sel != null) MarkerLayer(markers: transitionMarkers(sel.transitions, onTap: (t) => showTransitionSheet(context, t))),
            MarkerLayer(markers: [
              if (o != null) Marker(point: o!, width: 36, height: 36, child: _pin('A', JColors.ground)),
              if (d != null) Marker(point: d!, width: 36, height: 36, child: _pin('B', Colors.redAccent)),
            ]),
            const RichAttributionWidget(attributions: [TextSourceAttribution('© OpenStreetMap contributors')]),
          ],
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(children: [_header(context), const SizedBox(height: 6), _points(context)]),
          ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: Padding(padding: const EdgeInsets.only(right: 8), child: LevelSelector(levels: _selectorLevels, selected: viewLevel, onChanged: (v) => setState(() => viewLevel = v))),
        ),
        Align(alignment: Alignment.bottomCenter, child: SafeArea(child: Padding(padding: const EdgeInsets.all(10), child: _bottom(context, sel)))),
      ]),
    );
  }

  Widget _pin(String t, Color c) => Container(
        decoration: BoxDecoration(color: c, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 3), boxShadow: const [BoxShadow(blurRadius: 4, color: Colors.black38)]),
        child: Center(child: Text(t, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900))),
      );

Widget _header(BuildContext context) => Card(
  margin: EdgeInsets.zero,
  child: Padding(
    padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Brand row
        Row(
          children: [
            const JauntLogo(size: 30),
            const SizedBox(width: 8),
            Text(
              'JAUNT',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    letterSpacing: 2,
                  ),
            ),
          ],
        ),

        const SizedBox(height: 8),

        // Area selector
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final a in areas)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(a.name),
                    selected: area?.id == a.id,
                    onSelected: (_) => _openArea(a),
                  ),
                ),
            ],
          ),
        ),

        const SizedBox(height: 6),

        // Routing mode selector
        SizedBox(
          width: double.infinity,
          child: SegmentedButton<String>(
            showSelectedIcon: false,
            style: const ButtonStyle(
              visualDensity: VisualDensity.compact,
            ),
            segments: const [
              ButtonSegment(value: 'standard_2d', label: Text('2D')),
              ButtonSegment(
                value: 'elevation_aware',
                label: Text('Elevation'),
              ),
              ButtonSegment(value: 'compare', label: Text('Compare')),
            ],
            selected: {mode},
            onSelectionChanged: (s) => setState(() => mode = s.first),
          ),
        ),

        const SizedBox(height: 4),

        // Filters
        Wrap(
          spacing: 6,
          runSpacing: 0,
          children: [
            FilterChip(
              label: const Text('Step-free'),
              avatar: const Icon(Icons.accessible, size: 16),
              selected: stepFree,
              onSelected: (v) => setState(() => stepFree = v),
            ),
            FilterChip(
              label: const Text('Network'),
              selected: showNet,
              onSelected: (v) => setState(() => showNet = v),
            ),
            FilterChip(
              label: const Text('Stairs'),
              avatar: const Icon(Icons.stairs, size: 16),
              selected: showVert,
              onSelected: (v) => setState(() => showVert = v),
            ),
          ],
        ),
      ],
    ),
  ),
);

  Widget _points(BuildContext context) => Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          child: Column(children: [
            _pointRow('A', o, oLevel, pickingOrigin, () => setState(() => pickingOrigin = true), (v) => setState(() => oLevel = v)),
            _pointRow('B', d, dLevel, !pickingOrigin, () => setState(() => pickingOrigin = false), (v) => setState(() => dLevel = v)),
          ]),
        ),
      );

  Widget _pointRow(String label, LatLng? p, double? level, bool active, VoidCallback onPick, ValueChanged<double?> onLevel) {
    final levels = area?.levels ?? const <double>[];
    return InkWell(
      onTap: onPick,
      child: SizedBox(
        height: 48,
        child: Row(children: [
          Container(
            width: 26,
            height: 26,
            decoration: BoxDecoration(shape: BoxShape.circle, color: label == 'A' ? JColors.ground : Colors.redAccent, border: Border.all(color: active ? JColors.ink : Colors.transparent, width: 2)),
            child: Center(child: Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12))),
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(p == null ? (active ? 'Tap the map to set $label' : 'Set $label') : '${p.latitude.toStringAsFixed(5)}, ${p.longitude.toStringAsFixed(5)}', style: TextStyle(fontWeight: active ? FontWeight.w700 : FontWeight.w500))),
          if (levels.length > 1)
            DropdownButton<double?>(
              value: levels.contains(level) ? level : null,
              isDense: true,
              underline: const SizedBox(),
              hint: const Text('Level'),
              items: [
                const DropdownMenuItem<double?>(value: null, child: Text('Level: auto')),
                for (final l in levels) DropdownMenuItem<double?>(value: l, child: Text(levelLabel(l))),
              ],
              onChanged: onLevel,
            ),
        ]),
      ),
    );
  }

  Widget _bottom(BuildContext context, JauntRoute? sel) {
    if (loading) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(20),
          child: Row(mainAxisSize: MainAxisSize.min, children: [CircularProgressIndicator(strokeWidth: 3), SizedBox(width: 14), Text('Searching the pedestrian graph…')]),
        ),
      );
    }
    if (topErr != null) return _errorCard(context, topErr!);
    if (!_hasResult) {
      final msg = dataStatus == 'awaiting_osm_extracts'
          ? 'No OSM extracts loaded on the server.'
          : (o == null ? 'Tap the map to set point A' : d == null ? 'Tap the map to set point B' : 'Ready to route');
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            Expanded(child: Text(msg, style: Theme.of(context).textTheme.titleSmall)),
            FilledButton(onPressed: o != null && d != null ? _go : null, child: const Text('Find route')),
          ]),
        ),
      );
    }
    return Card(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * .56),
        child: ListView(padding: const EdgeInsets.all(14), shrinkWrap: true, children: [
          if (mode == 'compare')
            ComparisonPanel(result: CompareResult(standard, aware, stdErr, awareErr, explanation), stepFree: stepFree, selected: selected, onSelect: (k) => setState(() => selected = k))
          else if (sel != null)
            Text('${sel.distance.round()} m · ${(sel.durationS / 60).ceil()} min', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
          if (sel != null) ..._detail(context, sel),
        ]),
      ),
    );
  }

  List<Widget> _detail(BuildContext context, JauntRoute sel) {
    final notes = <String>[
      for (final w in sel.warnings) w.message,
      for (final t in sel.transitions) for (final n in t.notes) '${kindTitle(t.kind)}: ${n.message}',
    ];
    return [
      const Divider(height: 24),
      RouteLevelProfile(route: sel),
      ExpansionTile(
        tilePadding: EdgeInsets.zero,
        title: const Text('Directions'),
        children: [
          for (final i in sel.instructions)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: ActionIcon(actionForInstruction(i, segment: sel.segmentAt(i.segmentIndex)).kind, size: 26, unverified: actionForInstruction(i, segment: sel.segmentAt(i.segmentIndex)).unverified),
              title: Text(i.text),
              subtitle: i.subText == null ? null : Text(i.subText!),
            ),
        ],
      ),
      if (notes.isNotEmpty)
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: Text('Data notes (${notes.length})'),
          children: [for (final n in notes) ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: const Icon(Icons.info_outline, size: 18), title: Text(n))],
        ),
      const SizedBox(height: 6),
      FilledButton.icon(
        icon: const Icon(Icons.navigation),
        label: const Text('Start navigation'),
        onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => NavigationScreen(route: sel, api: api, verticals: verticals))),
      ),
    ];
  }

  Widget _errorCard(BuildContext context, ApiError e) => Card(
        color: Theme.of(context).colorScheme.errorContainer,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Icon(Icons.block),
              const SizedBox(width: 10),
              Expanded(child: Text(friendlyError(e.code, e.message), style: const TextStyle(fontWeight: FontWeight.w700))),
              IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() => topErr = null)),
            ]),
            Theme(
              data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(tilePadding: EdgeInsets.zero, dense: true, title: const Text('Details'), children: [Align(alignment: Alignment.centerLeft, child: Text('${e.code}: ${e.message}'))]),
            ),
            if (e.code == 'network') TextButton(onPressed: _boot, child: const Text('Retry')),
          ]),
        ),
      );
}
