# Service Level Objectives – sample-microservice

## Why SLOs

An SLO turns "the service should be reliable" into a number that can be
measured, alerted on and traded off against release speed. The difference
between 100 % and the SLO is the **error budget**: the amount of failure the
service is allowed before reliability work takes priority over new features.

## Scope

- Service: `sample-microservice` in `prod` (dev and staging are measured the same
  way, but only `prod` pages).
- Requests counted: every HTTP request **except** `/metrics` and `/health`
  (Prometheus scrapes and Kubernetes probes are not user traffic).
- Window: **28 days rolling**. Prometheus keeps 3 days of data on this lab, so
  the dashboards show the budget consumed over the retention window and the
  alerts use the burn-rate method below, which only needs short windows.

## SLIs and SLOs

| SLI | Definition (PromQL source) | SLO | Error budget (28 d) |
|---|---|---|---|
| **Availability** | `1 - (5xx requests / all requests)` from `http_requests_total` | **99.5 %** | 0.5 % of requests, ≈ 3 h 22 min of full outage |
| **Latency** | share of requests served in **≤ 300 ms**, from the `http_request_duration_seconds` histogram (bucket `le="0.3"`) | **95 %** | 5 % of requests slower than 300 ms |

The recording rules live in [`monitoring/rules/slo-recording-rules.yaml`](../monitoring/rules/slo-recording-rules.yaml).

## Alerting: multi-window, multi-burn-rate

A **burn rate** of 1 means the budget is consumed exactly at the end of the
window; a burn rate of 14.4 means it would be gone in 2 days. Each alert needs
a **long window** (is it significant?) **and** a short window (is it still
happening?), so it fires fast on big incidents and resolves fast after the fix.

| Alert | Burn rate | Long / short window | Budget used when it fires | Severity |
|---|---|---|---|---|
| `SLOAvailabilityFastBurn` | 14.4 | 1 h / 5 m | 2 % | critical (page) |
| `SLOAvailabilityMediumBurn` | 6 | 6 h / 30 m | 5 % | critical (page) |
| `SLOAvailabilitySlowBurn` | 1 | 3 d / 6 h | 10 % | warning (ticket) |
| `SLOLatencyFastBurn` | 14.4 | 1 h / 5 m | 2 % | critical |
| `SLOLatencySlowBurn` | 6 | 6 h / 30 m | 5 % | warning |

Threshold = burn rate × (1 − SLO). For availability, 14.4 × 0.005 = **7.2 %
of requests failing**. Source: Google SRE Workbook, chapter "Alerting on SLOs".

## Error budget policy

| Budget left | Action |
|---|---|
| > 50 % | Normal delivery |
| 10–50 % | Releases continue; every incident gets a post-mortem |
| < 10 % | Only fixes and reliability work are promoted to `prod` |
| Exhausted | Promotion PRs to `prod` are frozen until the budget recovers |

## Routing

Alertmanager sends every alert except `Watchdog` to Discord. `critical`
alerts repeat every hour, `warning` every 4 hours. A `critical` alert mutes the
`warning` alerts of the same namespace (inhibition), so one incident produces
one notification.
