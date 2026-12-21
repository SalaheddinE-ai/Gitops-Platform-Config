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

## Demo: three admission layers

The application namespaces are labelled for Pod Security Admission
`restricted`, so every pod crosses three independent checks. Each command
below passes the layers before the one it demonstrates.

| Layer | Owner | Refuses |
|---|---|---|
| 1. Pod Security Admission `restricted` | Kubernetes | root, capabilities, missing seccomp, privilege escalation |
| 2. Kyverno `workload-baseline` | this repository | `:latest` or no tag, missing limits and requests |
| 3. Kyverno `verify-sample-microservice-signature` | this repository | images not signed (with a signed SBOM) by our CI |

```bash
export KUBECONFIG=~/.kube/kind-gitops-lab

# Layer 1: default nginx (root, no seccomp)
kubectl -n dev run demo-nginx --image=nginx:1.27
# -> violates PodSecurity "restricted:latest": runAsNonRoot != true, ...

# Layer 2: compliant pod spec, but busybox:latest without limits
kubectl -n dev run demo-latest --image=busybox:latest \
  --overrides='{"spec":{"securityContext":{"runAsNonRoot":true,"runAsUser":1000,"seccompProfile":{"type":"RuntimeDefault"}},"containers":[{"name":"demo-latest","image":"busybox:latest","command":["sleep","3600"],"securityContext":{"allowPrivilegeEscalation":false,"capabilities":{"drop":["ALL"]}}}]}}'
# -> Policy workload-baseline failed: images must use a digest or an explicit tag

# Layer 3: our own image, old unsigned digest, everything else compliant
kubectl -n dev run demo-unsigned --image=ghcr.io/salaheddine-ai/sample-microservice@sha256:185e5f4de315178f204982f951e3548e6b69caf26910559c56eba0044f6244bc \
  --overrides='{"spec":{"securityContext":{"runAsNonRoot":true,"runAsUser":1000,"seccompProfile":{"type":"RuntimeDefault"}},"containers":[{"name":"demo-unsigned","image":"ghcr.io/salaheddine-ai/sample-microservice@sha256:185e5f4de315178f204982f951e3548e6b69caf26910559c56eba0044f6244bc","securityContext":{"allowPrivilegeEscalation":false,"capabilities":{"drop":["ALL"]}},"resources":{"requests":{"cpu":"50m"},"limits":{"memory":"64Mi"}}}]}}'
# -> Policy verify-sample-microservice-signature failed: image is not signed
#    by the sample-microservice CI (ci.yml on main) ... no signatures found

# The signed image deployed by Argo CD keeps running
kubectl -n dev get pods
kubectl get policyreports -n dev
```

Result recorded on 2026-12-21: all three refusals as above; running pods
`pass` for both Kyverno policies.
