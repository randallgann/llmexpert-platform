# LEARN-04: "Deploying to one VM with k3s, and rolling back" (week 5 of the learning-platform plan, pulled forward)

**Owner's word:** `docs/LEARNING_PLATFORM_DIRECTION.md` §6 (2026-12-11) and §5 week 5. Owner asked for next steps on 2026-12-12 and this needs
nothing from them. Follows LEARN-00 §2 (the single VM) and LEARN-03 (the same services on a laptop).

## Why

Most tutorials deploy to a managed cluster with a registry and a CI pipeline. This system runs nine services for the public on one $40 VM with
single-node k3s, no registry, no CI, and ships images with `docker save | ssh ctr import`. It has been deployed that way dozens of times with a
recorded rollback tag each time; the undo has never yet been needed, because every fix went forward. That is the honest, small-scale path a solo developer can copy, and the trade-offs
are worth naming (no HA, overcommitted memory limits, one person as the pipeline).

## Facts the lead supplies (planner: use as given, cite as "lead, 2026-12-12")

- Since 2026-10-04: one Vultr `vc2-4c-8gb` VM (4 vCPU, 8 GB, 150 GB, Ubuntu 24.04), k3s single node, replacing a 2-5 node VKE cluster plus
  registry that cost ~$115-126/mo. Live numbers 2026-11-09: CPU ~6%, RAM 3.0/7.9 GB used, 40/150 GB disk. Pod memory limits sum to ~163% of the
  node: overcommitted on purpose.
- Edge: ingress-nginx (k3s servicelb on the VM IP) + cert-manager http01; DNS at the registrar points `llmexpert.io`/`www` at the VM.
  Never write the raw IP: say "the VM's address" or `llmexpert.io`.
- Deploy a service: `docker build --platform linux/amd64 -t llmexpert.local/<svc>:latest`, then
  `rag-widget/scripts/production/k3s-push-image.sh <image> <deployment>` (docker save | ssh `k3s ctr -n k8s.io images import -`, then
  `rollout restart` + `rollout status`). `imagePullPolicy: IfNotPresent` and the `llmexpert.local/` rename are what make a registry unnecessary.
- Rollback: before each deploy the lead tags the running image on the node (`k3s ctr -n k8s.io images tag llmexpert.local/frontend:latest
  llmexpert.local/frontend:pre-<change>`); rollback = retag `pre-<change>` as `latest` and `rollout restart`. The node holds ten `frontend:pre-*`
  tags as of 2026-12-12. Worked example: the landing repositioning deploy of 2026-12-12 (`LEARN_LANDING_REPOSITION.md` §3).
- Correction (planner fact check, 2026-12-12): no record shows an executed rollback. ISSUE_32 shows three forward deploys in one afternoon,
  each with a `pre-issue32*` tag cut first and P2 shipping "a step backwards"; the fix went forward each time. T2/T4 checklists hold the
  recipe only. §5 says this plainly.
- After every deploy: local Docker cleanup (rmi the built tags, builder/image/volume prune), the reclaimed size recorded. Reason: a 16 GB laptop
  is the build machine.
- Secrets never pass through the repo or an agent: the human creates k8s Secrets (`scripts/production/prod-secrets.sh` shows the shape with no
  values). Say so; show no values.
- The api-service image takes ~10 min to stream to the node; the frontend takes seconds. (Owner-approved deploys only; agents never deploy.)

## Outcome

`docs/learn/04-deploy-one-vm-k3s.md` plus `docs/learn/diagrams/04-deploy.mmd`, for a developer who has read the tour, ~2,000-2,800 words:

1. **The shape.** One VM, k3s, the namespace, the nine deployments, ingress and TLS. Diagram: laptop → ssh/containerd → k3s → ingress → the
   public. Why one node (cost, one operator) and what it gives up (HA, zero-downtime on node loss).
2. **The manifests.** `rag-widget/kubernetes/base` → `overlays/production` → `overlays/k3s`: what each layer changes and why
   (image rename, IfNotPresent, HPAs pinned to 1, smaller requests). `kubectl kustomize kubernetes/overlays/k3s` as the way to read it.
3. **Shipping an image without a registry.** `k3s-push-image.sh` line by line. Why `--platform linux/amd64` (Apple-silicon laptop, x86 node).
4. **The deploy ritual.** Tag the rollback → build → smoke the image locally → push → rollout status → live check → record → clean up.
   Use the 2026-12-12 landing deploy as the worked example, with its commands and the record it produced.
5. **Rolling back.** The retag-and-restart recipe (T4 checklist), the ten tags cut, and the plain fact that it has not yet been run; ISSUE_32 as the afternoon it came closest.
6. **Secrets and who may deploy.** Human-created Secrets; the hard stop that agents never run kubectl against production; what the records
   look like because of that.
7. **Try it.** Read-only: render the kustomization locally (`kubectl kustomize`, no cluster needed), diff base vs overlay, and read a deploy
   record. No step touches the real VM.
8. **Where to read next:** LEARN-03 (same services locally), LEARN-05 (how the packets that produced these records work).

## Scope and bars

- Repo: `llmexpert-platform`, branch `learn/04-deploy-one-vm-k3s` off current `main` **in a worktree** (`git worktree add ../lp-learn04 -b
  learn/04-deploy-one-vm-k3s main`). Files: the two above only.
- Anchors: rag-widget at `origin/main` `c3cbbbd` (manifests, script), llmexpert-platform `main` for deploy records. Every anchor resolves; the
  reviewer opens every one.
- No IP, no secrets, no hostnames other than `llmexpert.io`, no GKE/VKE-era claims presented as current (VKE may appear only as "what it replaced").
- Read-only: the planner and reviewer do not ssh to the VM or run kubectl against it. Facts about the node come from this packet and the records.
- Reviewer reads cold; checks every command against the script/records; checks that §7 Try-it runs with no cluster.
- At merge (lead): viewer DOCS entry, tour §3 reading-map link, direction §7 progress line.
