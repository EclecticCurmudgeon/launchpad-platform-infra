# Edge: ingress, DNS, TLS, allowlist

Everything public goes through one entry point (`cluster/edge.tf`):

```
*.launchpad.grot.io  (Cloudflare, DNS only, one wildcard A record)
  -> launchpad-ingress-pip (static public IP in launchpad-rg)
  -> AKS Standard Load Balancer; NSG admits only ALLOWED_CIDRS
  -> Traefik (namespace traefik): routes by Host, TLS with one wildcard cert
  -> argocd.launchpad.grot.io, later portal./api./<app>-<env>.
```

Design and rationale: [`architecture/09-platform-v2-design.md`](archive/v2-build/09-platform-v2-design.md) §3.

## Pieces

| Piece | Where | Notes |
|---|---|---|
| Static IP | `azurerm_public_ip.ingress` | Terraform-owned so DNS never goes stale. The cluster identity has Network Contributor on `launchpad-rg` to attach it. Output `ingress_ip`. |
| DNS | `cloudflare_dns_record.wildcard` | `*.launchpad.grot.io` → the IP, `proxied = false`. |
| Certificate | local chart `cluster/charts/edge-certificates` | ClusterIssuer `letsencrypt` (DNS-01 via Cloudflare) + Certificate `wildcard` → Secret `traefik/wildcard-tls`. |
| Traefik | `helm_release.traefik` | Default IngressClass; HTTP → HTTPS redirect; default TLS cert = the wildcard; `externalTrafficPolicy: Local`; `loadBalancerSourceRanges = allowed_cidrs`. |
| ArgoCD | `argocd.tf` | Ingress `argocd.launchpad.grot.io`, `server.insecure` (TLS ends at Traefik), Entra sign-in (`identity.tf`). |

## Allowlist

`ALLOWED_CIDRS` (GitHub Actions variable on this repo, a JSON list such as
`["203.0.113.7/32"]`) is the only source. When your IP changes:

```fish
./scripts/allow-my-ip.sh          # replace with your current IP
./scripts/allow-my-ip.sh --add    # add it, keep the others
./scripts/allow-my-ip.sh --show   # just print the list
```

It sets the variable and runs **Update Ingress Allowlist**, which applies only
`helm_release.traefik`. An empty list is rejected by a Terraform validation,
because an empty `loadBalancerSourceRanges` would mean "allow everyone".

## ArgoCD sign-in

* Entra app `launchpad-argocd` with **user assignment required**: only the
  operator (`PLATFORM_KEYVAULT_READER_OBJECT_ID`) is assigned, so nobody else
  can sign in at all. To add someone: another `azuread_app_role_assignment`.
* ArgoCD RBAC: default `role:readonly`; the operator's object id (the token's
  `oid` claim) is `role:admin`.
* The built-in `admin` login is **disabled** (`argocd_admin_enabled = false`)
  since Entra sign-in was confirmed on 2026-10-30. Break-glass if SSO ever
  breaks: set it to `true`, run *Apply Cluster Infrastructure*, then
  `kubectl port-forward svc/argocd-server -n argocd 8080:80`.

Verified 2026-10-30: wildcard certificate issued by Let's Encrypt (valid to
2027-01-27, auto-renewed); `http://` → `301` to `https://`; the AKS NSG has a
single Allow rule for the allowlisted /32 on 80/443 (Azure's default
`DenyAllInBound` drops everything else); Entra sign-in to ArgoCD works with
admin rights.

## Gotchas

* **`externalTrafficPolicy` must be `Local`.** With `Cluster`, traffic is
  SNATed through a node and the allowlist sees node IPs, not yours.
* **DNS-01, not HTTP-01.** Let's Encrypt's HTTP validators would be blocked by
  the allowlist; DNS-01 only needs the Cloudflare API.
* **First minutes after a fresh install:** Traefik serves its self-signed
  default certificate until cert-manager has issued `wildcard-tls`, so the
  browser warns. Check: `kubectl get certificate -n traefik`.
* **cert-manager CRs live in their own chart** (`edge-certificates`), installed
  after cert-manager, because custom resources in the same release as their
  CRDs can fail on first install.
* **Cloudflare token scope:** Zone → Zone → Read and Zone → DNS → Edit, limited
  to `grot.io`. A token without Zone:Read fails the zone lookup in Terraform.
