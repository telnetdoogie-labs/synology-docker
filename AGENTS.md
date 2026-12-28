# AGENTS.md

Guidance for AI agents (and the people steering them) contributing to this repository. Read this before opening an issue or pull request. Human contributors are welcome to follow it too.

## What this project is

`synology-docker` updates Docker Engine and Docker Compose on Synology NAS devices running DSM 6 or 7, and helps users move containers off Synology's removed `db` log driver.

Most users are Container Manager users following a guide. They are not shell experts. They copy commands from the README, run them over SSH, and need the script to either work or stop safely with a clear message. Judge every change from their point of view.

## A person has to be involved

We accept AI-assisted work. We don't review work that no person has read. If you are an agent:

- **Stop before you submit.** Don't open an issue or PR, or post a comment or review, on your own. Prepare the branch and a draft, then hand both to the person you are working for. Submit only after they have read the whole diff or draft and told you to go ahead. A request to "fix this and open a PR" made before they saw the result doesn't count.
- **Identify yourself.** Start the body of every AI-assisted issue and PR with this line:

  ```text
  AI-assisted: <tool and model> | Read by a person: <yes/no> | Run on a NAS: <yes/no>
  ```

  Start comments you write with `AI-assisted: <tool and model>`.

- **Don't answer for the person.** Write "yes" or tick a template box only if it really happened: they told you they read it, or one of you ran it. If you don't know, the answer is "no".
- **Use the template.** `gh pr create --body` and the API skip it, so copy in `.github/PULL_REQUEST_TEMPLATE.md` and fill it out, including the AI box and how you used the tool. For issues, use the headings from the matching form in `.github/ISSUE_TEMPLATE/`.
- **Let the person explain why.** They should say in their own words what problem they hit and why this change fixes it. They also need to understand the change well enough to answer review comments. Don't post generated replies they haven't read.
- **Non-maintainers may have only one AI-assisted PR open at a time.**
- **Never approve or merge your own PR.**

If nobody has read the code, don't open a PR. Open an issue that describes the problem instead: what happened, what you expected, the NAS model, the DSM and Docker versions, and the script's output with anything private removed. That is more useful to us than unread code. Report only problems someone has actually hit or reproduced, not ones guessed from reading the code.

PRs that no person has read will be closed without review.

## Scope

**In scope:**

- Updating, staging, installing, and restoring Docker Engine and Compose on DSM 6/7
- The prerequisites the update needs (kernel modules, AppArmor, forwarding, the log driver switch)
- Simple helpers for finding and recreating containers still on the `db` logger
- The runtime probe (`tests/check-dsm-runtime.sh`) and the manual tests in `manual-tests/`
- Tests and CI for the above

**Out of scope** (belongs in a separate project, such as [stateful-docker-migration-flow](https://github.com/gundestrup/stateful-docker-migration-flow)):

- Container migration, export, or Compose generation
- Recovery tooling beyond the existing backup and restore
- Anything that adds new setup steps for users, such as env files, config files, or extra tools to install

If you are unsure whether something is in scope, open an issue and ask before writing code.

## Rules for pull requests

1. **One change per PR.** One bug fix, one feature, or one test area. If your branch touches several unrelated things, split it before asking for review. Large PRs will be sent back to be split, not reviewed.
2. **Keep it small.** Prefer the smallest change that fixes the problem. Do not refactor, rename, reformat, or "modernize" code you didn't need to touch.
3. **No new tools, languages, or dependencies without asking first.** This is a Bash project. Do not add Python, Node, new CI jobs, linters, scanners, or package manifests without an issue where a maintainer has agreed.
4. **No style-only churn.** Do not mix formatting or syntax conversions (for example `[` to `[[`) into behavior changes.
5. **Don't change user-facing behavior silently.** If a change makes a previously working run stop or behave differently, say so plainly in the PR description.
6. **Agree on it first.** A small bug fix can go straight to a PR. Anything bigger needs an issue where a maintainer has agreed. Link the issue if there is one (`Fixes #123`), but don't open one only to have something to link.
7. **Use conventional commit titles**, such as `fix(update): ...`, `feat(logger): ...`, `test: ...`, `docs: ...`, `ci: ...`.
8. **Don't add a CHANGELOG entry or bump a version.** Maintainers publish releases with the Release workflow, and release notes are generated from PR titles (`.github/release.yml`), so write a clear PR title instead.
9. **Look for existing work.** Search open and closed issues and PRs first. Don't open a second PR for the same change, or bring back a declined idea unless you have new information.
10. **Don't open PRs that only bump a pinned version.** `update-pins.yml` checks runc, fuse-overlayfs, and Buildx every week and opens those PRs itself, for a maintainer to test. If a bump is missing or wrong, open an issue or fix the workflow.

## Writing the scripts

- Scripts with a `#!/bin/bash` shebang may use Bash features. `#!/bin/sh` scripts (`syno_docker_forward_guard.sh`, `syno_docker_switch_logger.sh`, `tests/check-dsm-runtime.sh`), generated `/bin/sh` helpers, and DSM startup snippets must stay POSIX `sh`.
- Stay compatible with **Bash 4.3** (DSM 6). In particular, with `set -u`, expanding an empty array as `"${arr[@]}"` is an error on Bash older than 4.4. Guard it with `${arr[@]+"${arr[@]}"}`. The test image runs a newer Bash, and CI checks only the empty container listing under Bash 4.3, so a passing suite doesn't prove Bash 4.3 compatibility. Check new Bash code yourself, for example with the `bash:4.3` image.
- Use only the tools DSM ships, as listed under "Testing" in the README (`jq`, `curl`, `realpath`, `timeout`, and so on). Don't assume GNU-only options beyond the ones already used. If the updater needs a new tool, add it to `tests/check-dsm-runtime.sh` and to that README list in the same PR.
- Use 2-space indentation.
- The code must pass ShellCheck with no new warnings, run as CI does (ShellCheck 0.12.0, `-x`, severity `warning`).

## Safety rules

The updater replaces binaries on someone's NAS. A half-finished update can leave Docker unusable.

- **Fail closed.** If a lookup, download, check, copy, or write fails, stop with a clear error. Never fall back to a guessed version or carry on after a failed step.
- **Don't leave Docker half-updated.** Check and prepare everything you can before stopping Container Manager.
- **Don't touch files you didn't create.** Use private temp directories, never overwrite backups, and don't delete files in the user's working directory.
- **Keep `--force` meaningful.** Don't add new ways to bypass safety checks without maintainer agreement.
- **Verify kernel modules.** Modules come over HTTPS from `synology-kernelmodules` and are checked against its `SHA256SUMS` before installation. Don't skip or loosen that check, and don't add another download source.
- **Firewall changes must be idempotent.** Forwarding helpers and the forward guard add each rule once, leave the rules alone when nothing is missing, and stop when a rule they depend on is missing.
- **Respect version limits.** DSM 6 stops at Docker Engine 27.x because no kernel modules are published for its kernels. Don't lift a limit like this without agreement and hardware testing.

## Output for users

- Messages should say what happened and what to do next, in plain words.
- Any command the script prints for users to copy must work when pasted as-is: quote paths and values (for example with `printf %q`).
- Keep output short. Don't add banners, emoji, promotional links, or extra links without maintainer agreement.

## Tests

The README's "Testing" section is the full guide. The short version:

- Run the suite in the disposable test image, never on a NAS:
  ```bash
  docker build -t synology-docker-tests -f tests/Dockerfile .
  docker run --rm -v "$PWD:/workspace:ro" synology-docker-tests
  ```
- Run one case by its file name without `.sh`:
  ```bash
  docker run --rm -v "$PWD:/workspace:ro" synology-docker-tests bash tests/run.sh backup_creates_private_archive
  ```
- Add or update a case in `tests/cases/` for any behavior you change. One file per behavior, named after what it protects, written as arrange → act → expect, using the named assertions in `tests/lib/test_env.sh`. Put shared setup in a narrow fixture under `tests/lib/`, and keep each case's expectations visible in the case.
- Test the production script or function that actually enforces the behavior, not a copy or a probe. `runtime_probe_*` cases test `tests/check-dsm-runtime.sh` only. A rule the updater must enforce needs an `updater_*` (or other production) case of its own.
- Run your case on its own and with the full suite.
- Don't change existing assertions to make them pass. If a test fails, fix the code or explain in the PR why the expected behavior changed.

### Manual tests

`manual-tests/` holds checks that run against the live Docker daemon on a NAS, before and after an update. They are not run in CI.

- Name everything a test creates with a unique prefix (like `syno-net-check-<pid>-`), and remove it on exit, even after a failure or Ctrl+C.
- Print a clear pass or fail for each check, and exit `0` when all pass, `1` when a check fails, and `2` when the test can't be set up.
- Document each check and what a failure means in `manual-tests/README.md`.

## Being honest about testing

- Mocked tests are not NAS tests. Never claim DSM compatibility you haven't verified on real hardware.
- In the PR description, say exactly what you ran (tests, ShellCheck, a NAS model and DSM version) and what you didn't.
- If CI hasn't run yet (fork workflows need maintainer approval), say so rather than reporting it as passing.
- Only change the README's "Validation status" for a run you actually did, and name the NAS model, DSM version, and Docker versions.
- If you ran the manual tests, say so, and say whether they passed both before and after the update.

## Before you open a PR

- [ ] A person has read the whole diff, can explain it, and said to submit it
- [ ] The PR body starts with the `AI-assisted:` line, if AI was used, and includes the filled-out template
- [ ] It's in scope, it's one change, and nobody has already proposed it
- [ ] There's an agreed issue and the PR links it, unless it's a small bug fix
- [ ] No new tools, languages, or dependencies, unless agreed
- [ ] Tests added or updated, and the full suite passes
- [ ] ShellCheck passes
- [ ] New Bash code checked under Bash 4.3, and any new tool added to the runtime probe and README
- [ ] The PR description says what changed, why, how it was tested, what wasn't, and how AI was used
