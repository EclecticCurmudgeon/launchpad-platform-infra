# Launchpad demo kit (local, not in any repo)

Briefing pack and demo material for architecture and non-technical
leadership. Lives at the workspace root, outside the five repos, so it can
be iterated on freely; nothing here is committed anywhere.

| File | What | Audience |
|---|---|---|
| `docs/index.html` | Landing page for the pack | everyone |
| `docs/executive-brief.html` | Problem, what it does, what's proven, cost, path to production, the decision | leadership |
| `docs/architecture.html` | Components, flows, security model, change control, POC vs production, decisions, limits | architects |
| `docs/user-guide.html` | Every portal task, step by step | users |
| `demo/demo-outline.md` | Running order, timings, prep checklist, fallbacks, 20-minute cut | presenter |
| `demo/demo-script.md` | Word-for-word talk track with actions and likely questions | presenter |
| `demo/presentation.html` | 30-slide deck: the problem (copying, drift, day two), what an internal developer platform is, the architecture, how Terraform and Helm are shared, each workflow, the pattern vs the tools, why it's worth doing | the room |

## Using them

* **Open** any `.html` file in a browser (double-click). Fonts come from
  Google Fonts when online; offline they fall back to system fonts and
  everything else still works (diagrams are inline SVG).
* **Presentation:** ← → / space to move, **N** speaker notes, **F** full
  screen, **P** print. A slide number in the URL (`presentation.html#7`)
  opens that slide.
* **PDF for distribution:** open a page (or the deck) → Print → Save as
  PDF. The deck prints one 16:9 slide per page; the docs print without the
  side navigation.
* **Sharing as a link:** these can also be published as private web pages
  (ask Claude to publish one); the shareable *How Launchpad works* page
  already exists.

## Keeping the numbers honest

Figures come from the live proof of concept (November 2026): scaffold ~10
min, push to ci 3-5 min, rollback < 1 min, platform cost $3.12 on
2 November 2026. The database/queue/cache cost ($1-2/day) is an estimate.
Re-check before presenting if much time has passed: costs are on the
portal's Apps page, timings in any job's Activity view.

Source of truth for everything technical: `launchpad-platform-infra/docs`
(start with `how-launchpad-works.md`).
