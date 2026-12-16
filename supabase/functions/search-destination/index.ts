const projectUrl = Deno.env.get('SUPABASE_URL');
const anonKey = Deno.env.get('SUPABASE_ANON_KEY');
const googleKey = Deno.env.get('GOOGLE_MAPS_API_KEY');

function jujuyCenter(value: unknown) {
  if (!value || typeof value !== 'object') return undefined;
  const { latitude, longitude } = value as { latitude?: number; longitude?: number };
  if (typeof latitude !== 'number' || latitude < -24.8 || latitude > -21.6 ||
      typeof longitude !== 'number' || longitude < -67.5 || longitude > -63.7) {
    return undefined;
  }
  return { latitude, longitude };
}

Deno.serve(async (request) => {
  if (request.method !== 'POST') {
    return Response.json({ error: 'method_not_allowed' }, { status: 405 });
  }
  const authorization = request.headers.get('Authorization');
  if (!authorization) {
    return Response.json({ error: 'unauthorized' }, { status: 401 });
  }

  try {
    const auth = await fetch(`${projectUrl}/auth/v1/user`, {
      headers: { Authorization: authorization, apikey: anonKey ?? '' },
      signal: AbortSignal.timeout(5000),
    });
    if (!auth.ok) {
      return Response.json({ error: 'unauthorized' }, { status: 401 });
    }

    const body = await request.json().catch(() => null);
    if (body?.operation === 'place_position') {
      const id = body.placeId;
      if (typeof id !== 'string' || id.length > 300 || !/^[a-zA-Z0-9_-]+$/.test(id)) {
        return Response.json({ error: 'invalid_place' }, { status: 400 });
      }
      if (!googleKey) return Response.json({ error: 'search_unavailable' }, { status: 503 });
      const place = await fetch(`https://places.googleapis.com/v1/places/${encodeURIComponent(id)}`, {
        headers: { 'X-Goog-Api-Key': googleKey, 'X-Goog-FieldMask': 'location,formattedAddress' },
        signal: AbortSignal.timeout(8000),
      });
      if (!place.ok) {
        return Response.json({ error: 'search_unavailable' }, { status: place.status === 429 ? 429 : 502 });
      }
      const {location, formattedAddress} = await place.json();
      return Response.json({ location, formattedAddress }, { headers: { 'Cache-Control': 'no-store' } });
    }
    if (body?.operation === 'reverse') {
      if (!googleKey) return Response.json({ error: 'search_unavailable' }, { status: 503 });
      const points = body.points;
      if (!Array.isArray(points) || points.length < 1 || points.length > 2 ||
          !points.every(jujuyCenter)) {
        return Response.json({ error: 'invalid_points' }, { status: 400 });
      }
      const addresses = await Promise.all(points.map(async ({latitude, longitude}) => {
        try {
          const url = new URL(`https://geocode.googleapis.com/v4/geocode/location/${latitude},${longitude}`);
          url.searchParams.set('languageCode', 'es');
          const geocode = await fetch(url, {
            headers: {
              'X-Goog-Api-Key': googleKey,
              'X-Goog-FieldMask': 'results.formattedAddress,results.types',
            },
            signal: AbortSignal.timeout(6000),
          });
          if (!geocode.ok) return null;
          const {results} = await geocode.json();
          const types = ['street_address', 'premise', 'subpremise', 'intersection', 'route'];
          return results?.find(result => result.types?.some(type => types.includes(type)))
            ?.formattedAddress ?? null;
        } catch {
          return null;
        }
      }));
      return Response.json({ addresses }, { headers: { 'Cache-Control': 'no-store' } });
    }
    const query = typeof body?.query === 'string' ? body.query.trim() : '';
    if (query.length < 3 || query.length > 140) {
      return Response.json({ error: 'invalid_query' }, { status: 400 });
    }
    if (!googleKey) {
      return Response.json({ error: 'search_unavailable' }, { status: 503 });
    }

    const autocomplete = body?.operation === 'autocomplete';
    const center = jujuyCenter(body?.near);
    const locationBias = center || autocomplete
      ? { circle: { center: center ?? { latitude: -22.105, longitude: -65.595 }, radius: 15000 } }
      : undefined;
    const params = autocomplete
      ? { input: query, includedRegionCodes: ['ar', 'bo'], locationBias }
      : { textQuery: center ? query : `${query}, La Quiaca, Jujuy, Argentina`, pageSize: 5, locationBias };
    const method = autocomplete ? 'autocomplete' : 'searchText';
    const response = await fetch(`https://places.googleapis.com/v1/places:${method}`, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'X-Goog-Api-Key': googleKey,
        'X-Goog-FieldMask': autocomplete
          ? 'suggestions.placePrediction.placeId,suggestions.placePrediction.structuredFormat,suggestions.placePrediction.text.text,suggestions.placePrediction.types'
          : 'places.id,places.displayName,places.formattedAddress',
      },
      body: JSON.stringify({
        ...params,
        languageCode: 'es',
        regionCode: 'AR',
      }),
      signal: AbortSignal.timeout(8000),
    });
    if (!response.ok) {
      return Response.json({ error: 'search_unavailable' }, {
        status: response.status === 429 ? 429 : 502,
      });
    }
    const data = await response.json();
    const places = autocomplete
      ? (data.suggestions ?? []).flatMap(({ placePrediction }) => {
        const text = placePrediction?.structuredFormat;
        if (!placePrediction?.placeId || !text?.mainText?.text) return [];
        return [{
          id: placePrediction.placeId,
          displayName: { text: text.mainText.text },
          formattedAddress: text.secondaryText?.text ?? '',
          selectedStreetAddress: placePrediction.types?.includes('street_address')
            ? placePrediction.text?.text ?? null : null,
        }];
      })
      : data.places ?? [];
    return Response.json({ places }, {
      headers: { 'Cache-Control': 'no-store' },
    });
  } catch {
    return Response.json({ error: 'search_unavailable' }, { status: 503 });
  }
});
