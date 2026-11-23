# System overview: what Launchpad actually does

> **Superseded: this describes the v1 design (Sept-Oct 2026: laptop-hosted API, one long synchronous scaffold, ci only).** The current end-to-end explanation (platform v2, v0.7.0) is
> [`how-launchpad-works.md`](../../how-launchpad-works.md); one page per process in
> [`processes/`](../../processes/README.md). Kept for history.

This is the non-technical map. It explains what the system does, what
happens when someone uses it, and which piece is responsible for what —
deliberately without the implementation detail (Terraform internals,
identity federation, CSI drivers) that `01-project-context.md` onward
gets into. If you just need the one-paragraph version, see
`00-executive-summary.md` instead.

## The shape of the system

Four things exist, and each one has exactly one job:

```mermaid
flowchart LR
    Dev["Someone asking for a\nnew service (a developer,\nor an AI agent on their behalf)"]
    API["Launchpad Platform API\n(the orchestrator)"]
    GH["GitHub\n(code + infrastructure-as-code)"]
    Az["Azure\n(real cloud resources,\nidentities, secrets)"]
    GO["GitOps repo + ArgoCD\n(what should be running)"]
    K8s["The running cluster"]

    Dev -->|"one request"| API
    API --> GH
    GH -->|"provisions"| Az
    API -->|"describes the\ndesired end state"| GO
    GO -->|"continuously\nreconciles"| K8s
    Az -.->|"secrets &\nresources flow to"| K8s
```

The platform API is the only thing any person or agent talks to directly.
Everything after that — creating repos, provisioning cloud resources,
deploying — happens because the platform API orchestrates it, not
because anyone logs into GitHub or Azure by hand.

## How a new service actually gets created

This is the one flow the whole platform exists to run. Each step waits
for the previous one to genuinely finish (a real build, a real cloud
provisioning job) before starting the next — nothing here is simulated or
assumed to succeed.

```mermaid
flowchart TD
    A["1. Someone asks for a new service:\na name, and what it needs\n(a database? a secrets vault? nothing extra?)"]
    B["2. The platform creates the service's\ncode repo from a standard template,\nand builds it into a container image"]
    C["3. The platform creates the service's\ninfrastructure repo from a standard template"]
    D["4. That infrastructure repo provisions the\nreal Azure resources it asked for —\nand a dedicated identity + secrets vault\nfor this service alone"]
    E["5. The platform combines the build result\nand the provisioned resources into one\nplain description of 'what this service\nshould look like, running'"]
    F["6. That description is handed to the\ndeployment pipeline — the platform's\nown job ends here"]
    G["7. The cluster is brought in line with\nthat description, automatically"]
    H["Running service: its own identity,\nits own secrets, nothing shared,\nnothing hand-configured"]

    A --> B --> C --> D --> E --> F --> G --> H
```

Step 6 is the important hinge. The platform never issues a "deploy now"
command — it writes down what *should* exist, once. From there, a
separate system continuously watches that description and keeps the real
cluster matching it, correcting any drift on its own. That's why step 7
has no human or AI agent driving it: deployment isn't a one-time push,
it's an ongoing guarantee.

## Who does what

| Piece | What it actually does |
|---|---|
| The requester (developer, or an AI agent on their behalf) | States what's needed — a name, and which building blocks the service requires. Nothing more. |
| **Launchpad Platform API** | The orchestrator. Runs the sequence above end to end, waits for each real step to succeed before starting the next, and never touches Azure or Kubernetes directly itself. |
| **GitHub** (two standard templates) | Where the new service's code and its infrastructure-as-code get created — each from the same consistent starting point every time, never copy-pasted and hand-edited. |
| **Terraform**, run automatically by GitHub | Actually creates the Azure resources the service asked for, and a dedicated, isolated identity and secrets vault for just this one service — never a shared credential. |
| **The GitOps repo + ArgoCD** | The single source of truth for "what should be running." The cluster is continuously checked against this and corrected automatically — deployment is a standing guarantee, not a one-time action. |
| **Azure Key Vault + the cluster's secrets layer** | Every secret a service needs is generated once, stored centrally, and mounted directly into that service — never typed into a config file, never pasted into a chat, never shared between services. |

That last row also covers the platform's own operational secrets, not
just each generated service's — the platform's own credentials are
generated and stored the same way, for the same reason: a person
shouldn't have to hand-manage a secret just to keep the platform itself
running.

## What this proves, and what it doesn't yet

This is a real, working proof of concept — both demonstration services
built during this project have gone through this exact flow against real
GitHub and Azure infrastructure, not a simulation. It's deliberately
scoped to proving the *pattern* (one orchestrated request replacing three
uncoordinated teams, real infrastructure-as-code, real GitOps deployment,
real per-service identity isolation) rather than every operational
concern a production platform would eventually need — things like
interactive human sign-in, multiple application stacks, or automated
rollback are named, deliberate simplifications, not oversights. See
`03-poc-architecture.md` for the full list of what's real versus
simplified, and `06-build-status-and-handoff.md` for exactly what's been
proven against live infrastructure as of today.
