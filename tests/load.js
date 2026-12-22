import http from 'k6/http';

export const options = {
  discardResponseBodies: true,
  scenarios: {
    steady: {
      executor: 'constant-arrival-rate',
      rate: 50,
      timeUnit: '1s',
      duration: '1h',
      preAllocatedVUs: 50,
      maxVUs: 300,
      gracefulStop: '10s',
    },
  },
};

export default function () {
  http.get('http://127.0.0.1:8080/', { timeout: '5s' });
}

export function handleSummary({ metrics, state }) {
  const result = {
    seconds: Math.round(state.testRunDurationMs / 1000),
    requests: metrics.http_reqs.values.count,
    failed: metrics.http_req_failed.values.passes,
    not_sent: metrics.dropped_iterations ? metrics.dropped_iterations.values.count : 0,
    p95_ms: Math.round(metrics.http_req_duration.values['p(95)']),
  };
  const json = `${JSON.stringify(result, null, 2)}\n`;
  return { stdout: json, [`tests/results/${__ENV.NAME}.json`]: json };
}
