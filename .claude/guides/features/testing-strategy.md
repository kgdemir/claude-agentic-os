# Testing strategy

Applies to any project with tests, any language. Stack specifics:
`~/.claude/guides/stacks/dotnet-testing.md`, `~/.claude/guides/stacks/frontend-testing.md`.
Proving a test can fail is core: `~/.claude/guides/core/agent-working-rules.md` §1.

- **Most tests are fast tests of logic; fewer integration tests; few end-to-end tests** of the main user journeys.
  *Why: end-to-end tests are slow and brittle; a suite built mostly of them is run less and trusted less.*
- **Test behaviour through the public surface,** not private methods or internal calls.
  *Why: tests tied to implementation break on every refactor that keeps behaviour the same, and stop protecting anything.*
- **A bug fix starts with a test that reproduces the bug,** red before the fix and green after.
  *Why: a fix without a reproducing test can quietly come back in the next change.*
- **Integration tests run against real dependencies** (database, broker, cache in containers), not mocks of them.
  *Why: a mock agrees with whatever the code assumes; the real dependency is what disagrees in production.*
- **Services that call each other have contract tests** (consumer-driven, e.g. Pact) or a committed schema with a breaking-change check (`~/.claude/guides/features/api-design.md`).
  *Why: each side's own tests pass while the two drift apart.*
- **Tests are independent and deterministic:** own data, any order, parallel-safe; inject the clock and random seeds; wait on a condition, never a fixed sleep.
  *Why: order-dependent and time-dependent tests are the main source of flaky failures.*
- **A flaky test is quarantined with an issue and an owner,** then fixed or deleted within a set time; never silently retried until green.
  *Why: a suite people re-run until green has stopped being a gate.*
- **Coverage is a signal, not a target.** Review which changed lines are uncovered (diff coverage) instead of chasing a percentage.
  *Why: a coverage target gets met with tests that execute code without asserting anything.*
- **Test data comes from builders with sensible defaults,** each test setting only the fields it is about.
  *Why: a shared fixture that every test leans on breaks dozens of tests at once when one needs a change.*

## Which tests to run when

- **While working, run only the tests the change can affect:** the changed module's own tests and those of the code that uses it. Save it as `tools/test.sh --changed`; the flags are in the stack guides. A suite that finishes in under a minute runs whole every time.
  *Why: a slow suite after every edit costs more waiting than it finds, and gets skipped when it matters.*
- **Run the full suite at set points:** before a push or merge to a shared branch, in CI, and before a release or deploy.
  *Why: picking tests is a guess about what depends on what; the full run catches what the guess missed.*
- **Run the full suite at once when the change reaches everything:** dependencies or the lockfile, build or test configuration, shared test helpers, a database schema, CI or the gate script itself, or a file the picker has no rule for.
  *Why: these change how every test runs, and a picker that follows imports does not see them.*
- **Slow parts that do not depend on each other run side by side,** inside the test script: separate suites, projects or shards, each with its own data and ports, no more at once than the machine has cores for.
  *Why: the full run gets shorter with no test dropped; shared data or an overloaded machine turns it flaky instead.*
- **No test picked is not a pass.** Find the test that covers the change, add one, or run the full suite.
  *Why: import-based pickers miss dynamic imports, child processes, config and data files, and can report success on zero tests.*
- **Say which tests ran:** "affected tests pass, full suite not run", never just "tests pass".
  *Why: a partial run reported as a full one is acted on as a full one.*
