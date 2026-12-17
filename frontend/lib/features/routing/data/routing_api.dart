import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import '../domain/models.dart';

const apiBase = String.fromEnvironment('API_BASE', defaultValue: 'http://localhost:8000');

/// Thin HTTP client for the Jaunt backend. All routing/connectivity logic lives in the backend.
class RoutingApi {
  Future<dynamic> _send(String method, String path, [Map? body]) async {
    final uri = Uri.parse('$apiBase$path');
    http.Response r;
    try {
      r = method == 'GET'
          ? await http.get(uri)
          : await http.post(uri, headers: {'Content-Type': 'application/json'}, body: jsonEncode(body));
    } catch (e) {
      throw ApiError('network', 'Cannot reach $apiBase ($e)');
    }
    dynamic j;
    try {
      j = jsonDecode(utf8.decode(r.bodyBytes));
    } catch (_) {
      throw ApiError('bad_response', 'Unexpected response (HTTP ${r.statusCode})');
    }
    if (r.statusCode >= 400) {
      final e = j is Map ? j['error'] : null;
      throw ApiError((e?['code'] ?? 'http_${r.statusCode}') as String, (e?['message'] ?? 'Request failed (HTTP ${r.statusCode})') as String,
          (e?['details'] ?? const {}) as Map);
    }
    return j;
  }

  Future<Map> health() async => await _send('GET', '/health') as Map;

  Future<List<AreaInfo>> areas() async => [for (final a in await _send('GET', '/areas')) AreaInfo(a)];

  /// Real OSM pedestrian network, tagged with level and vertical flags.
  Future<List<GraphEdge>> graph(String id) async => [for (final f in (await _send('GET', '/areas/$id/graph'))['features']) GraphEdge(f)];

  /// Verified stair complexes / elevators with their verification status.
  Future<List<Transition>> transitions(String id) async => [for (final t in await _send('GET', '/areas/$id/transitions')) Transition.fromArea(t)];

  Map _req(LatLng o, LatLng d, String mode, bool stepFree, double? originLevel, double? destLevel, double? heading) => {
        'origin': {'lat': o.latitude, 'lon': o.longitude},
        'destination': {'lat': d.latitude, 'lon': d.longitude},
        'mode': mode,
        'profile': {'name': stepFree ? 'step_free' : 'default'},
        if (originLevel != null) 'origin_level': originLevel,
        if (destLevel != null) 'destination_level': destLevel,
        if (heading != null) 'heading': heading,
      };

  Future<JauntRoute> route(LatLng o, LatLng d, String mode,
          {bool stepFree = false, double? originLevel, double? destLevel, double? heading}) async =>
      JauntRoute(await _send('POST', '/route', _req(o, d, mode, stepFree, originLevel, destLevel, heading)) as Map);

  /// Both modes for the same request. A mode that fails keeps its OWN error; nothing is substituted.
  Future<CompareResult> compare(LatLng o, LatLng d, {bool stepFree = false, double? originLevel, double? destLevel}) async =>
      CompareResult.fromJson(await _send('POST', '/route/compare', _req(o, d, 'elevation_aware', stepFree, originLevel, destLevel, null)) as Map);

  Future<NavProgress> progress(String routeId, LatLng p, double? heading, List<int> confirmed) async => NavProgress(await _send('POST', '/navigate/progress', {
        'route_id': routeId,
        'position': {'lat': p.latitude, 'lon': p.longitude},
        if (heading != null) 'heading': heading,
        'confirmed_transitions': confirmed,
      }) as Map);
}
