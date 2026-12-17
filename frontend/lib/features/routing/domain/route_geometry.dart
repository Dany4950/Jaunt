// Display helpers only. Routing/connectivity is NEVER computed in Flutter.
import 'dart:math' as math;
import 'package:latlong2/latlong.dart';

double haversineM(LatLng a, LatLng b) {
  const r = 6371008.8;
  final p1 = a.latitude * math.pi / 180, p2 = b.latitude * math.pi / 180;
  final dp = p2 - p1, dl = (b.longitude - a.longitude) * math.pi / 180;
  final h = math.pow(math.sin(dp / 2), 2) + math.cos(p1) * math.cos(p2) * math.pow(math.sin(dl / 2), 2);
  return 2 * r * math.asin(math.min(1.0, math.sqrt(h)));
}

/// Point at fraction [f] (0..1) along an ALREADY-COMPUTED backend route geometry. Used only by the labelled "route preview" scrubber.
LatLng pointAtFraction(List<LatLng> g, double f) {
  if (g.length < 2) return g.first;
  final cum = <double>[0];
  for (var i = 1; i < g.length; i++) {
    cum.add(cum.last + haversineM(g[i - 1], g[i]));
  }
  final target = cum.last * f.clamp(0.0, 1.0);
  for (var i = 1; i < g.length; i++) {
    if (target <= cum[i]) {
      final span = cum[i] - cum[i - 1];
      final t = span == 0 ? 0.0 : (target - cum[i - 1]) / span;
      return LatLng(g[i - 1].latitude + (g[i].latitude - g[i - 1].latitude) * t, g[i - 1].longitude + (g[i].longitude - g[i - 1].longitude) * t);
    }
  }
  return g.last;
}
