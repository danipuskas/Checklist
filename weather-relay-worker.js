// Weather relay for Flight Checklists (version 7).
// METAR and TAF from aviationweather.gov (NOAA), and D-ATIS for US airports from atis.info (FAA data).
// Version 3 also sends the METARs of the last 3 hours, for the weather trend.
// Version 4: ?isigmet=1 sends the international SIGMETs, for the route map.
// Version 5: ?nat=1 sends the FAA's NAT track page (the official track message), for the route map.
// Version 6: ?get=<address> passes on a few weather files the map needs, as they are (only these sites):
//   aviationweather.gov's file of current pilot reports, GDACS's cyclone list and tracks, EUMETSAT's Meteosat
//   pictures, Open-Meteo's winds aloft.
// Version 7: RainViewer's rain radar (its list of frames and the radar pictures), for the rain layer.
const AWC = 'https://aviationweather.gov/api/data/';
const DATIS = 'https://atis.info/api/';
const UA = { 'User-Agent': 'FlightChecklists-weather-relay' };
const ALLOW = [
  ['aviationweather.gov', '/data/cache/aircraftreports.cache.csv.gz'],
  ['www.gdacs.org', '/gdacsapi/api/events/geteventlist/'],
  ['www.gdacs.org', '/contentdata/resources/TC/'],
  ['view.eumetsat.int', '/geoserver/'],
  ['api.open-meteo.com', '/v1/gfs'],
  ['api.rainviewer.com', '/public/weather-maps.json'],
  ['tilecache.rainviewer.com', '/v2/']
];
const HEAD = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET, OPTIONS',
  'Content-Type': 'application/json; charset=utf-8',
  'Cache-Control': 'no-store'
};

export default {
  async fetch(request) {
    if (request.method === 'OPTIONS') return new Response(null, { headers: HEAD });
    const url = new URL(request.url);
    const g = url.searchParams.get('get');
    if (g) {
      let u;
      try { u = new URL(g); } catch (e) { return json({ ok: false, error: 'Bad address' }, 400); }
      if (u.protocol !== 'https:' || !ALLOW.some(a => u.hostname === a[0] && u.pathname.startsWith(a[1])))
        return json({ ok: false, error: 'Not a site this relay passes on' }, 403);
      try {
        const r = await fetch(u.toString(), { headers: UA, cf: { cacheTtl: u.hostname === 'api.rainviewer.com' ? 60 : 120, cacheEverything: true } });
        const h = new Headers({ 'Access-Control-Allow-Origin': '*', 'Cache-Control': 'no-store',
          'Content-Type': r.headers.get('Content-Type') || 'application/octet-stream' });
        return new Response(r.body, { status: r.status, headers: h });
      } catch (e) { return json({ ok: false, error: String((e && e.message) || e) }, 502); }
    }
    if (url.searchParams.get('nat')) {
      try {
        const r = await fetch('https://notams.aim.faa.gov/nat.html', { headers: UA, cf: { cacheTtl: 600 } });
        if (!r.ok) throw new Error('FAA ' + r.status);
        return json({ ok: true, v: 7, at: Date.now(), nat: (await r.text()).slice(0, 200000) }, 200);
      } catch (e) { return json({ ok: false, error: String((e && e.message) || e) }, 502); }
    }
    if (url.searchParams.get('isigmet')) {
      try { return json({ ok: true, v: 7, at: Date.now(), isigmet: await get(AWC + 'isigmet?format=json', 300) }, 200); }
      catch (e) { return json({ ok: false, error: String((e && e.message) || e) }, 502); }
    }
    const ids = (url.searchParams.get('ids') || '').toUpperCase().split(/[\s,]+/)
      .filter(x => /^[A-Z0-9]{4}$/.test(x)).slice(0, 12);
    if (!ids.length) return json({ ok: false, error: 'Add airports to the address, e.g. ?ids=OMDB,YBBN' }, 400);
    const q = 'ids=' + ids.join(',') + '&format=json';
    const us = ids.filter(x => /^[KP]/.test(x)); // D-ATIS exists for US airports only
    try {
      const [m, t, a] = await Promise.all([
        get(AWC + 'metar?' + q + '&hours=3', 120),
        get(AWC + 'taf?' + q, 600),
        Promise.all(us.map(id => getAtis(id)))
      ]);
      const out = { ok: true, v: 7, at: Date.now(), metar: {}, taf: {}, atis: {}, hist: {} };
      for (const r of m) {
        const id = r.icaoId || r.stationId, raw = r.rawOb || r.rawText || r.raw_text;
        if (!id || !raw) continue;
        const time = when(r.obsTime ?? r.reportTime), cur = out.metar[id];
        // the latest one is the METAR; all of them (newest first, up to 8) are the history
        if (!cur || (time || 0) > (cur.time || 0)) out.metar[id] = { raw, time, cat: r.fltCat || '' };
        (out.hist[id] = out.hist[id] || []).push({ raw, time });
      }
      for (const id in out.hist) out.hist[id] = out.hist[id].sort((a, b) => (b.time || 0) - (a.time || 0)).slice(0, 8);
      for (const r of t) {
        const id = r.icaoId || r.stationId, raw = r.rawTAF || r.rawText || r.raw_text;
        if (id && raw && !out.taf[id]) out.taf[id] = { raw, time: when(r.issueTime ?? r.bulletinTime) };
      }
      us.forEach((id, i) => { if (a[i].length) out.atis[id] = a[i]; });
      return json(out, 200);
    } catch (e) {
      return json({ ok: false, error: String((e && e.message) || e) }, 502);
    }
  }
};

async function get(u, ttl) {
  const r = await fetch(u, { headers: UA, cf: { cacheTtl: ttl, cacheEverything: true } });
  if (r.status === 204) return [];
  if (!r.ok) throw new Error('aviationweather.gov answered ' + r.status);
  const txt = await r.text();
  if (!txt.trim()) return [];
  const j = JSON.parse(txt);
  return Array.isArray(j) ? j : [];
}
async function getAtis(id) {
  // a missing or failed D-ATIS never stops the weather
  try {
    const r = await fetch(DATIS + id, { headers: UA, cf: { cacheTtl: 60, cacheEverything: true } });
    if (!r.ok) return [];
    const j = await r.json();
    if (!Array.isArray(j)) return [];
    return j.filter(x => x && x.datis).map(x => ({
      type: x.type || 'combined', code: String(x.code || ''), text: String(x.datis),
      time: String(x.time || ''), updated: when(x.updatedAt)
    }));
  } catch (e) { return []; }
}
function when(v) {
  if (typeof v === 'number') return v < 1e12 ? v * 1000 : v;
  if (typeof v !== 'string') return null;
  const s = /Z$|[+-]\d\d:?\d\d$/.test(v) ? v : v.replace(' ', 'T') + 'Z';
  const t = Date.parse(s);
  return isFinite(t) ? t : null;
}
function json(o, status) { return new Response(JSON.stringify(o), { status, headers: HEAD }); }
