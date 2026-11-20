# Frontend — Smart Agriculture

Vanilla HTML, CSS and JavaScript clients for the Smart Agriculture API. No build step, no framework.

This directory contains **two** independent static frontends:

| Folder | Covers | Entry point |
|---|---|---|
| `public-v1/` | API endpoints **19–36** (field console) | `public-v1/index.html` |
| repository root (`*.html`, `assets/`) | API endpoints **1–18** (dashboard) | `index.html` |

Both are served as static files; ES modules require HTTP (not `file://`).

## Run locally

From this folder, start any static server:

```bash
cd frontend
python -m http.server 3000
```

Then open:
- **`http://localhost:3000/`** — dashboard (endpoints 1–18)
- **`http://localhost:3000/public-v1/`** — field console (endpoints 19–36)

Keep port 3000: the backend currently allows only `http://localhost:3000` through CORS. The API base URL defaults to `http://localhost:8000`.

---

## 1. Dashboard (root — endpoints 1–18)

Covers rows 1–18 of `../docs/API_DOCUMENTATION.md`. Pages for planned endpoints show an API error until the backend implements them. `GET /`, `GET /health` and `POST /api/v1/predict` work once the backend has its trained model and dataset.

| # | Endpoint | Page |
|---|----------|------|
| 01 | `GET /` | `system.html`, `index.html` |
| 02 | `GET /health` | `system.html`, `index.html` |
| 03 | `POST /api/v1/predict` | `predict.html` |
| 04 | `GET /docs`, `/redoc`, `/openapi.json` | `api-reference.html` |
| 05 | `POST /api/v1/auth/register` | `register.html` |
| 06 | `POST /api/v1/auth/login` | `login.html` |
| 07 | `POST /api/v1/auth/refresh` | `profile.html` |
| 08 | `GET /api/v1/auth/me` | `profile.html` |
| 09 | `PATCH /api/v1/users/me` | `profile.html` |
| 10 | `GET /api/v1/admin/users` | `admin-users.html` |
| 11 | `PATCH /api/v1/admin/users/{user_id}` | `admin-users.html` |
| 12 | `GET /api/v1/farms` | `farms.html` |
| 13 | `POST /api/v1/farms` | `farms.html` |
| 14 | `GET /api/v1/farms/{farm_id}` | `farm-detail.html` |
| 15 | `PATCH /api/v1/farms/{farm_id}` | `farm-detail.html` |
| 16 | `POST /api/v1/devices/ingestions` | `device-ingest.html` |
| 17 | `GET /api/v1/devices` | `devices.html` |
| 18 | `POST /api/v1/devices` | `devices.html` |

### Structure (root)

```text
index.html            overview and dashboard entry
system.html           service banner and health checks
predict.html          manual crop recommendation
login.html            sign in
register.html         account creation
profile.html          account details, refresh, sign out
admin-users.html      user list, role and status changes
farms.html            farm list and creation
farm-detail.html      farm detail and edit
devices.html          device list and registration
device-ingest.html    ESP32 batch submission
api-reference.html    generated docs links, base URL, coverage table
assets/
  css/styles.css      the entire design system
  js/config.js        runtime API base URL
  js/session.js       token and profile storage
  js/api.js           fetch client with refresh handling
  js/auth.js          login, register, profile, session helpers
  js/ui.js            DOM, validation and skeleton helpers
  js/shell.js         shared header and footer
  js/app.js           scroll progress, reveal and parallax
  js/pages/*.js       one script per page
  img/*.svg           flat placeholder illustrations
```

**Behaviour notes (root):** tokens in `localStorage`; 401 triggers one refresh via `POST /api/v1/auth/refresh`; ingestion uses only the device key header; low-confidence sentinel from `POST /predict` detected by prefix; exact API field names (`N`, `P`, `K`, `ph`, ...) used.

---

## 2. Field console (public-v1 — endpoints 19–36)

Routes correspond to rows **19–36** of `../docs/API_DOCUMENTATION.md`.

| # | Route | Endpoint |
|---:|---|---|
| 19 | `#/soil-readings` | `GET /api/v1/soil-readings` |
| 20 | `#/soil-readings/latest` | `GET /api/v1/soil-readings/latest` |
| 21 | `#/weather/current` | `GET /api/v1/weather/current` |
| 22 | `#/weather` | `GET /api/v1/weather` |
| 23 | `#/weather/refresh` | `POST /api/v1/weather/refresh` |
| 24 | `#/recommendations/new` | `POST /api/v1/recommendations` |
| 25 | `#/recommendations` | `GET /api/v1/recommendations` |
| 26 | `#/recommendations/latest` | `GET /api/v1/recommendations/latest` |
| 27 | `#/recommendations/detail` | `GET /api/v1/recommendations/{id}` |
| 28 | `#/crops` | `GET /api/v1/crops` |
| 29 | `#/crops/detail` | `GET /api/v1/crops/{code}` |
| 30 | `#/crops/manage` | `POST / PATCH / DELETE /api/v1/crops` |
| 31 | `#/admin/system-params` | `GET / PATCH /api/v1/admin/system-params` |
| 32 | `#/admin/datasets` | `GET / POST /api/v1/admin/datasets` |
| 33 | `#/model/info` | `GET /api/v1/model/info` |
| 34 | `#/reports/summary` | `GET /api/v1/reports/summary` |
| 35 | `#/reports/export` | `GET /api/v1/reports/export` |
| 36 | `#/audit-logs` | `GET /api/v1/audit-logs` |

`#/overview` is a composed dashboard using routes 20, 21 and 26.

### Structure (public-v1)

```text
public-v1/
  index.html          App shell, sidebar, connection panel
  styles/styles.css   Design system and layout
  js/api.js           Fetch client, config, query builder
  js/components.js    Shared markup primitives and skeletons
  js/router.js        Hash routes and dynamic view imports
  js/app.js           Shell wiring
  views/              One module per endpoint page
  assets/             Local SVG placeholders
```

Set the API base URL and bearer token with the **Connection** button in the top bar. Defaults to `http://localhost:8000`.

## Design rules applied (both)

- Single font family: Helvetica Neue / Helvetica / Arial
- Flat surfaces, 2px corners only, no glassmorphism or shadows except the connection popover
- No emoji, no pills, no decorative icon set
- Green-dominant palette with sand and clay as restrained secondary tones
- Scrollbars hidden globally; smooth scrolling and IntersectionObserver reveals
- Skeleton placeholders on every data view
- Local SVG placeholder illustrations in `assets/`
- All motion respects `prefers-reduced-motion`

## Decision-support notice

The system provides crop recommendations as decision support only. Always validate advice locally with an extension officer.
