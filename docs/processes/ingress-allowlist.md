# Update the ingress allowlist

> **In one sentence:** when your IP changes, one command lets your new
> address reach every `*.launchpad.grot.io` site again.

## Executive summary

Everything public (ArgoCD, the API, every app environment) is reachable only
from the IPs in the `ALLOWED_CIDRS` list; Azure drops all other traffic before
it reaches the cluster. Home IPs change, so `scripts/allow-my-ip.sh` detects
your current address, updates the list and runs a small workflow that
re-applies only the load balancer rules, in about a minute.

## Workflow

```mermaid
flowchart LR
  A[allow-my-ip.sh] --> B[detect IPv4]
  B --> C[gh variable set ALLOWED_CIDRS]
  C --> D[Update Ingress Allowlist workflow]
  D --> E[terraform apply -target=helm_release.traefik]
  E --> F[AKS rewrites the NSG rule]
```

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

## Where things live

`scripts/allow-my-ip.sh`, `.github/workflows/update-allowlist.yml`,
`cluster/edge.tf`; reference [`../edge.md`](../edge.md).

## Troubleshooting

| Symptom | Fix |
|---|---|
| Sites time out | your IP changed: run the script |
| Listed but still blocked | Traefik's Service must keep `externalTrafficPolicy: Local` |
