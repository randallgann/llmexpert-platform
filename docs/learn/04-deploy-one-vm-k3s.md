# 04. Deploying to one VM with k3s, and rolling back

*For a developer who has read [the tour](./00-tour.md), especially its deploy path (§2.4), and ideally [walkthrough 03](./03-run-it-locally.md),
which runs these same services on a laptop. This page is about the other machine: the one the public reaches.* Anchors are pinned at
rag-widget [`c3cbbbd`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506) for the manifests and the push script; deploy records are the packets in this repo's
[`docs/milestones/`](../milestones/README.md). Facts about the node itself (its size, what it costs, how full it is) come from the lead's
records, cited as "lead, 2026-12-12". Nobody writing or reviewing this page logged into the VM or ran `kubectl` against it, and §7 does not either.

```mermaid
%% Source: docs/learn/diagrams/04-deploy.mmd
flowchart LR
    subgraph laptop[the laptop, 16 GB, Apple silicon]
        BUILD[docker build --platform linux/amd64<br/>llmexpert.local/svc:latest]
        SAVE[docker save]
        KUBECTL[kubectl, kubeconfig for the node<br/>rollout restart + rollout status]
    end
    subgraph vm[one Vultr VM, 4 vCPU / 8 GB, Ubuntu 24.04]
        SSH[ssh root@llmexpert.io]
        CTR[k3s ctr -n k8s.io images import<br/>containerd image store<br/>latest + pre-* rollback tags]
        subgraph k3s[k3s, namespace rag-widget]
            DEP[9 Deployments, 1 StatefulSet<br/>imagePullPolicy IfNotPresent]
            SEC[Secrets, created by the human<br/>never in the repo]
        end
        LB[servicelb on the VM address]
        NGX[ingress-nginx]
        CM[cert-manager, http01<br/>llmexpert-tls]
    end
    DNS[DNS at the registrar<br/>llmexpert.io, www]
    PUB((the public))
    BUILD --> SAVE --> SSH --> CTR
    CTR -. restart picks up the tag .-> DEP
    KUBECTL --> DEP
    SEC --> DEP
    PUB --> DNS --> LB --> NGX --> DEP
    CM --> NGX
```

## 1. The shape

Most deployment tutorials assume a managed cluster, a container registry and a CI pipeline. This system serves the public from **one
virtual machine**: a Vultr `vc2-4c-8gb` (4 vCPU, 8 GB RAM, 150 GB disk, Ubuntu 24.04) running single-node **k3s**, since 2026-10-04. It
replaced a two-to-five node managed Kubernetes cluster plus a private registry that together cost about $115 to $126 a month; the VM is
about $40 (lead, 2026-12-12). On 2026-11-09 the node was using about 6% CPU, 3.0 of 7.9 GB of memory and 40 of 150 GB of disk (lead).

Everything lives in one namespace, `rag-widget`. The rendered manifests (§7 shows how to render them) contain **nine Deployments**:
`api-service`, `frontend`, `postgres`, `qdrant`, `redis`, `chat-copilot-webapi`, `youtube-video-transcriptor`, `apisix-gateway` and
`mcp-shim`, plus one StatefulSet for the gateway's etcd. The edge is **ingress-nginx**, exposed by k3s's built-in servicelb on the VM's
address, and **cert-manager** answers Let's Encrypt's http01 challenge for the certificate. DNS at the registrar points `llmexpert.io` and
`www` at the VM (lead). The ingress rules are in
[`ingress-prod.yaml`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/overlays/production/ingress-prod.yaml#L86): `/api` and the dashboard paths go to api-service, `/v1`
and `/mcp` go to the APISIX gateway ([lines 101 and 111](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/overlays/production/ingress-prod.yaml#L101-L111)), and `/` falls
through to the marketing site. The certificate is requested by the
[`cert-manager.io/cluster-issuer` annotation](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/overlays/production/ingress-prod.yaml#L29) against the
[`letsencrypt-prod` ClusterIssuer](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/overlays/production/ingress-prod.yaml#L6-L19) and stored as
[`llmexpert-tls`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/overlays/production/ingress-prod.yaml#L78-L83).

**Why one node.** Cost, and one operator. A single developer shipping by hand gets little from a control plane that survives node loss, because the same person is also the pipeline and the on-call. What it gives up is real and worth
saying out loud: there is **no high availability**. If the VM dies, the site is down until it is rebuilt from the manifests, the Secrets
and the database backup. There is no zero-downtime node replacement, and the memory limits are **overcommitted on purpose**: the
rendered limits for the nine deployments' main containers add up to roughly 12 GiB on a node with 7.9 GB, and the lead's count of
everything scheduled on the live node, ingress and cert-manager included, is about 163% (lead, 2026-12-12). It works because the services idle far below their limits, and would stop working the day they all spiked together.

| Deployment | memory limit in the k3s render | from |
|---|---|---|
| postgres | 4Gi | [production overlay](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/overlays/production/kustomization.yaml#L437-L445) |
| qdrant | 2Gi | [production overlay](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/overlays/production/kustomization.yaml#L461-L469) |
| youtube-video-transcriptor | 2Gi | [production overlay](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/overlays/production/kustomization.yaml#L515-L523) |
| api-service | 1Gi | [production overlay](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/overlays/production/kustomization.yaml#L70-L78) |
| chat-copilot-webapi | 1Gi | [production overlay](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/overlays/production/kustomization.yaml#L488-L496) |
| redis | 1Gi | [production overlay](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/overlays/production/kustomization.yaml#L542-L550) |
| apisix-gateway | 512Mi | [base](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/base/apisix.yml) |
| frontend | 256Mi | [production overlay](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/overlays/production/kustomization.yaml#L390-L398) |
| mcp-shim | 256Mi | [base](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/base/mcp-shim.yml) |

## 2. The manifests: three layers

The manifests are plain Kubernetes YAML composed with kustomize, in three layers under `rag-widget/kubernetes/`. Each layer exists for a
different reason, and reading them in order is the fastest way to understand what the single node changed.

**`base/`** is the application: the eleven resource files listed in
[`base/kustomization.yaml`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/base/kustomization.yaml#L4-L15), one per service plus the network policies, and a
[`configMapGenerator`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/base/kustomization.yaml#L22-L33) that turns the APISIX config and route JSON into a ConfigMap, so
the gateway's routes are versioned files rather than hand edits. Base was written for a laptop: every app image is a bare local name
such as [`rag-widget-api-service:latest`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/base/api-service.yml#L52-L53) with `imagePullPolicy: Never`, the gateway and the
shim run [two replicas](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/base/apisix.yml#L20) with HPAs that scale to five
([apisix](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/base/apisix.yml#L110-L119), [mcp-shim](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/base/mcp-shim.yml#L82-L91),
[api-service](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/base/api-service.yml#L281-L290)). Two details of base matter for deploys. api-service has an
[init container](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/base/api-service.yml#L21-L31) that runs the compiled migration runner before the app starts, so a deploy
that carries a migration applies it on the way up. And chat-copilot's data volume is
[ReadWriteOnce](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/base/chat-copilot-webapi.yml#L7-L8), which is why the tour says that service is scaled to zero and back
rather than rolled: a rolling restart would try to attach the volume to two pods at once.

**`overlays/production/`** is "this runs on the internet". It sets the [namespace](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/overlays/production/kustomization.yaml#L7),
adds the [namespace, configmap, ingress and service account](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/overlays/production/kustomization.yaml#L12-L16), and replaces
the whole environment block of api-service with the production one
([lines 85 to 359](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/overlays/production/kustomization.yaml#L85-L359)), where every credential is a `secretKeyRef` and every
public setting a `configMapKeyRef`. It also carries the history: the
[`images:` block](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/overlays/production/kustomization.yaml#L25-L43) still renames images to the old private registry, the
[first patch](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/overlays/production/kustomization.yaml#L49-L60) still adds a registry pull secret to every Deployment, and
pull policies are [`Always`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/overlays/production/kustomization.yaml#L67-L69). It is left in place so the next layer is a small, readable diff.

**`overlays/k3s/`** is "this runs on one small node with no registry". Its
[header comment](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/overlays/k3s/kustomization.yaml#L1-L15) says everything the file does, and the file does only that:

- **Image rename.** Each registry name becomes [`llmexpert.local/<name>`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/overlays/k3s/kustomization.yaml#L24-L39). There is no server called `llmexpert.local`; it is only a name containerd stores and matches on the node.
- **No pull.** The [pull secret is removed](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/overlays/k3s/kustomization.yaml#L43-L47) from every Deployment and the five app
  images get [`imagePullPolicy: IfNotPresent`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/overlays/k3s/kustomization.yaml#L49-L55), including api-service's
  [migration init container](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/overlays/k3s/kustomization.yaml#L57-L63). `IfNotPresent` on a fixed tag is the whole trick: the
  kubelet uses whatever `llmexpert.local/api-service:latest` is in the node's image store, and never tries to pull.
- **One of everything.** Every HPA is pinned to [min 1, max 1](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/overlays/k3s/kustomization.yaml#L77-L85), the gateway and
  shim drop to [one replica](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/overlays/k3s/kustomization.yaml#L87-L93), and postgres, qdrant, the gateway and the transcriptor
  get [smaller requests](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/overlays/k3s/kustomization.yaml#L95-L140) so the scheduler can place them all on 8 GB. The limits
  stay as production set them, which is the overcommit from §1.
- **Keep the real Secret.** Base ships a placeholder `postgres-secret`; the overlay
  [deletes it from the render](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/overlays/k3s/kustomization.yaml#L66-L74) so that applying the overlay can never overwrite
  the real one.
- **What was never committed.** The transcriptor's cookie and proxy Secrets were found by diffing a cluster backup against the rendered
  manifests and are now [in the overlay](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/overlays/k3s/kustomization.yaml#L128-L176), optional so the pod starts without them.

Rendered at `c3cbbbd`, the k3s overlay is 42 objects: 9 Deployments, 1 StatefulSet, 3 HPAs all at 1/1, 11 Services, 4 PersistentVolumeClaims,
4 NetworkPolicies, 3 Ingresses, the configure Job, the ClusterIssuer, the Namespace, two ConfigMaps and two ServiceAccounts. Every one of its
eleven `imagePullPolicy` lines says `IfNotPresent`, and it contains no `imagePullSecrets` where the production render has nine.

## 3. Shipping an image without a registry

A registry is a place to put an image so a node can pull it. With one node you can skip the middle: put the image straight into the node's
containerd. That is all [`k3s-push-image.sh`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/scripts/production/k3s-push-image.sh) does, in 30 lines.

```bash
# scripts/production/k3s-push-image.sh, abridged; see the anchors for the exact lines
K3S_HOST="${K3S_HOST:-root@llmexpert.io}"                 # line 17
KUBECONFIG="${KUBECONFIG:-$HOME/.kube/llmexpert-k3s}"     # line 18
IMAGE="${1:?usage: $0 <image> [deployment]}"              # line 21
docker save "$IMAGE" | ssh "$K3S_HOST" 'k3s ctr -n k8s.io images import -'   # line 25
if [ -n "$DEPLOYMENT" ]; then
    kubectl -n rag-widget rollout restart "deployment/$DEPLOYMENT"            # line 28
    kubectl -n rag-widget rollout status  "deployment/$DEPLOYMENT" --timeout=300s   # line 29
fi
```

Line by line:

- [Lines 17 and 18](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/scripts/production/k3s-push-image.sh#L17-L18): the SSH target defaults to the site's own hostname, and `kubectl`
  is pointed at a kubeconfig for the node. Both are overridable, neither is in the repo.
- [Line 25](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/scripts/production/k3s-push-image.sh#L25) is the deploy. `docker save` writes the image as a tar stream to stdout; `ssh`
  carries it to the node; `k3s ctr -n k8s.io images import -` reads the stream from stdin into containerd's `k8s.io` namespace, which is the
  image store the kubelet looks in. Nothing is written to disk on the laptop. The api-service image takes about ten minutes to stream;
  the frontend takes seconds (lead, 2026-12-12).
- [Lines 28 and 29](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/scripts/production/k3s-push-image.sh#L28-L29): if a deployment name was given, restart it and wait up to five
  minutes for the rollout. The restart is what makes the new image live, because the pod template did not change: the tag is still
  `latest`, but `latest` on the node now points at the image just imported, and `IfNotPresent` uses it.

**Why `--platform linux/amd64`.** The build machine is an Apple-silicon laptop, which builds `arm64` images by default. The node is x86.
An `arm64` image imports fine and then fails to start with an exec format error, so every build command in the records says
`docker build --platform linux/amd64 -t llmexpert.local/<svc>:latest` ([the script's own note](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/scripts/production/k3s-push-image.sh#L13)).



## 4. The deploy ritual

Because there is no pipeline, the discipline lives in a written sequence that every deploy follows and a record that every deploy produces.
The worked example is the landing-page repositioning shipped on 2026-12-12, recorded in
[`LEARN_LANDING_REPOSITION.md` §3](../milestones/LEARN_LANDING_REPOSITION.md). Read the record alongside the steps; each step has a line there.

1. **Owner's word.** Agents never deploy (§6). The record opens with when and where the owner said "deploy landing".
2. **Tag the rollback.** On the node, before anything else: `k3s ctr -n k8s.io images tag llmexpert.local/frontend:latest
   llmexpert.local/frontend:pre-learn-landing`. The record writes down the tag and the digest it points at (`sha256:8af944aa046d…`), so
   the undo is known before the change exists. The node held ten `frontend:pre-*` tags on 2026-12-12 (lead).
3. **Build for the node.** `docker build --platform linux/amd64 -t llmexpert.local/frontend:latest` from a named commit (`614e87e`), and
   the record keeps the resulting digest.
4. **Smoke the image locally.** Run the built image on the laptop and check the things the change was for. For the landing deploy that
   was three walkthrough links present, the new section heading present, and two retired phrases at zero occurrences. This catches a wrong bundle before the ten-minute upload.
5. **Push.** `scripts/production/k3s-push-image.sh llmexpert.local/frontend:latest frontend`. The record notes the rollout completing
   and the new pod's name.
6. **Check live.** Against `https://llmexpert.io`, the same checks as step 4 plus whatever the change could have broken: the title, the
   routes that should still answer 200 and the redirect that should be unchanged. If this fails, §5.
7. **Record.** The packet gets the commit, the digest, the rollback tag, the live checks, and anything odd seen on the way. For a code
   repo, the branch is fast-forwarded and pushed so the public source matches the public site.
8. **Clean up the laptop.** Remove the built tags, prune the builder, images and volumes, and write down what came back (890.7 MB that
   day). The build machine is a 16 GB laptop that also runs the test suites, so this is a step, not a courtesy (lead, 2026-12-12).

Two things in that record are worth copying even if you never copy the infrastructure: the rollback tag is cut **before** the build, and the live check is written down with its expected values.

## 5. Rolling back

The recipe is two commands, and it needs nothing from the laptop because the old image never left the node:

```bash
ssh root@llmexpert.io 'k3s ctr -n k8s.io images tag llmexpert.local/frontend:pre-learn-landing llmexpert.local/frontend:latest'
kubectl -n rag-widget rollout restart deployment/frontend
```

Retag the saved image as `latest`, restart, and `IfNotPresent` does the rest. That is exactly how the landing record
[writes its own undo](../milestones/LEARN_LANDING_REPOSITION.md). The older `/v1` checklists give the same move in the other order,
"retag `pre-t2` → `latest` on the node first" and then push with the script ([T2](../milestones/T2_DEPLOY_CHECKLIST.md),
[T4](../milestones/T4_DEPLOY_CHECKLIST.md)); the tour's §2.4 describes pushing the `pre-` tag with the script, which also works because the
tag is already on the node. Schema is the one thing the retag does not undo. Migrations are written to be additive so the old code runs
against the new schema; the checklists name the `.down.sql` for the rare case where it must go.

**When it was needed.** The packet for this walkthrough asked for the story of [ISSUE_32](../milestones/ISSUE_32_LANDING_PAGE.md), the
landing-page change of 2026-10-21, and the honest version is this. The frontend was deployed **three times in one afternoon** (§10,
§12 and §14 of that record), with a rollback tag cut before each: `pre-issue32`, `pre-issue32p2`, `pre-issue32p3`. The second deploy
shipped "a step backwards": a link to the MCP Registry was replaced by a bare URL because a check of the Registry's search had read only
the top of a page whose results sat five thousand pixels down. The record says so in those words, and names the lesson: a premise that
decides a fix gets checked at its source, all the way to the result. The third deploy restored the link with the search query in it.

So the tags were ready and the undo was one command away, three times, and each time the fix went **forward** instead, because the
broken thing was copy on a static page rather than a service that was down. No record in this repo shows a retag-and-restart actually
run against the node; what the records show is the tag being cut every single time, which is the part that lets you choose. If an api-service deploy came up failing, the two commands above are the first move, and the record would say which tag came back.

## 6. Secrets, and who may deploy

**Secrets never pass through the repo or through an agent.** The manifests reference them by name only. The production overlay's
api-service environment is a list of `secretKeyRef`s into `postgres-secret`, `auth0-secret`, `stripe-secret`, `api-keys-secret`,
`apisix-secret` and `x402-cdp` ([lines 98 to 359](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/overlays/production/kustomization.yaml#L98-L359)); the k3s overlay adds
the transcriptor's optional `youtube-cookies` and `youtube-proxy`. The human creates every one of those Secrets in the cluster.
[`prod-secrets.sh`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/scripts/production/prod-secrets.sh#L32-L66) shows the shape, a list of secret names and keys with no values, and
its `template` mode prints a skeleton to fill in by hand. The payment facilitator's credentials are the sharpest case: they exist only in
the `x402-cdp` Secret, never in a packet, a fixture or a log. The one value that is allowed in config is the receive-only payment address,
because knowing where to send money is not a secret.

**Agents never run `kubectl` against production, and never ssh to the node.** That is a hard stop in the team's working rules, not a
preference: an agent that could deploy could also deploy something it misread. The consequence shows in every record. Builders and reviewers verify on the laptop and in throwaway containers; the lead deploys by hand after the owner says the word, and writes the record. The same rule produced this page: the node's numbers are the lead's, and §7 renders manifests on your machine, not the cluster's.

## 7. Try it

Everything here runs on a laptop with `git`, `kubectl` (which bundles kustomize) and no cluster. No step talks to the VM.

1. **Get the manifests at the pinned commit.**
   ```bash
   git clone https://github.com/randallgann/rag-widget.git && cd rag-widget && git checkout c3cbbbd
   ```
2. **Render the k3s overlay.** This is the file the lead applies.
   ```bash
   kubectl kustomize kubernetes/overlays/k3s > /tmp/k3s.yaml
   grep -c '^kind:' /tmp/k3s.yaml                 # 42
   grep '^kind:' /tmp/k3s.yaml | sort | uniq -c   # 9 Deployment, 1 StatefulSet, 3 HorizontalPodAutoscaler ...
   grep imagePullPolicy /tmp/k3s.yaml | sort | uniq -c   # 11 IfNotPresent, nothing else
   ```
   A `commonLabels` deprecation warning is expected; the render exits 0.
3. **Diff the registry world against the one-node world.**
   ```bash
   kubectl kustomize kubernetes/overlays/production > /tmp/prod.yaml
   diff <(grep -E '^\s+image:' /tmp/prod.yaml | sort -u) <(grep -E '^\s+image:' /tmp/k3s.yaml | sort -u)
   grep -c imagePullSecrets /tmp/prod.yaml /tmp/k3s.yaml   # 9 and 0
   grep -A1 minReplicas /tmp/k3s.yaml                        # every HPA at 1 / 1
   ```
   Five image lines change and nothing else about the images does. Then read
   [`overlays/k3s/kustomization.yaml`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/overlays/k3s/kustomization.yaml) top to bottom and match each patch to a line of the diff.
4. **Read a deploy record.** Open [`LEARN_LANDING_REPOSITION.md` §3](../milestones/LEARN_LANDING_REPOSITION.md) and find the eight steps of
   §4 in it: the owner's word, the tag and its digest, the build commit, the local smoke, the push, the live checks, the pushed branch,
   the reclaimed megabytes. Then open [`ISSUE_32_LANDING_PAGE.md`](../milestones/ISSUE_32_LANDING_PAGE.md) §10, §12 and §14 and find the
   three rollback tags and the sentence that begins "So the old link was not broken".
5. **Read the push script** [in full](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/scripts/production/k3s-push-image.sh). It is 30 lines. Decide what you would add before using it
   for your own project; the records suggest "tag the rollback first" belongs in the script rather than in the operator's memory.

## 8. Where to read next

- [03 Run it locally, without a cloud account](./03-run-it-locally.md): the same platform as a `docker compose up`, fifteen compose
  services because the emulators and one-shots are containers too, with emulators standing in for Google Cloud.
- The deploy records themselves, newest first: [`LEARN_LANDING_REPOSITION.md`](../milestones/LEARN_LANDING_REPOSITION.md),
  [`T4_DEPLOY_CHECKLIST.md`](../milestones/T4_DEPLOY_CHECKLIST.md), [`T3_DEPLOY_CHECKLIST.md`](../milestones/T3_DEPLOY_CHECKLIST.md),
  [`T2_DEPLOY_CHECKLIST.md`](../milestones/T2_DEPLOY_CHECKLIST.md), [`T2_P1_DEPLOY_CHECKLIST.md`](../milestones/T2_P1_DEPLOY_CHECKLIST.md).
  Each has a "Rollback" heading.
- Next walkthrough, 05: how the packets that produced these records work, that is, running a solo project with an agent team
  ([direction §5](../LEARNING_PLATFORM_DIRECTION.md)).

To render this page with its diagram locally: `./diagram-viewer/serve.sh`, then open
`http://localhost:8000/diagram-viewer/?src=../docs/learn/04-deploy-one-vm-k3s.md`.
