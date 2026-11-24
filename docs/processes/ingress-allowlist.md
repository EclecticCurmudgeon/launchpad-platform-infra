# Update the ingress allowlist

> **In one sentence:** when your IP changes, one command lets your new
> address reach every `*.launchpad.grot.io` site again.

## Executive summary

Everything public (ArgoCD, the API, every app environment) is reachable only
from the IPs in the `ALLOWED_CIDRS` list; Azure drops all other traffic before
it reaches the cluster. Home IPs change, so `scripts/allow-my-ip.sh` detects
your current address, updates the list and runs a small workflow that
re-applies only the load balancer rules, in about a minute.

## How it works

```mermaid
flowchart LR
  A[allow-my-ip.sh] --> B[GitHub variable<br/>ALLOWED_CIDRS]
  B --> C[Update Ingress<br/>Allowlist workflow]
  C --> D[Terraform re-applies<br/>Traefik only]
  D --> E[AKS updates the<br/>load balancer rule]
```

1. **You run `scripts/allow-my-ip.sh`.** It detects your public IPv4.
2. **It updates the `ALLOWED_CIDRS` repo variable** and starts **Update
   Ingress Allowlist**.
3. **The workflow re-applies only the Traefik Helm release**
   (`-target=helm_release.traefik`), whose service carries the source
   ranges.
4. **AKS rewrites the network security rule** in about a minute; Azure
   drops traffic from anywhere else before it reaches the cluster.

## Run it

```fish
cd ~/code/launchpad/launchpad-platform-infra
./scripts/allow-my-ip.sh          # replace the list with this IP
./scripts/allow-my-ip.sh --add    # add this IP, keep others
./scripts/allow-my-ip.sh --show   # print the list only
```

## Automated vs manual

Running the script is the only manual part (you are the one whose IP
changed). An empty list is rejected, because an empty allowlist would mean
"open to everyone".

## Repos and files involved

| Repo | Files | Role |
|---|---|---|
| `launchpad-platform-infra` | `scripts/allow-my-ip.sh` | detect the IP, set the variable, run the workflow |
| | `.github/workflows/update-allowlist.yml` | the targeted apply |
| | `cluster/edge.tf` | Traefik and its allowed source ranges |

Reference: [`../edge.md`](../edge.md).

## Troubleshooting

| Symptom | Fix |
|---|---|
| Sites time out | your IP changed: run the script |
| Listed but still blocked | Traefik's Service must keep `externalTrafficPolicy: Local` |
