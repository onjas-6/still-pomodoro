# Repository workflow

When a change is complete, commit it and push it to the current branch's remote
without asking for confirmation. Verify that the remote branch contains the
commit before reporting completion.

If the user requests local-only changes or a different workflow, follow that request.

## Resource acceptance for every feature

For every feature, follow the [feature resource acceptance SOP](README.md#feature-resource-acceptance).
Measure the affected workflow in a Release build, compare it with a same-machine baseline,
and check that background work stops when the feature ends. Review at least one concrete
optimization opportunity and record the result with the measurements. Fix reproducible
regressions and rerun the checks before calling the feature complete.

Run `./scripts/test-local.sh` for quiet checks on the user's Mac. During testing, leave
their running app and current desktop alone. Use the hosted macOS workflow for native
windows, reminders and render benchmarks, including baseline measurements. Wait for
the hosted results before reporting acceptance. Use `--show-test-windows` on the
user's desktop only when they explicitly ask to see a test or preview.
