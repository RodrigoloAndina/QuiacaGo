const projectUrl = Deno.env.get('SUPABASE_URL');
const anonKey = Deno.env.get('SUPABASE_ANON_KEY');
const googleKey = Deno.env.get('GOOGLE_MAPS_API_KEY');
const browserKey = Deno.env.get('GOOGLE_MAPS_BROWSER_KEY');

type Point = { latitude: number; longitude: number };

function isPilotPoint(value: unknown): value is Point {
  if (!value || typeof value !== 'object') return false;
  const { latitude, longitude } = value as Partial<Point>;
  // Keep the demo regional while also supporting San Salvador de Jujuy.
  return typeof latitude === 'number' && latitude >= -24.8 && latitude <= -21.6 &&
    typeof longitude === 'number' && longitude >= -67.5 && longitude <= -63.7;
}

function waypoint(point: Point) {
  return { location: { latLng: { latitude: point.latitude, longitude: point.longitude } } };
}

function json(data: unknown, status = 200) {
  return Response.json(data, { status, headers: { 'Cache-Control': 'no-store' } });
}

Deno.serve(async (request) => {
  if (request.method !== 'POST') return json({ error: 'method_not_allowed' }, 405);
  const authorization = request.headers.get('Authorization');
  if (!authorization?.startsWith('Bearer ')) return json({ error: 'unauthorized' }, 401);

  try {
    const auth = await fetch(`${projectUrl}/auth/v1/user`, {
      headers: { Authorization: authorization, apikey: anonKey ?? '' },
      signal: AbortSignal.timeout(5000),
    });
    if (!auth.ok) return json({ error: 'unauthorized' }, 401);

    const body = await request.json().catch(() => null);
    if (body?.operation === 'browser_config') {
      if (!browserKey || browserKey === googleKey) {
        return json({ error: 'map_unavailable' }, 503);
      }
      return json({ browserKey });
    }
    const points = body?.points;
    if (!Array.isArray(points) || (points.length !== 2 && points.length !== 3) ||
      !points.every(isPilotPoint)) {
      return json({ error: 'invalid_pilot_points' }, 400);
    }
    if (!googleKey) return json({ error: 'route_unavailable' }, 503);

    const response = await fetch('https://routes.googleapis.com/directions/v2:computeRoutes', {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'X-Goog-Api-Key': googleKey,
        'X-Goog-FieldMask': 'routes.legs.distanceMeters,routes.legs.duration,routes.legs.polyline.encodedPolyline',
      },
      body: JSON.stringify({
        origin: waypoint(points[0]),
        destination: waypoint(points[points.length - 1]),
        intermediates: points.slice(1, -1).map(waypoint),
        travelMode: 'DRIVE',
        routingPreference: 'TRAFFIC_UNAWARE',
        polylineQuality: 'HIGH_QUALITY',
      }),
      signal: AbortSignal.timeout(8000),
    });
    if (!response.ok) {
      return json({ error: 'route_unavailable' }, response.status === 429 ? 429 : 502);
    }
    const data = await response.json();
    const legs = data.routes?.[0]?.legs;
    if (!Array.isArray(legs) || legs.length !== points.length - 1 ||
      legs.some((leg) => !leg.polyline?.encodedPolyline)) {
      return json({ error: 'route_not_found' }, 404);
    }
    return json({ legs });
  } catch {
    return json({ error: 'route_unavailable' }, 503);
  }
});
