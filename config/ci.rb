CI.run do
  step "Setup", "bin/setup --skip-server"

  step "Style: Ruby", "bin/rubocop"
  step "Architecture: ArchSpec", "bin/archspec check"

  step "Security: Importmap vulnerability audit", "bin/importmap audit"
  step "Security: Brakeman code analysis", "bin/brakeman --quiet --no-pager --exit-on-warn --exit-on-error"

  step "Tests: Rails", "bin/rails test"
  step "Tests: System", "bin/rails test:system"

  step "Coverage: Untested changes",
    "if [ -d .git ]; then bin/undercover --simplecov coverage/coverage.json; " \
    "else echo 'Skipped: undercover cannot read a linked worktree.'; fi"

  if success?
    step "Signoff: All systems go. Ready for merge and deploy.", "gh signoff" unless ENV["GITHUB_ACTIONS"]
  else
    failure "Signoff: CI failed. Do not merge or deploy.", "Fix the issues and try again."
  end
end
