# shipyrd/shipyrd

Guidance for agents working in this repository. `CLAUDE.md` is a symlink to this
file.

## What This App Does

Shipyrd is a deployment dashboard for your team. It tracks deploy lifecycle events, manages deployment locks, integrates with GitHub, and dispatches notifications to Slack/Discord/etc.

## Commands

```bash
bin/ci                  # the whole suite — see below
bin/rails test
bin/rails test test/models/deploy_test.rb
bin/rails test test/models/deploy_test.rb:42
bin/rails test:system
bin/rubocop             # lint; -a safe autocorrect, -A includes unsafe
bin/archspec check      # architecture rules
bin/brakeman            # security scan
bin/bundler-audit check # gem advisories; not part of bin/ci, see below
bundle exec guard       # watch mode (tests + lint)
bin/release 4.6.2       # bin/ci, bump VERSION, tag, push, create the GitHub release
```

**`bin/ci` is the definition of green. Always run it locally first. Never wait on
GitHub Actions to tell you something `bin/ci` already knows** —
`.github/workflows/test.yml` runs this very script, so a remote run is the same
suite, minutes slower, and tells you less. Run `bin/ci` before opening a PR,
after every push to one, and before calling anything finished.

Its steps, in order: setup, rubocop, archspec, importmap audit, brakeman,
`rails test`, `rails test:system`, undercover (coverage on changed lines — must
follow the tests, which write `coverage/coverage.json`), then `gh signoff` on
success.

There is **no gem audit step**. An advisory published against a transitive gem
would fail a branch that changed nothing, so version currency is Dependabot's job
(`.github/dependabot.yml`). `bin/bundler-audit` is still in the repo to run by
hand.

Note that `bin/ci` exits non-zero correctly but **its status is masked through a
pipe**: `bin/ci | tail` reports 0 whatever happened. Redirect instead.

### What GitHub Actions runs

`.github/workflows/test.yml` runs one job with a named step per check, mirroring
`config/ci.rb`. The two are kept in step by hand: a check added to `config/ci.rb`
belongs in the workflow too. Checks stop at the first failure, so a lint failure
does not go on to spend a couple of minutes running the tests. `bin/ci` is the run
that reports every failure at once, and it is the one to use.

Two steps behave differently on a runner:

- **`gh signoff` is skipped.** The runner has no such gh extension, and a workflow
  already reports its own conclusion. The skip is keyed on
  `ENV["GITHUB_ACTIONS"]`, **not `ENV["CI"]`**:
  `ActiveSupport::ContinuousIntegration` sets `CI=true` itself before running any
  step, so `unless ENV["CI"]` would skip everywhere, including on a laptop.
- **Undercover reports nothing.** With no `--compare` ref it diffs the working
  tree, and a fresh checkout is clean. Coverage on changed lines is therefore a
  local gate only — one more reason the local run is the one that counts.

Lint is **rubocop** with `rubocop-rails` and `rubocop-performance`. No omakase, no
`standard`. A clean tree reports **zero** offences, so any output is something the
current change introduced. Rubocop's "unsafe" autocorrections can change
behaviour, so always run the tests after `-A`.

`.rubocop_todo.yml` holds pre-existing offences that have not been fixed yet —
remove entries as the code is cleaned up, rather than adding to it.

The migration directories are not linted, and neither are the generated schema
files. A committed migration is history, and rewriting one does not change a
database that has already run it; the schema files are regenerated on the next
migration, so any change to them comes straight back as diff noise.
`db/seeds.development.rb` is hand-written and is still linted.

`Style/FrozenStringLiteralComment` is off. On Ruby 4 the magic comment is not
required: without it literals are still mutable and nothing warns unless you
mutate one under `-W:deprecated`. Constants that hold a string literal therefore
need an explicit `.freeze`, which `Style/MutableConstant` enforces.

## Comments

Add a comment only when it is absolutely necessary. Prefer making the code
self-explanatory, and let the tests be the reference for how something behaves —
a test states the intent and fails when the intent is broken, which no comment
does. Comments and code both have to be changed when behaviour changes, so a
comment that restates the code is a second thing to maintain and a second thing
to get out of date.

## Architecture

**Stack:** Rails 8.1, MySQL (multi-database), Hotwire (Turbo + Stimulus), Bulma CSS, Propshaft, Solid Queue, Solid Cable.

**Multi-database setup:**
- `primary` — app data (`SHIPYRD_DATABASE_URL`)
- `queue` — Solid Queue jobs (`SHIPYRD_QUEUE_DATABASE_URL`)
- `cable` — ActionCable subscriptions (`SHIPYRD_CABLE_DATABASE_URL`)

Migrations live in `db/migrate/`, `db/queue_migrate/`, and `db/cable_migrate/` respectively.

**Core model hierarchy:**
- `Organization` → has many `User` (via `Membership`), `Application`
- `Application` → has many `Destination`, `Deploy`; holds the API token used by Kamal hooks
- `Destination` — a named deploy target (e.g. "production"); can be locked; has many `Server`, `Channel`, `Deploy`
- `Deploy` — one record per Kamal lifecycle event (`pre-deploy`, `pre-connect`, `pre-build`, `post-deploy`); validates lock state on create
- `Channel` — notification channel config; triggers `NotificationJob` via `Deploy#dispatch_notifications`

**Real-time updates:** Models use `broadcasts` / `broadcasts_refreshes` (Turbo Streams over ActionCable) to push live updates to connected clients without explicit controller code.

**Authentication — two paths:**
1. User sessions (password or GitHub OAuth)
2. Bearer token — either an `Application` token (for Kamal webhook deploys) or a `User` token (for API calls); resolved in `ApplicationController#authenticate`

**Frontend:** No JS bundler — uses importmap. Stimulus controllers live in `app/javascript/controllers/`. CSS is Bulma + custom properties in `app/assets/stylesheets/application.css`.

**Background jobs (Solid Queue):** `NotificationJob`, `AvatarImporterJob`, `CleanupOldDeploysJob`, `CreateStripeCustomerJob`. Mission Control UI at `/jobs` (admin only).

**Notifications:** `Channel` is a polymorphic model (`app/models/channel.rb`) whose `owner` points to the integration type (`Webhook`, `OauthToken`). `lib/slack.rb` contains the low-level Slack client.

**Billing:** Stripe integration; `Organization` tracks trial/subscription state. Incoming Stripe webhooks handled by `Incoming::StripeController`.

**Testing:** Minitest + FactoryBot. System tests use Selenium. No mocking of the database — tests hit the real DB. SimpleCov writes `coverage/coverage.json` on every run, which is what `bin/ci`'s undercover step reads.

## Workflow

After creating a PR or pushing changes to an existing PR, run `bin/ci` to catch failures before GitHub Actions runs. Fix any issues before moving on.
