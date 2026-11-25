# Launchpad demo kit

> **In one sentence:** the briefing pack and presenter material for showing
> Launchpad to architects and non-technical leadership.

The step-by-step demo procedure for engineers is
[`../poc-demo-guide.md`](../poc-demo-guide.md). This kit is the version for
a room: a slide deck, a talk track and three short pages to hand out.
Current as of platform **v0.15.0**.

| File | What | Audience |
|---|---|---|
| `docs/index.html` | Landing page for the pack | everyone |
| `docs/executive-brief.html` | Problem, what it does, what's proven, cost, path to production, the decision | leadership |
| `docs/architecture.html` | Components, flows, security model, change control, POC vs production, decisions, limits | architects |
| `docs/user-guide.html` | Every portal task, step by step | users |
| `demo/demo-outline.md` | Running order, timings, prep checklist (including the app to create the day before), fallbacks, 20-minute cut | presenter |
| `demo/demo-script.md` | Word-for-word talk track with actions and likely questions | presenter |
| `demo/presentation.html` | 30-slide deck: the problem (copying, drift, day two), what an internal developer platform is, the architecture, how Terraform and Helm are shared, each workflow, the pattern vs the tools, why it's worth doing | the room |

## Using them

* **Open** any `.html` file in a browser (double-click, or from a clone).
  Fonts come from Google Fonts when online; offline they fall back to
  system fonts and everything else still works (diagrams are inline SVG).
* **Presentation:** ← → / space to move, **N** speaker notes, **F** full
  screen, **P** print. A slide number in the URL (`presentation.html#7`)
  opens that slide.
* **PDF for distribution:** open a page (or the deck) → Print → Save as
  PDF. The deck prints one 16:9 slide per page; the docs print without the
  side navigation.

## Keeping it current

The pages describe the platform, so a release that changes what people see
(portal labels, flows, limits) should update them in the same change. Check
the release tag on the deck's title slide, the brief and the architecture
page.

Figures come from the live proof of concept (November 2026): scaffold ~10
min, push to ci 3-5 min, rollback < 1 min, platform cost $3.12 on 2
November 2026. The database/queue/cache cost ($1-2/day) is an estimate.
Re-check them before presenting: costs are on the portal's Apps page,
timings in any job's Activity view.

The engineering source of truth is [`../how-launchpad-works.md`](../how-launchpad-works.md)
and the [process pages](../processes/README.md).
