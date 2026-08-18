# Self-Hosting the Platform — Hardware Sizing & Migration Notes

> **Purpose:** Replace the Vultr VKE cluster (~$50–100/mo) with a used rack server in the
> office, run as a learning lab. This document captures the measured resource footprint of
> the current deployment, the hardware that footprint implies, and the migration work
> required.
>
> **Status:** Analysis / not yet executed. Written 2026-08-09.
> **Source of truth:** `rag-widget/terraform/production/` and `rag-widget/kubernetes/`
> as committed. The live cluster was unreachable at the time of writing —
> `*.vultr-k8s.com` resolves to `127.0.0.1`, so the API-server DNS is dead and no live
> `kubectl top` numbers were available. Everything below is from the as-committed config.

---

## 1. Current Vultr footprint

### Node pool

From `rag-widget/terraform/production/variables.tf`:

| Setting | Value |
|---|---|
| `node_plan` | `vc2-4c-8gb` (4 vCPU / 8 GB) |
| `min_node_count` | 2 |
| `max_node_count` | 5 (autoscaler enabled) |
| `vultr_region` | `ord` (Chicago — chosen for latency to GCP `us-central1`) |
| `k8s_version` | `v1.34.5+1` |

**Floor: 8 vCPU / 16 GB. Ceiling: 20 vCPU / 40 GB.**

Also provisioned by Terraform: a Vultr container registry (`ragwidgetprod`, `start_up`
plan) — note that the production manifests actually pull from Docker Hub
(`ganntek/llmexpert.io:*`), so this registry appears unused.

### Workload resource requests / limits

From `rag-widget/kubernetes/base/` and `rag-widget/kubernetes/production/`:

| Workload | Replicas | CPU req | Mem req | CPU limit | Mem limit | Source |
|---|---|---|---|---|---|---|
| postgres (StatefulSet) | 1 | 500m | 2 Gi | 2000m | 4 Gi | `production/postgres-prod.yml` |
| qdrant | 1 | 500m | 1 Gi | 1000m | 2 Gi | `production/qdrant-prod.yml` |
| api-service (HPA 1–5) | 1 | 250m | 512 Mi | 1000m | 1 Gi | `production/api-service-prod.yml` |
| chat-copilot | 1 | 250m | 512 Mi | 1000m | 1 Gi | `production/chat-copilot-prod.yml` |
| youtube-transcriptor (HPA 1–10) | 1 | 500m | 1 Gi | 1000m | 2 Gi | `production/youtube-transcriptor-prod.yml` |
| apisix gateway (HPA 2–5) | 2 | 500m | 512 Mi | 2000m | 1 Gi | `base/apisix.yml` |
| apisix etcd (StatefulSet) | 1 | 100m | 128 Mi | 500m | 512 Mi | `base/apisix-etcd.yml` |
| mcp-shim (HPA 2–5) | 2 | 100m | 192 Mi | 600m | 512 Mi | `base/mcp-shim.yml` |
| redis (StatefulSet) | 1 | 100m | 256 Mi | 500m | 1 Gi | `production/redis-prod.yml` |
| frontend / landing | 1 | 100m | 128 Mi | 500m | 256 Mi | `production/frontend-prod.yml` |
| fluentd (DaemonSet) | per node | 100m | 200 Mi | 100m | 512 Mi | `production/monitoring.yml` |
| **Total (steady state)** | | **~2.9 vCPU** | **~6.2 Gi** | ~10 vCPU | ~13 Gi | |

Add ingress-nginx, cert-manager, metrics-server, CNI, and kubelet overhead:
**~4 vCPU / 8 GB requested** to schedule the whole platform.

The namespace `ResourceQuota` (`production/security-policies.yml`) caps this at
**8 CPU / 16 Gi requests, 16 CPU / 32 Gi limits, 200 Gi storage** — that is the intended
design ceiling, and it matches the 2-node floor almost exactly.

### Persistent storage

| PVC | Size | StorageClass |
|---|---|---|
| postgres | 50 Gi | `local-path` |
| qdrant | 30 Gi | `local-path` |
| backup | 50 Gi | `vultr-block-storage` |
| apisix etcd | 8 Gi | (default) |
| chat-copilot | 5 Gi | `standard` |
| redis | 5 Gi | (default) |
| **Total** | **148 Gi** | quota'd at 200 Gi |

Plus the transcriptor's **10 Gi ephemeral-storage limit per pod**. Under HPA it scales to
10 replicas → up to **100 Gi of node scratch space** during a large batch. This is the
easiest requirement to overlook when sizing local disk.

### Two things that make migration easier than expected

1. **postgres and qdrant already use `storageClassName: local-path`** — node-local disk,
   not Vultr block storage. Only the backup PVC is Vultr-specific.
2. **TLS is already DNS-01** (`production/certificate-dns01.yml` + `letsencrypt-issuer.yml`),
   so certificate issuance and renewal do **not** require inbound port 80 from the public
   internet. That removes the usual home/office-hosting blocker.

---

## 2. Hardware target

**16+ cores, 128 GB RAM, ~1 TB NVMe/SSD mirrored.**

That is roughly 4× the RAM actually needed today, which is intentional: the headroom is
what allows Proxmox + a 3-node k8s VM cluster + a local Whisper/LLM model, rather than one
cramped single node.

### Recommended — single-socket Dell R640 (1U) or R740xd (2U) · ~$700–1,200 used

- 1× Xeon Gold 6138 (20c/40t) or Xeon Silver 4214. **Single socket deliberately** — it
  roughly halves idle power versus a dual-socket config, and core count is not the
  constraint here.
- 128 GB DDR4 RDIMM (8× 16 GB). Used registered DDR4 runs ~$1.50/GB; this is the cheap
  part of the build.
- 2× 1 TB NVMe (the R740xd offers an NVMe backplane) or 2× 1.92 TB SATA SSD, mirrored.
- iDRAC9 Enterprise for out-of-band console — worth the premium the first time the node
  fails to boot.
- Idle ~100–130 W → **≈$12–15/mo** at $0.13/kWh.

### Budget — Dell R730 / R730xd (2U) · ~$350–550 used

- 2× E5-2680v4 (28c/56t total), or a single E5-2690v4 to cut power.
- 128 GB DDR4.
- PERC H730 flashed to HBA/IT mode if using ZFS. NVMe only via a PCIe adapter card.
- Idle ~150–200 W → **≈$17–25/mo**.
- **Loud.** R730 fans in an occupied office are noticeable.

### GPU option — kills the Replicate dependency

`youtube-video-transcriptor/transcriber-deployment.yaml` already contains a GPU variant
requesting `nvidia.com/gpu: 1` (4 CPU / 16 Gi req, 8 CPU / 24 Gi limit). Running
faster-whisper locally on an RTX 3060 12 GB or Tesla P40 would eliminate Replicate
entirely — including the credit-throttle batch failures documented previously
(under $5 credit ⇒ 6 predictions/min ⇒ silent empty transcripts).

The **R730 (2U) takes GPU riser kits** and is the practical choice for this. R640/R740xd
are much fussier — low-profile cards only, or the specific 740xd GPU SKU. This is the main
argument for choosing the older 2U box.

### Avoid

- Anything pre-Broadwell (DDR3 — poor performance per watt, and RAM is harder to source).
- 1U dual-socket if the rack sits anywhere near where you work.

---

## 3. Counterpoint — do you want a rack server at all?

At ~4 vCPU / 8 GB of actual requested load, a single **Minisforum MS-01** (i9-13900H,
96 GB, dual NVMe, 10 GbE, ~$1,100 built) would run the entire platform at **~20 W idle,
about $2/mo**, and would beat any of these used Xeons on single-thread performance — which
is what the Node and .NET workloads here actually care about.

If the only goal were "stop paying Vultr," that is the better machine.

The rack server wins on ECC memory, iDRAC/IPMI, hot-swap bays, redundant PSUs, and the
fact that you actually learn enterprise hardware. For a stated *learning lab*, that is a
legitimate reason to buy the Dell — just go in knowing the trade is ~$15/mo in power plus
fan noise in exchange for the education, not the theoretical maximum saving.

---

## 4. Migration work

Ordered roughly by effort.

1. **Replace GCP Pub/Sub + GCS — the big one.**
   Terraform provisions 5 Pub/Sub topics (`video-processing-requests/progress/results-prod`,
   `upload-processing-requests-prod`, `url-processing-requests-prod`), matching
   subscriptions, and 3 GCS buckets (`rag-widget-prod-uploads`, `-transcriptions`,
   `-audio-chunks`). The transcriptor pipeline depends on all of it.
   Either leave these in GCP (a few dollars/month, minimal work) or swap for NATS + MinIO
   in-cluster. This is the single largest chunk of actual engineering.

2. **StorageClass swap.** `vultr-block-storage` on the backup PVC
   (`production/backup-restore.yml`) → `local-path` or an NFS class. Everything else is
   already `local-path` / `standard`.

3. **Ingress and public reachability.** `production/ingress-prod.yml` binds `llmexpert.io`
   and `www.llmexpert.io`. On an office ISP, prefer a **Cloudflare Tunnel** over
   port-forwarding 443 (dynamic IP, inbound port blocking, and not exposing the rack
   directly). Since certs are already DNS-01, this works cleanly with no inbound :80.

4. **Container registry — nothing to do.** Production images come from Docker Hub
   (`ganntek/llmexpert.io:*`). The Vultr registry in Terraform is unused by the prod
   manifests.

5. **Kubernetes distribution.**
   - Fastest path: **k3s single-node.** It ships the `local-path` provisioner your
     manifests already assume. Disable the bundled Traefik and install ingress-nginx.
   - Better lab: **Proxmox + 3 VMs running k3s**, for real multi-node behavior, drain/
     upgrade practice, and HA experimentation.

6. **Housekeeping.** `rag-widget/terraform/production/terraform.tfvars` contains the live
   Vultr API key in plaintext. It is **not** tracked by git (verified — gitignored), so
   nothing leaked. Rotate/revoke it when the cluster is torn down.

---

## 5. Sizing summary

| Dimension | Needed today | Buy |
|---|---|---|
| CPU | ~4 vCPU requested, ~10 vCPU at limits | 16–20 physical cores |
| Memory | ~8 GB requested, ~13 GB at limits | 128 GB |
| Persistent disk | 148 Gi | 1 TB usable, mirrored NVMe/SSD |
| Ephemeral/scratch | up to 100 Gi under transcriptor HPA | included in the above |
| Network | 1 GbE is sufficient | onboard 1 GbE; 10 GbE optional |
| GPU | none (Replicate API) | optional — enables local Whisper |
