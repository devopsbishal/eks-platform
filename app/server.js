import { fileURLToPath } from 'node:url';
import express from 'express';
import mongoose from 'mongoose';
import client from 'prom-client';

const PORT = Number(process.env.PORT ?? 3000);
const MONGO_URL = process.env.MONGO_URL;
if (!MONGO_URL) {
  console.error('MONGO_URL is required');
  process.exit(1);
}

const Note = mongoose.model(
  'Note',
  new mongoose.Schema({ text: { type: String, required: true, maxlength: 500 } }, { timestamps: true }),
);

const register = new client.Registry();
client.collectDefaultMetrics({ register });
const httpRequestDuration = new client.Histogram({
  name: 'http_request_duration_seconds',
  help: 'HTTP request duration in seconds, by method, matched route and status code',
  labelNames: ['method', 'route', 'code'],
  buckets: [0.005, 0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1, 2.5, 5],
  registers: [register],
});

const app = express();

// First middleware, so requests rejected by the body parser are timed too. Label by the matched
// route pattern, never the raw URL, so label cardinality stays bounded.
app.use((req, res, next) => {
  const end = httpRequestDuration.startTimer();
  res.on('finish', () =>
    end({ method: req.method, route: req.route ? req.baseUrl + req.route.path : 'other', code: res.statusCode }),
  );
  next();
});
app.use(express.json({ limit: '10kb' }));

// Liveness: the process answers. Deliberately no DB check, or a Mongo outage restarts every pod.
app.get('/healthz', (req, res) => res.send('ok'));

// Readiness: the driver's view of the connection. It notices a lost server within one heartbeat (~10 s).
// ponytail: readyState, not a ping per probe; add a ping with a short timeout if 10 s of stale "ready" matters.
app.get('/readyz', (req, res) => {
  const ready = mongoose.connection.readyState === mongoose.ConnectionStates.connected;
  res.status(ready ? 200 : 503).send(ready ? 'ready' : 'mongo not connected');
});

app.get('/metrics', async (req, res) => {
  res.type(register.contentType).send(await register.metrics());
});

app.get('/api/notes', async (req, res) => {
  res.json(await Note.find().sort({ createdAt: -1 }).limit(50));
});

app.post('/api/notes', async (req, res) => {
  const text = typeof req.body?.text === 'string' ? req.body.text.trim() : '';
  if (!text || text.length > 500) return res.status(400).json({ error: 'text must be 1 to 500 characters' });
  res.status(201).json(await Note.create({ text }));
});

app.use(express.static(fileURLToPath(new URL('./dist', import.meta.url))));

// Express 5 forwards rejected promises here. Keep 4xx from body parsing; hide internals on 5xx.
app.use((err, req, res, next) => {
  const status = err.status ?? 500;
  if (status >= 500) console.error(err);
  res.status(status).json({ error: status >= 500 ? 'internal error' : err.message });
});

const server = app.listen(PORT, () => console.log(`listening on :${PORT}`));

// A failed first connection is fatal: exit and let the restart policy retry. Later drops reconnect on their own.
mongoose.connect(MONGO_URL).then(
  () => console.log('connected to mongo'),
  (err) => {
    console.error('mongo connection failed:', err.message);
    process.exit(1);
  },
);

for (const signal of ['SIGTERM', 'SIGINT']) {
  process.once(signal, () => {
    console.log(`${signal} received, draining`);
    server.close(async () => {
      await mongoose.disconnect();
      process.exit(0);
    });
    setTimeout(() => process.exit(1), 10_000).unref();
  });
}
