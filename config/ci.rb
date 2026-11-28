# frozen_string_literal: true

# Run using bin/ci

CI.run do
  step "Setup", "bin/setup --skip-server"

  step "Style: Ruby", "bin/rubocop"
  step "Architecture: ArchSpec", "bin/archspec check"

  # No gem audit here, on purpose: an advisory published against a transitive gem
  # would fail a branch that changed nothing. Version currency is Dependabot's job
  # — see .github/dependabot.yml. `bin/bundler-audit` is still there to run by hand.
  step "Security: Importmap vulnerability audit", "bin/importmap audit"
  step "Security: Brakeman code analysis", "bin/brakeman --quiet --no-pager --exit-on-warn --exit-on-error"

  step "Tests: Rails", "bin/rails test"
  step "Tests: System", "bin/rails test:system"

  # Must follow the tests: they write the coverage/coverage.json it reads. No -x
  # here, so undercover's own default exclusions apply (test, spec, db, config,
  # vendor) — passing -x would replace that list rather than add to it.
  #
  # Guarded on `.git` being a directory: undercover reads the repo through rugged,
  # which resolves the work tree as the parent of the path given to --git-dir. In a
  # linked worktree (`git worktree add`) `.git` is a *file* pointing at
  # ../.git/worktrees/<name>, that assumption breaks, and rugged dies with "file
  # changed before we could read it". --git-dir does not help, for the same reason.
  # Coverage on changed lines is therefore a gate in the main checkout; in a
  # worktree the step says so and moves on.
  step "Coverage: Untested changes",
    "if [ -d .git ]; then bin/undercover --simplecov coverage/coverage.json; " \
    "else echo 'Skipped: undercover cannot read a linked worktree (.git is a file, not a directory).'; fi"

  if success?
    # Local only: `gh signoff` needs a gh extension the GitHub Actions runner does
    # not have, and a workflow already reports its own conclusion, so there is
    # nothing for it to sign off there.
    #
    # Keyed on GITHUB_ACTIONS, not CI: ActiveSupport::ContinuousIntegration sets
    # ENV["CI"] = "true" itself before running any step, so `unless ENV["CI"]`
    # would skip everywhere, including on a laptop.
    step "Signoff: All systems go. Ready for merge and deploy.", "gh signoff" unless ENV["GITHUB_ACTIONS"]
  else
    failure "Signoff: CI failed. Do not merge or deploy.", "Fix the issues and try again."
  end
end
