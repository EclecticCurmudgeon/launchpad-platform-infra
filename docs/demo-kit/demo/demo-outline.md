# Launchpad demo — outline

**Audience:** architecture and non-technical leadership.
**Length:** about 49 minutes of talk and demo plus 6+ minutes of questions: book an hour. A 20-minute cut is at the end.
**Framing:** a proof of concept of what's possible for today's problems: it shows the pattern and why it's worth doing; it is not a go-live or approval request.
**Goal:** name the real problem (copied templates and pipelines that drift, no front door in front of them, and the day-two cost of ownership and developer experience that follows), then show how Launchpad is built and how each piece works: the architecture on one page, then each workflow on a slide and live in the portal. Leadership sees it is real and simple to use; architects see the how (GitOps, identity, guard rails, change control).
**The one sentence to land:** "One request now does what three teams did by hand over months, in about ten minutes, the same safe way every time."

---

## Running order

Each workflow: its slide (what happens, step by step), then the same thing live.

| # | Section | Min | Slides | Demo | Key message |
|---|---|---|---|---|---|
| 1 | Opening: the problem | 2 | 1–2 | — | Months of hand-offs |
| 2 | Why it's slow, why it drifts, and what day two costs | 6 | 3–5 | — | Copies drift on day one and diverge with every change; pipelines with no API can't be the front door; day two (patches, changes, onboarding, troubleshooting) is where TCO and developer experience suffer |
| 3 | What an internal developer platform is | 3 | 6–7 | — | A paved road: self-service, standards built in, run as a product; we have the bottom layers, not the front door |
| 4 | The idea | 3 | 8–9 | — | An API in front, one shared versioned copy behind it |
| 5 | The architecture | 3 | 10–11 | — | Six pieces, each with one job |
| 6 | How it's structured: shared logic, per-app data | 5 | 12–14 | — | One Terraform apply and one Helm chart for every app; apps hold only data (descriptor, environment files) |
| 7 | Workflow 1 (day one): create a service, start it live | 4 | 15–16 | Apps → New app (Azure DevOps) → job Activity | One request, every step visible |
| 8 | Workflow 2 (day two): ship a change | 3 | 17 | Apps page (orders-service) | Build once, ci in minutes |
| 9 | Workflow 3 (day two): promote and roll back | 3 | 18 | Deploy to ci, earlier commit | Same image moves; rollback < 1 min |
| 10 | Workflow 4 (day two): change resources | 2 | 19 | Change resources… (cancel) | Add first, remove last, people confirm |
| 11 | Workflow 5 (day two): tune an environment | 2 | 20 | qa → Settings, 2 → 3 pods | Self-service within limits, in Git |
| 12 | People and AI; safety; control and visibility | 4 | 21–23 | Chat draft → Skip; Destroy… (cancel) | Same rules for everyone |
| 13 | Back to event-service; the numbers | 3 | 24–25 | its URL, repos, ArgoCD | Ten minutes, nobody touched it |
| 14 | Cost and scope | 2 | 26–27 | — | Cheap to run; deliberately small |
| 15 | The pattern, not the tools | 2 | 28 | event-service runs in Azure DevOps, orders-service in GitHub Actions | Two pipeline systems run the same shared steps; the shape is what matters |
| 16 | Why it's worth doing | 2 | 29 | — | Each of today's problems has an answer |
| 17 | Questions | 6 | 30 | as asked | — |

---

## Before the day

- [ ] **Create orders-service the day before** (no apps are kept running between demos). Apps → New app: `orders-service`, `storage` + `keyvault`, **pipelines `github`** (see the next item), split layout. Then promote ci → qa, set qa to 2 pods (Details → Settings), and push one small change to `orders-service-src` so ci has an earlier commit to roll back to. About 25 minutes in all.
- [ ] **Why orders-service uses GitHub Actions:** the Azure DevOps project is on the free tier, which runs one pipeline job at a time. event-service (created live, Azure DevOps by default) keeps that job busy for most of its ten minutes, so orders-service's rollback and settings change would queue behind it. On GitHub Actions they run straight away, and the room sees both pipeline systems (slide 28).
- [ ] **Rehearse end to end** once on the day (the jobs list is kept in the API's memory: don't restart the API between rehearsal and demo, so last run's completed job is there as a fallback).
- [ ] **Check the portal answers from the venue network.** The ingress allowlist is open by default. Only if it has been narrowed: from the venue Wi-Fi run `./scripts/allow-my-ip.sh --add` in `launchpad-platform-infra` (fish). `--add` keeps the existing addresses; without it the list is *replaced*. Allow ~2 minutes for it to apply; `--show` lists what's allowed.
- [ ] **Sign in** to the portal and ArgoCD in the demo browser; zoom the browser to ~125%.
- [ ] **Pick the demo app name** (e.g. `event-service`), check it's free (Apps page). Resources: `storage`, `keyvault` (fast). Avoid SQL/Redis live (+8 min).
- [ ] **orders-service healthy** (Apps page: ci and qa Synced/Healthy); note an earlier ci commit for the rollback (GitHub → orders-service-src → Commits).
- [ ] **qa at 2 pods** (so going to 3 is visible); the cluster has room for one more small pod.
- [ ] **Chat works from the venue network** (one test question, on the demo laptop and network). Some company networks block or rewrite the streamed reply and the page goes black; if so, use a phone hotspot or skip the chat.
- [ ] **Fallback screenshots** of: Apps page, a finished job's Activity, the new service's page (from the rehearsal).
- [ ] **Open tabs:** portal, ArgoCD, GitHub account page, the Azure DevOps project `grot-launchpad` (Pipelines), the slide deck.

## After the demo

- [ ] Decommission event-service and orders-service (Apps → Decommission…, dry run then for real), unless another demo is coming soon: orders-service with storage + Key Vault costs cents a day.
- [ ] If orders-service stays: set qa back to 2 pods, and put ci back on the latest version (Apps → Deploy to ci, commit left empty): the demo rolled it back.

## If something goes wrong

| Problem | Fallback |
|---|---|
| New app fails at "Log in to Azure" (AADSTS700213) | A new identity trust hadn't reached every Azure sign-in server yet. The pipelines retry for several minutes on their own; if it still fails, run **New app** again with the same name: it resumes |
| Scaffold slow or failed | Say so; open the rehearsal's completed job and the rehearsal app; the Activity panel shows exactly which step and why |
| Portal unreachable at the venue | Allowlist (above); otherwise the screenshots |
| GitHub Actions or Azure DevOps incident (runs queued) | githubstatus.com / status.dev.azure.com; switch to screenshots and the architecture section |
| An Azure DevOps run sits "waiting" | The free tier runs one job at a time: another run is ahead of it. It starts when that one ends; keep talking or move to the next slide |
| Chat errors, or the page goes black on send | Likely the network blocking the streamed reply: switch to a phone hotspot, or skip the chat in section 12 and mention it drafts only |
| A question you can't answer | "Good question, I'll follow up": note it |

## 20-minute cut

Slides 1–2 and 5–7: problem, day two, what an IDP is (6 min) → slide 12, shared logic and per-app data (2 min) → start event-service + workflow 1 (4 min) → workflow 3, one rollback live (3 min) → the rehearsal app, slide 25 (2 min) → slide 29, why it's worth doing (2 min) → questions.
