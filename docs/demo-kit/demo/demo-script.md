# Launchpad demo — script

Talk track for the outline (`demo-outline.md`). **Plain text** is what you
say; **[ACTION]** is what you do; *(architects)* lines are optional depth
for the technical part of the room. Timings are cumulative.

---

## 1. Opening: the problem (0:00, slides 1–2)

> Thanks for the time. This is a proof of concept: what's possible for
> problems we have today. It isn't a request to go live with anything. I
> want to show you the pattern, how it's built and how each piece works,
> and all of it is running today, not a design.
>
> Here's how we start a new service now. A team needs one. They ask the
> infrastructure team for a repository and the Terraform. Then someone sets
> up permissions and policies by hand. Each of those is a queue, and none
> of these teams share anything, so every new project is a copy of the
> closest old one, adjusted until it works.
>
> That takes months. And every copy drifts a little further from our
> standards.

**[ACTION]** Slide 2 (the before/after picture).

## 2. Why it's slow, why it drifts, and what day two costs (0:02, slides 3–5)

**[ACTION]** Slide 3 (copy, paste, hope).

> Here's how a new project actually gets built today. There's no shared
> source, so we copy the templates, pipelines and scripts from the last
> project that worked, and tweak them until this one works too. So the
> copies are different on day one.
>
> Then the architecture changes: a new security policy, a new version of
> something. That change now has to be made in every copy, in different
> repositories, by different owners, on their own schedules, each reading
> the intent their own way. One team does it, one half does it, one never
> gets to it. And nobody can tell you for sure which projects follow the
> current standard.

**[ACTION]** Slide 4 (a pipeline is not a platform).

> The other half of the problem: our automation is pipelines, with nothing
> in front of them. A pipeline is good at doing a step. It's bad at being
> the front door. You have to know which repo, which file, which inputs. Bad
> input fails half-way through. Nothing keeps track of what exists. Nothing
> joins one repo's pipeline to the next, so people pass tickets. And the
> logic lives inside every copy, so it drifts like everything else.

**[ACTION]** Slide 5 (day one, day two).

> And here's the part we tend to forget. We call a new service a success
> when it's built: done, eventually. That's day one. Day two is every year
> after: patching and upgrading, changing an environment, onboarding
> someone new, working out why a deployment failed, proving to audit that
> we meet the standard, knowing what it costs.
>
> With copied pipelines and templates, each of those happens per copy, by a
> different owner, often through a ticket. That's where the total cost of
> ownership really is. And it's the developer experience too: waiting,
> learning each project's quirks, digging through someone else's pipeline.

*(architects)* Watch the workflow slides that follow: only the first is day
one. The other four are day two, done self-service.

## 3. What an internal developer platform is (0:08, slides 6–7)

> Before I show you Launchpad, a quick word on what this kind of thing is,
> because the name doesn't explain itself. An internal developer platform
> is a self-service layer, built once by a small platform team, that gives
> every development team a paved road: a quick, safe, already-maintained way
> to create, ship and run software, with our standards built in.
>
> Three things make it one. Developers serve themselves, without tickets.
> The standards live in the road itself, written once. And it's run as a
> product: a platform team owns it and the app teams are its customers. It
> isn't a new cloud or one tool; it sits on top of what we already have.

**[ACTION]** Slide 7 (anatomy).

> Every platform like this has roughly these layers. We already have the
> bottom ones: Azure, the cluster, pipelines. The golden paths we have, but
> as copies. What we don't have is the top: one front door that people and
> AI agents can use, and orchestration that joins the steps and remembers
> what exists. That gap is what Launchpad fills.

## 4. The idea (0:11, slides 8–9)

> So two fixes, and both pay off mostly on day two. An API in front: one checked request that the platform
> carries across every repository, and that a portal, a chat or an AI agent
> can all call. And one shared copy of the logic, released with a version
> number.

**[ACTION]** Slide 9.

> An app's repositories hold no pipeline logic of their own: they call the
> platform's shared pipeline steps, Terraform modules and deployment chart at a
> release, like v0.15.0. When the standard changes, it changes once, it's
> tested once, it's released, and each app moves to the new release with
> one scripted step. Same intent everywhere, and you can see exactly who's
> on which version.

## 5. The architecture (0:14, slides 10–11)

> Here's the whole thing on one page. On the left, the people and AI agents
> making requests. In the middle, our cluster: the portal and platform API,
> and ArgoCD, which deploys. Then GitHub, where the code, the infrastructure
> definitions and the deployment records live, and Azure, where the
> resources are.
>
> Six pieces, each with one job. The API starts work but never does the
> heavy lifting: each app's pipelines, in Azure DevOps or GitHub Actions,
> build and run Terraform, ArgoCD deploys, and identity is checked at every
> hand-off.

*(architects)* The API is an MCP server: the portal, the chat and AI agents
all call the same tools, so there's one set of checks, not three.

## 6. How it's structured (0:17, slides 12–14)

**[ACTION]** Slide 12 (shared logic, per-app data).

> Here's the structural change. Today each project's infrastructure repo
> holds its own Terraform, its own pipeline and its own deployment files,
> all written or copied separately. Launchpad splits that in two. The
> *logic* is written once in the platform and released as a version. Each
> app holds only *data*: what it needs, and its per-environment settings.

**[ACTION]** Slide 13 (Terraform).

> For infrastructure, there's one Terraform apply for every app. The app's
> descriptor says "storage and a SQL database". The shared pipeline runs the
> platform's environment module, which calls the shared modules, and only
> the ones listed. Out comes a resource group for that environment with its
> own identity and resources, already wired up. No app writes Terraform;
> adding a database is one line in the descriptor.

*(architects)* Each infra repo has a thin `main.tf` that calls the platform's
`app-environment` module at a release tag; the template owns it and every
release rewrites it. Teams own `environments/` and, for rare extras,
`custom.tf`. State is one file per app environment.

**[ACTION]** Slide 14 (Helm).

> Deployment works the same way. One Helm chart serves every app. A
> platform tool renders each environment's values from the descriptor, the
> Terraform outputs and the environment's settings, checks them against the
> cluster's limits, and commits them to the GitOps repo. ArgoCD puts the
> chart and the values together. When we added health probes and
> autoscaling, that was one chart change, not a change in every project.

## 7. Start a service (0:22, slides 15–16)

**[ACTION]** Portal → **Apps → New app**. Name `event-service`, tick
`storage` and `keyvault`, leave pipelines on Azure DevOps, **Run**. It opens **Jobs**; click the job, scroll
to **Activity**.

> I've asked for a new service called event-service. That's the whole
> request. It takes about ten minutes, so let's walk through what it's doing
> while it runs.

**[ACTION]** Slide 16 (workflow 1).

> The request is checked, then becomes a job. It creates two repositories
> from templates: one for the code, one for the infrastructure (a team can
> ask for one repository instead), and sets up the app's pipelines in Azure
> DevOps. The first build produces an image. Terraform creates the resource group, the app's
> own identity and the resources it asked for. The last step is just a Git
> commit: ArgoCD sees it and deploys. Every one of these is a step you can
> watch here; nothing is done by hand.

## 8. Ship a change (0:26, slide 17)

**[ACTION]** **Apps** page; point at orders-service ci and qa.

> This is a service we created earlier. A developer pushes code; it's built
> once, into an image named after the commit, and ci gets it automatically
> in three to five minutes. If the push also changed the resources the
> service needs, those are created first. You can see here which version is
> running, its health, what it's made of and what it costs, and jump
> straight into ArgoCD.

## 9. Promote and roll back (0:29, slide 18)

**[ACTION]** **Deploy to ci**, paste the earlier commit, **Run**. Watch
the job finish (< 1 minute).

> Promotion moves the exact image that was tested to the next environment;
> nothing is rebuilt. Rolling back is the same move, backwards: I pick
> yesterday's version, it's already built, and it's back in under a minute.

## 10. Change resources (0:32, slide 19)

**[ACTION]** orders-service → **Change resources…**: show the current
resources ticked; cancel.

> The resources a service needs are a list that travels with its code. New
> ones are created before the code that uses them is deployed. Removing one
> is two steps: it's flagged, and only deleted when someone confirms on a
> healthy environment that no longer uses it.

## 11. Tune an environment (0:34, slide 20)

**[ACTION]** qa row → **Details → Settings**. Pods 2 → 3. **Save and
apply**; show the job, then **Details → Logs** with three pods.

> The team wants more capacity in qa. They change it here, within limits we
> set, and it's live in about a minute. The form just commits a small file
> to the infrastructure repo, so the change is in Git: who, what, when.

## 12. People and AI, same rules (0:36, slides 21–23)

**[ACTION]** **Chat → New conversation**: "What's running in qa for
orders-service?" Run the lookup. Then: "Promote ci to qa." Show the draft;
**Skip**. Then a qa row → **Destroy…**: show the typed-name warning; cancel.

> You can just ask. It doesn't act: it prepares the same form we'd fill in,
> and a person presses Run. Anything destructive needs the name typed.

> *(slides 22–23)* Under all of this: Git is the record, so drift corrects
> itself. Identity instead of passwords: people sign in with Entra and
> access is one group; pipelines use short-lived tokens; apps use their own
> managed identity. And platform changes ship as versioned releases, while
> changes to the shared cluster only apply exactly the plan someone
> reviewed.

## 13. Back to event-service (0:40, slides 24–25)

**[ACTION]** **Apps → Refresh**: event-service ci Healthy. Open its URL;
its two repositories on GitHub; it in ArgoCD.

> And here's event-service, running at its own secure address, with its own
> repositories, resources and identity. About ten minutes from request to
> running, three to five from a code change to live, under a minute to roll
> back, and zero passwords handled by people.

## 14. Cost and scope (0:43, slides 26–27)

> It's cheap to run: the shared platform is about three dollars a day; an
> environment costs cents. Some things are deliberately small for a proof of
> concept: two small servers, no backups, and about ten GitHub Actions
> services before one identity setting needs changing (Azure DevOps apps
> don't count toward that).

## 15. The pattern, not the tools (0:45, slide 28)

> One thing to be clear about: the tools aren't the point. We started on
> GitHub Actions because it was quickest. The same steps now run in Azure
> DevOps Pipelines too, and that's the default: event-service, which we
> created today, runs there, and orders-service runs in GitHub Actions. Both
> use pipeline steps kept in one shared repository and referenced at a
> release tag, and both sign in to Azure with federated identity instead of
> stored secrets. The repositories stay on GitHub. The API, Terraform, Helm,
> ArgoCD and the cluster are the same for both. What matters is the shape:
> an API in front, one shared versioned copy behind it.

## 16. Why it's worth doing (0:47, slide 29)

> So, back to where we started. Copied templates that differ on day one
> become one shared copy everyone references. A standard change that
> needed every repo and every owner becomes one change, released, rolled
> to each app by script. Weeks of hand-offs become one request. Pipelines
> only experts can run become one checked front door. And "what do we
> have, on which version" has an answer in one place. Each of those you've
> seen working today.

## 17. Questions (0:49, slide 30)

Likely questions and short answers:

| Question | Answer |
|---|---|
| How are secrets handled? | Each environment has its own Key Vault; values are set through a write-only form and delivered to the app as files. Most services need none: they reach databases, queues and caches with their managed identity. |
| How is it secured? | Identity everywhere, no stored passwords, allowlisted network, audited actions; at larger scale it adds network policy and backups. |
| What if the AI does something wrong? | It can't act: it only drafts; a person runs each action through the same checks. |
| How does this lower the total cost of ownership? | Day-two work (upgrades, fixes, environment changes) happens once in the shared copy, or self-service by the team, instead of per copy by ticket. |
| Is it tied to GitHub Actions? | No. Each app's pipelines run in Azure DevOps (the default) or GitHub Actions, chosen when it's created; both run the same shared steps at a release tag (slide 28). |
| Is this a go-live proposal? | No. It shows the pattern works against today's problems; any next step is a separate conversation. |
| How do existing projects get onto this? | Not covered by the proof of concept: it creates new services. Moving an existing one means adopting the shared pipeline steps in place of its copied pipeline. |
| Where does the Terraform live? | In the platform: shared resource modules, one environment module (`app-environment`) and the apply pipeline, released together. Each app's infra repo has a thin `main.tf` calling that module at a tag (rewritten each release), plus its own `environments/` files. Other layouts are written up as patterns in the platform docs. |
| What does a team still own? | Their code, their resource choices, their environment settings, their secrets. The platform owns the how. |
| What happens when the platform changes? | Releases are versioned; each service moves to a new release deliberately. |
| How much effort to run it? | Mostly automated; every manual step is documented with a check. |
