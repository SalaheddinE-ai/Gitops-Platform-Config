# Alert runbook

Every alert links here through its `runbook_url` annotation. Each section says
what the alert means, how to confirm it, and what to do.

```bash
export KUBECONFIG=~/.kube/kind-gitops-lab
```

## SLOAvailabilityFastBurn

**Meaning:** more than 7.2 % of requests return 5xx over both the last hour and
the last 5 minutes. At this rate 2 % of the 28-day error budget is gone in one
hour.

**Confirm:** Grafana → dashboard *sample-microservice – SLO* → panel
*Requests and errors per second*; then the *Error logs* panel, or in Explore:

```logql
{app="sample-microservice", namespace="prod", level=~"50|60"}
```

**Act:** if a release went out recently, roll back by reverting the image
promotion commit in this repository (`git revert`, then push). Argo CD
redeploys the previous image in about 3 minutes.

## SLOAvailabilityMediumBurn

Same as above with a 6 h / 30 min window (burn rate 6). Less urgent, still
pages: the budget would be gone in under 5 days.

## SLOAvailabilitySlowBurn

Burn rate 1 over 3 days: the service is on track to use its whole budget.
Open an issue; no immediate action.

## SLOLatencyFastBurn

**Meaning:** more than 72 % of requests take longer than 300 ms (5 % budget ×
14.4). Check `p95 latency` on the SLO dashboard, CPU throttling
(`kubectl -n prod top pods`) and whether the HPA is at its maximum
(`kubectl -n prod get hpa`).

## SLOLatencySlowBurn

Latency budget burning 6× too fast over 6 hours. Investigate during working
hours.

## SampleMicroserviceDown

**Meaning:** no pod of the service can be scraped.

```bash
kubectl -n prod get pods,endpoints
kubectl -n prod describe pods -l app=sample-microservice | sed -n '/Events:/,$p'
```

Usual causes: image pull failure, crash loop (see the pod logs in Grafana),
NetworkPolicy change blocking Prometheus.

## ArgoCDAppUnhealthy

An Argo CD application has been `Degraded` or `Missing` for 10 minutes.

```bash
kubectl -n argocd get applications
kubectl -n argocd get application <name> -o jsonpath='{.status.conditions}'
```

## ArgoCDAppOutOfSync

The cluster has differed from Git for 15 minutes: a sync keeps failing, or
someone changed a resource by hand and self-heal cannot fix it. Check the sync
error as above; never fix it with `kubectl edit`, fix Git.

---

# Demo: trigger and resolve an alert (dev)

Fault injection is enabled only in `dev` (`FAULT_INJECTION=true`).
`/simulate/error?rate=0.5` makes half of the following requests fail with 500
for 10 minutes; `/simulate/reset` stops it.

```bash
kubectl -n dev port-forward svc/sample-microservice 8080:80 &
curl -s "localhost:8080/simulate/error?rate=0.5&minutes=10"

# Traffic generator (Ctrl+C to stop)
while true; do curl -s -o /dev/null localhost:8080/; sleep 0.2; done
```

What to show:

1. **Grafana → SLO dashboard (Environment = dev):** error ratio crosses the
   7.2 % red line, burn rate goes above 14.4.
2. **Prometheus → Alerts:** `SLOAvailabilityFastBurn` goes Pending, then Firing
   after 2 minutes. (The 1 h window needs enough bad requests: with 50 % errors
   this takes about 10 minutes.)
3. **Discord:** the alert arrives.
4. **Grafana → Error logs:** the injected errors, with their request ids.
5. `curl -s localhost:8080/simulate/reset`: errors stop, the 5 m window drops
   below the threshold and Discord receives **RESOLVED**.
