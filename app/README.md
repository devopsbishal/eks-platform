# app

A minimal MERN notes service: the stand-in workload the platform builds, ships, deploys and
observes. The platform around it is the point; the app stays deliberately small.

- `server.js`: Express 5 API and static file server, Mongo through Mongoose.
- `web/`: one React page, built by Vite into `dist/` and served by the same process.

## Contract with the platform

| Endpoint | Purpose |
|---|---|
| `GET /healthz` | Liveness. Answers while the process is up. It does not check Mongo, so a database outage doesn't restart every pod. |
| `GET /readyz` | Readiness. 503 while the Mongo connection is down (noticed within about one 10 s driver heartbeat). |
| `GET /metrics` | Prometheus. `http_request_duration_seconds{method,route,code}` plus Node process metrics. `route` is the matched pattern or `other`. |
| `GET`, `POST /api/notes` | The workload: list the latest 50 notes, add one (`{"text": "..."}`, 1–500 characters). |

- Config comes from the environment only: `MONGO_URL` (required) and `PORT` (default 3000).
- If the first Mongo connection fails, the process exits 1. Later drops reconnect on their own.
- On SIGTERM or SIGINT it stops accepting connections, finishes in-flight requests, disconnects
  from Mongo and exits 0. Anything still open after 10 s makes it exit 1.
- Logs go to stdout and stderr.

## Run locally

```sh
npm ci
npm run build                                   # React page into dist/
MONGO_URL=mongodb://localhost:27017/notes npm start
```
