# Supply chain security

**Question answered:** how does the cluster know that the image it is about
to run is the one our CI built, tested and scanned, and not something pushed
from a laptop, a fork or a compromised registry account?

## Chain of trust

```
sample-microservice CI (main)                       Cluster
─────────────────────────────                       ───────
tests · Gitleaks · Trivy gate
        │
docker build ──► Syft ──► SBOM (CycloneDX)
        │
push to GHCR (digest)
        │
cosign sign  ──── GitHub OIDC token ──► Fulcio certificate
cosign attest (SBOM)                    "ci.yml @ refs/heads/main"
        │                                      │
        │                               Rekor transparency log
        ▼
GitOps PR (digest) ──► Argo CD ──► Pod ──► Kyverno admission
                                            ├─ signature from that identity?
                                            ├─ signed SBOM attestation?
                                            └─ workload baseline?
```

| Control | Tool | Where |
|---|---|---|
| Software bill of materials | Syft, CycloneDX JSON | CI, every run (artifact) and attached to each image |
| Image signature | Cosign **keyless** (Sigstore Fulcio + Rekor) | CI on `main` |
| SBOM attestation | `cosign attest --type cyclonedx` | CI on `main` |
| Admission check | Kyverno `ImageValidatingPolicy` | `security/policies/verify-image-signature.yaml` |
| Workload rules | Kyverno `ValidatingPolicy` | `security/policies/workload-baseline.yaml` |

**Why keyless:** there is no private key to generate, store as a secret,
rotate or leak. Sigstore issues a 10-minute certificate to the GitHub Actions
OIDC identity of the run, the signature is recorded in the public Rekor log,
and the policy trusts the *identity* (repository, workflow file, branch).

## Workload baseline (Deny)

In `dev`, `staging` and `prod`, a pod (and the Deployment that creates it) is
refused unless:

- every image uses a digest or an explicit tag, never `:latest` or no tag;
- it runs as non-root;
- `allowPrivilegeEscalation: false` on every container;
- every container has a memory limit and a CPU request.

## Rollout of the signature policy

The image running before this change was built before signing existed. The
policy therefore starts in **Audit**:

1. Merge; Kyverno reports violations in PolicyReports, nothing is blocked.
2. Merge the app change: the next image is signed and attested; its GitOps
   PR deploys it.
3. Check that the running image passes (`kubectl -n dev get policyreports`).
4. Switch `validationActions` to `[Deny]` and `failurePolicy` to `Fail`.

Done on 2026-12-21: the signed image passed both checks (signature and SBOM
attestation) in the PolicyReports, then the policy was enforced. The older,
unsigned ReplicaSets still show `fail`: rolling back to them is now refused.

**Fail-closed trade-off:** when GHCR or Sigstore does not answer in time
(seen on the lab connection: `dial tcp ... i/o timeout`), the pod is refused
and its controller retries. A deployment can be slower on a bad network; an
unchecked image can never run.

## Lesson learned: the identity is case-sensitive

The first signed image was refused in Audit with `expected SAN value to match
regex ".../sample-microservice/...", got ".../Sample-Microservice/..."`. The
certificate carries the repository name exactly as GitHub stores it, while
GHCR always lowercases image paths. The policy now uses the exact name. Audit
mode caught it before it could block a deployment.

## Demo

```bash
export KUBECONFIG=~/.kube/kind-gitops-lab

# 1. Baseline: a default nginx pod runs as root and has no limits -> refused
kubectl -n dev run demo-nginx --image=nginx:1.27

# 2. Signature: the old, unsigned image of our own service, with a compliant
#    pod spec, so only the signature check can refuse it
kubectl -n dev run demo-unsigned \
  --image=ghcr.io/salaheddine-ai/sample-microservice@sha256:185e5f4de315178f204982f951e3548e6b69caf26910559c56eba0044f6244bc \
  --overrides='{"spec":{"securityContext":{"runAsNonRoot":true,"runAsUser":1000},
    "containers":[{"name":"demo-unsigned",
      "image":"ghcr.io/salaheddine-ai/sample-microservice@sha256:185e5f4de315178f204982f951e3548e6b69caf26910559c56eba0044f6244bc",
      "securityContext":{"allowPrivilegeEscalation":false},
      "resources":{"requests":{"cpu":"50m"},"limits":{"memory":"64Mi"}}}]}}'

# 3. The signed image from CI is admitted (it is what Argo CD runs)
kubectl -n dev get pods -l app=sample-microservice

# Reports
kubectl get policyreports -A
```

Expected: (1) and (2) are denied with the policy messages; in Audit mode (2)
is admitted and appears as `fail` in the PolicyReport of `dev`.
