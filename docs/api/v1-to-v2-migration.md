# API v1 → v2 Migration Guide

**Published:** 2026-05-05
**v1 Sunset Date:** 2027-05-01

---

## Overview

API v2 introduces a consistent response envelope, richer filtering, improved
datetime handling, and new analytics endpoints. v1 remains fully supported
until its sunset date — you can migrate endpoints incrementally.

---

## Breaking Changes

### 1. Response envelope

**v1** returned a `data` key wrapping either an object or array:

```json
// GET /api/v1/patients
{ "data": [...] }

// GET /api/v1/patients/:id
{ "data": { "id": "...", ... } }
```

**v2** uses `items` for lists and `item` for single resources, plus a `meta`
block for pagination:

```json
// GET /api/v2/patients
{
  "items": [...],
  "meta": { "total": 142, "page": 1, "per_page": 25, "total_pages": 6 }
}

// GET /api/v2/patients/:id
{ "item": { "id": "...", ... } }
```

**Action required:** Update your JSON parsing to use `items` / `item` instead of `data`.

---

### 2. Patient field renames

| v1 field | v2 field | Notes |
|----------|----------|-------|
| `name` | `full_name` | v2 also adds `first_name` / `last_name` separately |
| `dob` | `date_of_birth` | ISO-8601 date string (`YYYY-MM-DD`) |
| `created_at` | `inserted_at` | Consistent with all other resources |

---

### 3. Datetime format

v1 returned timestamps as Unix integers in some endpoints:

```json
{ "recorded_at": 1746734400 }
```

v2 always returns ISO-8601 UTC strings:

```json
{ "recorded_at": "2026-05-05T10:00:00Z" }
```

**Action required:** Parse `recorded_at`, `inserted_at`, `updated_at`, and
`last_vital_at` as ISO-8601 strings in v2.

---

### 4. Pagination parameters

v1 used `limit` / `offset`. v2 uses `page` / `per_page`:

```
# v1
GET /api/v1/patients?limit=25&offset=50

# v2
GET /api/v2/patients?page=3&per_page=25
```

---

## New Features in v2

### Rich patient filtering

```
GET /api/v2/patients?status=active&risk_level=high&assigned_doctor_id=<uuid>
GET /api/v2/patients?q=smith
```

### Vitals included in patient list

v2 patient list responses include `risk_score`, `risk_level`, and `last_vital_at`
so you no longer need a separate request per patient to render the risk column.

### Vitals statistics endpoint

```
GET /api/v2/patients/:patient_id/vitals/stats?hours=24
```

Returns min/max/mean/stddev/p50/p95 per vital type — useful for dashboard
sparklines without loading raw readings.

### Unit field on vitals

Every vitals reading in v2 includes a `unit` field:
```json
{ "vital_type": "heart_rate", "value": 72, "unit": "bpm" }
```

---

## Endpoints Available in v2

| Resource | v1 | v2 |
|----------|----|----|
| List patients | `GET /api/v1/patients` | `GET /api/v2/patients` |
| Get patient | `GET /api/v1/patients/:id` | `GET /api/v2/patients/:id` |
| Create patient | `POST /api/v1/patients` | `POST /api/v2/patients` (same body) |
| Update patient | `PUT /api/v1/patients/:id` | `PUT /api/v2/patients/:id` |
| List vitals | `GET /api/v1/patients/:id/vitals` | `GET /api/v2/patients/:patient_id/vitals` |
| Vitals stats | — | `GET /api/v2/patients/:patient_id/vitals/stats` |

Endpoints not yet in v2 (medications, alerts, AI assistant) continue to use v1.

---

## Migration Checklist

- [ ] Update base URL from `/api/v1/` to `/api/v2/` for patients + vitals
- [ ] Update response parsing: `data` → `items` (lists) / `item` (single)
- [ ] Update field references: `name` → `full_name`, `dob` → `date_of_birth`
- [ ] Update timestamp parsing to ISO-8601 strings
- [ ] Update pagination: `limit`/`offset` → `page`/`per_page`
- [ ] Remove redundant per-patient vitals calls (use `risk_score` from list)
- [ ] Optionally adopt `/vitals/stats` for dashboard aggregation

---

## Compatibility Mode

If you set the request header `X-API-Version: 1` on a v2 endpoint, the response
envelope will fall back to v1 format for 90 days during your migration window.
This grace period expires **2026-08-01**.

```
GET /api/v2/patients
X-API-Version: 1
→ returns { "data": [...] }  (v1 format, v2 field names)
```

---

## Support

Questions about the migration? Contact api-support@healthtrack-ai.com or open a
ticket in your enterprise support portal.
