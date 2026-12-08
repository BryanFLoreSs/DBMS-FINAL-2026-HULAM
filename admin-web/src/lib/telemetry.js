const DEDUP_WINDOW_MS = 60_000;
const recentFingerprints = new Map();

function shouldThrottle(key, now = Date.now()) {
  const last = recentFingerprints.get(key);
  if (last && now - last < DEDUP_WINDOW_MS) {
    return true;
  }
  recentFingerprints.set(key, now);
  if (recentFingerprints.size > 100) {
    const oldestKey = recentFingerprints.keys().next().value;
    recentFingerprints.delete(oldestKey);
  }
  return false;
}

async function sendTelemetry(client, payload) {
  if (!client) return;
  try {
    await client.rpc('log_app_telemetry', payload);
  } catch {
    // Telemetry must never disrupt UI or throw unhandled errors.
  }
}

export function reportWebError(client, source, name, error, metadata = {}) {
  const message = String(error?.message || error || 'Unknown error').slice(0, 500);
  const statusCode = error?.code ? String(error.code).slice(0, 32) : null;
  const fingerprint = `${source}:${name}:${message}`;
  if (shouldThrottle(fingerprint)) return;

  void sendTelemetry(client, {
    p_source: source,
    p_event_type: 'error',
    p_name: String(name || 'web_error').slice(0, 120),
    p_duration_ms: null,
    p_status_code: statusCode,
    p_error_message: message,
    p_metadata: metadata,
  });
}

export function trackWebTiming(client, source, name, durationMs, metadata = {}) {
  const safeMs = Math.max(0, Math.min(600_000, Math.round(Number(durationMs) || 0)));
  void sendTelemetry(client, {
    p_source: source,
    p_event_type: name.startsWith('/') ? 'page_load' : 'api_timing',
    p_name: String(name || 'operation').slice(0, 120),
    p_duration_ms: safeMs,
    p_status_code: 'ok',
    p_error_message: null,
    p_metadata: metadata,
  });
}

export function initWebTelemetry(client, source) {
  if (typeof window === 'undefined' || !client) return () => {};

  function onError(event) {
    reportWebError(client, source, 'window.error', event.error || event.message, {
      path: window.location.pathname,
    });
  }

  function onRejection(event) {
    reportWebError(client, source, 'unhandledrejection', event.reason, {
      path: window.location.pathname,
    });
  }

  window.addEventListener('error', onError);
  window.addEventListener('unhandledrejection', onRejection);

  return () => {
    window.removeEventListener('error', onError);
    window.removeEventListener('unhandledrejection', onRejection);
  };
}

export async function runLiveHealthProbes(client) {
  async function measureProbe(label, fn) {
    const start = performance.now();
    try {
      const detail = await fn();
      return {
        label,
        status: 'healthy',
        latencyMs: Math.round(performance.now() - start),
        detail: detail || 'Responding normally',
      };
    } catch (problem) {
      return {
        label,
        status: 'degraded',
        latencyMs: Math.round(performance.now() - start),
        detail: problem?.message || 'Check failed',
      };
    }
  }

  return Promise.all([
    measureProbe('Supabase Postgres', async () => {
      const { error } = await client
        .from('equipment_categories')
        .select('category_id', { head: true, count: 'exact' });
      if (error) throw error;
      return 'Query OK';
    }),
    measureProbe('Supabase Auth', async () => {
      const { data, error } = await client.auth.getSession();
      if (error) throw error;
      return data?.session ? 'Session verified' : 'No active session';
    }),
    measureProbe('Photo Storage', async () => {
      const { error } = await client.storage.from('equipment-photos').list('', { limit: 1 });
      if (error) throw error;
      return 'Bucket accessible';
    }),
    measureProbe('PayMongo Webhooks', async () => {
      const { data, error } = await client
        .from('payment_events')
        .select('status, created_at')
        .order('created_at', { ascending: false })
        .limit(1);
      if (error) throw error;
      if (!data?.length) return 'No webhook events yet';
      return `Latest: ${data[0].status}`;
    }),
  ]);
}
