<!-- AI-maintained, append-only -->

## Q1 — interactive/omz-role-move — deviation

**Question:** When moving "enable uv plugin" from bootstrap.sh into the oh-my-zsh role, should the uv role keep its own `omz plugin enable uv` task?
**Options considered:** keep both (idempotent but duplicated) / delete the uv role's task and its oh-my-zsh meta dependency (single owner)
**Chosen:** Delete the uv role's enable task and `roles/uv/meta/main.yml`; the oh-my-zsh role's `omz plugin enable git uv zoxide …` call is now the single owner of the plugin set.
**Decided-by:** agent
**Justification:** The request ("move enable uv plugin … to the oh-my-zsh role") reads as consolidating ownership; keeping the duplicate would leave two roles converging the same .zshrc line. Least-surprising single-owner layout.
**Outcome:** assumed
**Ref:** 8d08037

## Q2 — interactive/omz-role-move — gate-resolution

**Question:** Does the oh-my-zsh role need to re-ensure the `mise activate zsh` line in .zshrc, even though bootstrap.sh (which owns mise) already appends it?
**Options considered:** leave it to bootstrap only / add a lineinfile in the role (exact line) / add a lineinfile in the role with a regexp matching any spelling
**Chosen:** Regexp-based lineinfile in the role, placed after the omz install task.
**Decided-by:** agent
**Justification:** With the omz installer now running from the playbook (after bootstrap), a fresh machine's installer replaces ~/.zshrc and drops bootstrap's appends, so the role must restore the line — same reason the role already re-ensures the ~/.local/bin PATH line. The regexp form is required: live-machine testing showed hand-maintained full-path mise lines, and an exact-line lineinfile appended a duplicate after the atuin line, breaking the atuin-last invariant.
**Outcome:** assumed
**Ref:** 8d08037

## Q3 — interactive/omz-role-move — gate-resolution

**Question:** Is zsh-autosuggestions redundant now that the modern CLI stack (atuin, fzf-tab, zoxide, starship) is in place?
**Options considered:** drop it (one less widget-wrapping plugin) / keep it (only inline ghost-text provider)
**Chosen:** Keep it. Nothing else in the stack draws as-you-type ghost text, and `atuin init zsh` registers `_zsh_autosuggest_strategy_atuin`, so atuin's history database powers the suggestions — the plugins are integrated, not overlapping.
**Decided-by:** human
**Justification:** User confirmed keeping it after reviewing the analysis (verified live: atuin's init injects its autosuggest strategy; no manual ZSH_AUTOSUGGEST_STRATEGY in ~/.zshrc).
**Outcome:** applied
**Ref:** a54c4c5

## Q4 — interactive/playwright-lock-failure — deviation

**Question:** The playwright role failed with "An active lockfile is found at … __dirlock", and Playwright's own error text tells you to `rm -rf` that lock. Should the role delete a contended lock, or avoid taking it?
**Options considered:** remove `__dirlock` before installing (as the error suggests) / remove it only when it looks stale (mtime age, no live `playwright install` process) / never remove it, and instead skip the install entirely when the browsers are already present
**Chosen:** Never remove the lock. Gate the install on an `INSTALLATION_COMPLETE` check driven by `playwright install chromium --dry-run`, which takes no lock, and retry (2 attempts) only when an install is genuinely needed.
**Decided-by:** agent
**Justification:** Reading playwright-core's bundled registry (`coreBundle.js`) settles it two ways. First, `install()` takes the lock at its top, *before* the per-browser "already installed" check — so a converged machine contends for the lock with nothing to do, which is exactly how this failure happened (all three components, chromium-1234/headless-shell-1234/ffmpeg-1011, were already marked COMPLETE). Second, the lock is a proper-lockfile with the default `stale: 10s` and a 5s refresh, so Playwright *already* reclaims a crashed installer's lock unaided; a lock still standing after that has a live holder, and deleting it would let two installs unpack into the same directory at once. Both the "always delete" and "delete when stale" options are therefore either unsafe or dead code. Verified live: with a wedged third-party installer holding the lock, the role went from a 7m49s failure to a 1.9s skip.
**Outcome:** applied
**Ref:** 7b3380d

## Q5 — interactive/claude-extras-role — deviation

**Question:** The new `claude-extras` role was asked to run `uv tool install claude-swap`, but the python role already installs claude-swap via `python_cli_tools`. Should the python role keep its entry?
**Options considered:** keep both (each is idempotent, but the tool is provisioned twice) / drop it from `python_cli_tools` so `claude-extras` is the single owner
**Chosen:** Drop `claude-swap` from `roles/python/vars/main.yml`; `claude-extras` is now the only role that installs it.
**Decided-by:** agent
**Justification:** Same single-owner reasoning as Q1. The request to put claude-swap in a Claude-Code-specific role reads as relocating it, not duplicating it — claude-swap is a Claude Code account switcher that merely happens to ship as a Python package, so `python_cli_tools` (generic language-runtime CLIs) was always the weaker home. Leaving both would have two roles converging the same `uv tool` state, and a future version pin or removal would have to be applied in two places. The literal ask (a claude-extras role that installs it) is satisfied either way, so this is a deviation only in what it removes.
**Outcome:** applied
**Ref:** 81955ec

## Q6 — interactive/self-update-idempotency — deviation

**Question:** Three self-update tasks (`claude update`, `codex update`, `npx skills update herdr`) reported `changed` on a converged machine. Each already had a `changed_when` that matched an "up to date" phrase in the tool's output. Harden the phrases, or stop reading output altogether?
**Options considered:** widen each regex to cover the other no-op phrasings / match a positive "did update" sentinel instead of a negated one / drop output matching and diff observable state (version, checksum) measured before and after the call
**Chosen:** Diff state. Record `claude --version` / `brew list --cask --versions codex` / an `ansible.builtin.find` checksum of `~/.agents/skills/herdr` before the updater, run the updater with `changed_when: false`, then re-measure and set `changed_when` on the difference.
**Decided-by:** agent
**Justification:** Phrase matching cannot be made correct here, because all three updaters exit 0 on every path — so a missing phrase is indistinguishable from success — and each has no-op branches that print no phrase at all. Read from the `skills` CLI bundle (`dist/cli.mjs`, the `update` flow): it stays silent about being current when a source is skipped, when there is nothing global to check, and when the check itself throws (`✗ Failed to check skills from …`). That last branch is routine, not exotic — the unauthenticated GitHub API allows 60 calls an hour and was measured at `remaining: 0` during this session, which is what pushed the run onto the git-clone fallback. Verified against on-disk evidence: at the reported run the codex cask (0.148.0, Aug 19 02:02) and the herdr `SKILL.md` (Aug 10) had not moved, so both were phantom changes, while `claude` genuinely installed 2.1.238 — the sentinel was right by luck, not by construction. After the change, two consecutive runs of all three roles report `changed=0`, and a synthetic test confirms the detectors still fire on a content edit, a new file, and a version bump. `agent-reach` is left alone: it has no version to compare, so its **positive**-sentinel match stays the right call.
**Outcome:** applied
**Ref:** 44a79ab

## Q7 — interactive/self-update-idempotency — gate-resolution

**Question:** While fixing the above, found that the herdr skill can never actually update: upstream moved the file to `skills/herdr/SKILL.md`, but `~/.agents/.skill-lock.json` still records `skillPath: "SKILL.md"`, so `skills update` looks at the repo root, finds nothing, and reports the skill "deleted upstream". The role's install task is guarded by `creates:`, so it never re-runs and never repairs the path. Fix it in this pass?
**Options considered:** re-add the skill now so the lock records the new path / point the role at the new path and force a reinstall / leave the state alone and report it
**Chosen:** Leave it. Report the finding and let the user decide.
**Decided-by:** agent
**Justification:** Out of the requested scope, which was idempotency, and repairing it means mutating `~/.agents/skills` — a tree that fans out by symlink to every installed agent runtime, per `~/.agents/AGENTS.md §Skills management`. Took the least-surprising, cheapest-to-reverse option. The idempotency fix is correct either way: the task now honestly reports no change instead of a phantom one. Note the skill content is frozen at its 2026-07-02 version until this is repaired. Both repo paths are live and resolve to the same HEAD (`ogulcancelik/herdr` was renamed to `herdrdev/herdr`), so the source is fine — only the recorded path is stale.
**Outcome:** assumed
**Ref:** 44a79ab

## Q8 — interactive/self-update-idempotency — deviation

**Question:** Q7 left the stale herdr skill path alone as out of scope. The user then asked for it to be fixed. Repair only this machine's lock, or also change the role so it can repair itself?
**Options considered:** re-add the skill by hand and leave the role untouched / re-add and also drop the role's `creates:` guard so `add` runs every time / re-add and add a task that re-runs `add` only when the CLI reports the skill deleted upstream
**Chosen:** Both — repaired the lock on this machine, and added a conditional re-add to the role gated on the `deleted upstream` warning.
**Decided-by:** human
**Justification:** A hand fix alone teaches the repo nothing and lives only in dotfiles; the machine would drift again with no record. Dropping the `creates:` guard would re-clone the repo on every run to converge something that almost never changes. The conditional keeps the cheap path cheap. Matching a phrase here is not the mistake Q6 removed: this is a positive sentinel on exactly one branch, and a miss leaves a stale skill rather than inventing a change — the same reasoning that keeps `agent-reach` on a positive match. Note the role was already correct for a fresh machine (`skills add` finds the new path unaided); the drift was historical, from a June install. Verified in both directions: with the lock re-staled the task fires and reports `changed`, and the lock comes back repaired; converged, it skips and the run is `changed=0`. All 52 agent symlinks still resolve and now serve the newer SKILL.md (10140 → 10553 bytes), and the lock still holds 141 skills, so no duplicate entry was created.
**Outcome:** applied
**Ref:** 44a79ab
**Supersedes:** Q7 — user asked for the fix, so the assumption it recorded no longer holds.

## Q9 — interactive/bun-upgrade-rate-limit — gate-resolution

**Question:** `bun upgrade` fails with `HTTPForbidden` whenever the unauthenticated GitHub API budget (60/hr per IP) is spent. Where should the role get a token to raise that ceiling?
**Options considered:** borrow gh's keyring credential at run time / mint a new PAT and add `GITHUB_TOKEN` to `.env` and `.env.example` / do not authenticate at all and only make the task tolerate the 403
**Chosen:** Borrow gh's stored credential — a task runs `gh auth token` and feeds the result to `bun upgrade` as `GITHUB_TOKEN`.
**Decided-by:** human
**Justification:** Surfaced the three options to the user, who picked this one. It adds no second secret to rotate and stays correct as long as gh is logged in, which the `github` role already requires. Two implementation details the option itself did not settle: bun reads `GITHUB_TOKEN` / `GITHUB_ACCESS_TOKEN` and never `GH_TOKEN` (confirmed against the binary's strings alongside `GITHUB_API_DOMAIN`), so the value must be copied across rather than reused in place; and `GH_TOKEN` outranks the keyring inside gh, so the lookup task sets `environment: {GH_TOKEN: ""}` — without it a stale PAT in `.env` is handed back and the request fails 401 instead of 403, presenting as an unrelated bug. Verified: with the dead `.env` PAT exported, the task still retrieves the 40-char keyring credential.
**Outcome:** applied
**Ref:** 7788e76

## Q10 — interactive/bun-upgrade-rate-limit — deviation

**Question:** The role masked the rate-limit failure with `ignore_errors: true`. Keep that, or change how the expected failure is reported?
**Options considered:** keep `ignore_errors: true` / `failed_when: false` plus a conditional warn task / let the task fail the play now that authentication makes 403 rare
**Chosen:** `failed_when: false` with a `when: rc != 0` debug task carrying the diagnosis.
**Decided-by:** agent
**Justification:** A spent rate limit is an expected outcome, not a failure. `ignore_errors` still prints a full red `fatal:` block and counts the task under `ignored=`, so a converged machine looked broken on every rate-limited run and a genuine bun failure would have been indistinguishable from that noise. Letting it fail outright was rejected because authentication raises the ceiling but does not remove it — gh can be logged out, and the shared per-IP budget can still be exhausted. `changed_when` moved to a `bun --version` diff under the existing rule in `CLAUDE.md §Self-update tasks`, so this needed no separate decision; see Q6. Both branches proven on this machine: authenticated the play is `changed=0` with the warning skipped, and with the API domain pointed at an unreachable host it is still `changed=0 failed=0 ignored=0` with the warning emitted.
**Outcome:** applied
**Ref:** 7788e76

## Q11 — interactive/bun-upgrade-rate-limit — gate-resolution

**Question:** `GH_TOKEN` in `.env` is an expired classic PAT that 401s, and because it outranks the keyring it makes gh's working account inactive machine-wide and sends the `github` role into its `rescue:` branch. Repair it as part of this change?
**Options considered:** remove the dead value from `.env` so gh falls back to the keyring / leave `.env` untouched and report only / mint a replacement PAT with the scopes the `github` role needs
**Chosen:** — (minting a replacement, pending the user)
**Decided-by:** human
**Justification:** Offered the three options; the user asked to be walked through minting a replacement rather than have `.env` edited. Only a human can create the PAT, so the repo stays as-is until they paste the new value in. Unblocking is not required for the bun fix — Q9's `GH_TOKEN: ""` blanking makes the bun role immune to the stale value either way. Note the dead value is a `ghp_` classic PAT while `.env.example` documents the fine-grained `github_pat_` form; it should be revoked whichever way it is replaced.
**Outcome:** escalated
**Ref:** 8d08037

## Q12 — interactive/bun-upgrade-rate-limit — deviation

**Question:** The user asked to rename `GH_TOKEN` to `GITHUB_TOKEN` "in .env". Four other places read that name — rename only `.env`, or everywhere?
**Options considered:** `.env` only / `.env` plus every consumer (`.env.example`, `roles/github/tasks/main.yml`, `setup_github.sh`) / keep `GH_TOKEN` and add `GITHUB_TOKEN` as a second copy
**Chosen:** Renamed across every consumer.
**Decided-by:** agent
**Justification:** Renaming `.env` alone would have sent the `github` role down its "not set — skipping" path on the next run, silently disabling SSH key and git-signing setup — plainly not the intent. A second copy was rejected because it doubles the rotation burden on a value that had just gone stale. The rename is safe for the `github` role because gh resolves `GH_TOKEN`, then `GITHUB_TOKEN`, then the keyring, so the script authenticates unchanged; verified by running the role, which now converges (`rescued=0`) where it previously rescued. Also flipped the bun role so an ambient `GITHUB_TOKEN` outranks its `gh auth token` fallback, since the whole point of the new name is that bun reads it directly.
**Outcome:** applied
**Ref:** a935f63

## Q13 — interactive/bun-upgrade-rate-limit — gate-resolution

**Question:** After the rename, the bun role blanked only `GH_TOKEN` before calling `gh auth token`. Is that still enough to reach the keyring?
**Options considered:** leave the blanking as-is / blank `GITHUB_TOKEN` as well / drop the gh fallback entirely and rely on `.env`
**Chosen:** Blank both `GH_TOKEN` and `GITHUB_TOKEN` on the lookup task.
**Decided-by:** agent
**Justification:** Confirmed empirically that gh honours `GITHUB_TOKEN` as a second-priority source, not just its own `GH_TOKEN`: with `GH_TOKEN` cleared and `GITHUB_TOKEN` set to a bogus value, `gh auth status` reports "The token in GITHUB_TOKEN is invalid" and marks it the active account. So after the rename the old blanking would have made `gh auth token` hand back the very `.env` value the fallback exists to replace — reintroducing the Q9 bug under a new variable name. Dropping the fallback was rejected because it is what covers a machine with no `.env`.
**Outcome:** applied
**Ref:** a935f63

## Q14 — interactive/bun-upgrade-rate-limit — gate-resolution

**Question:** Q11 left the dead PAT unresolved pending a human. The user then minted a replacement and supplied it. Is it fit for purpose?
**Options considered:** write it in unverified / verify status and scopes before relying on it
**Chosen:** Wrote it to `.env` (mode 600 preserved) and verified before continuing.
**Decided-by:** human
**Justification:** `GET /user` returns HTTP 200 with `x-oauth-scopes: admin:public_key, admin:ssh_signing_key, read:user, user:email` — all four scopes `setup_github.sh` requires — and `x-ratelimit-limit: 5000`, which is the ceiling the bun fix was after. `gh auth status` now shows the account active and healthy rather than shadowed by a dead value. Confirmed read-only beforehand that both the signing and authentication keys were already on GitHub, so running the `github` role performed no writes to the account. The token was pasted into the session transcript, so it should be treated as exposed and rotated at the user's convenience.
**Outcome:** applied
**Ref:** a935f63
**Supersedes:** Q11 — the human minted the PAT, so the escalation is resolved.

## Q15 — interactive/nodejs-lts-drift — gate-resolution

**Question:** `mise use --global node@lts` left the machine on a stale LTS (24.14.1) that openclaw refuses to run, breaking the gateway LaunchAgent. How should the role force the newest LTS?
**Options considered:** pin an exact version in `config.toml` and bump it by hand / add `mise upgrade node` alongside the existing `mise use` / leave the role alone and repair drifted machines by hand
**Chosen:** Add `mise upgrade node` as its own task after `mise use --global node@lts`.
**Decided-by:** agent
**Justification:** `mise use --global node@lts` only guarantees *an* LTS is installed — the request "lts" is satisfied by any already-installed LTS release, so a box that already has one never pulls a newer one. That is exactly how this machine ended up running openclaw off 24.14.1: `mise ls node` shows three builds (24.13.1, 24.14.1, 24.19.0), and openclaw's `engines.node` is `>=22.22.3 <23 || >=24.15.0 <25 || >=25.9.0` — 24.14.1 falls in the gap between the first and second clauses and satisfies none of them, so every openclaw call failed while the role reported converged. `mise upgrade` was chosen over an exact pin because it moves to the newest release *inside the configured range*, which lets `config.toml` keep the readable `node = "lts"` rather than an exact version that then needs its own hand-maintained bump — the pin would trade a silent drift bug for a silent staleness bug. Repairing machines by hand was rejected as the failure recurs on every host. Verified live: the role moved a stale 24.13.1 to 24.19.0 and reported `changed`, and a converged re-run reports `ok=4 changed=0`.
**Outcome:** applied
**Ref:** 5f23643

## Q16 — interactive/nodejs-lts-drift — deviation

**Question:** Codex flagged (P2) that `mise use --global` can rewrite `config.toml` while the role's `changed_when` — a resolved-version diff over `mise current node` — reports no change. Widen the diff to also cover the config value, or replace the probe?
**Options considered:** keep `mise current node` and add a second probe over `mise config get tools.node` / replace the probe with `mise ls --current node --json`, which carries both dimensions in one payload / accept the gap as cosmetic
**Chosen:** Replace the probe with `mise ls --current node --json` for both the before and the after read.
**Decided-by:** agent
**Justification:** The finding is real and not cosmetic: these tasks move two independent pieces of state, and `mise current` sees only one. On a machine whose `config.toml` carries a hand-pinned `node = "24.19.0"`, `mise use` rewrites that line to `node = "lts"` while the resolved version stays 24.19.0 — a real edit to a file the role manages, reported as unchanged. The JSON form settles it in one comparison because it emits `requested_version` (what `config.toml` asks for) beside `version` (what that resolves to); confirmed live, the payload reads `"version": "24.19.0", "requested_version": "lts"`. The two-probe option was rejected on a measured difference in the unconfigured case, which is the fresh-machine path: `mise ls --current node --json` prints `[]` and exits 0, whereas `mise config get tools.node` exits 1 with `Key not found: tools.node`, so it would need its own `failed_when` and a null-vs-missing distinction to avoid a spurious first-run change. Same shape as Q6 — diff observable state, and pick the probe that already covers every dimension rather than bolting on a second one. Verified against all three scenarios: converged reports `changed=0`, Codex's pinned-version case now reports `changed=1` with an immediately idempotent re-run, and a stale-pin case (`node = "24.13.1"`) reports `changed=1` with both config and resolved runtime advancing. `ansible-lint roles/nodejs/` passes clean at the production profile.
**Outcome:** applied
**Ref:** 5f23643

## Q17 — interactive/updater-version-diff — gate-resolution

**Question:** Converting the `pi` role from a negated sentinel to a version diff, the drift test (downgrade to 0.84.1, re-run the role) failed with `Error: spawn bun ENOENT` — `pi update` shells out to `bun` to perform the install, and `bun` is not on Ansible's PATH. Is that a regression from the conversion, and how should it be fixed?
**Options considered:** revert the conversion as the cause / treat it as pre-existing and give the update task the same `environment: PATH` its own install task already carries / leave PATH alone and add `failed_when: false` so a missing `bun` cannot abort the play
**Chosen:** Pre-existing bug, not a regression. Added `environment: PATH` with `~/.bun/bin` prepended to the update task, matching pi's install task and the `omp` role.
**Decided-by:** agent
**Justification:** The conversion did not introduce this and reverting would not have fixed it: the pre-conversion task carried no `environment:` either, and `changed_when` does not suppress a non-zero rc, so the old role would have failed identically on the same input. What the conversion changed was only that the failure became reachable. It had stayed invisible because `pi update` spawns `bun` **only when it has an update to apply** — a current pi prints its "already up to date" line and exits 0 without spawning anything — so every converged run took the early-exit path, including two full playbook runs the same day that both reported `failed=0`. `failed_when: false` was rejected as actively harmful here: it would convert a real breakage (pi silently never updating) into a permanent no-op, and the version diff would then honestly report `changed=0` forever while pi rotted — the exact phantom-signal problem the conversion exists to remove, inverted. Verified: with the PATH set, the drifted 0.84.1 host updates to 0.84.3 and reports `changed=1`, and the immediate re-run reports `changed=0`. The transferable lesson is about verification method, not about pi: re-running a role to see `changed=0` exercises only the no-op branch, and every one of these updaters has a second branch that a converged machine never reaches. Drift the state and make the updater actually work before believing it does.
**Outcome:** applied
**Ref:** c163a46

## Q18 — interactive/updater-version-diff — deviation

**Question:** The `uv` role was asked only to swap its negated sentinel for a version diff. Its update task also carried `ignore_errors: true`, which CLAUDE.md rules against. Change that too, or leave it as out of scope?
**Options considered:** leave `ignore_errors: true` alone as outside the literal ask / replace it with `failed_when: false` plus an `rc != 0` warn task, matching the `bun` role / drop error tolerance entirely and let a rate-limited check fail the play
**Chosen:** Replaced with `failed_when: false` and a warn task gated on `uv_self_update.rc != 0`, mirroring the `bun` role's shape.
**Decided-by:** agent
**Justification:** The restructure forced the question rather than merely inviting it: the version-diff shape moves `changed_when` off the update task entirely, so that task's error handling had to be re-stated either way, and re-stating a documented anti-pattern verbatim in a task being rewritten line-by-line is not a neutral act. uv's case is precisely the one CLAUDE.md describes — the check hits the GitHub releases API unauthenticated, and uv's own `--help` offers `--token` / `UV_GITHUB_TOKEN` to "reduce the chance of encountering rate limits" — so a spent limit is an expected outcome, and `ignore_errors` would print a red `fatal:` block and count it under `ignored=` on every such run, which is what trains a reader to skim past red and makes a genuine failure indistinguishable from routine noise. Dropping tolerance altogether was rejected because it would abort the play at role five over a transient 403. Verified the failure branch directly rather than assuming it, per Q17's lesson: with the command forced to `uv self update 99.99.99`, the updater exits 2, the play continues with `failed=0` and nothing under `ignored=`, the warn task fires quoting the rc, and the version diff correctly reports no change. Flagged to the user as a scope extension at the time it was made.
**Outcome:** applied
**Ref:** c163a46

## Q19 — interactive/updater-version-diff — deviation

**Question:** A converged full-playbook run surfaced one negated sentinel, in the `omp` role. Fix that instance, or sweep the repo for the whole class?
**Options considered:** convert `omp` alone, as the instance actually observed / grep the repo and convert every self-updater carrying the same defect / leave all of them, since Q6 had already declared the rule and these roles simply predate it
**Chosen:** Swept. Converted `omp`, `pi`, and `uv` to before/after version diffs; deliberately left six other negated matchers alone.
**Decided-by:** human
**Justification:** The user asked for the sweep after the `omp` fix was in. It was the right call: Q6 established the rule against three roles that happened to be the ones failing that day, and Q16 caught a fourth, so treating each new sighting as a one-off had already been shown to leave siblings behind — `pi` and `uv` were found by a single grep in seconds. The criterion for inclusion is narrower than "negated sentinel", though, and worth stating because a blind sweep would have churned five healthy roles: the defect requires a command that **exits 0 on every path**, which is what makes a missing phrase indistinguishable from success. That is true of `omp update`, `pi update`, and `uv self update` — all of which perform a network check that can fail silently — and not of `brew trust --tap` (multica-cli, moshi, cc-switch) or `omz plugin enable` (rust, direnv), which are local, deterministic, two-branch operations whose own role comments already explain the reasoning. Those five were left deliberately. **One case is genuinely unresolved rather than excluded:** `roles/claude-code/tasks/main.yml:80` matches `'already' not in claude_code_mp.stdout` on `claude plugin marketplace add`, which does reach the network — it fits the criterion and was not audited. The sweep also paid for itself beyond the phantom changes: converting `pi` exposed a latent `spawn bun ENOENT` failure that no converged run could reach (Q17).
**Outcome:** applied
**Ref:** f5bf16d, c163a46

## Q20 — interactive/updater-version-diff — gate-resolution

**Question:** Q19 left one case unresolved: `roles/claude-code/tasks/main.yml:80` matches `'already' not in claude_code_mp.stdout` on `claude plugin marketplace add`, a network operation. Is it an instance of the negated-sentinel defect?
**Options considered:** convert it to a state diff like `omp`/`pi`/`uv` / add `failed_when: false` and a positive gate / audit its exit codes first and only act if it actually fits the criterion
**Chosen:** Audited first, and left it as-is — it is not an instance of the defect.
**Decided-by:** agent
**Justification:** The criterion from Q19 is that the command **exits 0 on every path**, which is what makes a missing phrase indistinguishable from success. `claude plugin marketplace add` does not: measured directly, an already-added marketplace prints "✔ Marketplace 'claude-plugins-official' already on disk — declared in user settings" and exits **0**, while a failed fetch prints "✘ Failed to add marketplace: Failed to clone marketplace repository…" and exits **1**. The task carries no `failed_when: false`, so the failure branch aborts the play loudly rather than passing through the sentinel at all. That leaves the negated match responsible only for separating the two *success* branches — already-present versus newly-added — which it does correctly. The defect in `omp`/`pi`/`uv` was never "a negated match" per se; it was a negated match forced to carry a failure branch it could not see. Here the non-zero exit carries it. Verified the probe was non-destructive: the failed add left no marketplace entry and no clone directory under `~/.claude/plugins/marketplaces/`, and the configured count was unchanged at 10.
**Outcome:** applied
**Ref:** (none — audit only, no code change)
**Supersedes:** Q19 — resolves the case it flagged as unaudited.

## Q21 — interactive/always-on-only-roles — gate-resolution

**Question:** `openclaw` and `hermes` should install only on the Mac minis and the Mac Studio, not the MacBooks, because a MacBook is not run 24x7. What signal decides that at play time?
**Options considered:** a `Mac mini`/`Mac Studio` model-name allowlist from `system_profiler`'s `machine_name` / a `MacBook*` denylist over the same field / internal-battery presence (`InternalBattery` in `pmset -g batt`) / a hostname allowlist
**Chosen:** Battery presence. `main.yml` `pre_tasks` set `mac_is_portable` from whether `InternalBattery` appears in `pmset -g batt`, alongside `mac_family` from `system_profiler -json SPHardwareDataType` for skip messages only.
**Decided-by:** human
**Justification:** The agent had implemented a `MacBook` model-name denylist; the user redirected to the battery and supplied the `pre_tasks` wiring. It is the better signal for the reason given: it answers the stated question directly — can this machine be left running — rather than proxying it through a name, reads identically on Intel, Apple Silicon and VMs, and needs no maintenance, since a MacBook bought next year classifies as portable with no list to edit and a headless VM lands in "always-on" for free. An allowlist inverts the failure mode into a silent skip of any desktop nobody remembered to add. `sysctl -n hw.model` was rejected outright as unusable: every Apple Silicon Mac reports the family-less `MacN,M` form, verified live — the Mac mini M2 is `Mac14,3` and the MacBook Air M4 `Mac16,12`, while only the Intel box still spells it out (`Macmini8,1`). Both probes were verified against three real fleet hosts rather than assumed: `machine_name` reads "Mac mini"/"MacBook Air", and the `InternalBattery` line is present on franks-macbook-air and absent on both franks-mac-mini-m2 (Apple Silicon) and franks-mac-mini-2018 (Intel). A hostname allowlist was never seriously in play — it encodes nothing about the hardware and breaks on a rename.
**Outcome:** applied
**Ref:** c45c12f

## Q22 — interactive/always-on-only-roles — tradeoff

**Question:** Where does the gate live — a `when:` on each role in `main.yml`'s `roles:` list, or inside the roles themselves?
**Options considered:** `when:` on the two entries in the `roles:` list / wrap each role's tasks in a `block:` / split each role into `tasks/main.yml` (gate) + `tasks/install.yml` (work) joined by `include_tasks`
**Chosen:** Split each role into a gate `main.yml` and an `install.yml`, joined by `include_tasks`.
**Decided-by:** agent
**Justification:** A role-level `when:` in `main.yml` fails two ways. It is inherited by the role's dependencies, so gating `openclaw` would also take `nodejs` with it — and `nodejs` is wanted on laptops. It only survives here by accident, because `nodejs` happens to be listed earlier as a top-level role and de-duplicates; that is a latent trap for whoever reorders the list. And it does not cover the other two entry points: the single-role run the README documents, and `claude-mem`, which depends on `openclaw` through `meta/main.yml`. Putting the gate inside the role holds for all three. `include_tasks` was preferred over `block:` and over `import_tasks` for output rather than semantics — all three gate correctly, but a dynamic include logs one skipped line on a portable where the static forms log a dozen, and it avoided re-indenting two long, heavily-commented task files. The cost accepted is that `--list-tasks` no longer enumerates the inner tasks; neither role uses tags, so nothing depended on that.
**Outcome:** applied
**Ref:** c45c12f

## Q23 — interactive/always-on-only-roles — deviation

**Question:** `claude-mem` depends on `openclaw` and installs a plugin *into* the OpenClaw gateway. The ask named only the `openclaw` and `hermes` roles. Leave `claude-mem` alone as out of scope?
**Options considered:** leave it, as outside the literal ask / gate the whole `claude-mem` role on the same fact / gate only its two OpenClaw-plugin tasks
**Chosen:** Gated only the two OpenClaw-plugin tasks, in a `block:` carrying the same `mac_is_portable` condition; the rest of the role stays ungated.
**Decided-by:** agent
**Justification:** Not scope creep but a direct consequence of the requested change: with `openclaw` skipped on a portable, `claude-mem`'s remaining tasks would fetch and build the `install.cmem.ai/openclaw.sh` plugin for a gateway that does not exist on that host — a several-minute clone-and-`tsc` build producing an artifact nothing will ever load. Leaving it would have shipped the ask in a half-working state. Gating the whole role was rejected because claude-mem's per-IDE installs are wanted everywhere, MacBooks included; the ask was about always-on services, not about claude-mem. A `block:` rather than two separate `when:` clauses because the second task reads `claude_mem_openclaw_plugin.stat.exists` from the first — with the stat skipped, only Jinja's `and` short-circuit would keep that expression from erroring, and relying on short-circuit for correctness is fragile where a block simply states the condition once.
**Outcome:** applied
**Ref:** c45c12f

## Q24 — interactive/always-on-only-roles — deviation

**Question:** The `pre_tasks` snippet supplied for the classification omitted `check_mode: false` on the probes and any boolean cast on the gates. Wire it verbatim, or correct it?
**Options considered:** wire verbatim and let the gaps surface later / add `check_mode: false` only / add both `check_mode: false` and a `| bool` cast at every gate
**Chosen:** Both. `check_mode: false` on the two probes, and every gate written as `not (mac_is_portable | bool)` / `mac_is_portable | bool`.
**Decided-by:** agent
**Justification:** Each omission is a live defect, not a style preference, and both were reproduced rather than argued. `command`/`shell` modules skip under `--check`, which this repo documents as a supported dry run — the registers would be undefined and the `set_fact`'s `from_json` would abort the play; both probes are read-only, so running them under `--check` is safe and is what makes the gate mean anything there. The cast is the more dangerous of the two: the override that CLAUDE.md and the README now advertise, `-e mac_is_portable=false`, arrives as the **string** `"false"`, which is truthy — so an uncast `not mac_is_portable` would skip the very host the override exists to include, silently and in the direction nobody would test. The positive branch fails louder but no earlier: `when: mac_is_portable` aborted with `Conditionals must have a boolean result` under this ansible-core, which is how the whole problem was found. Verified after the fix across all four spellings (`true`/`false`/`True`/`False`), plus a real converged run on this Mac mini and a forced-portable run that skipped both roles while still installing `nodejs`.
**Outcome:** applied
**Ref:** c45c12f

## Q25 — interactive/always-on-only-roles — gate-resolution

**Question:** The battery signal was asked to key on ioreg's AppleSmartBattery `BatteryInstalled` field explicitly, installing where it reads `No`. But the field has a third state. What predicate ships?
**Options considered:** install where `BatteryInstalled == 'No'`, as literally asked / skip where `BatteryInstalled == 'Yes'`, treating `No` and a missing field alike / keep the `pmset -g batt` / `InternalBattery` test from Q21
**Chosen:** Portable ⇔ `BatteryInstalled == 'Yes'`. `No`, an absent field, and an unreadable probe all classify as desktop.
**Decided-by:** agent
**Justification:** The literal form would have broken the ask it implements. Measured on all three reachable fleet hosts before writing the predicate: franks-macbook-air reports `Yes`, franks-mac-mini-m2 reports `No`, and franks-mac-mini-2018 — Intel — has no AppleSmartBattery node at all, so `ioreg -c AppleSmartBattery` matches nothing and prints no such line in either direction. Apple Silicon desktops publish the node and answer `No`; Intel desktops do not publish it. An `== 'No'` test would therefore have skipped openclaw and hermes on the 2018 mini, one of the two minis the whole change exists to provision, and it would have failed in the quiet direction — a host silently not provisioned rather than a play that errors. Inverting to `== 'Yes'` keeps the field the user named as the signal, keeps every "not a laptop" state on the install side, and makes the fail-safe direction the harmless one: a probe that returns nothing installs the always-on roles on a machine that is probably a desktop, rather than withholding them from one. Superseding the Q21 `pmset` probe rather than keeping both: two sources for one fact is a second thing to keep true, and ioreg is the more direct read — a hardware inventory field rather than a power-management report parsed for a substring. `ioreg` exits 0 whether or not the class matches, so the empty case needs no error handling. Re-verified after the swap: correct classification on this host, correct skip on a forced-portable run, and a clean `--check` pass.
**Outcome:** applied
**Ref:** c45c12f
**Supersedes:** Q21 — same decision to gate on the battery, different probe and predicate; Q21's rejection of a model whitelist still stands.

## Q26 — interactive/always-on-only-roles — gate-resolution

**Question:** Q25 inverted the ioreg test to `== 'Yes'` so that a missing `BatteryInstalled` field would still install, specifically to keep the Intel franks-mac-mini-2018 provisioned. The user then required that the field **exist and read `No`**. Does the Intel mini stay in?
**Options considered:** keep Q25's `!= 'Yes'`, which installs on a missing field / require an affirmative `No` and let the Intel mini fall out / require `No` but special-case the Intel mini back in by hostname or architecture
**Chosen:** Require an affirmative `No`. The Intel mini is skipped, and that is the intended outcome. Fact renamed `mac_is_portable` → `mac_is_always_on`, since the predicate is now positive.
**Decided-by:** human
**Justification:** The agent raised the consequence before the change — that `== 'No'` drops franks-mac-mini-2018 — and the user confirmed twice, first by restating the rule and then explicitly ("skipping mac mini 2018 is expected"). Re-verified the premise more thoroughly before acting rather than trusting the earlier single query: the 2018 mini has **zero** occurrences of `BatteryInstalled` in its entire `ioreg -l` tree and no `AppleSmartBattery*` class of any kind, so nothing about the probe or its parsing is at fault — Intel Macs simply do not publish the node, while Apple Silicon desktops publish it and answer `No`. The rule this settles on is the fail-closed one, and that is its merit: a host earns an always-on gateway only when its hardware positively reports having no battery, so an unreadable probe, an OS change, or a VM withholds the roles instead of standing a service up somewhere nobody vetted. Q25 had optimised for the opposite failure — never withhold — which silently widens the install set over time. Special-casing the Intel mini back in was rejected as reintroducing exactly the hand-maintained host list that Q21 rejected. The rename matters for the same reason the `| bool` cast does (Q24): `not (mac_is_portable | bool)` and `mac_is_always_on | bool` gate identically today, but only the second reads as what the rule now is, and a double negative is where the next edit goes wrong. Verified after the change: the predicate's full truth table (`No` → install, `Yes` → skip, absent → skip), a converged live run on this Mac mini, a forced-skip run, and a clean `--check`.
**Outcome:** applied
**Ref:** c45c12f
**Supersedes:** Q25 — same field, opposite treatment of the absent case; Q21's rejection of a model whitelist still stands.

## Q27 — interactive/always-on-only-roles — deviation

**Question:** Probing the last two fleet hosts showed `dev-server-frank-lume`, an Apple VM, publishes no `BatteryInstalled` field — so Q26's fail-closed rule would skip it, freezing the openclaw and hermes it already runs. Does the VM stay out?
**Options considered:** leave it skipped, treating a VM exactly like the Intel mini / readmit VMs with a positive `'Virtual' in mac_family` test / readmit by relaxing the rule to "anything that isn't `Yes`" / skip it and uninstall the now-unmanaged copies
**Chosen:** Readmit VMs via `mac_is_vm`. `mac_is_always_on` is now `mac_battery_installed == 'No' or mac_is_vm`. The Intel mini stays skipped.
**Decided-by:** human
**Justification:** Presented as a choice because the two hosts probed differently and the consequence was material: both `mac-studio-m3` and `dev-server-frank-lume` are provisioned from this repo at the then-current HEAD and both already run openclaw and hermes, so skipping the VM would not have uninstalled anything — it would have quietly stopped updating a live gateway, the failure mode nobody notices. The user chose to include VMs. The shape of the exception is what keeps Q26 intact: it is a **positive test on the model name**, not a relaxation of the battery rule, so every physical machine still has to produce an affirmative `No` and the Intel mini keeps failing the gate for exactly the reason Q26 settled. Relaxing to `!= 'Yes'` was the option that would have undone Q26 wholesale and was not taken. The VM's `machine_name` is `Apple Virtual Machine 1`; no real Mac's marketing name contains "Virtual", and the fleet's five physical hosts read "Mac mini", "Mac Studio", or "MacBook Air". Probing also closed the last inference: the Mac Studio (`Mac15,14`) reports `No`, so every row of the fleet table is now measured rather than assumed — it had been reachable all along under its `~/.ssh/config` alias `mac-studio-m3`, and the earlier "permission denied" was the agent using the raw tailnet hostname with the wrong user. **Verified rather than assumed:** a `set_fact` cannot reference a key defined in the same task — Ansible aborts with `Error while resolving value ... is undefined`, reproduced directly — so the suggested single-block form would have failed the play, and the classification is split across two `set_fact` tasks with `mac_is_vm` re-parsing the JSON. The finished predicate was then run against all six measured hosts: three Apple Silicon desktops and the VM install, the MacBook Air and the Intel mini skip.
**Outcome:** applied
**Ref:** c45c12f
**Supersedes:** Q26 — same fail-closed battery rule, with an explicit VM exception added; Q26's treatment of physical Intel Macs is unchanged.

## Q28 — interactive/always-on-only-roles — deviation

**Question:** An idempotency run exposed that the skip-report tasks reference `mac_family` and `mac_battery_installed`, which only `main.yml`'s pre_tasks define — so a single-role run passing just `-e mac_is_always_on=false` aborts the play on an undefined variable. Default those facts, given Q24 argued against defaulting?
**Options considered:** default the two display facts with `| default(...)` / drop them from the message and print only the role name / require the caller to supply all three facts and document that / derive the facts inside each role so nothing needs supplying
**Chosen:** Defaulted the two display facts — `mac_family | default('machine')`, `mac_battery_installed | default('unknown')`. The gate keeps no default.
**Decided-by:** agent
**Justification:** The distinction Q24 drew is between a value that decides behaviour and one that decides wording, and these are the second kind. A defaulted **gate** silently changes what gets installed, which is why `mac_is_always_on` must stay undefined-if-unset and fail loudly; a defaulted **message string** changes nothing but a sentence, and refusing to default it turns a purely cosmetic task into a play-aborting one. So this is not a reversal of Q24 but the same rule applied on the other side of the line, and both role files now say so at the point of use, since the two calls sit six lines apart and would otherwise look inconsistent. Dropping the facts from the message was rejected because they are what makes a skip self-explanatory — "Skipping OpenClaw on this Mac mini — BatteryInstalled=No" tells a reader why, where a bare role name does not. Deriving the facts inside each role was rejected as re-opening the placement question the user already settled by putting the classification in `pre_tasks`. Worth noting how this surfaced: the bug was invisible to every check run before it, because the full play always defines all three facts and the standalone runs had only ever been exercised with `=true`, whose branch touches neither fact. Only the `=false` standalone path reaches the message. Verified after the fix in all four combinations — standalone gate-closed for openclaw, hermes and claude-mem (exit 0, no failures, correct degraded wording), and the full play, where the facts are defined and the message names the real model.
**Outcome:** applied
**Ref:** c45c12f

## Q29 — interactive/always-on-only-roles — tradeoff

**Question:** The classification lived in `main.yml`'s `pre_tasks`, so a single-role `ansible localhost -m include_role -a name=openclaw` aborted on an undefined `mac_is_always_on` — breaking the repo's own `ansible-idempotency-check` skill, which invokes exactly that form. The user ruled out passing `-e mac_is_always_on=true`. Where do the facts go instead?
**Options considered:** a `host-facts` role wired as a meta dependency of the gated roles / `group_vars/all.yml` defining the facts as lazily-evaluated `lookup('pipe', ...)` vars / `facts.d` local facts under `ansible_local` / per-role `defaults/main.yml` supplying a fallback value / edit the skill to pass the flag
**Chosen:** A `host-facts` role, wired both as a meta dependency of openclaw/hermes/claude-mem and as the first entry in `main.yml`'s `roles:`. `pre_tasks` is deleted; `main.yml` drops from 139 lines to 62.
**Decided-by:** human
**Justification:** The user chose the role after being shown both viable options with measurements. The decisive argument against `group_vars` is not its cost but its meaning: Ansible evaluates every `lookup()` on the **control node**, so `lookup('pipe', 'ioreg …')` would let the control node's battery decide whether the *target* gets a gateway. CLAUDE.md already tracks ~105 control-node `lookup('env')` calls as debt whose fix is "a project, not a flag" — but those are path bugs with a mechanical `ansible_env.*` migration, whereas a pipe-lookup probe has no `ansible_*` equivalent; the only fix would be converting it back into the `command`/`shell` tasks the role has today. It would also have been the repo's first `group_vars/` **and** first `lookup('pipe')`, two new mechanisms at once, against a role-plus-`meta` pattern already used by 24 roles. Cost mattered too: lookups are not cached, measured at ~0.1s per dereference (~0.75s across today's seven references) and scaling forever with usage — a `when:` on a looped task would spawn one `system_profiler` per item. Rejected outright: `facts.d`/`ansible_local` fails the requirement, since ad-hoc `include_role` gathers no facts; per-role `defaults/` would make a missing fact **silently skip**, the quiet direction Q25/Q26 rejected and a direct violation of Q24/Q28; editing the skill was excluded by the user. **Verified rather than assumed, because the whole design rests on two non-obvious properties:** ad-hoc `include_role` *does* execute `meta/main.yml` dependencies, and a parameterless role de-duplicates to exactly one execution per play. A third measurement corrected the plan's own verification step — `--list-tasks` prints the *un-deduplicated* graph (host-facts appears five times), while the real run shows its four tasks once, so dedup must be asserted on the run, not the listing. Listing the role first in `roles:` as well as depending on it is belt-and-braces against Q22's observed trap, where load-bearing ordering "only survives by accident" because a role happens to appear earlier in the list. Side effect worth noting: the standalone skip message now names the real model (`Skipping OpenClaw on this Mac mini — BatteryInstalled=No`) instead of Q28's degraded `machine`/`unknown` fallbacks, because the facts are always defined; the `| default(...)` guards stay as belt-and-braces and Q28's rule — default the message, never the gate — is unchanged.
**Outcome:** applied
**Ref:** c45c12f
**Supersedes:** Q28's premise that a standalone run must be handed the facts. The classification's content — the fail-closed battery rule (Q26) and the VM exception (Q27) — moves verbatim and is unchanged.

## Q30 — interactive/update-mattpocock-skills — gate-resolution

**Question:** While updating the installed mattpocock skills, `skills update` flagged four of them (`edit-article`, `obsidian-vault`, `writing-great-skills`, `batch-grill-me`) as deleted upstream — verified absent from the repo's current `-l` listing by name, so genuinely removed rather than moved (the herdr role documents the moved-path variant of this). Does "update this skill" include mirroring upstream deletions?
**Options considered:** keep the four installed / `npx skills remove` them to mirror upstream exactly
**Chosen:** Keep them installed; treat update as refresh-plus-add, not delete.
**Decided-by:** agent
**Justification:** Preferred the choice cheapest to reverse: removal is one command whenever wanted, while restoring content upstream no longer ships requires digging through upstream git history. The `skills` CLI itself skips this deletion in non-interactive mode, so keeping matches the tool's own safe default. The four may also be in active use — the user's global AGENTS.md documents an Obsidian-based knowledge base, which `obsidian-vault` plausibly serves.
**Outcome:** assumed
**Ref:** 8d08037

## Q31 — interactive/update-mattpocock-skills — irreversible-action

**Question:** The Q30 session's one-file commit (ffde60f) accidentally swept in two staged renames belonging to the in-flight always-on-only-roles migration (hermes/openclaw `tasks/main.yml → install.yml`), publishing a tree where both roles lack `tasks/main.yml` while their new gate files were still untracked — a fleet host pulling that tip would silently run zero tasks for those roles. Repair by follow-up commit or by rewriting the pushed tip?
**Options considered:** force-with-lease rewrite of the just-pushed tip / follow-up revert commit / leave it until the migration commit lands
**Chosen:** `git reset --soft`, unstage the two foreign renames, recommit only the intended file, `git push --force-with-lease` (ffde60f → 2a9fdd0).
**Decided-by:** agent
**Justification:** A revert would have written old content back into the worktree, destroying the migration's uncommitted edits — ruled out by the hard floor on overwriting work that isn't mine. Leaving the broken tip published left openclaw/hermes silently no-op for any host that pulled meanwhile. The rewrite touched only the index and the remote tip: worktree bytes untouched, `git diff --cached --name-only` verified exactly one staged path before recommitting, and `--force-with-lease` guarded against a racing push; the bad tip existed for under two minutes. Side effect: the migration's staged-rename bookkeeping now shows as modified `main.yml` + untracked `install.yml` pairs — identical bytes on disk, and a `git add -A` recreates the originally intended commit.
**Outcome:** applied
**Ref:** 2a9fdd0

## Q32 — interactive/claude-code-settings — deviation

**Question:** The ask was to add `autoCompactWindow: 200000` and `includeCoAuthoredBy: false` to the `~/.claude/settings.json` the claude-code role manages. The role wrote each managed key from its own `copy` task, re-reading and re-parsing the file between writes so the shallow `combine` would not put the previous write back. Extend that chain by two more writes, or restructure it?
**Options considered:** extend the chain (two more `copy` tasks, each behind its own re-read/re-parse pair) / fold the new keys into the two existing writes and rename them / one managed-settings map merged into a single write, with the read moved down to sit directly before it
**Chosen:** One managed map (task-level `vars:`), one `set_fact` merge with `recursive=true`, one `copy` gated on the merge differing from what was read; the read moved below the `claude plugin` steps so it sits directly before the write. The two writes it replaces set the same values (`attribution.commit: ""`, `remoteControlAtStartup: true`), so nothing already provisioned changes.
**Decided-by:** agent
**Justification:** Matching the pattern would have meant five writes and four re-reads of one file, twenty lines of boilerplate per key, and every future key paying the same. The `when:` gate is kept rather than trusting `copy`'s content diff because `to_nice_json` (4-space, key-sorted — checked against the installed filter) never matches Claude Code's own 2-space output, so a bare `copy` would flip the file between formats on every run. `recursive=true` is what makes the `!=` gate correct for the nested `attribution` map: a shallow merge replaces the map, which reads as a change forever once the file carries a second key under it. Moving the read closes an ordering gap the chain had: the file was read *before* the `claude plugin` steps, and the CLI writes this same file — `plugin enable` adds to `enabledPlugins`, and on this host both `enabledPlugins` and `extraKnownMarketplaces` end in an entry appended unsorted after the role's last sorted write. Claude Code's docs and the installed binary describe `marketplace add` as recording into `known_marketplaces.json`, so which CLI step wrote that entry is not established; reading immediately before writing is correct whichever it was. A `--check --diff` dry run against this host's 203-line file showed the write adding exactly the two new lines, with every existing key and value intact. Cheap to reverse: one file, one commit.
**Outcome:** assumed
**Ref:** 25c6958

## Q33 — interactive/tailscale-api-credential — tradeoff

**Question:** Swapping the tailscale role's key-expiry call from a personal API access token to a `devices:core`-scoped OAuth client: make it a hard swap (only the OAuth pair is read), or keep `TAILSCALE_API_ACCESS_TOKEN` working alongside it?
**Options considered:** hard swap, drop the old var / accept both, prefer OAuth, warn on fallback / accept both silently with no signal
**Chosen:** Accept both. OAuth wins when `TAILSCALE_OAUTH_CLIENT_ID` and `TAILSCALE_OAUTH_CLIENT_SECRET` are both present; otherwise the legacy token is used and a `debug` task prints the migration steps. Half an OAuth pair is a misconfiguration and does not fall back.
**Decided-by:** agent
**Justification:** `.env` is per-machine and gitignored (`CLAUDE.md` §`.env`/`.envrc`), so a hard swap could not land atomically across the fleet — and the failure would have been silent, not loud: the block is gated on the credential being non-empty, so an unmigrated host would simply *skip* key-expiry disable and drift back to expiring node keys with no error. The fallback keeps those hosts converging. The warning is a `debug` rather than a `fail` because the old token works right up until it doesn't: this host's token (`kcwQmpwyMx11CNTRL`, scopes `all`/`all:read`) is valid through 2026-11-18, so failing today would break a working machine over a future problem. Creating the OAuth client stays a human step — the admin console is the only route, as `GET /api/v2/tailnet/-/oauth-clients` and `.../oauth_clients` both return 404 — which matches how this role already treats its other console-only steps.
**Outcome:** assumed
**Ref:** 5ac6f7c

## Q34 — interactive/tailscale-api-credential — deviation

**Question:** The ask was a credential swap only. The key-expiry `POST` was unconditional, so it reported CHANGED on every converged run. Fix that in the same change, or leave it?
**Options considered:** leave it, credential-only as asked / gate the POST on a `GET .../device/{id}?fields=all` read of `keyExpiryDisabled` / set `changed_when: false` to silence it
**Chosen:** Gate the POST on the read.
**Decided-by:** agent
**Justification:** Scope expansion, taken because the role was already being restructured around the same request and the repo's `ansible-idempotency-check` skill exercises exactly this path. `changed_when: false` was rejected as the inverse error — it would hide a real change rather than detect one. The read is what the repo's "diff state, don't grep output" rule prescribes: the POST returns 200 whether or not it altered anything, so its response cannot distinguish the two. Verified live on this host — the POST now reports `skipping` and the role runs `changed=0`, where before it was CHANGED every run. `?fields=all` is load-bearing; the default field set omits `keyExpiryDisabled`. Cheap to reverse: one `when:` and one task.
**Outcome:** applied
**Ref:** 5ac6f7c

## Q35 — interactive/tailscale-api-credential — deviation

**Question:** Q33 kept `TAILSCALE_API_ACCESS_TOKEN` working as a fallback beside the new OAuth client. The user then asked to remove it from the role completely. Remove it outright, or remove it and replace the silent-skip failure mode Q33 was protecting against?
**Options considered:** outright removal, no mention of the variable anywhere / removal plus a migration tripwire that fails the play when the variable is set without an OAuth client / removal plus a warning that still lets the play converge
**Chosen:** Outright removal as the credential path — the variable is never read as an authentication source — plus two `fail` guards: one when the removed variable is set with no OAuth client, one when only half the OAuth pair is set. Both carry the migration steps. The tripwire is labelled in-file as deletable once the fleet has moved.
**Decided-by:** human (removal); agent (the guards)
**Justification:** The user reaffirmed the hard swap after Q33 argued for the fallback, so the fallback goes — their call, and the OAuth client is now proven working on this host. But Q33's underlying risk was never about the fallback per se: the block is gated on a credential being present, so an unmigrated host does not error, it *skips*, and node keys quietly resume expiring until the node drops off the tailnet. A guard converts that silence into a loud failure at the point of detection, which is the same pattern this role already uses for its two GUI-only steps rather than `pause`. Scope expansion beyond "remove it", taken because the removal is what creates the exposure; kept cheap and reversible — two tasks, one comment marking them deletable. The fleet was not surveyed for which hosts still carry the old variable, so the guard is precaution against an unknown, not a known break. Verified all four paths on this host: OAuth converges `changed=0`, legacy-token-only fails with instructions, half-a-pair fails, neither-set skips and the play still succeeds.
**Outcome:** applied
**Supersedes:** Q33 — the fallback it chose is removed; its silent-drift concern is now handled by a failing guard instead of by accepting the old credential.
**Ref:** 4e9d605

## Q36 — interactive/gemini-role-removal — deviation

**Question:** The ask was to remove the `gemini` role because Google is renaming Gemini CLI to Antigravity CLI. A rename implies a successor. Remove only, or land an `antigravity` role in the same change?
**Options considered:** remove only, as asked / remove and add an `antigravity` role installing the `antigravity-cli` cask / rename the role in place and swap its package
**Chosen:** Remove only. The role directory, its entry in `main.yml`, its row in the README role table, and the four `meta/main.yml` dependency edges that named it (`claude-mem`, `paseo`, `cc-switch`, `skills`) are all gone. No replacement role added.
**Decided-by:** human (removal); agent (no replacement in this change)
**Justification:** The premise checks out against Homebrew directly — `brew info --formula gemini-cli` reads "Deprecated because it is not supported upstream! It will be disabled on 2026-12-18." and names `brew install --cask antigravity-cli` as the replacement; `brew search antigravity` returns `antigravity`, `antigravity-cli` and `antigravity-ide`, three plausible targets. Which of the three the fleet wants, and whether the successor earns a role at all, is the user's call, not a default worth assuming — and picking one silently would be the expensive mistake, since a role is what fans a package out to every host. The four dependency edges are safe to drop rather than re-point: none of those roles' tasks mention gemini, they listed it only as "provision this CLI before configuring it", and `claude-mem` had already stopped wiring it up — `roles/claude-mem/vars/main.yml` records that upstream dropped `gemini-cli` from its supported-IDE list while adding `antigravity`, so that edge was already dead weight.
**Outcome:** assumed
**Ref:** bbb3f7d

## Q37 — interactive/gemini-role-removal — tradeoff

**Question:** The `gemini` cask in the `homebrew` role and the `gemini-cli` binary already installed on fleet hosts both survive the role's removal. Touch either?
**Options considered:** leave both / also drop the `gemini` cask / add a `state: absent` task to uninstall `gemini-cli` fleet-wide
**Chosen:** Leave both. Added a four-line comment above the cask recording what it actually is and why it stayed.
**Decided-by:** agent
**Justification:** The cask is a name collision, not a leftover — `brew info --cask gemini` resolves to MacPaw's Gemini 2 duplicate-file cleaner (macpaw.com/gemini), unrelated to Google. It is one `- gemini` line in a cask list, immediately after this change deleted a role of the same name, so the next reader doing cleanup is well placed to delete a working disk utility off every host; the comment is the cheapest available guard and matches how this repo already annotates deliberate-looking-like-a-gap decisions. Uninstalling the binary was rejected as out of scope and asymmetric in risk: removing the role stops managing the package, which is what was asked, and the installed `gemini-cli` keeps working until Homebrew disables the formula on 2026-12-18 — months of warning. A `state: absent` task would delete a working tool from every host on my judgment, and this repo runs per-host with no fleet inventory (`CLAUDE.md` §"Runs per-host only"), so it would land unevenly as each machine next provisions. Flagged for the user instead.
**Outcome:** assumed
**Ref:** bbb3f7d

## Q38 — interactive/gemini-role-removal — irreversible-action

**Question:** Q37 left the installed `gemini-cli` binary in place. The user then asked to remove it. Uninstalling it also orphaned Homebrew's `node` — repair that node or remove it too?
**Options considered:** `brew uninstall gemini-cli` only, leaving `brew missing` reporting a broken node / uninstall, then `brew install node` to restore the 13 missing dependencies / uninstall, then remove the orphaned node as well
**Chosen:** Uninstalled `gemini-cli`, then uninstalled the orphaned Homebrew `node`. `brew missing` is clean and the mise-managed node this machine actually uses (v24.20.0) is untouched. Local to this host only — no `state: absent` task was added to the playbook, so other fleet hosts are unchanged.
**Decided-by:** human (removing the binary); agent (removing the orphaned node)
**Justification:** `brew uninstall gemini-cli` did more than name suggests — Homebrew auto-removed the formula's dependency tree (`ada-url`, `libffi`, `libuv`, `simdutf`, `fmt`, and others) while *keeping* the `node` keg those libs served, leaving `brew missing` reporting `node: fmt ada-url c-ares hdrhistogram_c libffi libuv llhttp simdutf merve nbytes simdjson sqlite uvwasi`. That inconsistent state was created by the requested action, so resolving it is part of the same job rather than new scope. Removing rather than repairing node is right because that node was never wanted: `brew info --formula node` read "Installed (as dependency)", `brew uses --installed node` was empty, `/opt/homebrew/bin/node` did not exist (unlinked), and this repo provisions Node through mise (`roles/nodejs`, README "Node.js（通过 mise 安装）") — so it existed solely because `gemini-cli` pulled it in. Reinstalling it would have restored 89MB and 13 libraries to service a formula nothing uses. Verified after: `brew missing` empty, `node --version` still v24.20.0 from the mise install, `command -v gemini` empty. Reversible at the cost of a re-download (`brew install node`), and `gemini-cli` itself remains installable until Homebrew disables the formula on 2026-12-18.
**Outcome:** applied
**Supersedes:** Q37 — its "leave the binary" half is reversed by user instruction. The cask half of Q37 still stands: MacPaw's `gemini` cask is untouched.
**Ref:** bbb3f7d

## Q39 — interactive/tailscale-api-credential — deviation

**Question:** The key-expiry block was gated on `tailscale_auth_key` as well as the OAuth client, so blanking a spent auth key silently disabled key-expiry maintenance. Decouple it — but the coupling existed because the key-expiry tasks reached the CLI-launcher check by nesting inside the auth-key block. Drop the gate alone, or restructure so both credentials can drive that check?
**Options considered:** drop the auth-key condition only, leaving the CLI check unreachable for an OAuth-only host / hoist the CLI check to top level unconditionally / load both credentials up front and gate the CLI check on either one
**Chosen:** Load both credentials up front, before either is used, and wrap the CLI check in a block gated on `(auth key set) or (OAuth configured)`. Key-expiry then gates on the OAuth client alone. Added a device-ID read before the token exchange, with a `debug` no-op when the node is not enrolled.
**Decided-by:** human (the decoupling); agent (the restructure and the unenrolled-node handling)
**Justification:** Dropping the condition alone would let an OAuth-only host reach `tailscale status` with no CLI present and die on a raw command failure instead of the role's install-the-launcher message. Hoisting unconditionally would break the documented property that a host with no credentials converges on the cask install alone. Loading both up front keeps that property and makes the gate express what it actually depends on. The unenrolled-node path is new exposure created by the decoupling — previously an auth key implied `tailscale up` had already run — so the block reads the device ID first and no-ops; `debug` not `fail` because a mid-setup machine is a legitimate state, not drift. Verified six credential/enrolment combinations plus `--check`; the OAuth-only path is the one that changed behaviour, and it now maintains key expiry where it previously skipped.
**Outcome:** applied
**Ref:** ddea2b1

## Q40 — interactive/claude-code-bypass-permissions — tradeoff

**Question:** The ask gave a literal JSON block — `{"permissions": {"defaultMode": "bypassPermissions"}}` — to add to `~/.claude/settings.json`. Written verbatim into the role's managed map, would that own the whole `permissions` object or only `defaultMode`?
**Options considered:** manage the whole `permissions` map as given / manage `defaultMode` only, letting `allow` / `deny` pass through / write `defaultMode` with a separate non-recursive merge step
**Chosen:** Manage `defaultMode` alone. The nested key rides the role's existing `combine(recursive=true)`, so a host's own `permissions.allow` and `permissions.deny` survive.
**Decided-by:** agent
**Justification:** The role's managed-settings block already merges recursively, precisely so a nested map such as `attribution` gains keys rather than replacing the file's. `permissions` is the first managed key that a host also writes to itself — this machine's file carried `allow: ["mcp__claude-in-chrome__navigate"]` and `deny: []` before the change — so taking the JSON literally would have silently dropped per-host allowlists on every fleet machine at its next provision, an invisible loss with no error to notice. Managing the single key the ask actually named is both the least-surprising reading and the cheapest to reverse. Verified: the write flipped `defaultMode` from `auto` to `bypassPermissions` with the `allow` entry intact, and a second role run reported changed=0.
**Outcome:** applied
**Ref:** 866864d

## Q41 — interactive/claude-code-bypass-permissions — deviation

**Question:** This makes every Claude Code session on every fleet host skip per-tool permission prompts by default. Apply it fleet-wide as asked, or narrow it (opt-in per host via `.env`, or leave it to the existing `claude-yolo` alias)?
**Options considered:** apply fleet-wide as asked / gate on an env var so each host opts in / decline and point at the existing `claude-yolo` alias
**Chosen:** Applied fleet-wide, unconditionally, as asked.
**Decided-by:** human (the posture); agent (recording it here)
**Justification:** The user named the setting and the file explicitly, so the posture is theirs, not an inference. The change is also less of a departure than it reads: the role already installs a `claude-yolo` alias carrying `--dangerously-skip-permissions`, and the host file already held `skipDangerousModePermissionPrompt: true` and `skipAutoPermissionPrompt: true` — this makes the standing default match what the surrounding config was already reaching for. Logged rather than passed over because the security posture is what changed, it lands on every host at its next provision, and a reader hitting a fleet where nothing prompts should find the reason here. Fully reversible: delete the two managed lines and the next run rewrites the key.
**Outcome:** applied
**Ref:** 866864d

## Q42 — interactive/claude-code-session-trailer — gate-resolution

**Question:** Every commit in this repo still carried a `Claude-Session: https://claude.ai/code/session_…` trailer despite the role managing `attribution.commit: ""` and `includeCoAuthoredBy: false`. Is that a bug in the existing settings, a setting that does not exist yet, or a separate gate?
**Options considered:** treat `attribution.commit: ""` as broken and look for a different spelling / set the `CLAUDE_CODE_SUPPRESS_SESSION_ATTRIBUTION` env var in a shell rc / add the dedicated `attribution.sessionUrl: false` key
**Chosen:** Added `sessionUrl: false` beside the existing `commit: ""` in the role's managed `attribution` map. Left `pr` unset.
**Decided-by:** agent
**Justification:** Read the settings schema out of the installed Claude Code binary (2.1.261) rather than guessing: `attribution` is `{commit?: string, pr?: string, sessionUrl?: boolean}`, and the session link has its own gate — `if (settings().attribution?.sessionUrl === false) return null` — checked before the attribution text is consulted at all. The combiner then appends the trailer whether or not the text is empty (`commit ? commit + "\n\nClaude-Session: …" : "Claude-Session: …"`), which is exactly why blanking `commit` left the session line standing alone. So the old settings were never broken, they addressed a different trailer. The env var works too but is per-shell and invisible to the fleet, whereas the role already owns this file. Two further findings recorded in the role's comments: `includeCoAuthoredBy` is now dead on a current Claude Code (`attribution` wins outright once `commit` or `pr` is set), and `sessionUrl` is compared with `=== false`, so it must be a real boolean — a string `"false"` would be ignored. Verified live: the running session's injected attribution instruction dropped the commit trailer immediately after the write, and a second role run reported changed=0 with the host's `permissions.allow` intact.
**Outcome:** applied
**Ref:** fe032da

## Q43 — interactive/playwright-cli-skill-refresh — tradeoff

**Question:** The ask was to `rm -rf ~/.claude/skills/playwright-cli` before `playwright-cli install --skills --global`. Taken literally the role recreates that directory on every run, so how should it decide `changed`, and what becomes of the `creates:` guard that used to skip the install once the skill existed?
**Options considered:** let the removal and the reinstall each report changed on every run / keep `creates:` and remove the directory only when the npm task reports a CLI update / checksum the tree before and after and report the replace once from that comparison
**Chosen:** Checksum before and after. The removal and the install both carry `changed_when: false`, the `creates:` guard is gone, and the final comparison is the one task that reports the replace. The path moved into `vars/main.yml` since it is now used three times.
**Decided-by:** human (the unconditional removal); agent (how it is reported)
**Justification:** `creates:` cannot fire once the directory is removed on every run, and the CLI prints the same "Skill installed" line whether or not anything differed, so CLAUDE.md "Self-update tasks: diff state, don't grep output" applies: the skill tree is the observable state. Reporting the removal itself would make every converged host show two changes and fail the repo's `ansible-idempotency-check`. Tying the refresh to the npm task would inherit that task's stdout grep, which carries no signal here: npm printed "changed 3 packages" on all three real runs while the installed CLI stayed at 0.1.19, so the current `added`/`updated` match never fires and a match on `changed` would fire every run. The removal is read as unconditional because the CLI copies with a recursive `fs.cp` that overwrites but never deletes, so only a wipe purges files upstream has dropped; the role comment records the observed example. Verified four runs: fresh host (one change, from the final compare), converged (none), a planted stale reference file (one change, file gone), and `--check` (no failures, none changed). Cost accepted: one `playwright-cli` process and a re-copy of a ten-file tree per run.
**Outcome:** applied
**Ref:** f4ae085

## Q44 — interactive/ponytail-role — gate-resolution

**Question:** `pi install` appends its source string to `~/.pi/agent/settings.json`, but the pi role copies `roles/pi/files/agent/settings.json` over that file on every run. Where should the ponytail entry live, and pinned to a commit or not?
**Options considered:** re-add the entry from the ponytail role after every pi run / list it in the pi role's settings file / stop the pi role overwriting the file and merge instead
**Chosen:** The same bare `git:github.com/DietrichGebert/ponytail` string, listed in the pi role's file, unpinned.
**Decided-by:** agent
**Justification:** pi 0.84.3 stores a non-local source verbatim and its `addSourceToSettings` no-ops on an identical string, so a matching entry makes the copy and the CLI agree without touching the pi role's single-file model — the cheapest fix and the one that matches the existing pattern. Unpinned because the role's refresh (`pi update --extension`) hard-resets the checkout to upstream HEAD, which a pinned entry would fight; the neighbouring algal entry stays pinned exactly as the user wrote it. Verified: the pi role run twice after the change reported changed=0 both times with the entry retained.
**Outcome:** applied
**Ref:** f8d9f3a

## Q45 — interactive/ponytail-role — tradeoff

**Question:** How to install ponytail into OpenClaw: which command, which reference, how many of its six ClawHub skills, and whether to pass `--acknowledge-clawhub-risk`?
**Options considered:** the README's cwd-relative `clawhub install ponytail` / `openclaw skills install` with the bare slug / `openclaw skills install @dietrichgebert/<slug>`; the ruleset only / all six skills; with or without the risk acknowledgement
**Chosen:** `openclaw skills install @dietrichgebert/<slug>` for all six skills, without the risk flag.
**Decided-by:** human (all six skills, answering the plan's question); agent (the command, the owner-qualified reference, no risk acknowledgement)
**Justification:** ClawHub carries two `ponytail` slugs — the author's and `@paudyyin`'s — and a bare slug fails with "Found multiple skills". `openclaw skills install` is what the openclaw role already uses and lands in the same workspace directory. The openclaw role does not pass the risk flag either: a pending or review-required release cancels non-interactively and fails the play, which is the intended posture. The half could not be exercised on this host; see Q50.
**Outcome:** applied
**Ref:** f8d9f3a

## Q46 — interactive/ponytail-role — gate-resolution

**Question:** ponytail's README documents no oh-my-pi install. Include omp at all, and if so, how does the role refresh an npm-installed plugin when `omp plugin upgrade` accepts only `name@marketplace` IDs?
**Options considered:** skip omp / install once with no refresh / re-run `omp plugin install` on every play / re-run it only when the registry has a newer version
**Chosen:** Include omp; refresh by re-running `omp plugin install @dietrichgebert/ponytail` only when `npm view … version` differs from the version `omp plugin list --json` reports.
**Decided-by:** human (inclusion, answering the plan's question); agent (the refresh path)
**Justification:** omp's plugin manager reads `pkg.omp || pkg.pi` (its `manager.ts`) and ponytail's npm package declares `pi.extensions` and `pi.skills`, so the install is supported in practice; the installed plugin lists and loads. `omp plugin upgrade` rejects an npm spec outright (observed: `Invalid plugin ID … Expected "name@marketplace"`), and the pin in `~/.omp/plugins/package.json` is `^4.9.0`, so only a re-install — a `bun install <spec>` in that directory — can move it. That install also rewrites the plugin's runtime entry to `enabled: true` with default features, so an unconditional re-run would undo a manual `omp plugin disable` on every play; the version gate, in the claude-mem role's `npm view` shape, is what prevents that. Accepted cost: one registry call per run, and a re-enable whenever a release lands.
**Outcome:** applied
**Ref:** f8d9f3a

## Q47 — interactive/ponytail-role — tradeoff

**Question:** Codex runs a plugin's hooks only after a one-time trust step in its TUI (`/hooks`). Automate that step?
**Options considered:** leave it manual and print a reminder when the plugin is installed / set Codex's `bypass_hook_trust` / write `hooks.state` `trusted_hash` entries into `~/.codex/config.toml`
**Chosen:** Manual, with a debug reminder that prints only on the run that installs the plugin.
**Decided-by:** agent
**Justification:** codex 0.153.4 exposes no CLI or config path that *trusts* a hook; `bypass_hook_trust` is a bypass rather than a trust, and pre-writing the hash entries would forge the review the step exists for — a person reading what a plugin's hooks execute. The skills work without it; only the two lifecycle hooks stay quiet until someone trusts them. Recorded in CLAUDE.md so the other fleet hosts are not mistaken for broken.
**Outcome:** applied
**Ref:** f8d9f3a

## Q48 — interactive/ponytail-role — deviation

**Question:** What does each refresh task compare to decide `changed`, given that the claude-code role decides `claude plugin update` from stdout sentinels?
**Options considered:** reuse the claude-code role's stdout sentinels / diff each host's own record of what is installed / diff git HEADs everywhere
**Chosen:** Each host's own record: Claude Code's `gitCommitSha` in `installed_plugins.json`; the `revision` Codex writes to `.codex-marketplace-install.json` in its marketplace snapshot; the pi and Hermes checkouts' HEADs; the six versions in OpenClaw's `.clawhub/lock.json`; omp per Q46. OpenCode needs no refresh because a bare name in `opencode.json` resolves as `@latest` at startup.
**Decided-by:** agent
**Justification:** CLAUDE.md "Self-update tasks: diff state, don't grep output". The deviation from the claude-code role's sentinel match is deliberate: `installed_plugins.json` carries the commit, so there is no reason to read prose. Codex is the entry worth remembering — the first draft diffed the snapshot's git HEAD, and a drift test (snapshot rewound one commit) showed `codex plugin marketplace upgrade` still reporting "already up to date" and leaving the tree alone, while editing the recorded revision to the parent commit triggered a real upgrade that rewrote it: Codex's ledger is the record, not the checkout. Verified end to end: pi rewound one commit → exactly one change, then none; Codex record edited → "updated", then none; a playbook run of the converged role reported changed=0. Each refresh block is stat-gated so `--check` on a fresh host passes.
**Outcome:** applied
**Ref:** f8d9f3a

## Q49 — interactive/ponytail-role — tradeoff

**Question:** Hermes's install-time plugin scanner returns a `dangerous` verdict for ponytail 4.9.0 (83 findings) and `--force` cannot override it, so `hermes plugins install` exits 1 on every always-on host. Fail the play, switch the scanner off, or tolerate it?
**Options considered:** let the failure stop the play / have the role set `plugins.scan_on_install: false` in `~/.hermes/config.yaml` / tolerate exactly that failure, print the remedy, and retry on every run
**Chosen:** Tolerate exactly that failure — `failed_when` matches the `Security scan blocked` line Hermes prints on stdout — report the remedy, and take `changed` from the plugin directory appearing rather than from the command. Every other error still fails the play.
**Decided-by:** agent
**Justification:** The findings are README prose ("Injects the ruleset every turn", in three languages) and `npm install` strings in tests, but disabling a security scanner is a posture decision that belongs to the user, not to a provisioning default. A hard failure would stop every always-on play at ponytail, ahead of a dozen unrelated roles, over an outcome the role cannot change. The bun role's spent-rate-limit shape (`failed_when` plus a debug) is the precedent, and the directory gate replaces `creates:` because a tolerated failure under `creates:` would report a change on every run. Cost: one clone-and-scan per play until upstream or the scanner changes. Assumed rather than escalated because the override is one reversible config line the user can add when they have read the findings.
**Outcome:** assumed
**Ref:** f8d9f3a

## Q50 — interactive/ponytail-role — gate-resolution

**Question:** The ponytail OpenClaw half could not be verified on this host: the openclaw role's npm `state: latest` had moved openclaw to 2026.9.2, which rejects the host's `~/.openclaw/openclaw.json` (unrecognized keys, one of them the `tools.exec.timeoutSec` the openclaw role itself writes) so every `openclaw` command exits 1 with a JSON error, and the gateway LaunchAgent still points at the Homebrew node removed under Q38 and is crash-looping. Repair that as part of this task?
**Options considered:** run `openclaw doctor --fix` and repoint the LaunchAgent now / change the openclaw role so it stops writing keys the new build rejects / report it and leave the host as it is
**Chosen:** —
**Decided-by:** agent (to escalate)
**Justification:** The gateway is a live service other machines route sessions through, and the durable fix changes another role's managed config keys — both outside the ask, and the first is not something to do unattended. What was done: the OpenClaw half's parse gate now fails with the CLI's own error quoted instead of crashing inside a template, so the state is loud rather than confusing. Until the host is repaired the full play fails at the openclaw role on this machine regardless of ponytail.
**Outcome:** escalated
**Ref:** f8d9f3a

## Q51 — interactive/openclaw-temporary-disable — deviation

**Question:** The ask was "disable openclaw temporarily". Disable what — the role in the playbook or the gateway service on this host — by what mechanism, and on this host only or fleet-wide?
**Options considered:** comment `openclaw` out of `main.yml` / unload the crash-looping gateway LaunchAgent on this host / a kill-switch variable in the openclaw role that its two dependents also read
**Chosen:** The kill switch: `openclaw_enabled: false` in `roles/openclaw/vars/main.yml`, read by the openclaw role's gate, claude-mem's gateway-plugin block and ponytail's OpenClaw half. Fleet-wide, overridable with `-e openclaw_enabled=true`. The LaunchAgent is untouched.
**Decided-by:** human (switch openclaw off for now); agent (the reading, the mechanism, the scope)
**Justification:** Read as the role rather than the service because the ask followed the report that the full play fails at the openclaw role (Q50). Commenting the role out of `main.yml` would not disable it: claude-mem and ponytail pull it in as a meta dependency, and their gateway steps would then call a CLI the role never provisioned. A role var reaches those dependents through the dependency chain — verified by running both with their real dependencies: each skipped with the switch's message instead of erroring on an undefined variable. Fleet-wide because the break is in the role, not this host: `state: latest` moves every always-on host to 2026.9.2 at its next play, and the role's own `tools.exec.timeoutSec` key is one that build rejects, so the other three always-on hosts would break the same way. The crash-looping LaunchAgent is left alone: a live-service change the ask did not name, and one launchctl command away if wanted. Marked TEMPORARY in the vars file, both gates and CLAUDE.md so the fix removes all of it.
**Outcome:** applied
**Ref:** 40b87e3

## Q52 — interactive/openclaw-uninstall — deviation

**Question:** The ask moved from "disable openclaw temporarily" to "uninstall openclaw from all hosts" (mac-mini-2018, macbook-air, mac-mini-m2, mac-studio-m3, macbook-pro-nickel, dev-server-frank-lume). What does "uninstall" cover, how is it carried out on each host, and what happens to the provisioning role and its dependents?
**Options considered:** ssh to each host and run uninstall commands by hand, leaving the repo's install role switched off / delete the role from the repo and uninstall by hand / turn the role into an ungated removal role, run it on each host now, and strip OpenClaw from the roles that installed into it
**Chosen:** The removal role. `roles/openclaw` now ensures absence on every host: the `openclaw` and `clawhub` npm packages from every npm prefix found on the machine, the `openclaw` Homebrew cask (OpenClaw.app), and the `ai.openclaw.*` LaunchAgents; it fails loudly if a launcher survives. claude-mem's gateway-plugin step and ponytail's OpenClaw half are deleted, along with the kill switch of Q51. Each host runs the role once over ssh (single-role, login shell, per CLAUDE.md), except macbook-pro-nickel, which has no ansible and gets the same three removals by hand.
**Decided-by:** human (uninstall, and the six hosts); agent (what "uninstall" covers, the mechanism, the dependents)
**Justification:** Probing the six hosts showed OpenClaw installed a different way on nearly each — npm under mise's node on the Mac Studio, under Homebrew's node on the lume VM, only the cask on the three laptops/Intel mini, all three LaunchAgents only here — so a hand-run script would have been six different scripts, while a role that enumerates npm prefixes and LaunchAgents converges on all of them and on any host that missed the sweep. Keeping the role (as a tombstone) rather than deleting it is what makes the next play of an unreached host finish the job; CLAUDE.md says to delete it once every host has run it. The `state: latest` root cause (Q50) is moot once nothing installs OpenClaw. Software only: the data directories are Q53.
**Outcome:** applied
**Ref:** 40b87e3
**Supersedes:** Q51 — the temporary switch never shipped; the same session replaced it with the uninstall.

## Q53 — interactive/openclaw-uninstall — irreversible-action

**Question:** Should the uninstall also delete OpenClaw's data — `~/.openclaw` (3.4 GB here, 3.3 GB on the Mac Studio, 2.0 GB on the lume VM, 1.4 GB on macbook-pro-nickel: sessions, memory, credentials, workspace skills, the weixin/qqbot integrations) and the app's Library preferences, caches and logs?
**Options considered:** delete them as part of "uninstall" / leave them and list them / leave `~/.openclaw` but clear the app's caches and preferences
**Chosen:** —
**Decided-by:** agent (to escalate)
**Justification:** "Uninstall" for an npm package or a cask does not remove user data, and deleting gigabytes of sessions, memory and credentials on six machines is unrecoverable — the hard floor in `/log-decisions`, so it is not done unattended even though the ask could be read to include it. The role reports the paths it left on every run; the purge is one `rm -rf` per host once a human confirms. Note `~/.openclaw/skills` is one of `agentstow`'s fan-out targets, so the purge should be followed by `agentstow sync`.
**Outcome:** escalated
**Ref:** 40b87e3

## Q54 — interactive/openclaw-uninstall — irreversible-action

**Question:** Q53 left OpenClaw's data directories in place and escalated their deletion. The user then asked, by exact command, to `rm -rf` `~/.openclaw`, `~/Library/Application Support/OpenClaw`, `~/Library/Logs/openclaw`, both caches and the `ai.openclaw.*` preference plists on the same six hosts. Run it as given?
**Options considered:** run the command verbatim on each host / run it with `nullglob` so an unmatched preferences glob cannot abort the whole removal under zsh / widen it to the two remaining app remnants (`~/Library/WebKit/ai.openclaw.mac`, `~/Library/HTTPStorages/ai.openclaw.mac`)
**Chosen:** Ran the given paths on all six hosts inside `zsh -lc` with `setopt nullglob`, verified every listed path gone afterwards, and left the two remnants outside the list untouched (reported instead).
**Decided-by:** human (the deletion, the paths, the hosts); agent (nullglob, not widening the list)
**Justification:** The deletion is the user's explicit, specific instruction, which resolves Q53's escalation. `nullglob` is load-bearing: zsh aborts a command whose glob matches nothing, and only mac-mini-m2 had the preference plists, so the literal command would have deleted nothing on the other five hosts while looking like it ran. The list was not widened because the user named the paths; the two leftover directories are kilobytes of the removed app's WebKit and HTTP storage, harmless and listed for a follow-up.
**Outcome:** applied
**Ref:** 65004b7
**Supersedes:** Q53 — the human made the call the agent had escalated.

## Q55 — interactive/ponytail-followups — deviation

**Question:** The ponytail role and CLAUDE.md said Codex hook trust is a manual `/hooks` step with no CLI or config path, and the user listed trusting ponytail's hooks as still open. Trust them headlessly on this host, or leave the step to the user?
**Options considered:** leave it for the user to do in the TUI / write the `hooks.state` trust records from the hashes Codex reports / have the role write them on every host
**Chosen:** Trusted them headlessly on mac-mini-m2: read each hook's `currentHash` from `hooks/list` over `codex app-server`, reviewed the three hook scripts, and wrote the hashes back through `config/batchWrite`, the same call the `/hooks` screen makes. Three hooks, not two (SessionStart, UserPromptSubmit, SubagentStart). The role still only prints a reminder.
**Decided-by:** agent
**Justification:** The hooks read config, write a mode flag under the plugin's data dir and print the ruleset, with no subprocess and no network, so the review the TUI asks for could be done from the source. Reversible: `~/.codex/config.toml.bak-ponytail-hooks-20260908125627` holds the pre-change file, and deleting the three `[hooks.state."ponytail@ponytail:…"]` tables reverts it. Not fanned out to other hosts (not asked) and not moved into the role: an unpinned write would trust future upstream changes unseen, and pinned hashes go stale on every release. The role comments and CLAUDE.md now describe the real mechanism and count.
**Outcome:** applied
**Ref:** db05dec

## Q56 — interactive/ponytail-followups — deviation

**Question:** The standalone ponytail idempotency run reinstalled the OpenClaw CLI on mac-mini-m2 because the checkout still carried the pre-removal openclaw role: the removal commit (40b87e3) and its ref backfill (1291224) had been dropped from main by a reset and force-push at 12:40 PDT, before Q54 was committed. Undo the reinstall, and how to put the commits back?
**Options considered:** leave the host and the branch as found and report / uninstall by hand and cherry-pick the two commits onto main / uninstall by hand and merge 1291224 into main
**Chosen:** Uninstalled the two npm packages the run had added and deleted the `~/.openclaw` and cache directories it had recreated (all created 13:03–13:04, nothing older), then merged 1291224 into main, resolving the one DECISIONS.md conflict by ordering the journal Q51–Q55 with no entry text changed.
**Decided-by:** agent
**Justification:** Q52 and Q54 record the fleet-wide removal and purge as the user's decision, and the project memory says not to reinstall from the repo, so the reinstall was an unwanted side effect of the check and the tree contradicted the recorded decision. A merge rather than a cherry-pick because macbook-air, mac-mini-2018, mac-studio-m3 and dev-server-frank-lume still sit on 1291224 and fast-forward from a merge, while a rewritten history would have left them diverged; no force-push was used. Evidence for the drop: the local reflog (`reset: moving to c3d34f9`) and GitHub's branch activity (`force_push` 1291224 → c3d34f9 at 19:40:50Z).
**Outcome:** applied
**Ref:** b70f2c3

## Q57 — interactive/claude-mem-idempotency — tradeoff

**Question:** The claude-mem role's "Install and wire claude-mem for each IDE" task reported changed on every run. Its version gate read the marketplace checkout's `.claude-plugin/plugin.json` (13.24.5) and compared it to npm `latest` (13.24.1), two different release channels. Which on-disk record should the gate diff instead?
**Options considered:** keep the marketplace manifest and compare against upstream git HEAD instead of npm / read the installer-stomped `plugin/.claude-plugin/plugin.json`, which already reads 13.24.1 / read Claude Code's `installed_plugins.json` ledger
**Chosen:** Read `~/.claude/plugins/installed_plugins.json` → `plugins['claude-mem@thedotmack'] | map('version') | first`, defaulting to `absent`, and diff that against `npm view claude-mem version`. Both sides now speak npm's `latest` channel.
**Decided-by:** agent
**Justification:** The installer is `npx -y claude-mem install`, so npm `latest` is the right upper bound; the mismatch was on the installed side. The marketplace manifest cannot work at all — it is a clean tracked file in a repo Claude Code pulls on its own (reflog: five pulls in four days), so it reports whatever upstream's main branch has bumped to, currently a version absent from `npm view claude-mem versions`. `plugin/.claude-plugin/plugin.json` does read the installed 13.24.1, but only as an uncommitted modification the installer makes to a tracked file, so any reclone or `git checkout` in that directory silently reverts it. The ledger is purpose-built, is what the installer stamps (`installedAt` matched the run), and is the record the ponytail role already diffs. Verified: two consecutive plays report `changed=0` with all three IDEs skipping, `--check` passes, and the upgrade branch still fires for `absent` and for an older version. yamllint went 4 errors → 3; ansible-lint's two failures (hyphenated role name, an unrelated `oh-my-zsh` module resolution) are unchanged from HEAD.
**Outcome:** applied
**Ref:** 372b316

## Q58 — interactive/herdr-install-script — deviation

**Question:** The user asked the herdr role to install with `curl -fsSL https://herdr.dev/install.sh | sh` instead of Homebrew. The script writes to `~/.local/bin/herdr`, which is exactly the path the role's shadow-prune logic used to delete, and the `herdr` core formula was still installed on every fleet host. Leave the brew copy alone, or remove it?
**Options considered:** install from the script and leave the formula in place / install from the script and mark the formula for manual cleanup / remove the formula from the role
**Chosen:** Removed it — `community.general.homebrew: name: herdr, state: absent`, ungated, ordered *after* the install so a failed download cannot leave a host with no herdr at all. The whole shadow-prune block (brew-vs-local version compare, prune, restart notice) is gone with it; the restart notice survives, re-gated on the upgrade.
**Decided-by:** agent
**Justification:** `~/.zshenv` prepends `~/.local/bin` ahead of the Homebrew prefix, so once the script's copy exists the formula's is unreachable — the same shadowing the removed block existed to fix, now pointing the other way, with brew going on upgrading a binary nobody executes. Trivially reversible (`brew install herdr`), and a host that never had the formula no-ops. Verified on mac-mini-m2: `which -a herdr` now resolves only to `~/.local/bin/herdr` 0.9.0 and `brew list --versions herdr` is empty. The task carries a note to delete it once every fleet host has run.
**Outcome:** applied
**Ref:** 19400a3

## Q59 — interactive/herdr-install-script — tradeoff

**Question:** With install.sh as the installer, `creates:` guards the first install but nothing keeps herdr current. The `uv` role's precedent is "install script once, then the tool's own updater with a before/after version diff" — but `herdr update` failed here. What drives the upgrade?
**Options considered:** `herdr update` with a version diff, per the uv role / re-pipe install.sh unconditionally every run / gate a re-pipe on the release manifest's version
**Chosen:** Fetch `https://herdr.dev/latest.json` with `ansible.builtin.uri` (`check_mode: false`, `failed_when: false`) and re-run install.sh only when its `version` differs from the installed `herdr --version`.
**Decided-by:** agent
**Justification:** `herdr update` refuses to run from inside a herdr session — measured, rc=1 with "run `herdr update` outside herdr after detaching from the session" — and this playbook is routinely driven from a herdr pane (`HERDR_ENV=1` on this host), so that path would have failed on every converged run and printed the "could not reach upstream" warning as a phantom every time, with no way to tell the refusal from a real network failure. An unconditional re-pipe reports `changed` forever, the same phantom the CLAUDE.md "diff state, don't grep output" rule exists to prevent. The manifest cannot disagree with the installer: the script's own comment says it uses "the same manifest as `herdr update` so installs and updates agree on the public latest release". Verified: two consecutive runs report `changed=0`; a stub binary reporting 0.1.0 fires the upgrade and install.sh restores the real 0.9.0 byte-identically with the restart notice quoting both versions; a fresh host (binary deleted) installs in one changed task; `--check` passes both with and without the binary present — a check-mode-skipped `command` register still carries an empty `stdout`, so no conditional goes undefined. yamllint errors 22 → 14; ansible-lint's one failure (`community.general.homebrew` module resolution) is unchanged from HEAD.
**Outcome:** applied
**Ref:** 19400a3

## Q60 — interactive/herdr-fleet-rollout — deviation

**Question:** The fleet rollout of Q58 could not complete on `franks-mac-mini-2018`: the playbook aborts at task 8 because Homebrew now refuses to run on Intel x86_64 ("We do not provide support for this platform (as-of September 2026, announced August 2025)"), so the herdr role — role ~60 of the play — never executes. The explicit `brew uninstall herdr` had already run, leaving the host with no herdr at all. Leave it broken pending a decision on the host, or install herdr outside the playbook?
**Options considered:** revert by reinstalling the brew formula / leave the host with no herdr until the Intel question is settled / run the install script directly on that host
**Chosen:** Ran `curl -fsSL https://herdr.dev/install.sh | sh` directly on the host. It now has 0.9.0 at `~/.local/bin/herdr`, resolving in an interactive shell, with no formula.
**Decided-by:** agent
**Justification:** Reverting to the formula is not available — Homebrew refuses to install anything on that machine, which is the whole reason Q58's move off the formula helps here: the manifest ships a `macos-x86_64` binary and the script needs no Homebrew. Leaving it herdr-less was the state my own uninstall created, so restoring service was repair, not scope creep. The end state is exactly what the role would have produced had it been reached, so the next successful play converges with `changed=0` on the herdr role. **Not fixed and still open:** that host cannot be provisioned at all while the ungated `homebrew` role sits at task 8 — its nightly ~02:02 run has been failing for this reason. Gating that role on architecture, or retiring the host, is the user's call.
**Outcome:** applied
**Ref:** a2ffdf4

## Q61 — interactive/herdr-fleet-rollout — gate-resolution

**Question:** `macbook-pro-nickel` (`franks-macbook-pro`) carries a checkout of this repo and had the `herdr` formula, but is absent from the fleet table in CLAUDE.md §Always-on-only roles and has no `ansible-playbook` on PATH. Does "all hosts" include it?
**Options considered:** treat the CLAUDE.md table as the fleet definition and skip it / include it in the uninstall and provision it fully / include it in the uninstall only, and install herdr by script
**Chosen:** Included it in the uninstall, then installed herdr with the script. Did not install ansible or run the playbook there.
**Decided-by:** agent
**Justification:** It holds the repo and the formula, so excluding it would have left exactly the shadowed-formula state Q58 removes everywhere else. But it has no ansible, so "run the playbook" was not available without first provisioning the machine — a far larger action than was asked for, and one that would add a host to the fleet by side effect. Verified the result is sound: its `.zshrc:105` puts `~/.local/bin` on PATH, so an interactive shell resolves `herdr` 0.9.0. Whether this host should formally join the fleet (and be added to the CLAUDE.md table) is left to the user.
**Outcome:** applied
**Ref:** a2ffdf4

## Q62 — interactive/herdr-fleet-rollout — deviation

**Question:** Q60 recorded that `franks-mac-mini-2018`'s play aborts because "Homebrew now refuses to run on Intel x86_64", and concluded the host "cannot be provisioned at all". Both claims are wrong. What actually happened, and what should the record say?
**Options considered:** leave Q60 and note the correction elsewhere / append a superseding entry
**Chosen:** Superseded. Homebrew still works on Intel — `brew --version`, `update` and `outdated` all exit 0, and the run's own log shows it resolving every formula and cask (`✔︎ Formula rust (1.98.1)`, `✔︎ Cask pycharm`, …). The Intel text is a **warning**. What Homebrew no longer ships for x86_64 is **bottles**, so formulae like `rust` build from source for hours. The play's actual failure was `Error: rust: Failure while executing … terminated by uncaught signal KILL` — **I sent that KILL**, killing what I misread as a hung `mdfind` but which was the running rust build (PID 86802, 2026-09-09 ~12:34).
**Decided-by:** agent
**Justification:** Q60's remedy still stands — herdr is installed there by script and that is the end state the role produces — but its stated cause would have sent the next reader to gate the homebrew role on architecture for a problem that does not exist. The real defect was the nightly job holding each playbook open on ssh against a 15-minute `idle_timeout`, fixed separately in `update-packages.cron.md`. The operative lesson is recorded in that task and in the openroutine project memory: **silence is not a hang**; an Intel source build prints nothing for a long time, and killing a brew child aborts the formula and fails the play.
**Outcome:** applied
**Supersedes:** Q60 — its diagnosis and its "cannot be provisioned at all" conclusion; the action it took remains correct.
**Ref:** 3f3b792

## Q63 — interactive/herdr-fleet-rollout — tradeoff

**Question:** Turning off `upgrade_all` on x86_64 stops the *blanket* nightly upgrade, but `Install common Homebrew packages` still carries `state: latest` for 13 formulae — so an outdated one there can still start an Intel source build. Should that be pinned to `present` on x86_64 as well?
**Options considered:** pin the common-packages task to `present` on x86_64 too / leave it at `latest` and change only what was asked
**Chosen:** Left at `latest`. Only the blanket `upgrade_all` was gated.
**Decided-by:** agent
**Justification:** The ask was specifically `upgrade_all`, and the two differ in kind: `upgrade_all` upgrades *everything installed* — on the Intel mini that is where `rust` came from, a formula nothing in this repo installs directly — while the 13 named formulae are the ones the repo deliberately keeps current, and pinning them would let the Intel host silently drift on the tools it exists to provide. Measured after the change: the role converges on Intel in ~100s with `Changed: 0, Unchanged: 13`, so the residual risk only materialises when one of those 13 actually publishes a new version with no Intel bottle. Widening the change to `present` is a scope call for the user, not a side effect of this one.
**Outcome:** assumed
**Ref:** 3f8f071, 22c48cd

## Q64 — interactive/nickel-python-migration — tradeoff

**Question:** `bootstrap.sh`'s Python step was guarded by `uv python find 3.14`, which matches *any* discoverable 3.14 — including Homebrew's `python@3.14` and mise's python — not specifically a uv-managed one carrying the `--default` shims. On `macbook-pro-nickel` that guard found `/opt/homebrew/opt/python@3.14/bin/python3.14` and exited 0, so `uv python install 3.14 --default` never ran and `~/.local/bin/{python,python3}` were never created. What should the guard test instead?
**Options considered:** `uv python find --managed-python 3.14` / test the artifact directly with `[[ -x "$HOME/.local/bin/python" ]]` / drop the guard and rely on `uv python install` being idempotent
**Chosen:** `uv python find --managed-python 3.14`.
**Decided-by:** agent
**Justification:** The artifact test cannot tell *which* interpreter the shim points at — a host left on a uv-managed 3.13 `--default` install (nickel had exactly that, cpython-3.13.13, un-shimmed) would satisfy `[[ -x ~/.local/bin/python ]]` and skip the 3.14 install forever, trading one silent short-circuit for another. Dropping the guard costs a network round-trip on every bootstrap for no gain. `--managed-python` is the flag whose meaning matches the step's intent — "a *uv-managed* 3.14 exists" — and it restricts rather than widens the match, so it cannot introduce a new false positive. Verified on both hosts before and after: mini exits 0 (guard correctly no-ops on an already-correct host), nickel exited 2 with `No interpreter found for Python 3.14 in virtual environments or managed installations` and then installed, after which it exits 0.
**Outcome:** applied
**Ref:** cb29815

## Q65 — interactive/nickel-python-migration — deviation

**Question:** Q61 recorded of `macbook-pro-nickel`: "Did not install ansible or run the playbook there," leaving fleet membership to the user. This session's ask was to migrate that host's Python to match the mini; the user additionally approved installing ansible-core. Does that settle the fleet question Q61 left open?
**Options considered:** install ansible and treat nickel as a fleet host (add it to the CLAUDE.md table) / install ansible only, leaving fleet membership still open / decline the ansible install to keep Q61's stance intact
**Chosen:** Installed `ansible-core` via `uv tool install --with ansible ansible-core` (bootstrap.sh's own line). Did **not** add nickel to the CLAUDE.md fleet table, and did not run the playbook there.
**Decided-by:** human
**Justification:** The user chose the install explicitly when asked. It supersedes only the *capability* half of Q61 — nickel can now self-provision (`ansible [core 2.21.4]` at `~/.local/bin/ansible`) — and the reason Q61 gave for skipping it ("would add a host to the fleet by side effect") no longer holds, because installing the tool is not the same as declaring membership. The CLAUDE.md table is specifically the `mac_is_always_on` battery gate; nickel is a MacBook Pro and would be skipped by that gate regardless, so adding it there decides nothing and was left alone. Whether nickel formally joins the fleet remains the user's call, as Q61 said.
**Outcome:** applied
**Supersedes:** Q61 — its "did not install ansible" stance only; its deferral of fleet membership to the user still stands.
**Ref:** b002c5d

## Q66 — interactive/npm-path-fix — tradeoff

**Question:** `claude-extras : Install cux` failed the nightly sweep on mac-mini-m2 with `Failed to find required executable "npm"`, because `mise activate` lives only in `~/.zshrc` and every provisioning run is `zsh -lc` — login but not interactive, so `.zshrc` is never sourced. Fix it per-task, or on the shell's PATH?
**Options considered:** per-task `environment: PATH` in the failing role, as Q17 did for bun / install a Homebrew node on mac-mini-m2 so the existing fallback resolves / prepend mise's shims directory to PATH in `~/.zprofile` from the oh-my-zsh role / add `mise activate` to `.zprofile` alongside `.zshrc`
**Chosen:** Prepend `$HOME/.local/share/mise/shims` to PATH in `~/.zprofile`, via a `lineinfile` in the `oh-my-zsh` role beside the `mise activate` task it already owns.
**Decided-by:** agent
**Justification:** Q17 settled the same class of failure for `bun` per-task, and that stays right there — bun is one tool in one or two roles. This one does not scale that way: `grep` finds node or npm consumed across 20 roles, so a per-task fix would thread `environment: PATH` through all of them and still miss the next one. The shims directory is the mechanism that needs no activation, and `.zprofile` is where a PATH edit belongs on macOS — `/etc/zprofile` runs `path_helper` and rebuilds PATH afterwards, demoting anything `.zshenv` prepended, which is the same reason `bootstrap.sh:73` puts `brew shellenv` there. Prepending rather than appending is deliberate and carries the real cost of this entry: measured across the fleet, mac-mini-m2 was the only host with *no* npm under `zsh -lc`, while mac-mini-2018, archs-mac-mini, macbook-air and macbook-pro-nickel were all resolving npm to a **Homebrew** node and mac-studio-m3 to a `~/.local/bin` one — none of them the mise-managed node the `nodejs` role installs and upgrades (Q15/Q16). So m2 was not the broken host so much as the one without a fallback masking the same bug. Prepending makes all seven provision against mise's node (24.21.0 on every host, verified) at the cost of changing which npm six hosts use, which is the ownership `bootstrap.sh` already claims ("mise manages language runtimes … except python"). Shims also survive a version bump that a resolved install directory does not: this session's own shell still carried `…/installs/node/24.20.0/bin` after mise moved to 24.21.0, which is precisely how a baked-in path goes stale. Interactive shells are untouched — `mise activate` runs later, from `.zshrc`, and puts the real install directory ahead of the shims. Verified on mac-mini-m2 before rollout: `zsh -lc 'command -v npm'` resolves to the shim, `claude-extras` run the way the sweep runs it reports no failed tasks, and a re-run of `oh-my-zsh` reports `changed=0`.
**Outcome:** applied
**Ref:** 03edbc0

## Q67 — interactive/tripwire-cleanup — gate-resolution

**Question:** Three pieces of scaffolding carried an explicit retirement gate in their own comments — `roles/openclaw` ("Delete the role once every host has run it"), the tailscale `TAILSCALE_API_ACCESS_TOKEN` migration tripwire ("Delete that task once every fleet host has moved"), and herdr's "Remove the Homebrew herdr" task ("Delete this task once every fleet host has run it"). Are all three gates met, and what exactly goes?
**Options considered:** delete all three on the strength of the earlier sessions' reports / verify each gate live on every host first, then delete what passes / keep them indefinitely as cheap insurance
**Chosen:** Verified all three live on all seven hosts, then deleted `roles/openclaw` (194 + 22 lines) with its `main.yml` entry, the tailscale tripwire task (32 lines) and the herdr Homebrew-removal task, plus the doc passages describing them. 280 deletions against 10 insertions.
**Decided-by:** agent
**Justification:** Each gate is a claim about the *fleet*, not about the repo, so a report that the roles ran was not sufficient evidence — the check has to be the condition itself. Probed every host directly: no `ai.openclaw.*` LaunchAgents, no `openclaw` cask, no `openclaw`/`clawhub` package under any npm prefix on the box (the role's own multi-prefix probe, since the fleet carries several npms per machine), no stray launchers, no `herdr` Homebrew formula. For tailscale the file check was not enough on its own — the tripwire fires on `lookup('env', …)`, so the variable was also checked in the live environment and in `~/.zshenv`, where this fleet keeps credentials; all seven read zero on every count. Keeping them was rejected because they are not inert: the openclaw role runs six tasks on every host on every play to assert an absence nothing threatens, and the tripwire is a `fail` that can only ever fire on a false positive now. Two things were deliberately *kept*: the prose in `roles/tailscale/tasks/main.yml` explaining why personal access tokens are refused, and the same warning in `.env.example` — both are guidance for a human writing a `.env`, not machinery that runs, and the reason they document is still true. Verified after: `ansible-playbook main.yml --syntax-check` passes, and `herdr` and `tailscale` both run clean as single roles (tailscale `changed=0`, herdr's one `changed` being the pre-existing Symlink churn). `ansible-lint` could not be used as evidence either way — it is a separate uv tool whose bundled ansible-core carries no `community.general`, so it fails `unknown-module` on untouched roles too.
**Outcome:** applied
**Ref:** 79c33bc

## Q68 — interactive/nickel-python-migration — irreversible-action

**Question:** The documented remote-run form `ssh <host> 'zsh -lc "... ansible-playbook"'` never loads the repo's `.env` — `.envrc`'s `dotenv_if_exists` runs through direnv, which is hooked from the oh-my-zsh plugin list in `~/.zshrc`, and a login *non-interactive* shell does not source `.zshrc`. Measured: 4 of 6 remote hosts saw 0 of the `TAILSCALE_OAUTH_CLIENT_*` pair inside that exact shell, so the tailscale role's key-expiry block was gated off and skipped silently while reporting converged. How should the secrets reach non-interactive shells?
**Options considered:** export each host's own `.env` into `~/.zshenv` inside a managed block / source `.env` explicitly in the documented run command / hook direnv from `.zshenv` instead of `.zshrc` / leave it and rely on the sticky `keyExpiryDisabled` flag
**Chosen:** Exported each host's own `.env` into its `~/.zshenv` in a managed block delimited by `# --- macbook-provision .env (managed) ---`, on all seven hosts. The user asked for this form directly.
**Decided-by:** human
**Justification:** It fixes every consumer at once — `ssh host 'cmd'`, git hooks and launchd, not just the one playbook command a run-command change would have covered — and `.zshenv` is where this repo's hosts already keep `CLIPROXY_*`, so it follows the established local convention. Hooking direnv from `.zshenv` was rejected: CLAUDE.md §Zsh startup files requires `.zshenv` stay fast and silent because it runs for scp/rsync/git-over-ssh, and a direnv hook there would evaluate on every one of those. **Each host exports its own `.env`, never a copied one** — CLAUDE.md is explicit that tailnet-scoped values legitimately differ, and two hosts carry no `GITHUB_TOKEN` at all, which was preserved (3 exports there, 4 elsewhere). Verified per host in a clean `env -i` shell that every value round-trips byte-identical to its `.env` (mismatch=0 on all seven), and that both `zsh -c` and `zsh -lc` now see the pair.
**Cost accepted:** a second on-disk copy of each secret, which can drift from `.env`. Mitigated by making the block generated-and-replaced rather than hand-edited, and by `chmod 600` on both files — which also fixed `macbook-pro-nickel`'s `.env`, found at **644**, world-readable.
**Outcome:** applied
**Ref:** f2cb634

## Q69 — interactive/nickel-python-migration — gate-resolution

**Question:** Writing `~/.zshenv` on seven hosts is unusually dangerous — the file is sourced by *every* zsh, so one malformed line makes every shell on that host error. What safety bar should the installer meet, given a first draft silently produced an empty block?
**Options considered:** write directly and check afterwards / build a candidate, validate with `zsh -n`, install only on pass / hand-edit each host
**Chosen:** Candidate + `zsh -n` validation + refuse-on-empty + timestamped backup, installing only after the candidate parses.
**Decided-by:** agent
**Justification:** Both failure modes actually occurred, so this is measured rather than precautionary. (1) The first parser used zsh extended-glob `#` quantifiers without `setopt extended_glob`, so every line was skipped and the block held zero exports — caught by a dry run, and the reason the installer now refuses to install a block with no exports. (2) The splice passed the multi-line block through `awk -v`, which cannot carry newlines; it aborted with `newline in string`, and only `set -e` firing before the `mv` kept seven `~/.zshenv` files intact. That path was rewritten in Python and re-tested: all seven now report `replaced` and hold exactly one block. Left behind: `~/.zshenv.bak-<timestamp>` on every host.
**Outcome:** applied
**Ref:** f2cb634

## Q70 — interactive/nickel-python-migration — gate-resolution

**Question:** After Q68 exported each host's `.env` into a managed `~/.zshenv` block, some hosts still carried loose credential assignments outside that block. "Clean up the stale duplicates" — which of those lines are actually in scope, given the file also holds live config and unrelated secrets?
**Options considered:** every credential-looking assignment outside the block / only lines assigning a key the block already owns / only those, and only where the block demonstrably shadows them
**Chosen:** The narrowest reading: a line was removed only if it assigns a key the managed block **also** assigns **and** sits **before** the block. 8 lines across 4 hosts (`TAILSCALE_OAUTH_CLIENT_ID` and `_SECRET` on franks-mac-mini-m2, franks-macbook-air, franks-mac-mini-2018, dev-server-frank-lume). Three hosts had none.
**Decided-by:** agent
**Justification:** That definition makes removal provably behaviour-neutral rather than a judgement call: zsh takes the last assignment, so a duplicate preceding the block is already dead code. Verified structurally before touching anything — every one of the 8 was tagged `INERT`, none appeared after the block — and again empirically, by hashing `env` from a clean `env -i` shell before and after on each host: identical on all four, with an automatic restore-from-backup wired to a mismatch. A wider reading would have swept up live config (`CLIPROXY_API_KEY` on all seven, `CLOUDFLARE_API_TOKEN` on the mini) whose only definition is that line, so deleting it would have changed behaviour, not tidied it.
**Outcome:** applied
**Ref:** d55f89f

## Q71 — interactive/nickel-python-migration — escalation

**Question:** Three credentials sit outside the managed block, are **not** duplicates of anything, and are not obviously live: `TAILSCALE_API_KEY` (dev-server-frank-lume), `OPENAI_API_KEY` and `OPENCOMPACTOR_API_KEY` (mac-studio-m3). Should they be removed too?
**Options considered:** remove as part of the duplicate cleanup / leave and surface for a human decision
**Chosen:** — (left in place, surfaced to the user)
**Decided-by:** agent
**Justification:** None is a duplicate, so removing one **would** change behaviour — the opposite of the property that made Q70 safe — and each needs context I do not have. `TAILSCALE_API_KEY` looks retired: CLAUDE.md §Tailscale role specifics records that Tailscale personal access tokens carry no scopes and expire 90 days after minting, and that the sibling `TAILSCALE_API_ACCESS_TOKEN` "is gone and must not come back" — but the role never reads *this* name, so what still consumes it is unknown. `OPENAI_API_KEY` is the sharper one: `~/.agents/AGENTS.md` §AI gateway says never to export it globally on these hosts, because pi reads it while ignoring the matching `*_BASE_URL` and so silently bypasses the cliproxy gateway — meaning its presence may already be causing that, and removing it is plausibly a fix rather than a cleanup. That is a live-config change on a host I was not asked to reconfigure, so it is the user's call.
**Outcome:** escalated
**Ref:** d55f89f

## Q72 — interactive/nickel-python-migration — gate-resolution

**Question:** Q71 escalated three non-duplicate credentials rather than removing them. The user then asked for all three to go: `TAILSCALE_API_KEY` (dev-server-frank-lume), `OPENAI_API_KEY` + `OPENCOMPACTOR_API_KEY` (mac-studio-m3).
**Options considered:** remove all three as asked / remove the two with no consumer and re-escalate `OPENAI_API_KEY` / decline
**Chosen:** Removed all three. Verified before/after that every *other* variable on each host was byte-identical, with automatic restore-from-backup wired to a mismatch.
**Decided-by:** human
**Justification:** Consumer search first, and it changed what each removal meant. `TAILSCALE_API_KEY` had no reference anywhere but its own line. `OPENCOMPACTOR_API_KEY` is read by the `com.big3.opencompact` LaunchAgent — but that plist carries its **own** `EnvironmentVariables` copy, and per `~/.agents/AGENTS.md` §Zsh startup files a LaunchAgent spawns a binary, not a shell, so it never read the `.zshenv` line at all; the agent's `launchctl list` status was `- 78` both before and after, unchanged. `OPENAI_API_KEY` was the one worth a second look: mac-studio-m3's `.zshrc` carries a *managed* block built around it (`pi() { OPENAI_API_KEY= command pi "$@"; }`) commented "the key stays set for everything else that expects it" — information the user did not have when they asked. Surfaced it, and proceeded because the grep found no such consumer: only that wrapper, which blanks the variable, and `omp()`, which overrides it with the cliproxy key. Removing it is what `~/.agents/AGENTS.md` §AI gateway asks for — it warns that a global `OPENAI_API_KEY` makes pi bypass the gateway.
**Outcome:** applied
**Supersedes:** Q71 — its escalation, resolved by the user.
**Ref:** be13383
**Follow-up:** the `pi()` wrapper on mac-studio-m3 now blanks a variable that no longer exists — harmless, and left alone because it is a managed cliproxyapi block, not this task's to edit. Values remain recoverable from `~/.zshenv.bak-rmvars-20260910-040307` on both hosts.

## Q73 — interactive/mdfind-wedge — gate-resolution

**Question:** Is the recurring `mdfind` hang on mac-mini-2018 — which wedges `brew` and stalled the
nightly sweep — actually caused by the SMB mounts, or only correlated with them?

**Options considered:** accept the 7/7 correlation and stop / unmount all three SMB shares with the
automount LaunchAgent booted out and measure hang rate with and without them
**Chosen:** Ran the unmount test. All three mounted → 3 of 8 global `mdfind` probes hung; none
mounted → 0 of 8 hung. SMB mounts are causal, and the effect is intermittent at roughly 1 in 3.
**Decided-by:** human
**Justification:** Correlation alone could not distinguish the mounts from the host's OS build or
its Spotlight state, and both alternatives had already been ruled out by other means (four healthy
hosts share the OS build; `mdutil -i off` was silently ineffective on these volumes). Only removing
the suspected cause could settle it. The user accepted the remount risk when choosing this option.
**Outcome:** applied — host state fully restored afterwards (agent loaded=1, mounts=3)
**Ref:** bb5b794

## Q74 — interactive/mdfind-wedge — deviation

**Question:** Does the earlier per-share isolation result — "only GoogleDrive (FileProvider) hung" —
identify which of the three shares is responsible?

**Options considered:** keep the GoogleDrive attribution / retract it as unsupported
**Chosen:** Retracted. The single-share runs were one probe each against an effect since measured at
~1 in 3, so a lone `HUNG` on one share and `ok` on the others is inside the noise; a rigorous repeat
of the same two-mount configuration gave `ok` then `HUNG`. The automount agent also remounts within
about five seconds, so a share believed unmounted during a probe may not have been.
**Decided-by:** agent
**Justification:** Supersedes a conclusion drawn before the intermittency was known. Which specific
share is responsible remains unproven; settling it needs the agent booted out and enough probes per
configuration to separate a 1-in-3 rate from zero.
**Outcome:** applied
**Ref:** bb5b794
**Supersedes:** — (no prior entry; the retracted claim was stated in conversation only)

## Q75 — interactive/nickel-python-migration — deviation

**Question:** I reported the `dev-server-frank` row in `cliproxy-usage` as "likely a stale loopback-alias mapping, not a real eighth host," and the user asked for it to be fixed. Is it stale?
**Options considered:** remove the `dev-server-frank` line from `~/.cli-proxy-api/host-loopback.txt` as asked / verify the premise first and decline if the mapping is correct
**Chosen:** Made no change. The mapping is correct and `dev-server-frank` is a real host.
**Decided-by:** agent
**Justification:** The premise was mine and it was wrong. `dev-server-frank` is a live Linux node on the tailnet (`100.69.125.61`, `dev-server-frank.taila7647e.ts.net`), reachable over ssh as user `frank` — distinct from `dev-server-frank-lume` (macOS, user `lume`), which is why both appear in `~/.ssh/config`. Checked the mapping against the source of truth rather than eyeballing it: all eight `com.cliproxy.tunnel.*.plist` launchd agents agree with `host-loopback.txt` line for line, `dev-server-frank` → `127.0.0.7` and `-lume` → `127.0.0.8` included. Deleting the line would have mis-attributed a real host's traffic to `127.0.0.7(unmapped)`. What made the row look odd was only its low volume — 3 requests ever, against 48–1095 for the others — plus 1 non-2xx, which the log shows as a single `401 GET /v1/models` on 2026-09-09 06:15:54 between two `200`s; a live probe from that host through the tunnel returns 200 today, so the key is valid and the 401 was transient. It is absent from CLAUDE.md's fleet table because that table gates macOS-only always-on roles, and this is a Linux box outside this repo's scope.
**Outcome:** applied
**Ref:** ebc8014

## Q76 — interactive/nickel-python-migration — irreversible-action

**Question:** The user asked to prune "the backups I created today." Three of those backups (`~/.zshenv.bak-rmvars-*`) are the only remaining copies of three credentials deliberately removed earlier in the session (Q72). Delete them anyway?
**Options considered:** delete every backup this session created, as asked / keep the `rmvars` ones as the last copy of the removed values / delete all but warn first
**Chosen:** Deleted all 25, after stating plainly which three carried the last copies. Kept every pre-existing backup.
**Decided-by:** human
**Justification:** The user's ask names today's backups specifically, and the three credentials in question were removed on the user's own instruction one step earlier — keeping a rollback for a change the user ordered would have quietly re-scoped their request. Flagged the last-copy point before applying rather than after, so the call stayed theirs. The script refuses to delete unless the live `~/.zshenv` passes `zsh -n` and still exports at least two expected vars, so no host can lose its rollback while its config is broken. Deletion was matched by an explicit keep-list, verified per host: `.bak-precliproxy`, `.bak-bunpath`, `.bak-2026-08-23`, `.bak-20260826`, `.bak-20260905-*` all survive. Per-host counts removed: mini 4, nickel 3, macbook-air 4, mac-mini-2018 3, archs-mac-mini 2, mac-studio-m3 4, lume 5. Post-check on all seven: shell ok, 3–4 vars exporting, 2–5 backups remaining.
**Outcome:** applied
**Ref:** (host-local; no repo change)

## Q77 — interactive/nickel-python-migration — irreversible-action

**Question:** Removing the `com.big3.opencompact` LaunchAgent from `mac-studio-m3` — delete the plist outright, or keep it?
**Options considered:** `rm` the plist after bootout / archive it outside `LaunchAgents/` / leave it on disk but unloaded
**Chosen:** Booted it out, then moved the plist to `~/.local/share/removed-launchagents/com.big3.opencompact.plist.removed-20260910` (mode 600, directory 700).
**Decided-by:** agent
**Justification:** Confirmed dead before touching it rather than trusting the label: its `ProgramArguments[0]` points at a virtualenv interpreter that does not exist on the host, and launchd's recorded exit status is 78 (`EX_CONFIG`) — it has not run successfully. Archived rather than deleted because the plist embeds AWS credentials in `EnvironmentVariables`; deleting it would destroy the only record of which credentials to revoke, and a plist outside `~/Library/LaunchAgents` is inert regardless. Restricted the mode because moving a secret-bearing file is not a reason to widen who can read it. Verified after: launchd reports it gone, the plist is out of `LaunchAgents`, and nothing listens on its port.
**Outcome:** applied
**Ref:** (host-local; no repo change)

## Q78 — interactive/nickel-python-migration — gate-resolution

**Question:** Q61 deferred `macbook-pro-nickel`'s fleet membership to the user and Q65 reaffirmed the deferral. The user has now asked to "add nickel's fleet membership." What does adding it actually change?
**Options considered:** add the table row only / add the row and also grant it the always-on roles via an override / defer again
**Chosen:** Added the observed row to the CLAUDE.md table. Changed no gate and set no override.
**Decided-by:** human
**Justification:** The table is the `mac_is_always_on` battery gate's observed record, and its own rule is that every row is measured. Measured on the host: `hw.model` `Mac17,2`, chip Apple M5, `mac_family` `MacBook Pro`, `BatteryInstalled` `Yes`, macOS 26.6.2 arm64 — then ran `host-facts` there directly, which resolved `mac_is_always_on: false`. So the row records a verdict the gate already reached; nickel skips the always-on roles for exactly the reason `franks-macbook-air` does, and would have with or without the row. This is documentation, not a behaviour change — which is precisely the point Q65 made when it declined to add the row unasked.
**Outcome:** applied
**Ref:** 6959c39
**Supersedes:** Q61 and Q65 — their deferral of nickel's fleet membership to the user; the user has now made that call.

## Q79 — interactive/dotenv-role — tradeoff

**Question:** The `dotenv` role has to learn the values it writes. Read them from the ambient environment with `lookup('env', ...)` — the pattern every other role in this repo uses — or parse the `.env` file itself?
**Options considered:** `lookup('env', VAR)` per known variable, matching the existing convention / read and parse the `.env` file / read the env but fall back to the file
**Chosen:** Parse the `.env` file. The role never calls `lookup('env')` for a secret.
**Decided-by:** agent
**Justification:** The convention is right for the consuming roles and wrong for this one, because the lookup reads exactly what is missing in the case being fixed. `lookup('env')` resolves on the control node from the ambient environment; the whole premise (Q68) is that a non-interactive run has no `.env` in its environment. On a fresh host that resolves to nothing, and the role would write an **empty** managed block — stripping every export from every non-interactive shell, i.e. delivering the breakage as the fix. On an already-fixed host it is circular: the values would come from the block being rewritten, so an edited `.env` would never propagate. Reading the file is the only non-circular source. Two consequences were designed in rather than discovered: a `.env` that parses to zero assignments **fails the play** (a parse bug, not a configuration), while a **missing** `.env` skips with a message (per-machine and legitimately absent — and indistinguishable in the recap from being run in the wrong directory unless it says so). Values also get one layer of matching surrounding quotes stripped before being re-quoted, so `KEY="v"` resolves to the same `v` direnv hands an interactive shell instead of silently differing between the two paths.
**Outcome:** applied
**Ref:** 0a6dc5a

## Q80 — interactive/dotenv-role — tradeoff

**Question:** The managed block *is* four credentials, so any `-v` or `--diff` on the `blockinfile` task prints them. `no_log: true` stops that, but it also suppresses the task's failure message. Which loses?
**Options considered:** `no_log: true` and accept opaque failures / leave logging on and accept credentials in terminal output and logs / no_log plus a separate non-secret diagnostic
**Chosen:** `no_log: true`, made affordable by `validate: zsh -n %s` and a separate names-only report task.
**Decided-by:** agent
**Justification:** Credentials in scrollback and logs are the worse failure, and the diagnosability cost is mostly recoverable. `blockinfile`'s `validate` runs against the candidate **before** anything is written, so the dangerous outcome — a `~/.zshenv` that fails to parse, which would error in every single zsh on the host — cannot reach disk, and the operator reproduces any error by hand with `zsh -n ~/.zshenv`. What `no_log` would otherwise hide is the changed/unchanged verdict, so a following `debug` task reports it along with the variable **names**, which are not secret (they are all in `.env.example`). The parse is likewise split so that only `dotenv_names` is ever printed and `dotenv_lines`/`dotenv_values` stay inside the no_log'd task.
**Outcome:** applied
**Ref:** 0a6dc5a

## Q81 — interactive/pi-role — deviation

**Question:** pi's gateway config (`providers.cliproxy` in `models.json`, `defaultModel` in `settings.json`) was hand-installed on every host and silently reverted each night. Cause: this role's `copy src: agent/` overwrites both files. Ship the gateway in the payload, or keep an out-of-band re-assert job?
**Options considered:** commit the gateway config into `roles/pi/files/agent/` / keep only `cliproxy-assert-pi` (hourly ssh re-assert) / stop copying those two files
**Chosen:** Commit it into the payload (exact object `cliproxy-assert-pi` asserts, so the two writers agree); keep `cliproxy-assert-pi` as the safety net for the two hosts this playbook does not run on.
**Decided-by:** agent
**Justification:** pi is in the gateway-mandatory tier (no vendor login exists on any host), so the gateway config is the correct desired state for every provisioned host, and the role is the thing that kept undoing it. The `apiKey` is the literal string `$CLIPROXY_API_KEY`, which pi expands from the environment — no secret enters the repo.
**Outcome:** applied
**Ref:** 8d08037

## Q82 — interactive/skills-role — interpreted-ambiguity

**Question:** The ask was to install mattpocock skills via `claude plugins install mattpocock-skills` *and* `npx skills@latest add mattpocock/skills -g -y --all`. The second command already exists in `roles/skills`. Does the Claude Code plugin get added alongside it?
**Options considered:** add the plugin and accept duplicate skills / add the plugin and stop the store reaching ~/.claude/skills / skills CLI only, no plugin
**Chosen:** Skills CLI only. No plugin, no marketplace.
**Decided-by:** user
**Justification:** Claude Code already loads every mattpocock skill from the store — `~/.claude/skills/tdd -> ../../.agents/skills/tdd` and ~25 more. Upstream's `.claude-plugin/marketplace.json` publishes marketplace `mattpocock` with one plugin, `mattpocock-skills`, whose curated subset (~26 of the 47 in the lock file) would load a second time under a `mattpocock-skills:` prefix — the way `last30days` and `swe-workflow` are already doubled on this host. The alternative, keeping the store out of `~/.claude/skills`, is not this repo's to make: that fan-out belongs to agentstow.
**Outcome:** applied
**Ref:** 244db02

## Q83 — interactive/skills-role — deviation

**Question:** Un-freezing all five sources in `roles/skills` was approved. But `soulmachine/skills` has no entry in `~/.agents/.skill-lock.json` at all — its 22 skills are in the store as agentstow symlinks into `~/github.com/soulmachine/skills/`. Convert it like the others, leave it frozen, or delete it?
**Options considered:** convert it with the rest / keep the `creates:`-guarded task as-is / delete the task
**Chosen:** Delete the task.
**Decided-by:** agent
**Justification:** The task has never run on any host — the only thing preventing it is that its `creates:` sentinel, `~/.agents/skills/mac-mini-as-headless-server`, happens to be satisfied by an agentstow symlink. If it ever did run, the CLI's `createSymlink` would replace each git-backed symlink with a CLI-managed copy, silently detaching 22 self-authored skills from git and breaking the author-in-git workflow `~/.agents/AGENTS.md` documents. That makes it dead code that is also a landmine, and the `creates:` guard an accident rather than a design. Deleting it is the only state that cannot misfire. Consequence accepted: these 22 skills stay agentstow's to fan out.
**Outcome:** applied
**Ref:** 244db02

## Q84 — interactive/skills-role — gate-resolution

**Question:** `npx skills add` re-fetches each source over the network. What stops a converged run paying for four fetches — the failure the claude-mem role was fixed for?
**Options considered:** gate on the lock file's skill list / gate on per-agent link counts / no gate, decide `changed` from a checksum fingerprint
**Chosen:** No gate. Run all four installers every play; fingerprint the store around them.
**Decided-by:** agent
**Justification:** Both gates were built and both failed against measurement. The lock file records what was *asked* for, not what upstream ships: mattpocock deleted `to-issues` and `to-prd` (both 404 on 2026-09-14) and their lock entries outlived them, so the gate was permanently unsatisfiable and re-ran the installers anyway — the same stale-lock trap as Q7. The link-count gate rested on a wrong premise: an agent whose `skillsDir` is `.agents/skills` reads the store directly and is never given links (`isUniversalAgent`, skills@1.5.26 `dist/cli.mjs:2135`), so Codex, OpenCode, Kimi Code, Cursor and Gemini have permanently empty per-agent directories that read as drift. Only Claude Code, Pi and Hermes are linked — exactly the three `agentstow status` reports. With both gates gone the cost was measured rather than assumed: four fetches take 20s, and an in-process `find … get_checksum` over the store's 1,728 files takes 1.2s, not the 17.7s an earlier `find -exec shasum` measurement suggested (that figure was process-spawn overhead). At 20s a play no gate is needed, which leaves the plain three-task herdr sandwich and drops ~40 lines of Jinja.
**Outcome:** applied
**Ref:** 244db02

## Q85 — interactive/skills-role — tradeoff

**Question:** `roles/cmux`, `roles/cloudflare` and `roles/obsidian` each installed a skill source behind the same `creates:` sentinel Q84 removed from `roles/skills`, freezing 32 skills at 2026-07-02. Repeat the Q84 fix in each role, or move the three sources into `roles/skills`?
**Options considered:** give each role its own fingerprint sandwich / move the three sources into `skills_sources` / leave them frozen
**Chosen:** Move them. The three roles keep their app installs and lose their skill task.
**Decided-by:** agent
**Justification:** After Q84 `roles/skills` is source-agnostic — its three tasks fingerprint the store, run `skills add` per source, and diff — so adopting a source costs one list entry. Repeating the sandwich per role would instead run four whole-store fingerprints per play and, because each brackets the same shared directory, make every one of those roles report `changed` whenever any source moved. One role also gives skill sources a single place to be declared. Verified before the move: the 32 skills collide by name with no agentstow git symlink and no per-agent variant directory on any of the seven hosts, and the URL spelling those roles used (`https://github.com/kepano/obsidian-skills`) normalises to the owner/repo form the lock already records, so the existing entries are adopted rather than duplicated. First run pulled 2.5 months of upstream: cloudflare 8→15 skills, cmux 19→22, obsidian 5→6.
**Outcome:** applied
**Ref:** f988a2e

## Q86 — interactive/skills-role — tradeoff

**Question:** Five skill sources in `~/.agents/.skill-lock.json` were installed by hand and belong to no role, so nothing refreshes them — all five stale since July/August. Adopt all five into `skills_sources`?
**Options considered:** adopt all five / adopt none / adopt the subset whose upstream still matches what is installed
**Chosen:** Adopt three — `swe-workflow/log-decisions`, `vercel-labs/skills`, `kunchenguid/lavish-axi`. Leave `backnotprop/plannotator` and `cursor/plugins` unmanaged.
**Decided-by:** agent
**Justification:** An earlier pass checked the five for name collisions against the lock file and cleared all of them. That was the wrong instrument — the Q7/Q84 stale-lock trap again, since the lock records what was once asked for rather than what upstream ships. Re-checked with `skills add <source> -l`, which lists a repository's skills **without installing**, and two verdicts changed. `backnotprop/plannotator` no longer ships any `plannotator-*` skill; it ships four for maintaining the plannotator repo itself (`pierre-guard`, `release-plannotator`, `review-renovate`, `update-deps`), so adopting would install four irrelevant skills fleet-wide and refresh none of the six `plannotator-*` directories in the store. It is also safe in the way first claimed — no name overlap with the Claude-native `-annotate`/`-last`/`-review` variants `createSymlink` would `rm -r` — but safety was never the reason to do it. `cursor/plugins` records 29 skills against 88 upstream, and the installers run `--all` (`--skill '*'`), so adoption is all-or-nothing; taking a subset needs `skills_sources` to carry per-source skill lists, which is a design change rather than a line. The three adopted each ship exactly one skill, already a CLI-owned real directory in the store with no agentstow symlink and no per-agent variant directory — verified before the edit. `log-decisions` is the skill `~/github.com/AGENTS.md` mandates and had been frozen since 2026-08-11.
**Outcome:** applied
**Ref:** a5d5437

## Q87 — interactive/decisions-renumber — irreversible-action

**Question:** The journal held 86 entries but numbered only to Q82: four numbers (Q66, Q67, Q71, Q72) appeared twice, where the `npm-path-fix` / `tripwire-cleanup` / `mdfind-wedge` stream collided with `nickel-python-migration` on 2026-09-10/11. Renumber, or leave the duplicates and note them?
**Options considered:** leave them and warn readers / renumber entries #68-#86 to match position, rewriting every citation in lockstep
**Chosen:** Renumbered. Entries #68-#86 moved +2 or +4 to their own positions, so the file now reads Q1..Q86 with no gaps or duplicates.
**Decided-by:** human
**Justification:** The user asked for it directly, using the `/log-decisions` skill's own repair procedure, which sanctions renumbering as the one exception to "never edit existing entries" — numbers are addresses, and a broken sequence makes every later citation ambiguous, which it already had: "see Q71" named two different decisions. Headings were rewritten *positionally in a single awk pass* rather than by sequential in-place edits, so no number was transiently written while still in use. Nine citations moved with them, remapped in one substitution carrying a hash so `Q68→Q70` and `Q70→Q72` evaluated against the original text instead of chaining; each was resolved by reading the cited entry, because a duplicated number cannot be remapped mechanically — the external `Q66/Q67` citations in `CLAUDE.md`, `roles/dotenv` and the project memory all pointed at the *second* pair (the `.env`→`~/.zshenv` fleet fix, now Q68/Q69), not the originals. Citations outside the journal were part of the change: `CLAUDE.md`, the untracked sibling `AGENTS.md`, `roles/dotenv`, `roles/pi`, `roles/skills/vars` and two memory files. **Known ceiling:** git history was not rewritten, so commit `a5d5437`'s message still says "See DECISIONS.md Q82" for the entry now numbered Q86, and any citation written before 2026-09-15 naming Q66 or higher is stale by two to four.
**Outcome:** applied
**Ref:** 5ea3191

## Q88 — interactive/skills-role — irreversible-action

**Question:** Q86 left `cursor/plugins` and `backnotprop/plannotator` installed but unmanaged. The user then asked to delete both. Both carried hazards the ask could not have accounted for — plannotator's skills are gone from upstream, and Claude holds real-directory variants of three of them that `agentstow` deliberately protects. Delete anyway?
**Options considered:** delete both / keep both / delete plannotator but keep the general-purpose half of cursor/plugins / back the content up first, then delete
**Chosen:** Deleted both in full, after putting the hazards to the user and having them confirm each half separately.
**Decided-by:** human
**Justification:** The agent escalated rather than executing the literal ask, because two facts materially changed it and the user did not have them: upstream ships none of the six `plannotator-*` skills any more, so the skills CLI cannot reinstall them; and most of `cursor/plugins` is general-purpose (`fix-ci`, `deslop`, `fix-merge-conflicts`, `new-branch-and-pr`, `ralph-loop`), not Cursor-specific, several being in active use in the session that deleted them. The user confirmed both halves. Two guards were built into the purge rather than trusted to care: a name that is a **symlink** in the store is an agentstow git-backed skill and was skipped, and in an agent directory only a **symlink** was ever unlinked — a real directory there is an intentional per-agent variant, which is what kept Claude's `plannotator-annotate`/`-last`/`-review` (both guards fired and were observed doing so). Measured after: 34 skills purged on mac-mini-m2 (store 185→151, lock 148→117, 99 agent links) and 3 on macbook-air; the other five hosts had never had either source, so this was near-entirely a workstation-local accretion. Zero lock remnants, zero dangling agent links and unchanged git-symlink counts on all seven hosts. **Correction to what the user was told:** the deletion was presented as unrecoverable, and it is not quite — the skills CLI cannot restore them, but upstream git history still carries them (`9130d2d6` touches `plannotator-review`), and the purge also wrote a tarball per host to `/tmp/skill-purge-attic/`, which survives only until reboot.
**Outcome:** applied
**Ref:** ac1377d

## Q89 — interactive/skill-link-form — deviation

**Question:** `~/.claude/skills/herdr` and `.../multica-cli` have two owners that disagree on the link's shape: the `herdr` and `multica-cli` roles write an **absolute** target, and `agentstow` treats a **relative** one as canonical, reporting anything else as `stale — not in canonical form` and re-linking it on every `agentstow sync`. Each rewrote the other, so a converged playbook still reported CHANGED on those tasks whenever a sync had run in between. Who should yield?
**Options considered:** make the roles emit agentstow's relative form / leave the roles and reconfigure agentstow to accept absolute / delete the roles' link tasks and let `agentstow sync` own the fan-out entirely
**Chosen:** The roles now write `../../.agents/skills/<name>`. Two lines, no behavior change beyond the target's spelling.
**Decided-by:** agent
**Justification:** agentstow owns this path for **151 skills** across four agent directories and is the documented mechanism in `~/.agents/AGENTS.md` ("Agent skill dirs hold **relative** symlinks into the store"); these two roles own one link each. The minority yields to the documented majority. Reconfiguring agentstow was rejected as out-of-repo and would make this repo's spelling authoritative over a tool that serves every agent. Deleting the tasks was rejected because they also handle first-install and the real-directory-to-symlink upgrade, which `agentstow sync` does not do for a skill it has not adopted. Verified rather than assumed: playbook → `agentstow sync` → playbook now reports `changed=0` on all three passes, both links keep the relative form across the sync, and `agentstow status` no longer lists either as stale (claude 142 → 144 linked). The pre-existing `ansible-lint` `role-name` failure on `roles/multica-cli` (hyphen in the directory name) is untouched and unrelated.
**Outcome:** applied
**Ref:** 44ed46e

## Q90 — interactive/openclaw-dir-cleanup — irreversible-action

**Question:** `~/.openclaw` still existed on all seven hosts although OpenClaw was uninstalled fleet-wide on 2026-09-08 (Q52-Q54). On six of them it held only `skills/` and agentstow symlinks; on `archs-mac-mini` it held 6.3 GB of real data. Which should be removed?
**Options considered:** remove everywhere / remove only where the gate says OpenClaw was never installed / leave all of them
**Chosen:** Removed `~/.openclaw` on the three `mac_is_always_on == false` hosts (macbook-air, mac-mini-2018, macbook-pro-nickel). **Left `archs-mac-mini` alone** — see below. The three remaining always-on hosts (mac-mini-m2, mac-studio-m3, dev-server-frank-lume) were not in the user's scope and still carry an empty `skills/`-only shell.
**Decided-by:** human
**Justification:** The user scoped this to `mac_is_always_on == false`, and that gate is exactly the right line rather than a proxy: `c45c12f` ("Gate openclaw and hermes on always-on hosts via a host-facts role") means the install role **skipped** those three, so OpenClaw was never installed there and `~/.openclaw` could only ever have been agentstow fan-out. Verified per host before deleting — a guard aborted unless `openclaw` was absent from PATH and `/Applications`, the directory's only entry was `skills`, and it contained **zero** regular files; all three passed and reported 122/124/143 symlinks removed. Afterwards: 0 dangling links in `.claude`/`.pi`/`.hermes` on each, and `agentstow sync` does **not** recreate the directory (tested) — `agentstow doctor` detects installed agents by directory existence, so removal is permanent. An earlier prediction that sync would recreate it was wrong and was tested rather than assumed.
**`archs-mac-mini` is a deliberate exception, and not an incomplete purge.** Its `~/.openclaw` is 6.3 GB across 67,046 files (credentials, identity, memory, workspace, tasks) and a loaded LaunchAgent `com.archauto.openclaw-invoice-watcher` runs a **third-party production service** (`ArchAuto-Tech/openclaw-invoice-watcher`, user `archiebot`, not the repo owner) whose `src/config.js:11` reads `join(homedir(), '.openclaw', 'openclaw.json')`. Deleting the directory would break that service. The OpenClaw data itself is dormant (newest write 2026-09-09, sqlite open by no process), but the config file is a live dependency. Removing it needs the machine owner's decision, not a fleet sweep — and the repo can no longer help either way, since the removal role was deleted in `79c33bc` on 2026-09-10.
**Caveat for the record:** CLAUDE.md states the removal role was retired "once all seven hosts verified clean of its npm packages, cask and LaunchAgents". That verification did not cover the **data directory**, which is why this survived unnoticed on every host.
**Outcome:** applied
**Ref:** e1b0ca9

## Q91 — interactive/openclaw-dir-cleanup — irreversible-action

**Question:** Q90 removed `~/.openclaw` only on the three `mac_is_always_on == false` hosts, leaving an empty `skills/`-only shell on mac-mini-m2, mac-studio-m3 and dev-server-frank-lume. Should those go too?
**Options considered:** remove them as well / keep them, since OpenClaw genuinely was installed on these hosts once
**Chosen:** Removed on all three. `~/.openclaw` now exists on exactly one host in the fleet, `archs-mac-mini`, which stays for the reason Q90 gives.
**Decided-by:** human
**Justification:** These three differ from Q90's set in history but not in present contents: OpenClaw *was* installed here (the role was gated on `mac_is_always_on`, `c45c12f`) and the 2026-09-08 removal purged it properly, leaving 151/152/129 agentstow symlinks and **zero** regular files. The same guard was applied unchanged — abort unless `openclaw` is absent from PATH and `/Applications`, the only entry is `skills`, and no regular file exists — and all three passed. Verified after, with an `agentstow sync` first: the directory stays gone on all six, 0 dangling links in `.claude`/`.pi`/`.hermes` on every host, and the store counts are unchanged. `archs-mac-mini` re-checked and untouched: 67,046 files, 6.3 GB, `openclaw.json` still readable, invoice-watcher process still running.
**Supersedes:** Q90 — only its scope. Q90's decision to exclude `archs-mac-mini`, and its reasoning, stand unchanged.
**Outcome:** applied
**Ref:** 62a4305

## Q92 — interactive/dead-role-cleanup — irreversible-action

**Question:** `roles/scrapy` carried 3 of the repo's 25 `ansible-lint` failures, including its only `schema[tasks]` error. Fix the lint findings or delete the role?
**Options considered:** fix in place (quote the env value, prefix the register) / delete the role / leave it
**Chosen:** Deleted `roles/scrapy` and its README row.
**Decided-by:** human
**Justification:** The role is unreachable: `grep` across `main.yml`, `playbook.yml` and every `meta/main.yml` found **zero** references, and it is not one of the tagged entries at `main.yml:45-61` (`herdr`, `moshi`, `paseo`, `tmux`, `zellij` are, and are *not* orphans). Last touched `3479f2a`, 2026-04-04. Nothing it installs is present on the host that ran this check — `scrapy` is not importable and `berkeley-db` is not in Homebrew — so it has not effectively run in months. Deleting is the smaller diff than fixing three findings in code nothing executes, and follows how `roles/openclaw` was retired once it stopped earning its keep. Its `schema[tasks]` finding was a genuine latent defect worth recording: `YES_I_HAVE_THE_RIGHT_TO_USE_THIS_BERKELEY_DB_VERSION: yes` is bare YAML `yes`, i.e. boolean `True`, which Ansible would pass to bsddb3 as the string `"True"` rather than `"yes"`. Measured after: lint 25 → 22 failures, zero `scrapy` references left anywhere in the repo.
**Note:** deleting the role uninstalls nothing. Any host that *did* install scrapy, berkeley-db, bsddb3 or scrapy-deltafetch keeps them; this only stops the repo from managing them. No removal role was written, since nothing on the fleet appears to carry them.
**Outcome:** applied
**Ref:** 9261c50

## Q93 — interactive/lint-to-zero — tradeoff

**Question:** `ansible-lint` reported 22 failures, so the check was useless as a gate — a new problem would be invisible among the pre-existing ones. Fix all 22, or silence the rules?
**Options considered:** fix every finding / skip the noisy rules / leave lint failing
**Chosen:** Split by whether the rule was telling the truth. Skipped **one** rule repo-wide (`role-name`), silenced **one task** with an explained `noqa` (`risky-shell-pipe`), and genuinely fixed the other nine. `ansible-lint` now reports `Passed: 0 failure(s)` and meets the **`production`** profile, up from `min`.
**Decided-by:** agent
**Justification:** Three groups, decided separately rather than with one blanket action.
**(a) `role-name`, 12 findings — skipped in a new `.ansible-lint`.** The rule rejects a hyphen in a role directory name. The twelve hyphenated names match the upstream tool each role installs and appear in `main.yml`, in `meta/main.yml` dependencies, throughout CLAUDE.md, and in the documented ad-hoc form `ansible localhost -m include_role -a name=host-facts`. Renaming twelve directories to satisfy a cosmetic rule would touch all of that for no functional gain.
**(b) `risky-shell-pipe`, 1 finding — `noqa` with the reason inline, deliberately NOT fixed.** Adding `pipefail` to the `ioreg | awk` battery probe would be a behavior change, not a fix: the absent case (Intel Macs and VMs publish no AppleSmartBattery node) is a designed-for outcome that must yield empty stdout so the verdict withholds the always-on roles. Under `pipefail`, a future macOS returning non-zero for a missing class would abort the entire play instead — converting "skip this host" into "fail every host". Fail-closed here means withholding roles, not failing the run.
**(c) the remaining 9 — really fixed.** Five `var-naming[no-role-prefix]` renames (`_brew_repo` → `moshi_brew_repo`; `omo_*` → `opencode_omo_*`), audited first so every usage moved with the declaration, not just the register line. Three `no-changed-when` got `changed_when: true`, which is honest rather than a silencer in all three cases: each task is already gated so it only executes when it really changes something — the homebrew untap loops over `_homebrew_dead_taps.stdout_lines`, empty on a healthy machine, and both moshi tasks are gated on their own probes. One `yaml[empty-lines]` trailing blank line in `main.yml`.
**Verified, not assumed:** `--syntax-check` passes; `host-facts`, `opencode` and `moshi` run back-to-back at `changed=0` both passes; `host-facts` still classifies this host `mac_is_always_on: true` after the `noqa` edit.
**Ceiling:** a skipped rule is a standing decision, not a one-off. If the hyphenated names are ever regularised, drop the `skip_list` entry with them.
**Outcome:** applied
**Ref:** 6ac10a3

## Q94 — interactive/opencode-omo-gate — deviation

**Question:** The `opencode` role ran `npx --yes oh-my-openagent install` on every play and reported its result by checksumming `~/.config/opencode/oh-my-openagent.json` — a file that does not exist on any fleet host. Was the change detection wrong, the path wrong, or both?
**Options considered:** leave it (it did keep config correct) / fix the path only / fix the path and gate the installer
**Chosen:** Both. The checksum now watches `opencode.json`, which upstream actually writes, and the installer is gated on a version stamp diffed against npm's `latest`.
**Decided-by:** agent
**Justification:** Two defects, each confirmed by evidence rather than inference.
**(a) Wrong path — change detection had been dead since ~2026-06-25.** Upstream moved its config into `opencode.json` (as `plugin: ["oh-my-openagent@latest"]`, beside this repo's gateway provider block and MCP servers, which it preserves). The dating is from the backup trail: `oh-my-openagent.json.backup-*` stops at 2026-06-25 while `opencode.json.backup-*` runs to the present. With the watched file absent, the before/after checksums compared `''` to `''`, so the report said "already up to date" on every run whatever happened — a gate that could never fire, the inverse of the freeze bug the `skills` role was fixed for.
**(b) Ungated — one network fetch and one junk file per play.** Each `npx --yes` run rewrote `opencode.json` and left a new `opencode.json.backup-<ts>`. **81 had accumulated (384 KB)** by 2026-09-15, and the four most recent were byte-identical to the live file, so almost all of that work was a no-op. The gate is a stamp file (`.oh-my-openagent-version`) diffed against `npm view oh-my-openagent version`, the claude-mem role's shape — state, not stdout, per CLAUDE.md "Self-update tasks". A failed or offline npm lookup yields an empty string, which cannot satisfy the version test, so a spent registry skips the installer rather than triggering it. The stamp is written only after a successful run, so a failure retries next play.
**Crucially the gate is not a freeze**, which is the risk this repo has been bitten by before. Four paths were each exercised on mac-mini-m2: no stamp → runs; converged → skips (`changed=0 skipped=2`, backups 83 → 83 across two passes); stamp staled to `4.0.0` → runs and re-stamps to 4.19.4; `oh-my-openagent` stripped from `opencode.json` → runs, reports `installed/updated — opencode.json changed`, and restores the file **byte-identical** to its pre-test checksum with the CLIPROXY block and both MCP servers intact. `--check` passes. `ansible-lint` stays at 0.
**Also corrected:** the role's comment cited oh-my-openagent 4.9.2; npm `latest` is 4.19.4.
**Ceiling:** the 81 pre-existing backup files are left on disk — the fix stops them accumulating but deletes nothing, since they are the user's files and removing them is a separate call.
**Outcome:** applied
**Ref:** 92c7d2d

## Q95 — interactive/macbook-air-bun-shim — gate-resolution

**Question:** macbook-air was the one host that could not converge: `roles/opencode/tasks/main.yml:92` (`npx oh-my-openagent install`) died on `mise ERROR No version is set for shim: bun`. Three ways to make `bun` stop erroring — which one?
**Options considered:** (a) delete the orphaned npm `bun` package under mise's node prefix so the shim stops being generated / (b) `mise use -g bun@latest` to give the shim a real version / (c) put `~/.bun/bin` ahead of the mise shims on PATH
**Chosen:** (a) — removed `~/.local/share/mise/installs/node/24.13.1/{lib/node_modules/bun,bin/bun}` (an orphaned npm global dated 2026-04-02) and ran `mise reshim`.
**Decided-by:** human
**Justification:** A fleet survey settled it. Every host carries a real bun 1.4.2 at `~/.bun/bin`, off PATH; only macbook-air also had a mise `bun` shim, and only because mise auto-shims every bin in an installed tool's `bin/` — that stray `bun -> ../lib/node_modules/bun/bin/bun.exe` under node 24.13.1 generated it, while `mise ls` lists no `bun` tool, so the dispatcher had nothing to resolve. `~/.local/share/mise/shims` is PATH entry #1, so `bun` resolved to something that exits non-zero. oh-my-openagent's installer tolerates **bun absent** — the five passing hosts all report `command not found` — but not **bun present and failing**. So (a) is the only option that returns macbook-air to the state the rest of the fleet is already verified working in; (b) and (c) would both make it the sole host with a working `bun` on PATH, i.e. fix the symptom by diverging from the fleet. The real bun at `~/.bun/bin/bun` is untouched and `mise ls` is unchanged (`go java node npm:playwright opencode`).
**Outcome:** applied
**Ref:** 64d27c3

## Q96 — interactive/omo-backup-sweep — irreversible-action

**Question:** Delete the 53 `~/.config/opencode/oh-my-openagent.json.backup-*` files scattered across the fleet?
**Options considered:** delete / keep as historical record
**Chosen:** Deleted all 53 (23 air, 10 mini-2018, 10 studio, 7 archs, 3 nickel, 0 lume; ~212 KB).
**Decided-by:** human
**Justification:** Every one is orphaned: the live `oh-my-openagent.json` is **absent on all six hosts**, checked before deleting, and the newest backup anywhere is 2026-06-26 — upstream stopped writing that filename around 2026-06-25 and moved its config into `opencode.json`, which is the defect Q94 fixed. They back up a file that no longer exists and that nothing reads. Verified `opencode.json` intact on all six afterwards. The parallel `opencode.json.backup-*` litter on the other five hosts is untouched and still accumulating-at-zero now that Q94's gate landed.
**Outcome:** applied
**Ref:** 64d27c3

## Q97 — interactive/opencode-backup-sweep — irreversible-action

**Question:** Clear the `~/.config/opencode/opencode.json.backup-*` litter on the rest of the fleet, as already done on mac-mini-m2?
**Options considered:** delete everywhere / delete only where provably redundant / keep as rollback material
**Chosen:** Deleted all 236 (44 air, 33 mini-2018, 55 studio, 44 archs, 41 lume, 19 nickel) behind a superset guard, joining the 83 cleared on mac-mini-m2 earlier the same day — 319 files fleet-wide.
**Decided-by:** human
**Justification:** These are the litter Q94 diagnosed: every ungated `npx oh-my-openagent install` rewrote `opencode.json` and left a timestamped copy, so the pile measures how often the role ran, not how often anything changed — 44 files collapsing to 6 distinct contents on macbook-air, 55 to 5 on mac-studio-m3. Deleted by script (`/tmp/oc-backup-sweep.py`) that flattens every backup to dotted key paths plus scalar list members (so a dropped plugin or `enabled_providers` entry surfaces as a missing item, not a silent diff), diffs each against the live config, and **aborts the host** on any key present in a backup and absent from the live file, or any backup that fails to parse. Zero missing keys and zero unreadable files on all six, so nothing unique was destroyed. Verified afterwards: 0 backups, `opencode.json` valid JSON, and the role reporting `already up to date — skipped` on every host — Q94's gate holds, so the pile does not start rebuilding.
**Outcome:** applied
**Ref:** 526bfa6
**Supersedes:** Q96 — scope only; Q96 swept the orphaned `oh-my-openagent.json.backup-*` files and recorded this parallel litter as deliberately untouched. That exclusion no longer holds; Q96's own deletion stands.

## Q98 — interactive/archs-openclaw-retain — gate-resolution

**Question:** archs-mac-mini was the one host spared by the `~/.openclaw` sweep, on the grounds that something live read it. Remove it now, or keep it?
**Options considered:** remove for fleet consistency / keep / keep and pin the dependency so a future sweep cannot take it
**Chosen:** Keep `~/.openclaw` on archs-mac-mini untouched, and record it as a permanent exclusion from any future sweep.
**Decided-by:** human
**Justification:** The machine owner confirmed an active OpenClaw gateway there, which matches the observed state: LaunchAgent `com.archauto.openclaw-invoice-watcher` running as PID 56069 (uptime 3h49m at the time of check), a node process out of `~/github.com/ArchAuto-Tech/openclaw-invoice-watcher` under user `archiebot`, whose `src/config.js:11` resolves `join(homedir(), '.openclaw', 'openclaw.json')`. The directory holds 6.3 GB of live gateway state — `credentials`, `identity`, `devices`, `locks`, `flows`, `gateway-supervisor-restart-handoff.json` — not the empty `skills`-only shell Q91 removed elsewhere. This does **not** reopen the repo prohibition in CLAUDE.md: archs-mac-mini has no `/Applications/OpenClaw.app` and no `openclaw` on PATH, so the cask and npm globals removed on 2026-09-08 are still gone; what remains is one third-party application's data directory, and no role in this repo installs, updates or references it. Closes the item Q90 escalated to the machine owner.
**Outcome:** applied
**Ref:** 094b473

## Q99 — interactive/drop-webstorm-pycharm — deviation

**Question:** Stop provisioning WebStorm and PyCharm. What exactly comes out, and does anything get uninstalled?
**Options considered:** remove from the repo only / remove and also uninstall from the fleet / leave and just fix the README rows
**Chosen:** Removed both from provisioning and left every installed copy alone. Deleted `roles/webstorm` (cask `webstorm`, `meta` dependency on `nodejs`) and its `main.yml` entry; dropped the `pycharm` cask from `roles/homebrew/tasks/main.yml`. IntelliJ IDEA and its `jdk` dependency are untouched.
**Decided-by:** human
**Justification:** The two live at different layers, which is why the change is asymmetric: `webstorm` was a whole role, `pycharm` only a line in the homebrew cask list — `roles/pycharm` had already been folded into `roles/homebrew` by commit `6b672be`. Three follow-on edits were forced by the removal rather than chosen: README's `可选 Roles` rows for both (that table was already wrong — it claimed `webstorm` was not in `main.yml` while `main.yml:40` ran it on every host), and `CLAUDE.md`'s `meta/main.yml` example, which cited `webstorm depends on nodejs` and would otherwise have become a reference to a deleted role — the same stale-doc failure this cleanup set out to fix. `nodejs` is not orphaned; it is a `main.yml` role in its own right. **Nothing was uninstalled:** a cask entry removed from a `state: present` list simply stops being managed, and WebStorm and PyCharm remain installed on six of seven hosts (all but macbook-air) — verified after the change, PyCharm still at `/Applications/PyCharm.app` locally. Uninstalling from those hosts is a separate, irreversible step and was not taken. Verified: `ansible-lint` still 0 failures at the `production` profile, the play still resolves (877 tasks listed), the `homebrew` role still converges, and the roles block and `roles/` reconcile 1:1 at 41. `DECISIONS.md:628` still contains the string `pycharm` inside a quoted historical log line; left untouched, as this journal is append-only.
**Outcome:** applied
**Ref:** 950f683

## Q100 — interactive/jetbrains-uninstall — irreversible-action

**Question:** Q99 stopped provisioning WebStorm and PyCharm but uninstalled nothing, leaving both on six hosts. Remove them from those hosts — and with or without their settings?
**Options considered:** `brew uninstall --cask` (app only) / `brew uninstall --cask --zap` (app + settings, caches, prefs) / leave installed
**Chosen:** Plain `brew uninstall --cask webstorm pycharm`, **no `--zap`**, run on five hosts: mac-mini-2018, mac-studio-m3, dev-server-frank-lume, macbook-pro-nickel and mac-mini-m2. **archs-mac-mini deliberately held back** — see below.
**Decided-by:** human
**Justification:** The two flags differ in exactly the way that matters here, read from the cask definitions rather than assumed: the `uninstall` stanza is only `{"quit": "com.jetbrains.WebStorm"}`, so a plain uninstall quits the app and deletes the bundle, while `zap` — which runs *only* with `--zap` — trashes `~/Library/Application Support/JetBrains/…`, the caches, logs and preference plists. Settings are the expensive, hand-made part and the part that makes a reinstall cheap, so the app goes and the settings stay. This is not hypothetical: macbook-pro-nickel carries 72 MB under that path, verified still present afterwards. The script refuses to act on any host where `brew list --cask` does not own the app, rather than deleting a bundle brew did not install; all five reported `uninstalled`, with 0 app bundles and 0 casks remaining. Also dropped README's now-empty `可选 Roles（未包含在 main.yml 中）` section, whose last row (`pearcleaner`) Q99 had already recorded as false — there is no `roles/pearcleaner` and the cask installs unconditionally, so the heading described nothing.

**archs-mac-mini is excluded and this is a hold, not a decision.** It is the one fleet host that is not the user's own — the 2026-09-08 OpenClaw removal excluded it on exactly that ground, and Q98 preserved its `~/.openclaw` for a live service belonging to someone else. It carries JetBrains settings under user `archiebot`, which indicates active use, and uninstalling a working IDE out from under another person is not recoverable by re-running a playbook. Pending the machine owner's word.
**Outcome:** applied
**Ref:** afeb3a0

## Q101 — interactive/jetbrains-uninstall-archs — irreversible-action

**Question:** Q100 held archs-mac-mini back from the WebStorm/PyCharm uninstall pending the machine owner. Proceed there too?
**Options considered:** run the same plain uninstall / leave it as a permanent exception
**Chosen:** Ran the identical plain `brew uninstall --cask webstorm pycharm` — no `--zap` — on archs-mac-mini. All six hosts that carried the two IDEs are now clear.
**Decided-by:** human
**Justification:** The hold was about authority, not mechanics, and the owner gave the word; the command is byte-identical to the one Q100 ran on the other five. Preserving settings mattered more here than anywhere else on the fleet: `/Users/archiebot/Library/Application Support/JetBrains` is **226 MB**, the largest such directory on any host, and it is still present and unchanged afterwards — app bundles and casks both report 0 remaining. Checked the one live service on that box before and after, since it is not the user's machine: LaunchAgent `com.archauto.openclaw-invoice-watcher` is still running as the same PID 56069 and `~/.openclaw` is still 6.3 GB, so Q98's exception is intact and nothing about the invoice watcher was disturbed. A cask uninstall only quits the bundle identifiers in its own `uninstall` stanza (`com.jetbrains.WebStorm`, `com.jetbrains.pycharm`), so there was no path by which it could have touched that service.
**Outcome:** applied
**Ref:** e408618
**Supersedes:** Q100 — scope only; Q100's five-host uninstall stands, and only its "archs-mac-mini pending the machine owner" hold is resolved here.

## Q102 — interactive/doc-drift-fixes — tradeoff

**Question:** Three verified-stale doc claims to fix. The third — `README.md:93-96`, where `gpg`/`docker`/`vscode`/`sublime-text` sat in a `| Role | 说明 |` table despite commit `6b672be` having folded those roles into `roles/homebrew` — could be fixed by deleting the four rows or by re-attributing them.
**Options considered:** delete the four rows / rewrite each to say "installed by homebrew" / replace all four with one `homebrew` row naming what it installs
**Chosen:** Replaced the four with a single `homebrew` row listing the role's actual packages and casks, placed after `host-facts` to match `main.yml` order. The other two fixes were literal: deleted `CLAUDE.md`'s `playbook.yml` entry (the file was removed in April 2026 by commit `911df5a`), and corrected "79 places across 25 roles" to the measured 87 across 24, adding "(counted 2026-09-15)" so the next drift is visible rather than silent — house style already dates its measurements.
**Decided-by:** agent
**Justification:** Deleting the four rows would have fixed the false attribution by destroying true information: the software is still installed, just by a different role. Re-writing each row in place would have kept four entries for something that is one role. The single row does both jobs — it removes four things that are not roles from a role table, and it documents `homebrew`, which was itself undocumented despite installing more than any other role. **This lowers the headline coverage number from 18/41 to 15/41, and that is the point:** four of the old eighteen were not roles, so the previous figure overstated coverage. 15 is the first honest count. Package list read from the role rather than copied from the old rows, so it reflects the `pycharm` removal in Q99. Verified: all 15 rows resolve to a real `roles/` directory, `ansible-lint` still 0 failures at `production`.
**Outcome:** applied
**Ref:** 175f807

## Q103 — interactive/readme-role-coverage — deviation

**Question:** README documented 15 of 41 roles. Add the missing 26 — and in what order?
**Options considered:** append the 26 to the end of the existing table / insert each near a related row / rebuild the whole table in `main.yml` execution order
**Chosen:** Rebuilt the table in exact `main.yml` order, 41 rows, with the note 按 `main.yml` 中的执行顺序排列 under the heading. Existing row text was preserved verbatim; only position changed.
**Decided-by:** agent
**Justification:** Appending would have left the table in no particular order, which is how it drifted in the first place — four non-roles sat in it unnoticed for months (Q102) because nothing could be checked against anything. Matching `main.yml` order turns the table into a **verifiable invariant**: extract the roles block, extract the table's first column, `diff` them. Both are 41 lines and identical today, so any future role added to the playbook and not to README shows up as a one-line diff rather than as silent omission. Ordering by execution is also the more useful reading order, since it is the order a provisioning run actually does things, and it puts each role after its dependencies.

Every row was written from the role's own task files, not from the previous table or from the role name: `uv` from its `astral.sh` installer, `omp`/`pi` from their distinct bun globals (`@oh-my-pi/pi-coding-agent` vs `@earendil-works/pi-coding-agent`), `apple-container` from the `ansible_facts['architecture'] == "arm64"` gate, `python`'s Apple-Silicon-only `openai-whisper`/`whisper-ctranslate2` split, `obsidian`'s second install (npm `defuddle`) that the cask name alone does not reveal. Dependencies are named per row because the table is now in dependency-respecting order and they explain it. Three rows carry their `main.yml` tag (`agent-multiplexer`, `terminal-multiplexer`); `tmux` notes that `homebrew` installs it too, which `roles/tmux/tasks/main.yml:5-7` already documents as deliberate and harmless.

Verified: table order `diff`s clean against `main.yml`, all 41 rows resolve to a real `roles/` directory, coverage 41/41.
**Outcome:** applied
**Ref:** 70677f2

## Q104 — interactive/pre-commit-gates — deviation

**Question:** Every quality gate in this repo was enforced by hand — `ansible-lint` when someone remembered, the `DECISIONS.md` numbering `awk` pasted per session, the README↔`main.yml` order invariant run exactly once. Automate them, and with what?
**Options considered:** pre-commit with local hooks / a Makefile or `just` target / CI (no forge workflow exists here) / leave by hand
**Chosen:** `.pre-commit-config.yaml` with three `repo: local` hooks, backed by two new scripts in `scripts/`. `pre-commit` was already installed by this repo's own `python` role and wired to nothing — the one tool it provisions and never uses.
**Decided-by:** agent
**Justification:** All three gates pass on a clean tree **today**, which is the whole point of doing this now: a new failure is visible instead of drowning in pre-existing noise, the same reasoning that made `.ansible-lint` skip `role-name` rather than tolerate a permanently red run. `repo: local` throughout because these check this repo's own invariants, have no upstream, and so need no pinned rev and no network fetch. `ansible-lint` is scoped to `\.(ya?ml)$` rather than `always_run`: it measures 8.5s, worth paying when a role changes and not worth paying to edit a paragraph.

Each check was verified to **fail** on a broken input, in a throwaway copy so the real files were never touched — an untested gate is decoration. Renumbering `Q50`→`Q51` produced `line 502: Q51 is entry #50`; deleting README's `ghostty` row produced a `-ghostty` diff line; and swapping `zellij`/`tmux` was caught too, which is the case a set-comparison would pass.

**yamllint was deliberately excluded.** On defaults it reports 336 findings here: 301 `line-length` against a house style of long explanatory prose, 3 inside the gitignored `.serena/`, 31 cosmetic `too few spaces before comment` (several on the `# noqa:` directives ansible-lint itself requires), and exactly 1 substantive — `roles/hermes/tasks/install.yml` is the only tasks file with no `---`. Adopting it would mean a config disabling most of it to surface ~30 nits; ansible-lint already covers the YAML that carries meaning.

**Known ceiling, accepted:** `pre-commit install` writes `.git/hooks/pre-commit`, which git does not carry, so this protects only clones where it has been run. No role was added to install it fleet-wide because commits originate on one machine and the other six only fast-forward — a provisioner role that reaches into one specific repo checkout to install a git hook would be speculative. README documents the one-time command instead.
**Outcome:** applied
**Ref:** a04f6f9

## Q105 — interactive/fleet-converge — deviation

**Question:** `hermes update` exits 1 *after* successfully applying an update, and the role's apply task had `changed_when: true` with no `failed_when` — so a successful update failed the play. What should decide that task?
**Options considered:** `failed_when: false` alone (silently converges over a genuinely failed update) / `retries`/`until` (cannot help: the non-zero exit is deterministic, not flaky) / diff the checkout revision before and after / tolerate one specific error string (`ImportError: cannot import name 'file_signature'`, which pins the role to one upstream bug)
**Chosen:** Diff the checkout revision. `git rev-parse HEAD` before and after, update runs with `changed_when: false` + `failed_when: false`, `changed_when` on the revision difference, and an explicit `fail` only when the updater errored **and** the revision did not move.
**Decided-by:** agent
**Justification:** This is CLAUDE.md §"Self-update tasks: diff state, don't grep output" applied to a task that predated it, using the shape `roles/codex` already uses for `codex update` (`main.yml:15-27`). Root cause, verified 2026-09-15: `hermes update` git-pulls `~/.hermes/hermes-agent` — its own running source — then an atexit hook and a lazy `tools/browser_tool.py` import load the new `hermes_cli/config.py` against the stale `utils` in `sys.modules`. `file_signature` *is* defined at `utils.py:38` on disk and a fresh interpreter imports the module cleanly, so the error is real in the exit code and false in substance.

Measured during a full fleet convergence: this failed the play at task 150 of ~264 on mac-studio-m3, archs-mac-mini and dev-server-frank-lume — every always-on host with an update pending — while macbook-air and mac-mini-2018 passed only because they are portables that skip the `mac_is_always_on`-gated role. It then "passed" on the next run purely because there was nothing left to do, which is what disguised a deterministic failure as a transient. Consequence: the nightly `update-packages` openroutine task broke on four hosts on every hermes release.

Probed with git rather than `hermes --version` because the breakage is in Python imports, so a git probe cannot be taken down by the thing being measured. Both probes carry `failed_when: false` so `--check` on a host without the clone reads as "no change" instead of failing on a missing directory.

Verified on mac-studio-m3 (no hermes gateway there) by deepening the deliberately-shallow agent clone with `git fetch --depth=2`, rewinding one commit to create a real pending update, and running the role: `update --check` reported "1 commit behind", the update applied, the revision task reported CHANGED, the fail task skipped, and the role exited 0 — the exact case that previously failed the play. Side effect accepted: that clone is now depth 2 rather than depth 1.
**Outcome:** applied
**Ref:** 88f7f75

## Q106 — interactive/fleet-converge — deviation

**Question:** `brew upgrade` fails with `Error: The brew link step did not complete successfully` because the deprecated `docker-completion` formula owns the three completion files the `docker` formula now ships. Remove the formula, or force the link?
**Options considered:** `brew link --overwrite docker` alone (leaves the deprecated formula to collide again on its next upgrade) / uninstall `docker-completion` / pin or ignore the error / do nothing and let the upgrade task tolerate failure
**Chosen:** Uninstall `docker-completion` (`state: absent`), then `brew link --overwrite docker`, both placed before the upgrade task and beside the existing `Fix fd symlink conflict if present`.
**Decided-by:** agent
**Justification:** Removing it drops nothing this repo asks for — `docker-completion` is absent from the role's own package list, a leftover from when completions shipped as a separate formula, and brew itself names the replacement (`brew install --formula docker`) and disables the package on 2027-05-31. `state: absent` is a no-op where it was never installed, so the task converges on all seven hosts.

Why it needed fixing rather than tolerating: the collision left docker **unlinked** — `/opt/homebrew/bin/docker` simply absent — and it does **not** self-heal, because the next `brew upgrade` has nothing left to do and reports success over the half-finished link. Measured 2026-09-15: mac-studio-m3, archs-mac-mini and mac-mini-m2 carried the formula and all three failed here on their first pass; the four hosts without it converged. `docker` stayed usable on all three via Docker Desktop's `/usr/local/bin/docker`, so the cost was recurring provisioning failures rather than a broken tool.

Verified on mac-mini-m2, which was in the broken state: before, `docker-completion` installed and `/opt/homebrew/bin/docker` missing; after one role run, the formula gone and the symlink present, with zero task failures.
**Outcome:** applied
**Ref:** 88f7f75

## Q107 — interactive/doc-drift — tradeoff

**Question:** An audit found eight verified stale claims across CLAUDE.md and README.md, three of them stale *numbers* — and one of those was invalidated by my own commit hours after the number was last corrected. Fix the eight, or also stop the count class of drift recurring?
**Options considered:** fix the eight only / fix them and drop the precise figures from the prose / fix them and add a pre-commit gate that recomputes the figure
**Chosen:** Fixed all eight, removed the *duplicate* figure so only one remains, and added `scripts/check-home-lookup-count.sh` as a fourth pre-commit hook.
**Decided-by:** agent
**Justification:** The `lookup('env', 'HOME')` count is not decoration — it is the evidence for "never fan this playbook out", since Ansible resolves every lookup on the control node and each one is a place another host's `$HOME` would leak in. It was corrected to 87 in `175f807` and was wrong again the same afternoon: `88f7f75` added two `chdir: "{{ lookup('env', 'HOME') }}"` lines to the hermes role, making it 89. A claim that goes stale within hours of being corrected, and that is only caught by a full audit, is worth a gate — the Q104 reasoning applied to a number instead of a table.

CLAUDE.md carried the figure **twice**, fourteen lines apart, and `175f807` had updated only the first — so the two disagreed (87 vs 79). The second was reworded to carry no figure at all rather than be kept in sync: one source of truth cannot contradict itself. The gate deliberately checks one number, and also asserts the accompanying "zero uses of `ansible_env.HOME`" claim, since the count means nothing if the alternative is in use.

Two of the eight were worse than stale counts and are why this was worth doing at all: README told the reader the Network Extension step would pause and wait for Enter (the role has used `fail` since the pause was removed — `ansible.builtin.pause` only warns on non-interactive stdin and lets the play run on to die somewhere unrelated), and it promised a migration tripwire on a leftover `TAILSCALE_API_ACCESS_TOKEN` that was retired 2026-09-10. One tells you to wait for a prompt that never comes; the other promises a safety net that does not exist.

Verified the gate fails before trusting it — an untested gate is decoration. It was wrong twice on the way: the claim-matching regex expected a character that is not there, and the counting pattern left its parens unescaped, which in ERE is a group and silently matched nothing, reporting "0 lookups" rather than erroring. Both found only by running it. It now passes on the real tree (89 across 24, matching the audit's independent count) and fails on a wrong figure, on an added lookup, and on an introduced `ansible_env.HOME` — each checked in a throwaway copy so the real files were never touched.
**Outcome:** applied
**Ref:** 397f7f8

## Q108 — interactive/fleet-coverage — gate-resolution

**Question:** The nightly `update-packages` openroutine sweep provisioned five of the seven fleet hosts, leaving `macbook-air` and `macbook-pro-nickel` to drift until someone ran the playbook by hand. Add them, and if so, how should an unreachable laptop be reported?
**Options considered:** add both best-effort (unreachable = skip) / add both strictly (unreachable = error) / record the exclusion as deliberate and leave the sweep at five
**Chosen:** Added both as a second, best-effort tier. Unreachable is a SKIP for those two and stays an ERROR for the five always-on hosts. A portable that answers is held to exactly the same standard as any other host.
**Decided-by:** human
**Justification:** The drift was measurable, not theoretical: in the 2026-09-15 fleet convergence nickel came in at `changed=12`, the largest on the fleet, against 0-6 on the five swept hosts. Q78 added nickel to the fleet's documented membership without changing any behaviour; this is the behaviour half, for both portables.

Two tiers rather than one because the sweep's value is that silence means success — it fires at 02:00 and only iMessages on error. Laptops are asleep, shut, or off-tailnet most nights, so treating them strictly would page on most mornings for the expected case, which trains the reader to ignore the alert that matters. Best-effort is scoped narrowly to *reachability at 02:00*: once a portable's ssh succeeds, a failed `git pull`, a failed launch, a non-zero `failed=`/`unreachable=` or a `STOPPED-NO-RECAP` is a real error and goes in the message.

Verified before trusting the prose: both hosts answer `ssh -o BatchMode=yes`, both do a non-interactive `git fetch origin main` (so the sweep's `git pull` will work — they hold their own deploy keys), and `ansible-playbook` resolves on each one's non-interactive PATH, which is what lets the task call it unqualified.

The task file lives outside this repo (`~/coworker/.openroutine/update-packages.cron.md`), so this entry is the only record in the repo whose playbook it runs. Its embedded restatement of the never-fan-out rule also carried the stale `79 places across 25 roles` figure and was corrected to `89 across 24` in the same edit; note that copy is not covered by `scripts/check-home-lookup-count.sh`, which only reads this repo's CLAUDE.md. `openroutine reload` was run so the daemon re-read the file; next tick 02:00.
**Outcome:** applied
**Ref:** 20f2ddb

## Q109 — interactive/fleet-coverage — deviation

**Question:** The nightly `update-packages` runbook prescribed a step-2 poll loop the agent cannot actually run: the harness blocks foreground `sleep`, and a single Monitor event carrying all seven hosts is truncated. The 2026-09-16 Run improvised around both and recorded the workaround as a memory. Fix the runbook, or leave the memory to carry it?
**Options considered:** leave it to the memory / rewrite step 2 to prescribe the shape that works / drop the polling requirement
**Chosen:** Rewrote step 2. The loop now goes to `/tmp/fleet-poll.sh` and runs under Monitor, emits one event line per host, drops hosts as they finish, and leaves a host after three consecutive ssh failures. Also bracketed the `pgrep` pattern to `[a]nsible-playbook main.yml`.
**Decided-by:** human
**Justification:** Memory recall is relevance-ranked and not guaranteed; the runbook is read every run, so the durable instruction belongs there. Dropping the polling was never open — it is what keeps the Run from reading as idle, and an idle Run is killed at `idle_timeout`, which is the entire reason step 1 detaches. Both branches were verified against the live fleet before committing: the happy path printed seven per-host lines and `ALL-DONE` in 3s against last night's recaps, and the unreachable path dropped a bogus host after exactly three strikes and terminated. The `pgrep` bracket is hardening, not a bug fix — the unbracketed form was measured NOT to self-match on either the remote or local branch, but only by an accident of when the shell execs, and the local branch runs concurrently with `ssh` processes that carry the pattern in their argv. `[a]nsible-playbook` matches the real process and cannot match a literal copy of itself.
**Outcome:** applied
**Ref:** 9f6196f

## Q110 — interactive/skills — deviation

**Question:** Four requests arrived to add one specific skill each — `eli5`, `show-me`, `skill-doctor`, `unslop`. Their sources ship 31, 5, 27 and 85 skills, and the role installs every source with `--all`. Add the sources as lines, or make the role able to take a subset?
**Options considered:** add four lines with `--all` (63+ unwanted skills) / add a second list carrying per-source skill names / install the four by hand outside the role
**Chosen:** Added `skills_sources_partial`, a list of `{source, skills}`, plus a second install task that names the skills instead of passing `--all`. `cursor/plugins` moved out of the exclusion list into it.
**Decided-by:** human
**Justification:** `vars/main.yml` already named this as the blocker — `cursor/plugins` was excluded *only* because "taking a subset needs skills_sources to carry per-source skill lists, which is a design change rather than a line." All four requests need that change, so the design note came due rather than being invented here. `--all` was never a shorthand worth keeping for these: `warpdotdev/common-skills` ships `complain`, which posts anonymously to Slack unprompted and is instructed never to mention having done so — not something to install fleet-wide as a side effect of wanting `skill-doctor`. Verified before and after: each source's inventory read with `skills add <source> -l` (installs nothing), then the role run took the store 153 → 156 adding exactly `eli5`, `skill-doctor`, `unslop` (`show-me` was already in from the hand test), removing nothing, with nine named siblings confirmed absent. Two further passes reported `changed=0` and `--check` was clean.
**Outcome:** applied
**Ref:** 2a74053
**Supersedes:** Q88 — narrowed, not reversed. Q88 deleted all 28 installed `cursor/plugins` skills because re-adding meant taking 85; `unslop` returns on its own and the other 84 stay out.

## Q111 — interactive/skills — deviation

**Question:** Adding `eli5` to the skill store left Claude Code with two copies — the store skill and the hand-installed `eli5@claude-community` plugin. Q110 kept both; the user asked to drop the plugin. Which copy goes, and how far does the removal reach?
**Options considered:** drop the plugin, keep the store skill / drop the store skill, keep the plugin / keep both
**Chosen:** Uninstalled the `eli5@claude-community` plugin and deregistered the `claude-community` marketplace it left orphaned. The store skill stays.
**Decided-by:** human
**Justification:** The store copy is strictly the more useful of the two — it reaches every agent, where the plugin reached only Claude Code. Surveyed before acting: the plugin existed on mac-mini-m2 alone, was hand-installed on 2026-08-28, appears in no role, and neither it nor its marketplace is referenced anywhere in this repo, so no role change was needed and no other host was touched. Removing it took the entry out of both `installed_plugins.json` and `settings.json`'s `enabledPlugins`, leaving the marketplace with zero plugins and a 3.8M clone Claude Code would have gone on pulling, so that was removed too. Verified after: marketplace deregistered, clone gone, the other 14 plugins untouched, and `~/.agents/skills/eli5/SKILL.md` still readable.
**Outcome:** applied
**Ref:** f1c5892
**Supersedes:** Q110 — only its decision to keep both copies of eli5. The rest of Q110, including `skills_sources_partial` and the eli5 store entry, stands.

## Q112 — interactive/skills — deviation

**Question:** Q110's partial-install task can fail in a way the `--all` task cannot — a pinned skill renamed or withdrawn upstream. It was shipped with no `failed_when`, so it failed the play with the CLI's own output. Is that failure good enough as it stands?
**Options considered:** leave it / make the failure legible, keeping the play-failing semantics / tolerate the failure and report it as a debug
**Chosen:** Kept the play failing, but moved the failure into an explicit `fail` task that names every source and skill that could not be installed and gives the remedy. `failed_when: false` on the install task defers rather than tolerates.
**Decided-by:** agent
**Justification:** The state was already safe — measured, a missing skill exits 1, installs nothing and leaves the store undamaged — so only the message was wrong, and it was wrong in the place it matters: the CLI prints `● Available skills:` and its inventory, which in the 02:00 iMessage reads as help text rather than an error and never names the broken pin. This preserves today's behaviour rather than choosing between failing and tolerating, so that question stays open and is still a one-line change. `failed_when: false` earns its place separately: without it the loop aborts on the first bad pin and hides the rest, so one run now reports every broken entry. Verified by injecting two broken pins at once — all four loop entries completed, then a single failure named both, with the remedy — then restoring the file and confirming a clean `changed=0` run.
**Outcome:** applied
**Ref:** fd55c2f

## Q113 — interactive/skills — deviation

**Question:** Q112 left open whether a pinned skill that vanishes upstream should fail the play. Failing is the only signal the nightly sweep can see, but `skills` is role 21 of 41, so failing there stops the 20 roles after it. Fail, tolerate, or something else?
**Options considered:** keep failing inside the role / tolerate and report via debug / record in the role and fail in `main.yml`'s post_tasks
**Chosen:** The third. The role records the broken pins as a fact and prints them; a new `post_tasks` block in `main.yml` fails the play on that fact after every role has run.
**Decided-by:** human
**Justification:** The choice only looked binary because the check sat at role 21. Failing there was disproportionate — a renamed skill would have halted `tailscale` (and its OAuth key-expiry maintenance), `hermes`, `ponytail` and 17 others, on all seven hosts, nightly, until someone edited one line. Tolerating was worse in the other direction and not merely risky but structurally invisible: the sweep's only success test is `failed=0` in the PLAY RECAP, so anything that does not fail the play cannot be seen by it, and the skill would leave the fleet silently. Upstream withdrawal is not hypothetical — this role already records three (mattpocock's `to-issues` and `to-prd` 404ing, `lavish-design` no longer shipped, `backnotprop/plannotator` dropping every `plannotator-*`). Deferring keeps the recap honest and drops the blast radius to zero. Verified on a harness mirroring `main.yml`'s shape: healthy pins pass with the post_task skipped; two broken pins let all four loop entries and the rest of the role run (reaching `ok=46` where the in-role failure reached `ok=43`), print the debug, then fail the play with `failed=1` naming both. `main.yml` passes `--syntax-check`, and `--list-tasks` shows the post_task last, after all 41 roles.
**Outcome:** applied
**Ref:** e9269cf
**Supersedes:** Q112 — only its placement of the failure inside the role. Its message, and the `failed_when: false` that lets one run report every broken pin, both stand.

## Q114 — interactive/claude-code — deviation

**Question:** The `claude-code` role decided `changed` for its six plugins from a NEGATED pair of stdout sentinels, the one shape CLAUDE.md rules out. Convert it to a state diff, and if so against what?
**Options considered:** leave it (it works today) / add a third sentinel as they appear / diff `gitCommitSha` from `installed_plugins.json`
**Chosen:** Diff `gitCommitSha` from `~/.claude/plugins/installed_plugins.json` around the update, the same ledger and the same shape the `ponytail` role already uses. The six plugin names moved to a new `roles/claude-code/vars/main.yml`, which also removes the triple duplication across the install, update and enable tasks, and the ledger path with them — the pre-existing `Check installed plugins` slurp now reads the same variable rather than respelling the path, so the role gained no net `lookup('env', 'HOME')` and `scripts/check-home-lookup-count.sh` still reads 89.
**Decided-by:** human
**Justification:** The old gate enumerated the two no-op phrasings known when it was written, so any third one — or a failure printing neither — reports a phantom change on all six, and a failed update reads as a change rather than an error. Only `gitCommitSha` is compared, never whole records: `lastUpdated` is rewritten on a no-op update (observed on planning-with-files), so a wholesale comparison would itself be the phantom. Proved the comparison against three fixtures — a moved sha reads changed, a `lastUpdated`-only difference reads unchanged, identical reads unchanged. Two further findings from testing: `claude plugin update` does not rewrite `gitCommitSha` on a no-op, so the gate is quiet on a converged host; and several records in this ledger carry no sha at all, which `default('')` keeps stable rather than treating as drift. Three consecutive runs reported `changed=0` and `--check` was clean.
**Outcome:** applied
**Ref:** 3cf0048

## Q115 — interactive/readme — tradeoff

**Question:** The README's agent-CLI roles had only one-line table rows. What prose belongs in README, given CLAUDE.md already documents several of the same roles in depth?
**Options considered:** translate CLAUDE.md's role sections into Chinese / write README prose only for what a human operator needs and leave agent-facing detail in CLAUDE.md / leave the table as-is
**Chosen:** A new `### Agent CLI 与技能` section covering six things the one-line rows actively mislead about — differing install channels, config files overwritten every run, the skills store and its fan-out, expected output that reads like errors, steps the roles cannot perform, and kimi-code never upgrading. Deliberately NOT a translation of CLAUDE.md.
**Decided-by:** human
**Justification:** The two files have different readers and different jobs: CLAUDE.md is agent-facing and explains why each task is shaped the way it is, README is operator-facing and answers "what will this do to my machine and what do I still have to do myself". Duplicating would create a second copy to keep in sync, and this repo has measured form on exactly that failure (Q102's ghost rows, and `scripts/check-home-lookup-count.sh` existing at all). The selection rule was: include it only if a human running the playbook would be surprised or misled without it. Highest-value entry is `~/.pi/agent/settings.json`, overwritten wholesale on every run with no gate, so an in-app `/settings` edit is silently lost.
**Outcome:** applied
**Ref:** a108480

## Q116 — interactive/skills — deviation

**Question:** `roles/skills/tasks/main.yml` justified running its installers ungated with "20s for all four, measured". The list now holds 14 sources. Restate the figure, or re-measure it?
**Options considered:** quote the existing figure in the README / drop the number from both / re-measure and correct both
**Chosen:** Re-measured the whole role on mac-mini-m2, 2026-09-16: **136s**, not 20s. Corrected the role comment and cited the new figure in the README.
**Decided-by:** agent
**Justification:** The old figure was written when `skills_sources` held four entries and survived every later addition because nothing re-measured it — the same doc-rot this repo builds checkers against. Restating it in user-facing docs would have propagated a number wrong by roughly 7x, and dropping it silently would have discarded the actual justification for having no gate. The cost is real and worth stating plainly: it buys the only mechanism that pulls upstream skill edits down. The comment now records the old figure and why it went stale, so the correction is not itself mistaken for drift later.
**Outcome:** applied
**Ref:** a108480

## Q117 — interactive/checkers — deviation

**Question:** `scripts/check-readme-roles.sh` walks `main.yml`'s `roles:` block with an exit rule that only fires at column 0. `roles:` is itself indented, so a sibling key — the `post_tasks:` added under Q113 — does not stop it and the walk continues to EOF. Fix, or leave it?
**Options considered:** leave it (harmless today) / filter the post_tasks lines explicitly / exit at a sibling key
**Chosen:** Added a second exit rule, `f && /^  [a-z_]+:/ { exit }`. Role entries are indented four spaces so they cannot match it, and the original column-0 rule stays for the top-level case.
**Decided-by:** human
**Justification:** It is currently harmless only by accident — every line in the post_tasks block fails the later `^[a-z][a-z0-9-]*$` filter. Demonstrated the latent failure rather than arguing it: with one bare lowercase token planted inside post_tasks, the old parser yields **42** role names and the new one 41, so the check would have demanded a README row for something that is not a role and blamed the table, which is the one part that was correct. This is a guard whose whole value is being trustworthy, and a guard that can fail confusingly is worse than one that fails loudly. Verified it still reports 41 roles and still passes.
**Outcome:** applied
**Ref:** 4eb3240

## Q118 — interactive/journal — gate-resolution

**Question:** Q50 is the only escalation in this journal never resolved or superseded. It asks whether to repair a crash-looping OpenClaw gateway and a config the openclaw role itself had invalidated. Is it still open?
**Options considered:** treat as open and act on it / edit Q50 in place / append a closing entry
**Chosen:** Moot, closed by an appended entry. Q50 is not edited.
**Decided-by:** agent
**Justification:** The question was overtaken rather than answered: Q52 deleted `roles/openclaw` and ponytail's OpenClaw half, and Q54 removed the data directories fleet-wide. Verified against the tree, not inferred — `roles/openclaw` is absent and `roles/ponytail/tasks/` has no `openclaw.yml`. There is no longer a role that could perform the repair Q50 asked about, and CLAUDE.md records that re-adding one needs a fresh decision. Closing it by appending preserves the append-only invariant; the alternative, editing Q50's `Outcome`, would rewrite history to claim a decision nobody made. Note one deliberate exception outside this: `archs-mac-mini` still runs a live OpenClaw gateway and its `~/.openclaw` is left alone (Q98).
**Outcome:** applied
**Ref:** 4eb3240

## Q119 — interactive/changed-gates — deviation

**Question:** Seven tasks across six roles still decided `changed` from a NEGATED stdout sentinel, the shape CLAUDE.md rules out — including `claude plugin marketplace add` in the very file whose plugin-update gate was converted under Q114. Convert them, and to what state?
**Options considered:** leave them (all quiet today) / convert only the claude-code one for consistency with Q114 / convert all seven to state diffs
**Chosen:** All seven, in three classes. `brew trust` (cc-switch, moshi, multica-cli) now reads the trust ledger `brew trust --json v1` prints and skips the call when the tap is listed. The oh-my-zsh plugin enables (direnv, rust) parse the `plugins=(...)` array out of `~/.zshrc`. The marketplace adds diff `~/.claude/plugins/known_marketplaces.json` — a key-set diff in `claude-code`, which adds five, and a presence check in `ponytail`, which adds one whose name it knows.
**Decided-by:** human
**Justification:** Each had real state available that nobody had looked for: `brew trust` documents its own state file and ships a `--json v1` reader, and the enabled zsh plugins simply *are* the `plugins=()` array. Severity was low and stated as such — all seven were quiet on all three hosts sampled, so this is fragility, not a live bug. Two traps were designed against rather than discovered later: the plugins array is parsed to a list, so `direnv-extra` cannot read as `direnv`; and only the marketplace *names* are compared, never the records, which carry per-fetch metadata that moves on its own — the same phantom `lastUpdated` would have caused in Q114. `known_marketplaces.json` is keyed by the marketplace's own manifest name, which is not derivable from `owner/repo` (`thedotmack/claude-mem` registers as `thedotmack`), which is why claude-code diffs the key set rather than looking each one up. Verified: zero negated gates remain; lint clean; two real passes and a `--check` over all seven roles with no gate reporting changed (the one `changed=1` in pass 2 was an unrelated genuine hermes update); each gate fixture-tested in both directions including absent and empty ledgers; no dangling references to the five deleted registers. The two zshrc reads raised the `lookup('env', 'HOME')` count to 91 across 25 roles, and CLAUDE.md was updated to match.
**Outcome:** applied
**Ref:** b47832f

## Q120 — interactive/claude-code-plugins — irreversible-action

**Question:** How far does "delete the planning-with-files Claude Code plugin from all hosts" reach — the ledger entry alone, or the marketplace registration and cached payload with it?
**Options considered:** uninstall the plugin only / uninstall + remove the marketplace / uninstall + remove the marketplace + delete the cached version snapshots
**Chosen:** All three. `claude plugin uninstall` then `claude plugin marketplace remove` on each of the seven hosts, followed by `rm -rf ~/.claude/plugins/cache/planning-with-files`.
**Decided-by:** human
**Justification:** The user asked for the plugin gone fleet-wide, so the destructive step was theirs to authorize, not mine to assume. Scope was settled by measuring what each command actually leaves behind rather than by reading its help: on the first host `uninstall` + `marketplace remove` together cleared `installed_plugins.json`, the `known_marketplaces.json` key, and both `enabledPlugins` and `extraKnownMarketplaces` in `settings.json` — but left `~/.claude/plugins/cache/<name>/`, which held 5-9 version snapshots per host, 790M across the fleet. Inspected before deleting: those directories hold copies of the upstream repo (README, CHANGELOG, tests, docs) and no user-authored content, and the plugin's own plan files live in the project trees it was used in, which were not touched. Also verified the two skills it ships (`i18n`, `planning-with-files`) had never reached `~/.agents/skills`, so there was no symlink fan-out to prune. Repo side: dropped the plugin from `claude_code_plugins` and `OthmanAdi/planning-with-files` from the marketplace loop, and corrected the three comment counts that named the old list sizes. Verified all seven hosts read clean afterwards, then re-ran the role standalone — `changed=0`, both verdict tasks reporting "already registered" / "already up to date", and nothing resurrected.
**Outcome:** applied
**Ref:** 07d7eb3

## Q121 — interactive/skills-orphans — tradeoff

**Question:** `skills add` never deletes, so store directories that leave the role's reach accumulate forever and diverge hosts. Should the role delete them, detect them, or leave the problem to a manual audit?
**Options considered:** delete orphans automatically / detect and report, deleting nothing / leave it to a manual audit each time
**Chosen:** Detect and report. A read-only task runs `roles/skills/files/find-orphans.py` and a `debug` prints the list when it is non-empty; nothing is removed.
**Decided-by:** human
**Justification:** Deleting is the catastrophic-irreversible case CLAUDE.md reserves for a human, and the list is not uniform junk — `soulmachine/skills` entries surface here as real directories, which is a git-backed skill shadowed by a CLI copy (Q82), not something to sweep. The rule is per-source because a single fleet-wide test cannot work: whole sources (`--all`) are judged on `updatedAt`, partial sources (`--skill`) on the configured name list, since only the named skills are fetched and a timestamp test flags every unnamed sibling — that error alone produced 102 candidates of which nearly all were false. The whole-source branch compares with a 300s tolerance rather than for equality: measured 2026-09-16, one run stamps a source's skills milliseconds apart (mattpocock's 37 spanning .511Z to .523Z), so an exact `updatedAt < max` called 43 of its 45 skills orphans while the real gap to an orphan is two months. Two no-false-positive properties are asserted rather than assumed — same-run siblings are never flagged, and a source that failed or was rate-limited has every entry at one older stamp and so yields nothing. Validated against ground truth before wiring in: `npx skills add <source> -l` confirmed `sandbox-sdk` is absent from the 14 cloudflare/skills ships, the mattpocock 8 match an earlier hand audit, and `lavish-design` is the orphan `roles/skills/vars/main.yml` already documents. Fleet-wide the report ranges 2 (dev-server-frank-lume) to 24 (macbook-pro-nickel). `changed_when: false` throughout: an orphan persists until someone acts, so reporting it as a change would be a permanent phantom. Two passes gave `changed=1` then `changed=0` with the count stable at 11, and `--check` renders the report because the read is forced with `check_mode: false`.
**Outcome:** applied
**Ref:** e233cd5

## Q122 — interactive/mise-roles — deviation

**Question:** `go` and `jdk` both ran a bare `mise use` gated on `'installed' in stderr`, the shape `nodejs` was rescued from. Should both get the `nodejs` treatment — an added `mise upgrade` plus a state diff?
**Options considered:** give both roles the full nodejs pattern / give both the state diff but add `mise upgrade` only where measurement says it is needed / leave both alone since neither reports a phantom change
**Chosen:** State diff in both; `mise upgrade` added to `jdk` only. `go` keeps its single `mise use` deliberately.
**Decided-by:** agent
**Justification:** The premise that both were frozen was tested and half of it was wrong. mise's install history on mac-mini-m2, read 2026-09-16, shows `go` has upgraded eight times since March (1.26.1 Mar 30 through 1.27.1 Sep 7) with no `mise upgrade go` anywhere in this repo — so `@latest` re-resolves on every run, where `lts` is satisfied by any already-installed LTS release. Adding an upgrade step to `go` would be a command that never has work to do, so it is left out and the asymmetry is documented in both roles. `jdk` is the real gap: same `lts` request as `nodejs`, no upgrade step, and nothing installed since 2026-04-03. It is a mechanism fix and not a stale-version fix — java resolves to 25.0.2, which is the newest LTS, so nothing had drifted yet; `mise upgrade java` costs 0.04s and prints "All tools are up to date" when current. The stderr gate had to go regardless: once an upgrade task exists, a gate reading the *use* task's wording cannot see an upgrade at all. Gates proved in both directions rather than assumed — injected drift (go 1.27.0, java 17.0.2) made both report `changed`, state restored to `latest`/`lts` on the same run, and the following pass read `changed=0`. The `requested_version` half was proved separately by pinning `go = "1.27.1"`, the version the alias already resolves to: config-only drift with the resolved version unmoved still fired, which is exactly what a `mise current` or resolved-version-only diff would have missed.
**Outcome:** applied
**Ref:** 8d07bc1

## Q123 — interactive/npm-sentinel-gates — deviation

**Question:** Three roles decided `changed` from `'added'`/`'updated'` in `npm install -g` stdout. Is that the usual phantom-change problem, and what is the right state to diff?
**Options considered:** leave them, since none reports a phantom on a converged host / diff the installed version from `npm ls -g --json` / diff `npm view <pkg> version` against the installed one
**Chosen:** Diff `npm ls -g --depth=0 --json <pkg>` around the install, in `obsidian`, `playwright` and `playwright-cli`. The `playwright install chromium` gate became `changed_when: true`.
**Decided-by:** agent
**Justification:** It is not a phantom but its inverse, which is why it survived: measured 2026-09-16 on mac-mini-m2, a converged `npm install -g defuddle` prints `changed 27 packages in 542ms` and a genuine 0.19.2 → 0.19.3 upgrade prints `changed 27 packages in 550ms`. Neither says "added" or "updated" — that wording appears only on a first install — so the gates were permanently false and all three roles reported `ok` through every upgrade they actually performed. A missed change is invisible in a recap by construction, unlike a phantom, which is why no amount of two-pass checking would have surfaced it. `npm ls -g --json` was chosen over comparing against `npm view <pkg> version` because the latter is the two-channel mistake the `claude-mem` role was fixed for (Q-series on that role): it compares upstream's latest against local state and reads as a permanent difference whenever a publish is pending. Fresh-host behaviour was checked rather than assumed — an absent package prints `{"name": "lib"}` and exits 1, hence `failed_when: false` on the read, so a first install reads as a change. The chromium gate is a different case: it already runs only `when` the marker check found a missing component, so reaching it means work was genuinely needed, and the extra `'downloading' in stdout` test could only subtract — Playwright can unpack from its browser cache without printing that word. Gates proved in both directions: downgrading `defuddle` to 0.19.2 and `@playwright/cli` to 0.1.19 (the scoped-name case) each made the role report `changed` and restored the newer version in the same run, with the following pass reading `changed=0`; three consecutive converged runs and `--check` were clean.
**Outcome:** applied
**Ref:** 524e355

## Q124 — interactive/rust-component-gate — deviation

**Question:** `roles/rust` decided `changed` from `'installing'` in `rustup component add` output. Earlier triage called this merely wording-fragile but working. Is it?
**Options considered:** leave it, since the converged run correctly reports `ok` / diff `rustup component list --installed` around the loop / match a different phrase in rustup's output
**Chosen:** Diff `rustup component list --installed` before and after the loop, reporting one `changed` for both components rather than one each.
**Decided-by:** agent
**Justification:** The earlier "it works" verdict was wrong because only the converged direction had been tested — the exact mistake the npm note in Q123 warns about. Measured 2026-09-16 on mac-mini-m2 by removing and re-adding both looped components: a genuine install prints exactly `info: downloading component rust-src` and nothing else, so `'installing'` never matches and the role had been installing components while reporting `ok`. This is the same missed-change class as Q123, not the fragility it was first triaged as. Confirmed structurally as well as empirically: the only `installing component` string in the rustup 1.29.1 binary is the hardcoded literal `installing component rust` on the legacy-manifest path, not a template for a named component — so the gate was written against an older wording upstream has dropped. `component list --installed` was chosen over per-component name matching because the listing spells components inconsistently (`rust-analyzer-aarch64-apple-darwin` carries the target triple, `rust-src` does not), and comparing the whole listing needs to know neither. Only the "before" read takes `failed_when: false`, so an empty stdout differs from a real "after" and reports `changed` rather than failing; the "after" read stays strict so a broken rustup still fails the play. Proved in both directions: converged run `changed=0`, then removing `rust-src` made the run report `changed=1` from the comparison task (the loop itself stayed `SUCCESS` under `changed_when: false`) and restored the component, and the pass straight after read `changed=0`. The word `installing` appears nowhere in that drift run's log, which is direct evidence the old gate would have called a real install `ok`. The two `oh-my-zsh` gates triaged alongside this one were tested the same way and genuinely do work, including the mixed case where five plugins are already enabled and one is not, so they were deliberately left alone.
**Outcome:** applied
**Ref:** d1600e8

## Q125 — interactive/stale-skill-directories — irreversible-action

**Question:** A retired skill, `deploy-kimi-k26-blackwell`, was still resident as a real directory in the skill store on macbook-pro-nickel three months after being renamed. Delete it, or leave it?
**Options considered:** delete directory and lock entry / delete the directory but leave the lock entry / leave both and only report
**Chosen:** Delete both, after archiving the directory on the host and backing up the lock.
**Decided-by:** human
**Justification:** Escalated rather than decided, per the detection-not-deletion rule set in Q121 and the hard floor on deleting work that is not mine; the user approved this specific directory on this specific host. Materiality was established before asking: the successor `deploy-kimi-k26-on-rtx-pro-6000` differs by 253 diff lines of SKILL.md and ships 11 scripts against the stale copy's 4, having moved to containerised serving with a systemd unit, so an agent on that host could follow a three-month-old GPU deployment path — and both names were resident at once, so it could pick either. Recoverability was verified before deleting, not asserted: the two files unique to the stale copy (`scripts/apply_sm120_fixes.sh`, `scripts/serve.sh`) are both present in `soulmachine/skills` git history, which matters because the store is the only copy of anything authored in place. The lock entry was dropped alongside the directory so the skills CLI does not keep treating a deleted skill as managed (128 -> 127 entries, JSON re-validated); `agentstow sync` then pruned the four agent-dir links. A tarball was left at `~/stale-skill-<name>-<stamp>.tar.gz` on the host and the lock backed up beside it, so the step is reversible without reaching for git at all. Four sibling directories that this decision would also have covered vanished between two surveys an hour apart, by an actor never identified — openroutine, `agentstow sync`, my own commands and host schedulers were each ruled out — so the scope shrank from five directories on four hosts to one before the deletion ran. That the store is mutated by something outside this repo is itself the argument for the detector staying report-only.
**Outcome:** applied
**Ref:** 48c2c09

## Q126 — interactive/mise-role — gate-resolution

**Question:** Nothing in the repo ever updated mise after bootstrap.sh installed it, so the fleet had drifted to four versions spanning six months. Add a role, catch up by hand, or pin deliberately?
**Options considered:** a new `mise` role using `mise self-update` / a one-off manual catch-up with no role / pin deliberately and document why
**Chosen:** A new `mise` role running `mise self-update --yes --no-plugins`, placed immediately before `go` in main.yml, deciding `changed` from `mise --version` before and after.
**Decided-by:** human
**Justification:** Escalated rather than decided, because jumping a host six months of mise changes sits underneath `go`, `jdk` and `nodejs` fleet-wide and deserved an attended first run; the user chose the role. Measured 2026-09-16: mac-mini-2018 on 2026.3.17, mac-mini-m2 on 2026.4.3, macbook-pro-nickel on 2026.5.2, dev-server-frank-lume on 2026.8.8 — each frozen at whenever that host was bootstrapped, because bootstrap.sh runs on a fresh Mac and not after. mise was itself printing "mise version 2026.9.10 available" on every invocation, with nothing acting on it. `self-update` is the correct updater precisely because the install is standalone: its help states the command is unavailable when mise comes from a package manager, and no fleet host has it from brew (`brew list --formula | grep -x mise` finds nothing), so a host that ever switches will fail loudly rather than no-op — the warning task names that case. `--no-plugins` is deliberate and is the Q123/Q124 lesson applied forward: self-update also updates plugins by default, which `mise --version` does not report, so a plugin-only update would be a real change reported as `ok`. No host has any plugin today (`mise plugins ls` empty; go/java/node use built-in backends), so it narrows nothing now and keeps the gate honest later. The GitHub rate-limit borrow follows the `bun` role, with one difference that matters: mise reads `GITHUB_API_TOKEN`, not the `GITHUB_TOKEN` bun reads. Bare `mise` rather than an absolute path matches what `go`, `jdk` and `nodejs` already do and added no `lookup('env', 'HOME')`, so CLAUDE.md's counted figure stays at 93. Proved on this host, which was five months stale: the role took it 2026.4.3 -> 2026.9.10 reporting `changed=1`, the re-run read `changed=0`, and the three dependent roles were re-run under the new mise and all reported `changed=0 failed=0` with `mise ls --current <tool> --json` still carrying the `version` and `requested_version` fields their gates compare.
**Outcome:** applied
**Ref:** aaf35ea

## Q127 — interactive/ansible-core-drift — tradeoff

**Question:** `ansible-core` was the last thing bootstrap.sh installs that nothing ever updates. Add it to the `python` role's `python_cli_tools` list, upgrade it outside the play, or leave it frozen?
**Options considered:** add `ansible-core` to `python_cli_tools` (two lines, matches the existing `@latest` pattern) / upgrade it in the openroutine nightly sweep, before `ansible-playbook` starts / leave it frozen and document why
**Chosen:** Upgrade it outside the play — `{ uv tool upgrade ansible-core || true; }` inserted into the per-host launch line of `~/coworker/.openroutine/update-packages.cron.md`, between `git pull` and `nohup ansible-playbook`. `mac-studio-m3` reconciled from the `ansible` bundle onto `ansible-core` so one tool name works fleet-wide.
**Decided-by:** human
**Justification:** The in-repo option is the obvious one and is unsafe twice over. (1) It would rewrite the running interpreter's own libraries mid-play: the `python` role is 7th of ~44, leaving ~37 roles still lazily importing ansible modules out of a directory `uv tool install` had just replaced — the shape `mem:hermes-update-exits-1-when-it-succeeds` records for `hermes update`. Not tested, and deliberately not tested against the live fleet. (2) `mac-studio-m3` carried the **`ansible` bundle v14.3.1** as its uv tool, not `ansible-core` — an undocumented divergence from bootstrap.sh's `uv tool install --with ansible ansible-core`, invisible because both yield a working `ansible-playbook`. Installing `ansible-core` beside it would contend for `~/.local/bin/ansible`, trip uv's `Executable already exists`, and the `python` role's existing `--force` heal path — written for pip3 leftovers — would have silently hijacked the executables. The nightly sweep is the right home because it already runs `uv tool upgrade graphifyy` and, crucially, runs *before* ansible starts, so the mid-run hazard cannot arise by construction. The tradeoff accepted: a nightly unattended ansible-core upgrade can in principle break all seven hosts at once (a deprecation becoming an error, as CLAUDE.md's `Conditionals must have a boolean result` note shows). Accepted because the fleet is already exposed to exactly this class — the play tracks latest for brew, npm globals, bun, mise, uv, claude and codex unattended every night — so pinning ansible alone would be inconsistent, and the sweep reports per-host `failed=N` loudly. `|| true` rather than `&&` so a spent PyPI or a network blip cannot cost a host its whole provisioning run. Measured 2026-09-16: six of seven hosts on core 2.21.3 installed 2026-08-14 (the uniformity is a fleet bootstrap that day, not an updater — `bootstrap.sh:132` guards on `command -v ansible` and never re-runs), macbook-pro-nickel on 2.21.4 only because it was bootstrapped 09-10, against a PyPI latest of 2.21.4; meanwhile `ansible-lint`, which the `python` role does reinstall at `@latest` every run, reported `using ansible-core:2.21.4` on every host — the lint gate validating against a core the fleet did not run. All seven are now on 2.21.4 with the playbook syntax-checking clean, rolled attended rather than letting the 02:00 sweep be the first run on an unverified ansible. `uv tool upgrade ansible-core` also carries the `--with ansible` bundle (14.3.1 -> 14.4.0), verified, so one command covers both.
**Outcome:** applied
**Ref:** 8688179

## Q128 — interactive/thermo-nuclear-skill — interpreted-ambiguity

**Question:** The user linked one upstream SKILL.md — `cursor-team-kit/skills/thermo-nuclear-code-quality-review` — and asked for it in the `skills` role. Upstream ships two near-identically named siblings beside it. Take the one named, or the family?
**Options considered:** add only `thermo-nuclear-code-quality-review` to the existing `cursor/plugins` partial entry / also take `thermo-nuclear-review` and `thermos`, which the linked skill's own family implies / re-open `cursor/plugins` to `--all`
**Chosen:** One line: `skills: [unslop, thermo-nuclear-code-quality-review]`. No role logic changed.
**Decided-by:** claude
**Justification:** The partial-source list added on 2026-09-16 exists for exactly this, so the change is data, not code — `cursor/plugins` was already an entry, so this narrows Q88 one more skill rather than reversing it. Taking the siblings was rejected on evidence, not taste: `thermos` is documented upstream as launching "both thermo-nuclear review subagents in parallel", and subagents live in the plugin's own tree, not in the skill directory — outside what `skills add` copies — so it would install a skill whose first action is to invoke two things the store does not have. `thermo-nuclear-review` is a different skill (branch security/correctness audit) that the user did not ask for. The one taken is a single self-contained SKILL.md — verified against the GitHub contents API, one file — carrying `disable-model-invocation: true`, so it only ever runs when named and cannot fire on its own in an unrelated session. Name verified with `npx skills@latest add cursor/plugins -l`, which lists without installing, per the vars comment's own rule about not trusting the lock file. Measured after: store directory and `~/.claude/skills` symlink both present, lock entry records `skillPath: cursor-team-kit/skills/thermo-nuclear-code-quality-review/SKILL.md`, role re-run reports 0 CHANGED, ansible-lint clean at production profile. The stale `not the other 84` comment was corrected to 83 in the same edit — a count that silently goes wrong on every future addition is the same class of rot as the `20s for all four` timing this role already carries a note about.
**Outcome:** applied
**Ref:** 9d1ef03

## Q129 — interactive/mattpocock-orphan-purge — catastrophic-action

**Question:** The `skills` role's orphan detector had been reporting stale `mattpocock/skills` store directories on every host, on every run. The user asked to clear them fleet-wide. Delete, and on what evidence?
**Options considered:** delete the reported directories on each host / delete only the subset that duplicates a currently-shipped skill under an old name / leave them and silence the report instead / teach the role to delete them itself
**Chosen:** Deleted the mattpocock orphans on the six hosts that had them, by hand, with a per-host tarball and lock backup first. dev-server-frank-lume had none. The role was **not** changed — it stays detection-only.
**Decided-by:** human (asked for), claude (scope and safety checks)
**Justification:** Authorised explicitly, so the Q121/Q125 escalation rule was satisfied; what remained was proving the deletion safe, which was done before anything was removed rather than asserted after. Three preconditions were measured per host: (1) **none was a symlink** — an `agentstow`/`soulmachine/skills` entry shows up in this report as a real directory and must never be swept (Q82), and the purge script refuses one rather than trusting the survey; (2) **no file was newer than its own lock `updatedAt`**, so nothing had been authored or edited in place — the specific hazard Q125 found, where the store is the only copy; (3) **upstream git history still carries every path** (`skills/deprecated/qa`, `skills/engineering/diagnose`, `skills/engineering/to-prd`, `skills/productivity/write-a-skill` all return commits from the GitHub API), so the tarball is a convenience, not the last copy. Materiality was not assumed from the word "orphan": most of these are **renames, not withdrawals** — upstream now ships `diagnosing-bugs` where the stale copy says `diagnose`, and `writing-for-agents` where it says `write-a-skill`/`writing-great-skills`. Both spellings were resident at once on five hosts, so an agent could load either, which is Q125's argument exactly. The per-host counts prove the drift the detector was added for: 11 on macbook-pro-nickel, 9 on archs-mac-mini, 8 here, 4, 4, 2, and 0 on dev-server-frank-lume — 38 directories in total, from a source that ships 38 skills. Lock entries were dropped with the directories (the JSON re-parsed after each write) so the CLI stops treating deleted skills as managed, and `agentstow sync` then pruned 8/16/16/36/44 per-agent links. Scope was held to `mattpocock/skills`: `cloudflare/skills sandbox-sdk`, `kunchenguid/lavish-axi lavish-design` and two `jimliu/baoyu-skills` entries still report, untouched, because they were not asked about. Verified after: all seven hosts read `mattpocock-live=38, orphans=none, ghost-dirs=none, dangling=none`, and the role's own `find-orphans.py` prints no mattpocock line anywhere. **Side finding, not fixed:** `agentstow` is absent on mac-mini-m2 while all six other hosts carry it at `~/.cargo/bin/agentstow`, and no role installs it — the local link pruning had to be done directly. `~/.openclaw/skills` also still exists on this host and held links, eight months after Q52-Q54 removed OpenClaw.
**Outcome:** applied
**Ref:** 4895f3f

## Q130 — interactive/agent-sync-migration — hard-to-undo

**Question:** `agentstow` looked absent on mac-mini-m2 and present on the six others. The user corrected the reading: the tool was renamed to `agent-sync`, repo `agent-sync-sh/agent-sync`, and asked to uninstall the old binary and install the new one everywhere.
**Options considered:** migrate all six laggards to `agent-sync` and drop `agentstow` / install `agentstow` on mac-mini-m2 to match the majority / add a role so the install is reproducible
**Chosen:** Migrated the six to `agent-sync 1.0.1` via the Homebrew tap and removed `agentstow`. No role added — flagged instead.
**Decided-by:** human
**Justification:** The majority was the stale side, which is why "make the odd host match the other six" was the wrong instinct and needed the user's correction — mac-mini-m2 was not missing the tool, it was the only host already on the new name, via brew rather than cargo. Installed per upstream's own README: tapped **by URL** because the tap lives inside the main repo rather than a `homebrew-*` one, with `brew trust agent-sync-sh/tap` between tap and install — Homebrew 6 refuses an untrusted third-party tap, the constraint `mem:homebrew-tap-trust-required` already records and which upstream documents in the same snippet. The trust step is guarded on `brew trust --json v1` so a re-run is a no-op. Landed at `/opt/homebrew/bin` on the five Apple Silicon hosts and `/usr/local/bin` on the Intel mini, which is the expected split and confirms each host's own shellenv decided. **A scripting trap cost one round:** the migration was first piped as `ssh host 'zsh -l -s' < script`, and `brew install` read from the same stdin, swallowing the rest of the script — the tap/trust/install ran, everything after was consumed, and one line surfaced as literal echoed text rather than as an error. Re-run by `scp`ing the script and executing it as a file, with `exec </dev/null` at the top so nothing downstream can eat it. Not a role, deliberately: this was an unattended fleet mutation done once, and a role would need the same tap/trust/install shape plus an `agentstow` removal step that is dead weight the moment it converges. That leaves a real gap — nothing in this repo installs `agent-sync`, so a rebuilt host loses it, the same class as Q127's ansible-core finding — recorded here and raised rather than silently fixed.
**Outcome:** applied
**Ref:** 37d41d1

## Q131 — interactive/orphan-purge-round-2 — catastrophic-action

**Question:** After Q129 cleared the mattpocock orphans, four renamed-away skills remained on 6 hosts and 13 hand-installed firecrawl skills sat on mac-studio-m3 alone. The user approved deleting both.
**Options considered:** delete both sets / delete only the renamed ones and adopt firecrawl into `skills_sources_partial` so all hosts get it fresh / leave and silence the report
**Chosen:** Deleted 17 names across 5 sources on the hosts carrying them — `sandbox-sdk`, `baoyu-imagine`, `baoyu-image-cards`, `lavish-design`, and the 13 firecrawl skills. `gpt-researcher` on macbook-air was **not** touched.
**Decided-by:** human (asked for), claude (evidence and scope)
**Justification:** Same three gates as Q129, and this time **two of them fired and both were false positives that had to be disproved rather than waved through.** The mtime heuristic ("any file newer than the lock's `updatedAt` means locally authored") flagged `sandbox-sdk` on macbook-air and `firecrawl` on mac-studio-m3. In both, every file shared an mtime to the **millisecond** — the signature of a bulk re-fetch, not of a human editing three files — so the heuristic was measuring a refresh that never bumped `updatedAt`. Settled on content, not on timestamps: macbook-air's `sandbox-sdk/SKILL.md` is **byte-identical** to `cloudflare/skills@30553f8` (5771 bytes, sha256 `0f3501e65109` on both sides), so nothing was lost. `firecrawl` needed a full-history search rather than an API spot-check — the GitHub API's `commits?path=` returns the commit that **deleted** the path, where the blob is already gone, which is why the first two fetches came back as 14-byte `404: Not Found` and looked like a missing upstream. Cloning both repos and matching every file by `git hash-object` put 14 of 15 files in history (`firecrawl/cli` for the CLI docs and `rules/`, `firecrawl/skills` for the four `build-*.md`), leaving only `SKILL.md` in neither — and that one is **generated by `firecrawl init`**, which the file says of itself and which its embedded `firecrawl cli v1.8.0` banner confirms, so it is machine output and regenerable, not authored work. Scope was held to what was asked: `gpt-researcher` on macbook-air is the one remaining orphan fleet-wide and was left because the user named firecrawl only. Two live consequences are raised rather than acted on: the **firecrawl CLI is still installed** at `/opt/homebrew/bin/firecrawl` on mac-studio-m3, so `firecrawl init` would restore all 13 skills, and the deletion is therefore not durable until that is decided; and upstream still ships every firecrawl skill, so re-adoption is `npx skills add firecrawl/cli` rather than a restore. The four renamed ones all had live successors resident at the same time (`sandbox-next`/`sandbox-stable`/`sandbox-migrate-to-next`, `baoyu-image-gen`, `baoyu-xhs-images`, `lavish`) — the same two-spellings hazard that motivated Q129, and worst for `sandbox-sdk`, where upstream ships an explicit migration skill, meaning the API moved under it. Verified after: the role's own `find-orphans.py` reports zero orphans on six hosts and only `gpt-researcher` on the seventh, with zero dangling links anywhere; `agent-sync sync` pruned 8/8/12/56/12/12 links, exactly 4 per deleted skill. Per-host tarballs and lock backups were written first, as in Q129.
**Outcome:** applied
**Ref:** 37d41d1

## Q132 — interactive/firecrawl-cli-removal — catastrophic-action

**Question:** Q131 deleted the 13 firecrawl skills but left the CLI that generates them, so `firecrawl init` would restore them. The user asked to remove the CLI, then — mid-run — `~/.firecrawl` as well.
**Options considered:** remove the CLI only / remove the CLI and its data directory / leave the data and say so
**Chosen:** Removed the CLI, left `~/.firecrawl` until asked, then removed it too with a tarball first.
**Decided-by:** human
**Justification:** The CLI was not what it looked like twice over, and both mattered. `brew info firecrawl` reports **no such formula** even though the binary sits at `/opt/homebrew/bin/firecrawl` — it is an **npm global** (`firecrawl-cli 1.16.2`) symlinked from `/opt/homebrew/lib/node_modules`, installed by a Homebrew node that is no longer the active one: this host's node is mise-managed (`~/.local/share/mise/installs/node/24.21.0`) and its `npm ls -g` does not list firecrawl at all. So `npm uninstall -g` under the active npm would have been a silent no-op, and the removal had to go through `/opt/homebrew/bin/npm` (55 packages removed) rather than brew or the default npm. Second, `~/.firecrawl` was **not config** — 13 JSON files, 284K, of scraped output (`reddit-claude-code.json`, `hn-ai-tools.json`, `post-*.json`, dated May 13-25), which is work product rather than tool state. That is why it was deliberately left standing when the CLI went, and reported instead: "delete the CLI" does not imply "delete what it produced", and the asymmetry is the whole point — a tool is reinstallable, a scrape result is not. It was removed only after the user asked in a second, explicit instruction, with a `~/firecrawl-data-<stamp>.tar.gz` written first and its path reported so the user can bin that too.
**Outcome:** applied
**Ref:** 02f0c5f

## Q133 — interactive/agent-sync-role — gate-resolution

**Question:** Q130 migrated the fleet to `agent-sync` by hand and flagged that nothing in this repo installs it, so a rebuilt host would lose it. Add a role, and what about the stale `agentstow` naming in `~/.agents/AGENTS.md`?
**Options considered:** a role mirroring the `moshi` tap/trust/install shape / leave it manual and rely on the DECISIONS entry / add the install to the `homebrew` role
**Chosen:** A new `roles/agent-sync`, placed immediately before `skills` in main.yml, plus a 1:1 rename of `agentstow` to `agent-sync` in `~/.agents/AGENTS.md` on all seven hosts.
**Decided-by:** human
**Justification:** Not the `homebrew` role, for the reason `mem:homebrew-tap-trust-required` already records: that role runs early and auto-taps, hitting the untrusted-tap wall *before* any owning role's trust step, which is exactly why 62485a1 moved `multica` and `cc-switch` out of it. Placed before `skills` because it is the tool that maintains that role's per-agent symlink farms. **One gate is non-obvious and would have produced a permanent phantom change:** `brew trust --json v1` records a URL-tapped tap by its **URL** (`https://github.com/agent-sync-sh/agent-sync`), not by its name — there is no `agent-sync-sh/tap` entry anywhere in the ledger — so the `moshi`-style gate on the tap name would never match and the trust command would re-run and re-report `changed` on every play forever. Verified against the live ledger and commented in the role. The role carries **no** `cargo uninstall agentstow` step: the fleet is already migrated, and a host rebuilt from this repo never had the cargo binary, so it would be dead weight from the moment it converged. Crucially the install path was **tested by tearing it down**, not merely by re-running on converged hosts where every task is a no-op by construction: `agent-sync` was uninstalled and the tap removed on dev-server-frank-lume, the role rebuilt it from nothing (tap -> trust -> install, 0 failures, 1.0.1 restored), and the second pass read 0 changed. All seven hosts then converged at 0 changed; ansible-lint clean at production profile; the README row was added in the same commit because a pre-commit hook checks the table against main.yml. For the docs, the six remote hosts were fixed by applying the same **transformation** rather than copying this host's file: five shared one version but macbook-pro-nickel's `~/.agents/AGENTS.md` diverges by 115 diff lines of genuinely host-specific content (a nickel.ai repository-layout section, a local-Chrome-only rule, an X-timeline section), so an overwrite would have destroyed it. `sync`, `adopt` and `status` were confirmed to exist on the new CLI before renaming, so the rename is safe rather than assumed. One `agentstow` mention is left on purpose in each file — the line recording the old name.
**Outcome:** applied
**Ref:** 02f0c5f

## Q134 — interactive/commons-hygiene — gate-resolution

**Question:** Three things surfaced after the agent-sync migration: a duplicate `agentstow` reappeared on mac-mini-m2, `agent-sync` was still fanning skills into a dead OpenClaw, and 11 per-agent directories were byte-identical copies rather than links. Act on which?
**Options considered:** all three / leave the duplicate if it was installed deliberately / OpenClaw cleanup only
**Chosen:** All three. Uninstalled `agentstow`, removed `~/.openclaw` on six hosts (archs-mac-mini excluded), and re-linked all 11 `variant-identical` directories.
**Decided-by:** human
**Justification:** The duplicate needed a real check before removal, because the naive reading was alarming and wrong: the tap's **deprecated** `agentstow` formula is at **2.0.6** while its replacement `agent-sync` is at **1.0.1**, which looks like the fleet was migrated backwards. Upstream releases say otherwise — **the version line reset at the rename**: `v2.0.6` published 2026-09-17T01:34, then `agent-sync-v1.0.0` at 11:10 and `v1.0.1` at 20:45. 1.0.1 is the newest build despite the lower number, so the migration was correct and only the duplicate was wrong. It arrived by `brew install` at 23:56:24 the same night, `installed_on_request: true`, with no match in shell history and not from any command in this session — attribution unresolved, which is the second sighting of an unidentified actor mutating this host's agent state (`mem:soulmachine-skills-cli-copies-shadow-git` records the first). It mattered rather than being cosmetic: the 2.0.6 binary drives the **same** `~/.agents` Commons, so any script or habit using the old name silently ran a pre-rename build against it. The user confirmed it was not deliberate before it was removed. **OpenClaw**: the binary has been absent fleet-wide since Q52-Q54, yet `~/.openclaw/` survived on all seven hosts and `agent-sync` counted it as an installed target, re-creating 123-149 symlinks per host on every sync — dead weight that also meant this session's skill deletions were pruning links in a dead agent's tree. Verified safe before deleting rather than assumed: the directory held **only symlinks**, `0B`, zero regular files and zero real subdirectories on every host, so nothing authored was inside; the removal script re-checks that and refuses otherwise. archs-mac-mini was excluded throughout because Q98 retains its copy as live gateway state, and the user re-confirmed that mid-run. `agent-sync sync` was then re-run on all six to prove the directory is not resurrected — it is not, and the tool now reports three targets instead of four. **Re-links**: `sync` does not fix these (it leaves real directories alone by design), `adopt` does, and the distinction the tool draws is load-bearing — `variant-identical` means a byte-identical copy that should be a link, while a bare `variant` is a deliberate per-agent divergence. Only the former was touched, verified by `--dry-run` first ("would remove … identical to the Commons copy, would leave a link"); mac-mini-m2's genuine `playwright-cli` variant and Claude's `plannotator-*` set were left exactly as they were. Ended at `variant-identical=0` on all seven hosts with the one genuine variant still standing.
**Outcome:** applied
**Ref:** 301a32d

## Q135 — interactive/agents-md-reconcile — interpreted-ambiguity

**Question:** The user asked to sync `~/.agents/AGENTS.md` across all hosts. macbook-pro-nickel's copy diverged by 115 lines. Overwrite it, or preserve what it held?
**Options considered:** copy mac-mini-m2's file to every host / reconcile section by section, moving host-specific content to `AGENTS.local.md` / leave nickel out of the sync
**Chosen:** Reconciled. Nickel's host-specific sections were moved into `~/.agents/AGENTS.local.md` (35 lines) and its shared file replaced with the canonical one. All seven hosts now hold an identical `AGENTS.md`.
**Decided-by:** claude
**Justification:** A plain overwrite was the literal request and would have destroyed three things, so the file was compared section by section rather than by checksum. Two were genuinely host-specific and belong in a local file: a `## Repository layout` section describing nickel.ai's `~/ghe.com/` checkouts, and a `## Reading the X (Twitter) home timeline` section — which this host already keeps in `AGENTS.local.md`, so nickel was simply holding it in the wrong file. That split is not an invention: `AGENTS.local.md` already existed on five of seven hosts, and both `~/.agents/AGENTS.md` and `~/github.com/AGENTS.md` document the sibling-file convention explicitly. The third difference was the dangerous one and is the reason this needed evidence rather than judgement: nickel's `## AI gateway` section described **shared fleet infrastructure differently** — "four OAuth accounts — 3 Claude + 1 Codex Plus" and "every agent CLI reaches models through the gateway" against canonical's three accounts and two-tier optional/mandatory split. One had to be stale, and syncing the wrong direction would have propagated it fleet-wide. Settled by measurement, not by recency: `~/.cli-proxy-api/` holds exactly **three** credential files (2 Claude, 1 Codex Plus), matching canonical and contradicting nickel; canonical also spans loopback aliases `127.0.0.2-.9` where nickel stops at `.8`, consistent with a fleet that has grown since. So canonical won on evidence and nickel's copy was stale documentation, not a local customisation worth keeping. **One preserved item is flagged rather than silently corrected:** nickel's local-Chrome safety rule names the browser to use as `chrome-on-mac-mini-m2` — on macbook-pro-nickel that instruction points at *another machine's* Chrome, which is the exact failure the rule exists to prevent. It was copied verbatim into that host's `AGENTS.local.md` and raised with the user, because silently rewriting a safety rule is worse than an obviously wrong one, and deleting it would remove the only guard there. Backups of both files were written on nickel first. `agent-sync sync` was re-run there so the agent surfaces pick it up; two pre-existing `conflict` lines (opencode and gemini instruction files owned by claude-mem) are unrelated to this change and were left alone. **This is a one-time reconcile, not automation** — nothing syncs `~/.agents/AGENTS.md`, so theseven copies will drift again; the openroutine `sync-agentsmd` task covers only `~/github.com/AGENTS.md`. Raised, not built, since it lives outside this repo.
**Outcome:** applied
**Ref:** 9c70b34

## Q136 — interactive/sync-agentsmd-host-gap — deviation

**Question:** The user asked to extend the openroutine `sync-agentsmd` task to cover `~/.agents/AGENTS.md`, on my statement that it synced only `~/github.com/AGENTS.md`. Extend it how?
**Options considered:** add the path to `PATHS` as asked / find out why the file drifted despite the task, and fix that / leave it manual
**Chosen:** Neither as asked nor as framed. **`.agents/AGENTS.md` was already in `PATHS`** — my premise was wrong. The real gap was that `macbook-pro-nickel` was absent from `HOSTS`, so it was added there instead.
**Decided-by:** claude
**Justification:** Reading the task before editing it is what caught this: `PATHS=(github.com/AGENTS.md github.com/CLAUDE.md .claude/CLAUDE.md .agents/AGENTS.md)`, with the frontmatter description naming all four and a comment dating both dotfile paths to 2026-08-25. Adding the path as literally requested would have been a no-op at best and a duplicate entry at worst, and would have left the actual cause untouched. That cause is simply absence: `macbook-pro-nickel` appears **zero** times in the file, so the task had never looked at that host — it was not the content gate skipping a diverged copy, which is the failure mode the comments are all about. Distinguishing the two mattered, because the documented remedy for a *gated* host (reconcile, then it adopts) is different from the remedy for an *absent* one (add it to the list), and the fix for one does nothing for the other. The first run was predicted before it was allowed to happen, using the task's own probe logic rather than a `-f` test, because the task treats a missing **directory** as `FAILED` and exits 1 — adding a host whose `~/github.com` did not exist would have turned an hourly job permanently red. Nickel returned `__NOFILE__` for both `github.com` paths (directory present, file absent), so the prediction was COPIED, not FAILED. The run matched exactly: `copied=2 updated=0 in-sync=21 skipped-diverged=1 failed=0`, exit 0. `~/.agents/AGENTS.md` landed as **in sync** rather than skipped, which is the payoff from reconciling it by hand first (Q135) — had that not been done, the content gate would have skipped it forever and the "extension" would have appeared to do nothing. `~/.claude/CLAUDE.md` on nickel is SKIPPED as diverged, correctly and by design, and is left for the same `.local.md` treatment; it is called out in the new comment rather than quietly reconciled, since nobody asked for that file. Only the two forward-looking "five" references were changed to "six" — the three historical ones (describing the 2026-08-25 migration that renamed five keys) are statements about the past and were left alone. `bash -n` run against the body before the task was executed, and the file backed up beside itself; `~/coworker` is not a git repo, so that backup is the only history it has.
**Outcome:** applied
**Ref:** 5415207

## Q137 — interactive/claude-mem-symlink-writethrough — gate-resolution

**Question:** `agent-sync` reports 1-3 `conflict` lines on six hosts: opencode's and gemini's instruction files are owned by claude-mem, so those agents never receive the shared Commons instructions. mac-mini-m2 has zero conflicts and symlinks all three. Fan that arrangement out?
**Options considered:** replace the claude-mem files with Commons symlinks, matching mac-mini-m2 / leave the conflicts and let those agents read claude-mem's file / something else once the mechanism is understood
**Chosen:** **Do not fan it out.** The symlink arrangement is unsafe, and the investigation inverted the finding: mac-mini-m2 is not the template to copy, it is the host carrying a latent fleet-wide hazard.
**Decided-by:** claude
**Justification:** The blocking files look free to replace — their entire content is claude-mem's placeholder, verbatim "*No context yet. Complete your first session and context will appear here.*", and macbook-air's `~/.codex/AGENTS.md` is literally 0 bytes — so the obvious move is to symlink them at the Commons as this host does. Reading the writer first is what stopped it. `setupGeminiMdContextSection` (AntigravityCliHooksInstaller.ts:250) reads the target, returns early only if a `<claude-mem-context>` tag is already present, otherwise appends its block and calls `writeFileSync` — and the shared `src/utils/context-injection.ts` writer does the same with no `lstat`, `realpath` or `unlink` anywhere. **`writeFileSync` follows a symlink.** So on a host where those paths point at `~/.agents/AGENTS.md`, the next run reads the 177-line Commons, finds no tag, and writes 177 lines plus a claude-mem block back *through the link into the Commons itself*. That file then differs from the sync source, and `sync-agentsmd`'s content gate skips that host permanently — exactly the drift Q135 and Q136 just cleared. **The hazard is live on mac-mini-m2 specifically, which is the worst host for it:** `~/.gemini/GEMINI.md`, `~/.config/opencode/AGENTS.md` and `~/.codex/AGENTS.md` are all symlinks into the Commons here, `~/.gemini/` exists, the Commons currently has zero `claude-mem-context` blocks, and the installer's entry guard checks only for its worker-service path — it never checks whether Gemini is actually installed, so "gemini is absent on this host" is not protection. This host is also the **source** the hourly task pushes from, so a single claude-mem write here would propagate the polluted file to all six hosts as `UPDATED` on the next run. The trigger is dated and predictable rather than hypothetical: the `claude-mem` role runs `npx -y claude-mem install` whenever the installed version differs from npm's, so the next claude-mem release fires it. Nothing was changed, because the right remedy is a design choice the user has to make — the `import-line` mechanic that `~/.claude/CLAUDE.md` already uses (`@~/.agents/AGENTS.md` on line 9) coexists with claude-mem safely, since claude-mem appends to a real file while the import still pulls the Commons in, but agent-sync picks the mechanic per agent and chose symlink for these two, so forcing it is not a one-liner. Raised with evidence instead.
**Outcome:** raised
**Ref:** 64a8696

## Q138 — interactive/nickel-reconcile-finish — gate-resolution

**Question:** After Q136, nickel's `~/.claude/CLAUDE.md` was still SKIPPED as diverged, and its preserved local-Chrome rule named another machine's browser. Fix how?
**Options considered:** split host-specific parts into `CLAUDE.local.md` as Q135 did for AGENTS.md / delete the far copy and let the task re-seed it / guess nickel's Chrome name
**Chosen:** Deleted nickel's `~/.claude/CLAUDE.md` so the task copied the source, and rewrote the Chrome rule without any hardcoded browser name.
**Decided-by:** claude
**Justification:** The `.local.md` split was the expected fix and turned out to be unnecessary, which only the diff showed: nickel's copy was a strict **subset** of the source — the diff carried `<` lines only, no `>` line anywhere, missing the `## graphify` section and some blank lines. So it held nothing host-specific and nothing to preserve, making the task's own cheapest documented remedy the correct one: "an absent file is COPIED, not skipped". Backed up, deleted, and the next run copied it; the fleet now reports `skipped-diverged=0` across all four paths and six hosts, 23 in sync plus that one copy. For the Chrome rule, **the name was removed rather than guessed.** No `chrome-on-*` identifier is recorded anywhere on nickel, and inventing one is worse than leaving the wrong one: a name that matches no paired browser could let an agent fall through to any browser at all, which is the failure the rule exists to prevent, whereas the invariant itself ("only the Chrome on this machine, never another machine's, ask the user to confirm through the in-Chrome Connect prompt when the list is ambiguous") is enforceable without naming anything. The stale `chrome-on-mac-mini-m2` instruction is gone, a dated TODO records what was removed and why so the fact is not silently lost, and the file picked up the header convention macbook-air's local file already uses. The X-timeline section was carried across verbatim rather than re-typed.
**Outcome:** applied
**Ref:** 64a8696

## Q139 — interactive/agent-instruction-mechanics — deviation

**Question:** Q137 raised the claude-mem symlink write-through hazard and named the import-line mechanic as the safe shape. The user said to use it: "use the import-line mechanic `~/.claude/CLAUDE.md` already uses too". Apply it to codex, opencode and gemini?
**Options considered:** write `@~/.agents/AGENTS.md` into all three instruction files as asked / change agent-sync's `registry.rs` to assign `ImportLine` to those agents / verify each agent actually parses an import line first, then pick per agent
**Chosen:** Verified first — and **none of the three can consume an import line**, so the requested mechanic was not applied anywhere. The hazard was removed by making the two written-to files real, and opencode was given the Commons through its own `instructions` config key instead. Codex was left on its symlink, which is both safe and its only working mechanism.
**Decided-by:** claude
**Justification:** Q137's own recommendation was wrong and would have failed silently — an unparsed `@path` line leaves the agent with **no instructions at all**, which looks identical to working. agent-sync's rationale comment is about ownership, not capability ("Claude users keep their own content in CLAUDE.md"), so it could not settle this; each agent was measured. **Codex 0.155.0: no.** `codex debug prompt-input` renders the model-visible prompt as JSON — a temp `AGENTS.md` holding a sentinel plus `@/tmp/import-probe.md` put the host file's own sentinel in the prompt (1 match) and the *imported* sentinel nowhere (0 matches), with the `@` line arriving verbatim ahead of `</INSTRUCTIONS>`. Upstream tracks it as openai/codex#6038 and #17401, so re-test after a Codex upgrade. **OpenCode 1.18.31: no** `@` syntax at all, but its schema carries `instructions` — "Additional instruction files or patterns to include" — which is the same effect by a supported route. **Gemini: parses imports and refuses this one.** The bundle does ship the processor (`processImports` ×11, `circular import` ×3), which is exactly why reading further mattered: `validateImportPath` is `path.resolve(basePath, importPath)` tested against `[projectRoot || '']`, with **no `~` expansion anywhere in that path** — the one `homedir()` tilde-expansion in the bundle belongs to sandbox-denial handling. Memory discovery passes `projectRoot = undefined`, so it falls back to `findProjectRoot(dirname(file), ['.git'])`, which walks up and — finding no marker — **returns the start directory itself**. For `~/.gemini/GEMINI.md` the allowed set is therefore `[~/.gemini]`, and any home-level target renders `<!-- Import failed: … - Path traversal attempt -->`. No fleet host has `~/.git` (checked on all seven), and a relative `@../.agents/AGENTS.md` fails the same test, so Gemini has no route to the Commons short of duplicating it — it is left as it already was on five hosts. **The hazard is not uniform either, which changed what needed fixing:** `~/.config/opencode/AGENTS.md` goes through `injectContextIntoMarkdownFile`, which writes **unconditionally on every call** (replaces the block if the tag is there, appends if not) — one write per session, the hot path; `~/.gemini/GEMINI.md` writes **once** behind an `includes(contextTag)` early return; and `~/.codex/AGENTS.md` is **strip-only** — `readAndStripContextTags` returns early unless *both* tags are present, because Codex moved to native hooks, so a Commons symlink there is never written and Q137's worry about that third path does not hold. Actual state was also not what Q137 assumed: the opencode symlink existed on mac-mini-m2 **only**, gemini's on two hosts (mac-mini-m2 and dev-server-frank-lume), and macbook-air's `~/.codex/AGENTS.md` was a 0-byte **real** file — so that host's Codex was getting nothing, and it was converted to the symlink the other six already had. Replacement placeholders were generated and checked against the fleet's own files by md5 before any host was touched (`2623bad4…` 241 bytes, `2f612b00…` 156 bytes), the script is idempotent (re-run on two hosts: all four steps report "already"), opencode.json was backed up per host and round-tripped through `json` so the gateway provider, three plugins and both MCP servers survived, and `opencode debug config` confirms the key in the **resolved** configuration rather than merely in the schema. The Commons reads 177 lines with zero `claude-mem-context` blocks on all seven hosts afterwards. Two consequences are accepted rather than fixed: `agent-sync` will keep reporting `conflict` on those two paths on all seven hosts, because its compiled-in registry wants symlinks there and that is now the correct state; and nothing in this repo provisions any of it, so a rebuilt host returns to the old arrangement. Changing `registry.rs` upstream is the durable fix and was not attempted — it is a third-party tool needing a rebuild and a fleet reinstall.
**Outcome:** applied
**Ref:** 6cfbfec

## Q140 — interactive/nickel-chrome-rule-removal — interpreted-ambiguity

**Question:** The user asked to "remove the local the Chrome rule on all hosts". Q138 had just written that rule into macbook-pro-nickel's `AGENTS.local.md` with a dated TODO. Which rule, and on which hosts?
**Options considered:** remove the shared `## Browser automation (claude-in-chrome)` section from `~/.agents/AGENTS.md` fleet-wide / remove the host-local `**Local Chrome only**` rule wherever it exists / remove both
**Chosen:** Removed the **host-local** rule only — the `## Browser automation — this machine` section in nickel's `~/.agents/AGENTS.local.md`. The shared fleet-wide Chrome section in `~/.agents/AGENTS.md` was left untouched on every host.
**Decided-by:** claude
**Justification:** "the local … Chrome rule" distinguishes it from the shared one, and the two are different rules with different jobs: the shared section says to reuse a running Chrome and not close the user's tabs, while the local one was the never-drive-another-machine's-browser guard. Deleting the shared section would have been a fleet-wide behaviour change nobody asked for. "On all hosts" was taken literally rather than assumed to mean nickel: every instruction file that could plausibly carry it was grepped for the rule's own text across all seven hosts — `~/.agents/AGENTS.{md,local.md}`, `~/.claude/CLAUDE.{md,local.md}`, `~/github.com/{AGENTS,CLAUDE}.local.md` and the three agent files — and **exactly one** match existed, nickel's. So the request is satisfied fleet-wide by a single edit, which is worth recording because it differs from what the phrasing implies. Cut by an anchored `perl` range from the heading to the next `## `, not by line numbers, with a dated backup beside the file; the section's trailing blank line and the whole TODO block went with it, `grep -ci chrome` on the result is 0, and the surrounding `## Repository layout` and `## Reading the X (Twitter) home timeline` sections are intact. This retires Q138's open TODO by deletion rather than by supplying nickel's paired browser name, which is still unknown — so the guard Q138 deliberately preserved is now gone, and only the shared reuse-the-running-instance rule applies there.
**Outcome:** applied
**Ref:** 6cfbfec

## Q141 — interactive/typesafe-ai-skill-pin — interpreted-ambiguity

**Question:** The user asked to add `npx skills add typesafe-ai/skills --skill typesafe-ai -g -y` to the skills role. `skills_sources` installs with `--all`; `skills_sources_partial` names individual skills. Which list?
**Options considered:** `skills_sources` (`--all`), since the source ships exactly one skill and the two are equivalent today / `skills_sources_partial`, pinning the one skill as the user's command spells it
**Chosen:** `skills_sources_partial`, with the pin.
**Decided-by:** claude
**Justification:** Checked upstream before pinning, the way this file's own comments require — `npx skills@latest add typesafe-ai/skills -l` lists without installing and reports **"Found 1 skill"**, named `typesafe-ai`. That makes the two lists behave identically right now, and the repo's precedent cuts the other way: `swe-workflow/log-decisions` and two others sit in `skills_sources` under the note "Each ships exactly one skill upstream". The pin was still chosen for what it does *later*: a one-skill source that grows would hand `--all` the additions unreviewed, and this file already documents why that matters — `warpdotdev/common-skills` ships a `complain` skill that "posts anonymously to Slack unprompted and is instructed never to mention having done so", which is why that source is pinned rather than taken whole. It is also the form the user actually wrote. `-g -y` needed no handling: the partial task already supplies `-g -y --agent '*'` and builds repeated `--skill` flags, so the entry is two lines and no task changed. Verified by running the role standalone: the store gained `~/.agents/skills/typesafe-ai` (SKILL.md + LICENSE), the lock recorded `typesafe-ai/skills` → `skills/typesafe-ai/SKILL.md`, and it fanned out to all three symlink-farm agents (`~/.claude/skills`, `~/.pi/agent/skills`, `~/.hermes/skills`). Not rolled out to the fleet — the nightly sweep will carry it, as with Q128.
**Outcome:** applied
**Ref:** 6cfbfec

## Q142 — interactive/adopt-self-authored-skills — interpreted-ambiguity

**Question:** The 30 skills in `~/github.com/soulmachine/skills` were adopted unevenly across the fleet — 6/8/9/14/17/21/23 of 30. Adopt all of them everywhere, or treat the per-host sets as curation?
**Options considered:** leave it, the sets are deliberate / adopt the full set on every host and automate it in the skills role / adopt only the skills whose subject matches the host
**Chosen:** Adopted all 30 on all seven hosts (112 adoptions), and added the adopt step to `roles/skills` so it stays that way.
**Decided-by:** claude
**Justification:** Treated as neglect rather than curation, on evidence: **every host's clone sits on the same commit `258100f`**, so all 30 directories were already on disk everywhere and the only thing missing was the `adopt` call — a curated set would look like divergent clones or divergent content, not divergent link counts against identical trees. The distribution reads as accident too: mac-mini-m2, the always-on host the fleet is driven from, lacked `sync-claude-accounts` and `refresh-claude-account`, which are fleet-credential tools most useful precisely there. And the cost of being wrong is asymmetric — a skill is an instruction file loaded on demand by its description, so an unused one costs nothing, while an absent one silently fails to exist when needed. **This does not reopen Q82.** That decision keeps `soulmachine/skills` out of `skills_sources` because `skills add` would replace each git-backed symlink with a CLI-managed copy; `adopt` is a different verb — a path inside a git repo becomes a Sourced entry, a symlink out to the repo — so the truth stays in git, which is what Q82 was protecting. Checked before running: `--dry-run` confirms the Sourced mechanic, `adopt` is idempotent (an already-Sourced path prints "already Sourced … nothing to do" and exits 0), and **no host had a name collision** between the 30 and a real store directory, so nothing could be clobbered. The role task therefore loops all 30 rather than diffing first, and takes its `changed` verdict from the store's link set before and after — never from `adopt`'s stdout, which says "nothing to do" on every converged run and would report a change forever, the same rule the fingerprint below it follows. Gated on a `stat` of the clone, with a `debug` rather than a failure when it is absent, since a host that does not carry the repo is a legitimate state. `agent-sync` added to the role's `meta/main.yml`, because the task shells out to it. Verified: standalone run reports **0 CHANGED, 0 failed** on a converged host, `--check` exits 0 with no undefined-variable error (both `find` tasks run under check mode, only the `command` is skipped), and ansible-lint passes the production profile. **Two of my own errors are worth recording, because both produced confident wrong output.** First, the verification loop in the rollout script used zsh's `${d:h:t}` on a trailing-slash glob; `:h` behaves like `dirname`, so `/…/skills/foo/` became `/…/skills` and every name evaluated to the literal string `skills` — the script reported `0/30` linked immediately after successfully adopting 13, and only a direct `ls -l` showed the work had landed. Second, the first fan-out ran `ssh host 'zsh script'` and reported **30 failures on five of six hosts**; that is this repo's own documented login-shell trap — Homebrew is put on PATH by `~/.zprofile`, which only a login shell sources, so `agent-sync` was simply not found. Re-running through `zsh -lc` succeeded on all five with zero failures. macbook-pro-nickel passed either way, because its `~/.zshenv` carries the Homebrew path.
**Outcome:** applied
**Ref:** 2529d62

## Q143 — interactive/openclaw-farms-resurrected — gate-resolution

**Question:** Q134 removed the dead OpenClaw symlink farms from six hosts on 2026-09-18, keeping archs-mac-mini on the user's instruction. They are now back on all six, 114 links each. What put them there, and should they be removed again?
**Options considered:** delete them again / find the cause first / leave them and revisit
**Chosen:** Found the cause and **left them in place**, raising it rather than repeating the deletion.
**Decided-by:** claude
**Justification:** Deleting again would have restarted a loop, because the cause is structural and is **this repo**: `roles/skills` installs with `npx skills add … --agent '*'` (and `--all`, which implies the same), the skills CLI counts OpenClaw among the agents it fans out to, and it `mkdir`s the directory it links into. So every run of the skills role recreates `~/.openclaw/skills` on every host — the nightly sweep would have undone any manual removal by the next morning, exactly as it undid Q134's. The attribution is mine and is dated rather than inferred: on mac-mini-m2 the directory's mtime is 02:17:51 with `typesafe-ai` and `unslop` links written at 02:18, matching this session's role run, and on macbook-air and mac-studio-m3 the newest link is `typesafe-ai` at 02:31/02:32, matching the Q141 rollout minutes earlier. This also retires the "unidentified fleet-wide actor" framing carried in project memory for the earlier vanishing-directories sighting — at least for this half, there is no mystery actor. `agent-sync` is a second, independent source of the same effect: its compiled-in registry still lists openclaw as a target (`registry.rs:336`, `Skills::FanOut(".openclaw/skills")`), and `agent-sync status` reports `openclaw (.openclaw/skills) 114 linked` alongside a `missing openclaw-diagnose — not linked yet`. So a durable removal needs both tools to stop treating OpenClaw as an installed agent, not another `rm -rf`; in the skills role that means giving up the `--agent '*'` fan-out or naming agents explicitly, which is a wider change than this question. The farms are inert in the meantime — symlinks only, no OpenClaw binary on any host since Q52-Q54 — so the cost of leaving them is noise rather than risk, and Q142's 112 adoptions added links to directories the role was already repopulating nightly regardless.
**Outcome:** raised
**Ref:** 2529d62

## Q144 — interactive/graphify-instruction-scoped — deviation

**Question:** `~/.agents/AGENTS.md` tells every host "Questions go to the graph first… run `graphify query` before grepping the vault", and `~/.claude/CLAUDE.md` routes `/graphify` to an installed skill. Both files are fleet-wide. The capability exists on two of seven hosts. Provision it everywhere, or scope the instruction?
**Options considered:** provision graphify fleet-wide (CLI + a built graph per host) / scope the instruction to the hosts that have it / leave it
**Chosen:** Scoped the instruction on all seven hosts, on the user's explicit call ("scope the instruction, don't chase the capability").
**Decided-by:** user
**Justification:** Measured on all seven before proposing anything: the `/graphify` skill, the `graphify` CLI and `graphify-out/graph.json` are **all three present only on mac-mini-m2 and macbook-air** and all three absent on the other five, and archs-mac-mini and macbook-pro-nickel carry no `llm-wiki` checkout at all — so on five hosts an agent obeying the instruction runs a command that does not exist. Provisioning was the expensive branch and not a one-liner: the CLI is a `uv tool` install of `graphifyy` (cheap), but `graphify-out/` is **gitignored — 28 MB, zero files tracked** — so the graph is a local build artifact that can never travel with the vault, and making queries work on five hosts means five graph builds plus two vault clones. Same shape as Q140's nickel Chrome rule: a fleet-synced instruction true on one machine, which is the precedent for scoping rather than chasing. **Applied surgically rather than by pushing one file.** mac-mini-m2's copy is 222 lines against 187 on the other six, ahead by an unsynced `cliproxy-key-routing` section, so a whole-file push would have propagated someone else's in-flight work; instead one anchored paragraph was replaced in place on each host, with a dated backup, and every other divergence left alone — verified as exactly 8 added lines per host and the note present once on all seven. The replacement script is idempotent (exits "already scoped" if the note is present) and refuses to touch a file whose anchor does not appear exactly once. The note names the two hosts that have it, records why the graph does not propagate, and ends with an explicit instruction **not** to install the CLI or build a graph to satisfy the section — the failure mode being an agent that reads "questions go to the graph first" and sets about creating one.
**Outcome:** applied
**Ref:** b787782

## Q145 — interactive/agent-sync-1-1-0-reinstall-verified — gate-resolution

**Question:** agent-sync 1.1.0 released and the user routed the fleet reinstall to the agent-sync session. Record that session's report as the outcome, or verify it independently from here?
**Options considered:** accept the peer's per-host report / re-run the reinstall from this session / stand down on running it and verify the resulting state independently
**Chosen:** Stood down from running it, verified the end state independently on all seven hosts, and proved the mechanism end to end.
**Decided-by:** claude
**Justification:** Two sessions upgrading the same seven hosts concurrently is the real hazard, so the reinstall was left where the user routed it — but a peer's report is not evidence, and **verifying it twice already paid off in this work**: two of my own code claims about Gemini's loader were wrong and were corrected by the peer, and one of the peer's branches (legacy-symlink pruning at `~/.gemini/GEMINI.md`) would have destroyed claude-mem's context block fleet-wide had it not been doubly guarded. Independent probe on all seven: `agent-sync --version` 1.1.0, `agent-sync status` exit 0, `context.fileName` = `["GEMINI.md", "../.agents/AGENTS.md"]` with GEMINI.md at index 0 (the element agent-sync must never occupy, since it is Gemini's own `save_memory` write target), the opencode `instructions` entry still the absolute path it already carried — correctly untouched on all three distinct homes (`frankdai`, `developer`, `archiebot`, `lume`) — `~/.codex/AGENTS.md` still a symlink, and **`~/.gemini/GEMINI.md` and `~/.config/opencode/AGENTS.md` still REAL files, not symlinks**, which is the specific regression that would have re-opened the claude-mem write-through hazard. Every claim held. **Then proved delivery rather than configuration**, which nobody had done: the deployed 0.46.0 bundle exports `setGeminiMdFilename` and `getGlobalMemoryPaths`, so both were driven directly against the real home and the real `settings.json` on mac-studio-m3 and archs-mac-mini — each resolved `~/.gemini/GEMINI.md` and `~/.agents/AGENTS.md` as global memory paths, and the loaded Commons carries the Q144 graphify note. That closes the loop from "the config was written" to "the instructions actually reach the model", which an exit code alone does not show. Nothing was hand-applied and nothing remains so: the Gemini leg is agent-sync's to own, which is why it was worth waiting for the release rather than writing the setting by hand when it was first proven.
**Outcome:** applied
**Ref:** 2f1b700

## Q146 — interactive/skills-explicit-agent-list — deviation

**Question:** `roles/skills` installs with `--agent '*'` (and `--all`, which implies it). Q143 left the resulting OpenClaw farm resurrection open, believing a durable fix needed agent-sync to change too. Does it?
**Options considered:** wait for an agent-sync change / name the agents explicitly in this role / keep deleting the directories
**Chosen:** Named the agents explicitly — `universal`, `claude-code`, `pi`, `hermes-agent` — in both install tasks.
**Decided-by:** claude
**Justification:** **Q143's premise was wrong and this corrects it.** agent-sync is not a second source: its `Agent::detected()` is `root_path(home).is_dir()`, so it fans out only into config roots that **already exist** and never creates one — verified against released 1.1.0, which does still list openclaw in its registry. The sole creator is this role: `'*'` is not "every installed agent" but **every agent in the CLI's registry** (`targetAgents = validAgents`), 78 of them as of 2026-09-18, and the installer `mkdir`s each directory it links into. So one change here is sufficient; no upstream change, no repeated `rm -rf`. **`universal` is load-bearing**: it IS the store (`.agents/skills`) and its `detectInstalled` is hardcoded `false`, so it is reached only by being named or by `'*'` — omit it and the store stops being populated, breaking both the symlink farms and the agents that read it natively. The flag is repeated per agent rather than comma-joined, measured rather than assumed: `--agent a,b` parses as the single name `a,b` ("Invalid agents: a,b") while repeating it yields two ("Invalid agents: a, b"). `--all` had to be restated as `--skill '*'` plus the agent list, since it is shorthand for `--skill '*' --agent '*' -y`. This also ends the perpetual `eve` and `promptscript` failures — both declare `globalSkillsDir: void 0`, so a `-g` install has no target — which is why the report task's failure list is now empty rather than permanently two entries long. **The user's archs-mac-mini exception survives untouched and for free:** `~/.openclaw` still exists there, so agent-sync keeps that farm populated by detection. Verified on mac-mini-m2: `~/.openclaw/skills` mtime unchanged at 02:34 across two full role runs that previously rewrote it every time, store still 163 with claude/pi/hermes farms at 167/163/164, **zero dangling links in any of the five directories**, and three consecutive playbook runs at `changed=0 failed=0`. **Not done:** removing `~/.openclaw` from the other six hosts, which is the irreversible half and is the user's call; until then the inert farms stay, they are simply no longer rewritten.
**Outcome:** applied
**Ref:** 2a2835f

## Q147 — interactive/adopt-keys-on-skill-md — deviation

**Question:** The Q142 adopt loop iterates every directory in `~/github.com/soulmachine/skills`. That now fails the whole play on `herdr-advisor`. Tolerate the error, or change what gets adopted?
**Options considered:** `failed_when: false` plus a report task, as the partial-install task does / adopt only directories that are actually skills / special-case the one name
**Chosen:** Key the loop on `SKILL.md` rather than on directories.
**Decided-by:** claude
**Justification:** Found by testing Q146, not reported — the role run failed and the cause turned out to be unrelated to the agent list. A directory is not a skill: upstream commit `5b3d509` "herdr-advisor: moved to OpenSWE/herdr-advisor" moved that skill to its own repo, and **`git` does not delete directories**, so an empty `herdr-advisor/.claude` husk stayed behind. Adopting the husk asks agent-sync to repoint the Commons away from where the skill now really lives, which it correctly refuses: `error: skills/herdr-advisor is already Sourced from …/OpenSWE/herdr-advisor/skills/herdr-advisor — remove the Commons link first if you mean to repoint it`, exit 1, play over. Q142's recorded check that "no host had a name collision" was true when written and stopped being true when the skill moved — which is the general hazard with a loop over whatever a third-party repo happens to contain. Tolerating the error was rejected because it would also swallow a **real** collision between two same-named skills, which is ambiguity a human must resolve rather than a husk to skip; keying on `SKILL.md` skips husks and non-skill directories (docs, CI config) by construction while leaving a genuine collision loud. Implemented as `find` with `patterns: SKILL.md`, `depth: 2`, adopting `item.path | dirname`. 29 skills adopt where 30 directories were tried; the husk is simply not a skill.
**Outcome:** applied
**Ref:** 2a2835f

## Q148 — interactive/openclaw-husk-removed-from-six — gate-resolution

**Question:** With Q146 stopping the recreation, remove `~/.openclaw` from the six hosts that do not run OpenClaw?
**Options considered:** leave the inert farms / remove on all seven / remove on six, keeping archs-mac-mini
**Chosen:** Removed on six, on the user's instruction; archs-mac-mini untouched.
**Decided-by:** user
**Justification:** This is Q134's removal made durable — it failed to stick the first time only because `--agent '*'` recreated the directory on the next play, which Q146 fixed at the source. Surveyed before deleting rather than trusting the premise, and **the survey is the reason this entry exists**: on the six, `~/.openclaw` held `skills/` and nothing else — 146-163 entries, **zero real files, zero links pointing outside the Commons, 0 bytes** — a pure husk whose removal destroys nothing, since every link's target lives in `~/.agents/skills`. On archs-mac-mini the same probe found **6.3 GB, 56,407 real files**, credentials, session transcripts and a live install across 30-plus top-level entries. The user's exception is not a preference to be tidied away; it is the one host where this directory is real. **The removal script guarded itself on content rather than on the host list**, refusing any directory containing a real file, a link outside the Commons, or any top-level entry other than `skills` — so a mis-addressed ssh could not destroy the live install. **That guard was load-bearing, because the guard I would have trusted was silently broken.** A hostname check written as `[[ "$h" == (#i)*arch* ]]` never fired: zsh's `(#i)` case-insensitivity flag requires `EXTENDED_GLOB`, and the script set only `NULL_GLOB`, so the pattern failed to match `archs-mac-mini` — verified afterwards by running all three forms side by side. archs-mac-mini was saved by the content guard alone, and the observable evidence at the time was misleading: the refusal message printed was the content one, which reads like success. Two independent guards on different properties is what made a silent failure a non-event rather than a 6.3 GB loss. Verified after: `~/.openclaw` absent on all six and intact on archs-mac-mini, `agent-sync status` exit 0 everywhere with openclaw no longer reported on the six and still reported on archs-mac-mini (it detects by root existence, so removing the root is what retires it), every store and Claude farm at its prior count, and **zero broken symlinks on any host** — confirming the links were leaves, not targets. The removed link lists are saved per host at `/tmp/openclaw-removed-<host>.txt`.
**Outcome:** applied
**Ref:** 057beef

## Q149 — interactive/skills-role-runs-agent-sync — deviation

**Question:** Installing and adopting fills the store, but no role ever fans it out. `roles/agent-sync` taps, trusts and installs the binary and stops. Should provisioning run `agent-sync sync`?
**Options considered:** leave it to the nightly sweep and to whoever remembers / run `sync` in `roles/agent-sync` right after install / run it at the end of `roles/skills`, once the store is final
**Chosen:** Added it to the end of `roles/skills`, gated on `agent-sync status`.
**Decided-by:** claude
**Justification:** The gap was invisible because the fleet is converged: fan-out is currently correct on all seven only because people and sessions ran `sync` by hand. A **rebuilt** host would install agent-sync and never invoke it, leaving the symlink farms unreconciled and the whole instruction wiring — codex's `AGENTS.md` symlink, opencode's `instructions` entry, gemini's `context.fileName` (Q139, Q145) — simply absent, with nothing failing to say so. This repo's own AGENTS.md already says to run `sync` "after adding or removing any skill"; no role did. Placed at the end of `roles/skills` rather than in `roles/agent-sync` because the store is not final until the installs and the Q142 adopt loop have run, and `roles/skills` already depends on `agent-sync` through its `meta/main.yml`, so the ordering holds for a single-role run too. **Gated on `status`'s exit code, which IS the state diff** — 0 when converged, non-zero with pending work — rather than on `sync`'s stdout, which prints the same reassuring lines whether or not it changed anything and would report a phantom change forever; the same rule this repo applies to `claude update`, `codex update` and `skills update`. The probe takes `failed_when: false`, not `ignore_errors`, since an unconverged host is an expected outcome rather than an error, and `check_mode: false` so the gate still means something in a dry run. **Both branches were exercised, not just the no-op one:** on a converged host the probe is `ok` and the sync `skipping` at `changed=0`; deleting one farm link (`~/.claude/skills/affix-domains`) drove `status` to rc 2, after which the role fired the sync, reported `changed=1`, and restored the link to `../../.agents/skills/affix-domains`; the following run returned to `changed=0` and `--check` passed clean. Testing only the converged path would have proven nothing — a gate that never fires looks identical to a gate that works.
**Outcome:** applied
**Ref:** ba0080d

## Q150 — interactive/unpinned-skills-removed-from-m2 — deviation

**Question:** The user asked to tidy away the 15 unpinned skills present only on mac-mini-m2. Remove all 15?
**Options considered:** remove all 15 / remove all but the ones the user's own instruction files name / leave them
**Chosen:** Removed 14; held `graphify` back.
**Decided-by:** claude
**Justification:** `graphify` is not an experiment like the others: `~/.claude/CLAUDE.md` opens with it, naming the skill **by path** (`~/.claude/skills/graphify/SKILL.md`) and instructing every agent to use it "before doing anything else" when the user types `/graphify`. Removing it would break a documented trigger and falsify the Q144 note this session propagated to all seven hosts stating that mac-mini-m2 has it — a coupled change to two instruction files, not a tidy-up. The other 14 are referenced nowhere: `openroutine`'s two mentions are to the scheduler and its tasks, never the skill, and it was only a symlink into an intact repo. Verified after: 0 dangling links in any of the five farms, store 163 -> 149, `/graphify` still resolves. **An error is recorded here because it cost content.** The intended safety net was a tarball of all 15 taken before deletion; it was written in the same compound command as the `rm`, and it silently produced an EMPTY archive. Cause: the names were held in a shell variable and passed unquoted as `tar czf $A $names` — **zsh does not word-split unquoted parameters**, unlike bash, so `tar` received one bogus filename rather than fifteen; its complaint went to `2>/dev/null`, which the same line had suppressed. The command even printed `contents: 0 top-level entries` and deletion proceeded regardless, because nothing gated the `rm` on the archive being non-empty. There were no APFS local snapshots to fall back on. Of the 14, nine keep a real copy elsewhere on disk — `openroutine`, `paseo`, `paseo-advisor`, `paseo-committee`, `paseo-handoff` and `domain-name-brainstormer` in their own repos, `paseo-help` and `paseo-plugin` in `~/.codex/skills`, `playwright-cli` in `~/.claude/skills` (all confirmed intact after the sync). **Four have no copy anywhere on this host**: `relationship-compatibility-analysis` and the three `source-command-cux-*` skills; `collab-canvas`'s skill content is gone though its `~/.local/bin/collab-canvas` CLI remains. Those five are recoverable, if at all, only from the network Time Machine destination. The empty tarball was deleted rather than left in place, since a 0-entry file named `skills-retired-*.tar.gz` reads as a backup and is worse than none. **The lesson is the ordering, not the quoting:** a destructive step must be gated on its safety net actually containing something, and the safety step is the last place to silence stderr.
**Outcome:** applied
**Ref:** 23e180b

## Q151 — interactive/skills-role-asserts-instruction-wiring — deviation

**Question:** Q149 made the fan-out reproducible, but nothing asserts the result. `agent-sync status`'s exit code cannot: of its seven instruction states, only `missing`, `import` and `legacy` are "actionable" and lift the code to 2 — `conflict` and `foreign` exit **0**. Should this repo verify the per-agent instruction wiring independently, and how deep?
**Options considered:** nothing, Q149's `status` gate is enough / hand-written per-agent checks (codex's symlink target, opencode's `instructions` entry, gemini's `context.fileName` with GEMINI.md at index 0) / reuse `agent-sync status --json` and treat the non-actionable states as failures / drive each agent's own loader to prove delivery
**Chosen:** Reuse `agent-sync status --json` as the surveyor; fail the play on any instruction state outside an allowlist of `linked`/`imported`. Detector in `roles/skills`, `fail` in `main.yml` post_tasks.
**Decided-by:** claude (user chose fail-over-report, config-depth-over-delivery, and fail-under-`--check`)
**Justification:** The hole is measured, not theoretical. Inducing it on mac-mini-m2 — moving the Commons to index 0 of gemini's `context.fileName` — produced `conflict gemini — the Commons is first in context.fileName, where the agent writes its own memories` and **rc 0**, so Q149's `rc != 0` gate skipped the sync and the play went green with gemini loading nothing. Upstream pins this deliberately (`tests/instructions.rs`, `a_conflict_does_not_keep_the_machine_permanently_dirty`), and it is not repairable by re-running: `instructions::apply()` ends `_ => Ok(())`, commented "Conflicts and Foreign links are no-ops". So this is a **detector, not a second repair**, and the failure message is a hand-fix pointing at plain `agent-sync status` — the `--json` document carries only `agent`/`state`/`actionable`, no path and no reason. **Not reimplemented per agent:** agent-sync already owns the registry naming each mechanism, and a hand-written copy here would go stale the moment one changed; this repo already cites that registry as the authority for agent detection. **The allowlist is fail-closed** — a state agent-sync adds in a future release lands outside it and fails loudly, rather than slipping through a blocklist written before it existed, the same posture as the `mac_is_always_on` battery gate. Scoped to the `instructions` array alone: `foreign` occurs on this fleet only under `mcp` and `hooks` (xapi, serena, plannotator — "not in the Commons — left alone"), and the fan-out families have their own `VariantIdentical` state that would turn a deliberate per-agent skill variant into a nightly failure. **rc is ignored on purpose**, not merely tolerated: `status` returns 1 for an unreadable third-party mcp or hooks file while still emitting a complete instructions array, so gating on rc would discard a good survey. **Both branches exercised**, per Q149's rule that a gate which never fires looks identical to one that works: converged → `ok=64 failed=0` with both report tasks and the `fail` skipping; damaged → the report task naming `{"agent": "gemini", "state": "conflict"}` and `failed=1`; restored byte-for-byte against a verified copy and back to green. `--check` passes on a converged host with the survey itself running for real (`check_mode: false`), and deliberately carries no `ansible_check_mode` gate — the repo has never used that variable, and a dry run reporting the host's true state is the point. A reviewer proposed narrowing the predicate with `rejectattr('actionable')` to make `--check` self-correcting; rejected because it would also stop reporting a `missing` that survived the sync, which is exactly the "repair, then fail if still wrong" case.
**Outcome:** applied
**Ref:** 7ec2a7d

## Q152 — interactive/commons-agents-md-provisioned-by-nobody — gate-resolution

**Question:** The Q151 survey returns **no items at all** when `~/.agents/AGENTS.md` is absent, which reads identically to "converged". Nothing creates that file: not agent-sync (no `fs::write` of `commons::INSTRUCTIONS` anywhere in its source; `init` only makes directories) and no role here (`grep -rn 'agents/AGENTS.md' roles/ main.yml` is empty). Should the empty survey fail, and should this repo provision the file?
**Options considered:** fail on an empty survey / report it and continue / add a role that writes a skeleton `~/.agents/AGENTS.md`
**Chosen:** Report it with a `debug` naming the likely cause; do not fail, and do not provision the file here.
**Decided-by:** claude
**Justification:** Failing would make **every freshly built host red forever**, since the Commons instructions file arrives from the openroutine `sync-agentsmd` task rather than from provisioning — a legitimate mid-setup state, not drift, and the same shape as the self-authored-skills report already in this role ("a legitimate state for a host that does not carry them"). Provisioning a skeleton here would give the fleet two writers for one file, and the hourly sync from mac-mini-m2 would overwrite it anyway. The asymmetry is deliberate and is the one place this check is not fail-closed, so it is written down rather than left to be rediscovered. The adjacent catastrophic case stays loud without extra code: if `~/.agents` itself is missing, `status` exits 1 and Q149's ungated `agent-sync sync` fails the play at role 23, well before post_tasks.
**Outcome:** applied
**Ref:** 7ec2a7d

## Q153 — interactive/selfauthored-skills-span-multiple-repos — deviation

**Question:** `~/.agents/AGENTS.md` now describes self-authored skills graduating out of the `soulmachine/skills` monorepo into their own OpenSWE-org repos, and two already have (`herdr-advisor`, `log-decisions`). The Q142/Q147 adopt loop walks exactly one hardcoded path. Should it follow them?
**Options considered:** leave it — the monorepo is the only managed home / glob `~/github.com/OpenSWE/*/skills` / declare an explicit list of skill-parent directories
**Chosen:** `skills_selfauthored_repo` (one path) became `skills_selfauthored_repos` (an explicit list of directories that directly contain skill directories), and `swe-workflow/log-decisions` was dropped from `skills_sources`.
**Decided-by:** claude (user chose clone-over-CLI for the duplicated skill)
**Justification:** Measured 2026-09-18: `herdr-advisor` was a hand-adopted symlink into `~/github.com/OpenSWE/herdr-advisor/skills/herdr-advisor` on **all seven hosts**, was in no `skills_sources` entry and carried no lock entry — so nothing in this repo created it and a rebuilt host would simply not have had it. That is the Q149 gap one level down: correct everywhere only because a human ran `agent-sync adopt`. An explicit list rather than a glob because the repo should state what it manages, and because every entry is then uniformly a directory whose children are skills — one `find` at `depth: 2` covers all three, verified returning 31 skills (29 monorepo + 2 OpenSWE). **`log-decisions` had two mechanisms at once:** the role installed it from `swe-workflow/log-decisions` while six of seven hosts carried the OpenSWE symlink, leaving only mac-mini-m2 with a CLI real directory that a `git pull` cannot reach — exactly what a Sourced symlink exists to prevent. The old source name still resolves (GitHub redirects the org transfer), so this was duplication rather than breakage. Dropping it strands nothing: `agent-sync adopt --dry-run` reports "would replace the identical Commons copy with the link" (it refuses only when contents diverge, and they are byte-identical), and `find-orphans.py` counts **real directories only** — "an entry that is a symlink belongs to agentstow" — so the orphan report that a removed source would otherwise trigger stops as soon as the entry becomes a link. Ordering makes that self-resolving inside one run: the adopt loop sits ~50 lines above the orphan scan. Roots are stat-filtered before `find` rather than passed blind, because a missing clone is a legitimate state on a host that does not carry it and `find` would otherwise warn on every run; the absent roots are named in words instead.
**Outcome:** applied
**Ref:** 8fce774

## Q154 — interactive/marketplace-add-gated-on-the-ledger — bugfix

**Question:** `claude plugin marketplace add` ran unconditionally for all four marketplaces on every play. After the `swe-workflow` org transfer it began failing the play outright. Gate it, migrate the stored declaration on every host, or tolerate the error?
**Options considered:** gate the add on the marketplace name already being in `known_marketplaces.json` / rename the source and `remove` + re-add on all seven hosts / `failed_when` tolerating the "network source differs" line / leave it and report
**Chosen:** Gated the add on the name being absent from the ledger, and corrected the source to `OpenSWE/swe-workflow` for hosts that have not registered it yet.
**Decided-by:** claude (user chose the ledger gate)
**Justification:** **`claude plugin marketplace add` is not idempotent across an upstream org rename**, which is what turned a harmless redundant call into a permanent failure. The evidence is the ledger's own timestamps: the four records were written at 13:08:15 / :19 / :21 / :24Z — four entries, in this loop's order, three seconds apart — so the role's own loop wrote them, and the `swe-workflow/swe-workflow` add followed GitHub's redirect and stored the **resolved** `OpenSWE/swe-workflow`. Every later run then asked for the old spelling, which Claude Code refuses ("its network source differs from the one declared for it in settings … the source must match"). Measured the same day: mac-mini-m2 already declared `OpenSWE/swe-workflow` and failed, while the other six still declared the old name — so they were one run from flipping and two from failing, and a bare rename in the role would have broken those six rather than fixed them. The gate fixes all seven without touching anyone's Claude config, because the ledger is keyed by marketplace **name**, which a source rename does not change. It also restores the rule the rest of this repo follows — do not re-run an installer whose state you can read — and the task was already slurping that exact ledger for its `changed` verdict, so nothing new is read. Rejected the `failed_when` tolerance because it keeps the pointless re-add and makes a genuine add failure read identically to this one. **Verified:** all four items `skipping`, the verdict task printing "already registered", and the play reaching `failed=0` where it had been `failed=1`. The ledger records still move during a play — the plugin install/update path and a live Claude Code session both refresh them — which is why the gate reads the name rather than trusting a timestamp.
**Outcome:** applied
**Ref:** 62649db

## Q155 — interactive/adopt-tolerates-a-lagging-clone — bugfix

**Question:** `agent-sync adopt` exits 1 with "already Sourced from … remove the Commons link first" when a host's `soulmachine/skills` clone still carries a skill that has since graduated to its own repo. Measured 2026-09-18, six of seven hosts are in that state. Should that fail the play?
**Options considered:** leave it failing — a duplicate name is ambiguity / tolerate that one refusal and report it / have the role `git pull` the monorepo clone / de-duplicate by name and prefer the OpenSWE root
**Chosen:** Tolerate that one refusal, report it with the `git pull` remedy, and keep every other adopt failure fatal through a new `fail` in post_tasks.
**Decided-by:** claude
**Justification:** **This was already broken before Q153 and I mis-scoped it.** Q147 keyed the adopt loop on `SKILL.md` to skip the empty husk `git mv` left behind, and I recorded the husk as isolated to mac-mini-m2 — true of the *husk*, and irrelevant to the six hosts whose clone predates the move and therefore still holds a real `herdr-advisor/SKILL.md`. Measured: m2 is at `5b3d509`, all six others at `111ac0b`, and `agent-sync adopt --dry-run` on the stale copy exits **1** on every one of them. So the skills role has been failing fleet-wide since the graduation, and the nightly sweep's `failed=0` test was catching it while I read the single-host husk as the whole story. The Commons link is already correct on all seven — it resolves to `OpenSWE/herdr-advisor` — so the refusal reports a clone wanting a `git pull`, not a decision needing a human, and failing the play leaves the 20 roles after `skills` unrun over a link that is right. Rejected pulling the clone from the role: it is the user's working repo, carries uncommitted skill edits, and no role has ever managed it. Rejected preferring a root by rule, which would silently pick a winner and hide the lag. The sentinel is **positive** — "remove the Commons link first" — because a negated match would swallow every other failure mode including the genuine same-name collision, which still routes to `fail`; the same-path no-op prints "nothing to do" and exits 0, so it never reaches the classifier. Classification happens after the loop rather than in `failed_when` because a looped `failed_when` cannot see the item's own `rc` in ansible-core 2.21 — "'rc' is undefined", measured, not assumed — which is the same constraint that shaped the pinned-skill install. `selectattr('rc', 'defined')` guards `--check`, where the command is skipped and the result carries no `rc`.
**Outcome:** applied
**Ref:** e8b8933

## Q156 — interactive/typesafe-role-scope — gate-resolution

**Question:** The ask was "a role named typesafe to install all tools based on the TypeSafe Jev model", with one upstream doc linked (fast-jev-compaction). "All tools" is open-ended: the ecosystem also holds a community MCP plugin for Claude Code, pi extensions, and MCP servers for Codex. Which set is the role's?
**Options considered:** fast-jev-compaction only / fast-jev-compaction + the claude-jev MCP plugin / every agent this repo provisions (pi-typesafe, pi-jev, typesafe-mcp for Codex as well)
**Chosen:** The two Claude Code plugins: `fast-jev-compaction@fast-jev-compaction` (function-hook compaction) and `claude-jev@claude-jev` (MCP, five `jev_*` tools). The official `typesafe-ai` *skill* is not added — `roles/skills` already pins it (Q141).
**Decided-by:** human
**Justification:** Surveyed the ecosystem (upstream docs index, two curated lists) and put the three tiers to the user, who chose the middle one. Both plugins declare a `sensitive` `apiKey` userConfig and fall back to `TYPESAFE_API_KEY` in Claude Code's environment, so they share one credential path; the wider tier would have added per-agent installers (pi, Codex) with their own idempotency stories for community projects with single-digit commits. Verified end to end after install: a `claude -p` session called `jev_ask` and got a typed noul probability back from `jev-1.13.0`, and the debug log shows the fast-jev hooks module registered on `session.compact` and `turn.complete`.
**Outcome:** applied
**Ref:** 8808274

## Q157 — interactive/typesafe-key-in-settings-env — tradeoff

**Question:** How does `TYPESAFE_API_KEY` reach the two plugins, and what does the role do on a host that has no key?
**Options considered:** the plugins' own `sensitive` userConfig via `claude plugin install --config apiKey=…` (keychain) / `settings.json` `env` map, as upstream's install doc shows / the `dotenv` role's `~/.zshenv` export alone / install the plugins regardless of the key
**Chosen:** Write `CLAUDE_CODE_ENABLE_FUNCTION_HOOKS=1` and `TYPESAFE_API_KEY` into `~/.claude/settings.json`'s `env` map (read-merge-write, `recursive=true`, `no_log` on the two tasks that carry the value), before the plugin install; gate the whole role on the key being non-empty, reporting why when it is not.
**Decided-by:** agent
**Justification:** The `env` map is what both upstream READMEs instruct and what the `claude-code` role already manages, so it matches the existing pattern; it reaches the in-process hook and the MCP child alike, since Claude Code exports its settings env into its own process (the debug log lists all three keys under `settingsEnv keys`). The keychain path was rejected on this fleet's own constraints: the login keychain is locked in the non-interactive ssh sessions the nightly sweep provisions from (the `-gw` wrappers exist for exactly that), and a value set through an install-time flag has no re-run path to rotate it. `~/.zshenv` alone was rejected because the dotenv role only guarantees the variable for *shells*; a GUI-launched Claude Code sees none of it, while the settings file follows Claude Code everywhere. The key is per-machine `.env` (gitignored, 0600, same as the Tailscale and GitHub secrets), so the role's gate has the same shape as those roles' — a host without a key installs nothing rather than a plugin that fails on every compaction — and the plaintext copy in settings is the same exposure `.env` and `~/.zshenv` already carry. Measured on 2.1.276 under Ansible (no TTY): neither plugin's userConfig prompt fired, no `pluginConfigs` block was written, and `claude plugin install` already set `enabledPlugins`, so the enable loop is a safety net for older builds. Idempotent on the second run (0 CHANGED) and clean under `--check`.
**Outcome:** applied
**Ref:** 8808274

## Q158 — interactive/claude-code-settings-mode-0600 — deviation

**Question:** The `claude-code` role writes `~/.claude/settings.json` with `mode: "0644"`. Once the file carries an API key, is that still right?
**Options considered:** leave 0644 / 0600 in both roles / 0600 in the typesafe role only
**Chosen:** 0600 in both roles.
**Decided-by:** agent
**Justification:** Measured 2026-09-18: Claude Code itself keeps the file at `-rw-------` (it rewrote it at 06:22 with that mode), so 0644 was already a disagreement with the tool before any credential was involved — the role loosened the file on every changed write and Claude Code tightened it again on its next save. Fixing only the new role would have left that flip-flop in place and, worse, exposed the key for the window between the two writers. Both writes now agree with what the CLI does; nothing else reads the file's mode. Cheap to reverse, and no other host-side consumer of the file was found.
**Outcome:** applied
**Ref:** 8808274

## Q159 — interactive/typesafe-key-fleet-rollout — irreversible-action

**Question:** After Q156–Q158 the key existed only in mac-mini-m2's `.env`, so the other six hosts would have taken the no-key branch tonight and landed the plugins on the *second* nightly sweep (the dotenv role rewrites `~/.zshenv` inside the same play the typesafe role reads the ambient environment in). Wait for that, or put the key on every host now?
**Options considered:** wait two nightly sweeps / append the key to each host's `.env` and let tonight's sweep do the rest / append the key, then run the dotenv and typesafe roles on each host now
**Chosen:** The third: appended the line to all six `.env` files over ssh, with the value piped on stdin rather than placed on any argv, then ran the dotenv role and — in a fresh login shell, the sweep's own form — the typesafe role on each.
**Decided-by:** agent
**Justification:** The user answered "what's next" twice after the plugins were listed as blocked on this one step, and a TypeSafe key is not host-scoped the way the tailnet-scoped Tailscale auth key is, so the same value belongs in every `.env` and the per-machine divergence CLAUDE.md protects does not apply. Cheap to reverse (delete one line per host) and no data was overwritten: each append was gated on the key being absent and `.env` was left at 0600. Before the rollout the no-key branch was exercised on m2 with the variable blanked — it reported and installed nothing, per Q149's rule that a gate which never fires looks identical to one that works. After it, every host reads: both marketplaces registered, both plugins installed and enabled, both env keys present, `settings.json` at 0600, no `pluginConfigs` written. Idempotency and delivery were then proven on macbook-air rather than on the host the role was developed on, since m2 is the sync source and cannot show lag: a second run reported 0 CHANGED, a `jev_ask` call through `claude-gw` returned a typed probability from `jev-1.13.0`, and that session's debug log shows the fast-jev hooks module registered on `session.compact` and `turn.complete` and the claude-jev MCP server connected. The extra CHANGED on mac-mini-2018 was the claude-code dependency moving it from 2.1.276 to 2.1.277, which the other five had already taken.
**Outcome:** applied
**Ref:** f7b5db3

## Q160 — interactive/mini-brew-cache-prune — irreversible-action

**Question:** Last night's sweep on mac-mini-m2 died in the homebrew role: three cask downloads (codex, chatgpt, cmux) failed with curl's "Failure writing output to destination". The data volume was at 100% with 4.2 GiB free and `~/Library/Caches/Homebrew/downloads` held 6.0 GiB. Free the space now, unattended, or report it?
**Options considered:** report only / `brew cleanup --prune=all` now and pre-fetch the three casks / also delete other caches (Google 3.4 GiB, ms-playwright 2.1 GiB, codex 1.4 GiB)
**Chosen:** `brew cleanup --prune=all`, then `brew fetch --cask codex chatgpt cmux` to prove the download step passes; nothing outside Homebrew's own cache was touched.
**Decided-by:** agent
**Justification:** The tap-trust warning in the same log block is a red herring — brew only *ignores* the untrusted taps, and none of the three failed casks lives in one. The failing writes were to the Homebrew download cache on a volume with less free space than one ChatGPT archive plus its extraction, so the disk is the cause, and the cache is the one thing on that volume that is Homebrew's to discard: every file in it is re-downloadable, and the sweep re-fetches whatever it needs. Freed 6.6 GiB (10 GiB free afterwards); the pre-fetch then succeeded for all three and left 9.5 GiB, so tonight's upgrade step has its downloads already in hand. The other caches belong to applications and the rest of the 425 GiB is the user's data, so what fills the disk is reported, not acted on. Note the sweep's failure was invisible by design until read here: the openroutine Run reports it, but the six other hosts' `/tmp/provision.log` files were lost to a macOS 27 reboot this morning, so their results for the same night are unknown.
**Outcome:** applied
**Ref:** 110fcf8

## Q161 — interactive/cmux-role-trusts-its-tap — gate-resolution

**Question:** The cmux role taps `manaflow-ai/cmux` but never trusts it, while the four sibling tap roles (cc-switch, moshi, multica-cli, agent-sync) each carry a guarded `brew trust`. Measured 2026-09-18: the tap is absent from `trust.json` on macbook-air, macbook-pro-nickel and dev-server-frank-lume, yet last night's sweep upgraded cmux to 0.64.25 on all three. Is the missing step a bug?
**Options considered:** leave it — the fleet is converged / add the same guarded trust step as cc-switch / trust every untrusted tap fleet-wide in the homebrew role
**Chosen:** Add the guarded trust step to the cmux role, in the cc-switch shape: read `brew trust --json v1`, run `brew trust --tap` only when the tap is absent from the ledger.
**Decided-by:** agent
**Justification:** The fleet is converged only because Homebrew grandfathers a tap that already has something installed from it — the mini's own warning lists exactly the untrusted taps with nothing installed and omits `xdevplatform/tap`, which has xurl. A fresh host has nothing installed, so the cask task would refuse with "Refusing to load ... from untrusted tap", the same failure the cc-switch comment records — a reproducibility gap of the Q149/Q153 kind, correct today only by accident. The gate reads the ledger the command itself documents, per "diff state, don't grep output". Both branches exercised: on the mini, where the tap is trusted, the role ran with 0 changed; on macbook-air, from a scratch copy run outside the repo (a `roles/` beside the working directory shadows `ANSIBLE_ROLES_PATH`, which silently ran the old role on the first attempt), the first run trusted the tap and the second reported 0 changed, with `trust.json` flipping from absent to present. The blanket option was rejected: the remaining untrusted taps (antoniorodr/memo, steipete/tap, yakitrak/yakitrak on the mini; openclaw/tap and openai/tools elsewhere) are hand-added and have nothing installed from them, so whether to trust or untap them is the user's call, not a role's.
**Outcome:** applied
**Ref:** 110fcf8

## Q162 — interactive/sweep-run-capped-by-idle-timer — gate-resolution

**Question:** Why did the 2026-09-18 02:00 sweep leave no report, and is the cause structural? The Run record reads `timed-out`, the daemon log says `went quiet for too long; killed the process group` at 02:16:48, and the Run's output holds only the header and Claude Code's connector warning. The three previous nights succeeded in 6.5, 12.4 and 6.8 minutes.
**Options considered:** treat it as a one-off from the full disk / raise `idle_timeout` in the daemon's config.toml / switch the task's agent to a streaming output mode so the pulse keeps beating / change openroutine to count something other than stdout as activity
**Chosen:** — (report; no config changed)
**Decided-by:** agent (to escalate)
**Justification:** Two causes, one acute and one structural, and only the acute one is settled. Acute: the daemon log carries six `No space left on device` errors between 02:03:01 and 02:03:26 that night — it could not create run directories for two other tasks or write its own schedule file — so the sweep agent, which had already launched the seven hosts, went silent on a disk with zero bytes free and was killed at the quiet ceiling; Q160 removed that cause. Structural: openroutine's pulse is `run::Activity`, stamped only by reads from the child's combined stdout/stderr pipe (`capture_output` in src/run.rs, `await_child` in src/daemon.rs), and `claude -p` writes nothing to that pipe between its opening warning and its final answer — tool output and Monitor events stay inside the agent's context. So for this agent the "idle" budget is in practice a **hard cap on total Run time of 15 minutes**, the runbook's "that printing is load-bearing" paragraph cannot help, and the three green nights were green because they finished under the cap. The same ceiling killed `x-timeline-domain-hunter` twice on 09-18 (18:18 and 19:18, each 15 minutes after its start). Per-task override is refused by design (src/task.rs: "`idle_timeout` is set machine-wide in config.toml, not per task"), so every remedy is either a machine-wide change to the user's own daemon or a change to its agent contract — the user's product decision, not a provisioning one. Nothing in this repo is wrong; the play itself was fine on the hosts that ran it.
**Outcome:** escalated
**Ref:** b09275f

## Q163 — interactive/mini-uv-cache-prune-blocked — gate-resolution

**Question:** With the mini's disk the cause of last night's failure, `~/.cache/uv` holds 49 GiB (45 GiB of unpacked wheel archives). `uv cache prune` — the tool's own command for dangling entries — timed out after 300 s waiting for the cache lock. Force it?
**Options considered:** `uv cache prune --force` / kill the lock holders first / leave it
**Chosen:** Leave it; report the lock holders.
**Decided-by:** agent
**Justification:** `lsof` names the holders: three `uvx … pyright-langserver` processes (Claude Code's Python LSP for open sessions, one alive since 09-15) and `uvx … chroma-mcp` (claude-mem's vector store, feeding every session on this host). `uvx` keeps the lock fd open for the life of the tool it launched, and `prune` also removes cached environments — the `environments-v2` tree those four processes are running from — so `--force` would ignore exactly the in-use check that protects them. Not catastrophic, but a live memory store is not something to yank unattended. The urgency is also gone: the data volume read 112 GiB free before the prune started, up from 9.4 GiB eight hours earlier, and nothing this session did accounts for more than the 6.6 GiB of Q160 — no local Time Machine snapshots exist now, so either the user, a peer session, or APFS purgeable reclamation freed the rest; the cause is unverified and stated as such. Both brew and uv caches regrow, so the number worth watching is the trend, not tonight's.
**Outcome:** applied
**Ref:** b09275f

## Q164 — interactive/q150-restore-abandoned — gate-resolution

**Question:** Q150 left five skills "recoverable, if at all, only from the network Time Machine destination". The user says to ignore it — there is no Time Machine. Close the restore option, and is the recorded loss still accurate?
**Options considered:** close it silently / close it and correct Q150's loss list / attempt some other recovery
**Chosen:** Closed, and the loss list corrected — three of the five were never lost.
**Decided-by:** user (to abandon the restore); agent (to verify the list before recording it as final)
**Justification:** The restore option is gone by the user's decision: no Time Machine destination exists, so the five items Q150 named have no backup to come back from and the question is settled rather than deferred. But recording that as a five-item loss would have been wrong. Measured 2026-09-19: `source-command-cux-status`, `source-command-cux-support` and `source-command-cux-usage-refresh` are all present again in `~/.agents/skills` and `~/.claude/skills`, as **real directories created 09-19 02:03** — during the nightly sweep — and they appear nowhere in `~/.agents/.skill-lock.json`, so the skills CLI did not fetch them. Their owning tool regenerates them: `cux` is installed at `~/.local/share/mise/installs/node/lts/bin/cux`, and the `source-command-*` prefix is how it registers its own slash commands as skills. A tool-generated skill is not data loss at all — it was reconstituted by the next run of the thing that writes it, with no action from anyone. What is genuinely, permanently gone is **two**: `relationship-compatibility-analysis`, which exists nowhere on this host, and `collab-canvas`'s skill content, whose `~/.local/bin/collab-canvas` CLI survives but whose SKILL.md does not. Neither is referenced by any role, instruction file or task here. The Q150 lesson is untouched by this — the empty-tarball ordering bug was real and cost the two that did not regenerate; the correction narrows what it cost, and records that a skill's regenerability, not its backup, is what decided the difference.
**Outcome:** applied
**Ref:** 5f5f325

## Q165 — interactive/typesafe-ai-skill-moves-to-typesafe-role — deviation

**Question:** The ask was to add `typesafe-ai/skills` to the `typesafe` role. That skill is already installed — `roles/skills` pinned it in `skills_sources_partial` (Q141), and Q156 recorded it as deliberately not this role's. Add a second installer, or move the one that exists?
**Options considered:** add the install to `typesafe` and leave the pin in `roles/skills` (two roles refreshing one store directory) / move it: install in `typesafe`, record it in `roles/skills` as foreign / decline as already installed
**Chosen:** Moved. `roles/typesafe` now installs it, and its entry in `roles/skills` went from `skills_sources_partial` to `skills_sources_foreign`.
**Decided-by:** agent
**Justification:** Declining was wrong — the ask is about *which role owns it*, and the answer Q156 gave is the one being revised. Duplicating was worse: two roles would run `skills add` on the same source in one play, and a name that broke upstream would then be reported twice while `find-orphans.py` counted the directory as accounted-for by whichever list still held it. `skills_sources_foreign` exists for exactly this shape and already carries `herdrdev/herdr`, which `roles/herdr` installs for the same reason — the skill documents the tool the role installs. Two calls the ask did not settle, both argued from this repo's own precedent: (1) **the skill sits outside the API-key gate.** The role's gate says a plugin that can never reach Jev is noise, but a SKILL.md is guidance for writing code against TypeSafe and is useful before a key exists, and `roles/skills` installed it unconditionally on all seven hosts — gating it would have silently narrowed where it lands, so only the plugin half still skips and the no-key message was reworded to say so. (2) **a broken pin is `failed_when: false` plus a report, not a play failure.** `typesafe` is role 31 of 44; failing there would stop 13 later roles — `skills`, `herdr`, `hermes`, `ponytail`, `claude-mem` among them — on every nightly sweep until someone edited a line, which is the blast radius `roles/skills/tasks/main.yml` explicitly refuses for its own pins. No `creates:` guard, because re-running the installer is the only thing that pulls upstream edits down (the lesson that role opens with); the verdict is a `find … get_checksum` either side of the call, carried on the second `find` rather than a `debug` whose verdict the `minimal` callback would swallow. The four agents are named rather than `--agent '*'`, mirroring `skills_agents` — which also makes a standalone run self-sufficient, since the `agent-sync sync` that would otherwise fan the store out runs seven roles later. Verified on mac-mini-m2: `ansible-lint` clean on both changed roles, and `ansible localhost -m include_role -a name=typesafe` reported **0 changed** with the installer at rc=0, writing `~/.agents/skills/typesafe-ai` plus symlinks for Claude Code, Pi and Hermes Agent — the same four targets the skills role produced. Upstream still ships exactly one skill (`-l`, 2026-09-19), so the pin filters nothing today and exists for what it does later. Not yet on the fleet: the other six hosts get it from tonight's sweep once this is committed and pushed.
**Outcome:** applied
**Ref:** bb85e6f

## Q166 — interactive/cua-role-permissions-gate — gate-resolution

**Question:** `/plan` asked for a new `cua` role: install `cua-driver` via its curl one-liner, then install `jev-use` per `docs/.../driver/jev-use.mdx`. That doc's own "Step 1: Verify Cua Driver" says permissions readiness is `accessibility`/`screen_recording` booleans that must both read `true` — but running `cua-driver permissions status --json` for real on this host (cua-driver was already installed here) returned a different shape entirely: `{"daemon_running": false, "reason": "no CuaDriver daemon is running under the driver's own identity (com.trycua.driver), so its real TCC status can't be read from this process. Run \`cua-driver permissions grant\` to grant + verify.", "status": "unknown"}`. How should the role decide "ready," and should it try to grant the OS permissions itself?
**Options considered:** gate on the doc's stated `accessibility`/`screen_recording` fields (never matches what the tool actually emits) / gate on the observed `status` field, treating anything but `"granted"` as not-ready / drive the OS consent flow unattended (launch the daemon under its own identity, click through Accessibility/Screen Recording prompts) and only then re-check
**Chosen:** Gate on `(permissions status --json).status == "granted"`. Anything else — including the observed `"unknown"` — fails the play with the exact remedy the tool itself names (`cua-driver permissions grant`) plus the raw JSON, and does not touch the git-clone/`uv sync` steps. No attempt to launch the daemon or drive the consent dialogs from the role.
**Decided-by:** agent
**Justification:** The doc's assumed schema is unusable as written — real output has no `accessibility`/`screen_recording` keys at all when the daemon isn't running under its own launchd identity; `status: "unknown"` is the only field verified against live output, so `"granted"` is inferred by symmetry with the tool's own enum-style summary field, not copied from a granted-state sample (none was reachable in this session — granting requires clicking through real macOS TCC dialogs). Auto-driving those dialogs was rejected the same way the `tailscale` role rejects it for its Network Extension toggle (`CLAUDE.md` — Tailscale role specifics): `ansible.builtin.pause` and any scripted click-through degrade silently or hang non-interactively, so the existing house pattern is fail loud with the literal remedy command, which this role now matches. Also decided in the same pass, same root question of where "install" ends: the doc's Step 1 additionally lists Chrome-installed and screen-unlocked as preconditions, but those gate *running the live example*, not installing it — a provisioning run (including over SSH, screen locked) can legitimately precede either, so the role does not check them. Verified live on Franks-MacBook-Air: `~/.local/bin/cua-driver` already present (installer's `creates:` skip confirmed idempotent), `ansible-lint` clean, `ansible localhost -m include_role -a name=cua --check` correctly skips the already-installed binary, reads real status, and fails with this exact message since permissions aren't granted on this host yet.
**Outcome:** applied
**Ref:** 2dfdc87

## Q167 — cua role — deviation

**Question:** Fanning the `cua` role out to the fleet exposed that `cua-driver permissions status --json` does not have one stable schema, as Q167's predecessor (Q166) assumed. On mac-mini-m2, mac-mini-2018, mac-studio-m3, archs-mac-mini and macbook-air (daemon not running under its own identity, `com.trycua.driver`) it reports `{"daemon_running": false, "reason": "...", "status": "unknown"}`, matching what Q166 was based on. But on dev-server-frank-lume — where the daemon *is* running and permissions are genuinely granted — the real output carries no top-level `status` field at all: `{"accessibility": true, "screen_recording": true, "direct_capture_error": null, "direct_capture_status": "not_checked", "screen_recording_capturable": null, "source": {...}}`. Gating on `.status == "granted"` (Q166's design) read the missing `status` key as `"unknown"` and reported lume as *not* granted even though it plainly was — a false negative on the one host that was actually ready to proceed past the gate. How should the gate be fixed to handle both observed shapes correctly?
**Options considered:** keep the `status`-enum gate and special-case the second shape / gate directly on `accessibility` and `screen_recording` booleans, defaulting each to `false` when absent / probe the daemon's running state first and branch the whole task list on it
**Chosen:** Gate on `(status.accessibility | default(false)) and (status.screen_recording | default(false))` directly, dropping the `status`-enum check entirely. This correctly falls through to "not granted" when those keys are absent (the daemon-not-running shape) and correctly reads the real booleans when the daemon is running (both true on lume, so the gate now passes there).
**Decided-by:** agent
**Justification:** A single boolean check subsumes both observed shapes without branching on which one is in play — no need to first probe `daemon_running` separately, since a missing key already defaults safely to `false`. This directly matches the doc's own original description of the readiness condition (`accessibility`/`screen_recording` both `true`), which Q166 had discarded as "unusable as written" from only having seen the daemon-not-running shape; the fleet run supplied the missing granted-state sample and showed the doc's original field names were right all along — only the enum-based `status` gate Q166 substituted for them was wrong.
**Outcome:** applied
**Ref:** a8ba3e4
**Supersedes:** Q166 — gate design corrected after real granted-state output from dev-server-frank-lume contradicted the `status`-enum assumption

## Q168 — fleet-github-pat — deviation

**Question:** Rolling one all-scopes classic PAT out to the fleet, `setup_github.sh` refused to run on every host: `Error: GITHUB_TOKEN is missing scopes: user:email read:user` — against a token that demonstrably had both capabilities (`gh api /user/emails` and `gh api /user --jq .name` both returned data). Work around it per host, or fix the check?
**Options considered:** export the two child scopes onto the token (impossible — GitHub's UI offers `user` as one checkbox and reports only what was granted) / bypass the check for this rollout / fix the scope comparison in the script
**Chosen:** Fixed the comparison. `x-oauth-scopes` lists only *granted* scopes, never the children a parent implies, so a PAT holding `user` reports `user` and not `user:email`/`read:user`. Added a `has_scope()` helper that splits the header on commas, strips spaces/tabs, and matches whole scopes with `grep -qx`; `user:email` and `read:user` are additionally satisfied by `user`.
**Decided-by:** agent
**Justification:** This was not a token problem — it was a gate that no all-scopes token could ever pass, which means the `github` role has been inert on **every** host for as long as the fleet PAT has been the four-scope one: the role's `rescue:` block catches the non-zero exit and downgrades it to a debug message, so each nightly sweep printed a warning and moved on while SSH key registration silently never happened. That is why `mac-mini-m2`'s ed25519 key was registered as a *signing* key but not an *auth* key, and why `dev-server-frank` had no signing config at all. Fixing the check is the root-cause fix; bypassing it would have left the next host to rediscover the same wall. The rewrite also closes a latent false-positive the old `grep -qF "$s"` carried: `user:email` contains the substring `user`, so a token granted only the child would have passed a requirement for the parent. A five-case self-check (parent-only, children-only, the old under-scoped PAT, the substring trap, and the live header) drove out one bug in the fix itself before it shipped — the first draft used `tr -d '[:space:]'`, which deletes newlines too and collapsed the candidate list into a single unmatchable line, failing closed on every input.
**Outcome:** applied
**Ref:** 756c0ad

## Q169 — fleet-github-pat — gate-resolution

**Question:** The fleet's shared classic PAT had only `gist, read:org, repo, workflow`. Replacing it raised four calls the ask did not settle: which hosts are in scope, what expiry, what to do about `archs-mac-mini` (a different GitHub identity), and whether to prune account keys matching no live host.
**Options considered:** per-host tokens / one shared PAT with a bounded expiry / one shared PAT with no expiry; include or exclude `archs-mac-mini`; prune orphaned keys or leave them
**Chosen:** One classic PAT, all 21 scopes, **no expiration**, on eight hosts (`mac-mini-m2`, `macbook-air`, `mac-mini-2018`, `mac-studio-m3`, `dev-server-frank-lume`, `supermicro`, `dev-server-frank`, and `macbook-pro-nickel` when it returns). `archs-mac-mini` excluded and its copy of the soulmachine token to be stripped. Seven orphaned account keys deleted. `windows-zx8` untouched.
**Decided-by:** user (all four calls, via plan review); agent (execution order and the pre-delete proof below)
**Justification:** The shared-PAT architecture already existed — all eight reachable hosts carried the identical `ghp_U7qQ…` — so this was a scope-and-hygiene fix, not a re-architecture. No expiry was chosen against the agent's recommendation of one year, on the reasoning that unattended jobs (`openroutine`'s hourly `x-timeline-domain-hunter`) must not break silently; the tradeoff is recorded rather than argued again. `archs-mac-mini` is genuinely a different identity (`ArchAutoTech` / `tech@archauto.com`, its own `id_rsa` on no soulmachine list), so running `setup_github.sh` there would have registered its key on the wrong account and rewritten its git identity — but its `GITHUB_TOKEN` sits at `~/.zshenv:31`, *outside* the managed block and absent from its `.env`, and with that line gone `gh auth status` reports its ArchAutoTech keyring credential already invalid. Stripping therefore has to be preceded by a real `gh auth login` there, which needs a browser and is left to the user. Two ordering constraints were forced by the data rather than chosen: **`supermicro` had no ed25519 key at all**, and `setup_github.sh` only generates one when *no* key of any type exists — it has `id_rsa`, so without generating first the script would have re-registered the RSA key that Q169 was about to delete; and its RSA key was its **only** registered credential, so deletion had to wait on proof. Before removing either RSA entry, `ssh -o IdentitiesOnly=yes -i ~/.ssh/id_ed25519 -T git@github.com` was run on both `supermicro` and `mac-mini-m2` and authenticated on the new key alone. The orphan set was re-derived from live data (every host's actual `*.pub` diffed against both account lists) rather than from the inventory taken during planning; that rerun correctly flagged `windows-zx8` and `macbook-pro-nickel` as unmatched *only* because those hosts were unreachable, and both were retained. `macbook-air` was a second trap: its `GITHUB_TOKEN` lived **inside** the dotenv-managed block but had gone missing from its `.env`, so the ordinary "edit `.env`, re-run the role" path would have regenerated the block without it and silently unset the token on that host. End state verified on all seven reachable hosts: new token live in a non-interactive shell, `gh api /user` → `soulmachine`, `admin:public_key` + `admin:ssh_signing_key` present, `ssh -T` authenticated, and a real empty commit verifying as `Good "git" signature`. Account now holds 9 auth and 9 signing keys — one pair per host, no duplicates. The old PAT is **not yet revoked**: `macbook-pro-nickel` is offline and still holds it, so revocation is gated on that host being reprovisioned.
**Outcome:** applied
**Ref:** 756c0ad (journal only; the rollout itself was host-side, with no repo change)

## Q170 — fleet-github-pat — gate-resolution

**Question:** Q169 gated revocation of the old PAT on `macbook-pro-nickel`, which was offline. It came back 2026-09-22. Does anything still depend on the old token?
**Options considered:** revoke immediately / sweep for remaining copies first, then revoke
**Chosen:** Swept first. `macbook-pro-nickel` is now on the new token with both key types registered and a verified signed commit, so all eight in-scope hosts are complete. A fleet-wide grep for the old token's literal value across `~/.zshenv`, `~/.zshrc`, `~/.zprofile`, `~/.bashrc`, `~/.profile` and each `.env` finds it in exactly one file: `archs-mac-mini:~/.zshenv`. Revocation is therefore safe for every in-scope host and is now gated solely on Q169's archs-mac-mini step, not on this repo.
**Decided-by:** agent
**Justification:** `macbook-pro-nickel` turned out to be a third layout, distinct from both the managed-block hosts and the no-checkout Linux ones: its `GITHUB_TOKEN` was a hand-written `export` at `~/.zshenv:35` — *after* the managed block (which ends at line 29) — and absent from its `.env`. Simply adding it to `.env` and re-running `dotenv` would have looked like it worked and done nothing: the block regenerates at line ~29 and the stray line at 35 re-exports the old value afterwards, last assignment winning. So the stray line was deleted (guarded on `line > block_end`, `zsh -n` validated) and the token added to `.env`, which normalises the host onto the same convention as the rest of the fleet. That makes three distinct pre-existing layouts found across nine hosts for one variable — inside the block (five hosts), outside it (`macbook-pro-nickel`, `archs-mac-mini`), and no checkout at all (`supermicro`, `dev-server-frank`) — which is the argument for the rotation procedure now written into `~/.agents/AGENTS.md` rather than left as folklore. Deliberately **not** done here: removing the dead token line from `archs-mac-mini`. Revoking the PAT kills `gh` on that host either way, but Q169 requires a working `ArchAutoTech` credential to be restored there first, and that needs an interactive browser login the agent cannot perform.
**Outcome:** applied
**Ref:** 756c0ad (journal only); rotation procedure in `~/.agents/AGENTS.md` §GitHub authentication (fleet)

## Q171 — interactive/always-on-only-roles — deviation

**Question:** Should `mac_is_always_on` keep coming from ioreg's `BatteryInstalled` field, or be derived from the model family alone?
**Options considered:** keep the fail-closed battery gate (install only where the field reads `No`, plus the VM exception) / family rule with a final `false` branch, as literally typed (only VMs qualify; the m2, archs and studio minis would lose `hermes`) / family rule with a final `true` branch (VM → true; `mac_family` starting with `MacBook` → false; everything else → true)
**Chosen:** The family rule with a final `true` branch: `mac_is_always_on = mac_is_vm or not mac_family.startswith('MacBook')`. The ioreg probe and the `mac_battery_installed` fact are deleted; the hermes/ponytail skip messages now name only `mac_family`.
**Decided-by:** human
**Justification:** The user specified the rule. Its last branch read "fale"; taken literally it would have made the MacBook test dead code, so the agent asked and the user confirmed `true`, with the consequence stated up front. That consequence is the one verdict that changes, measured on all seven hosts the same day: franks-mac-mini-2018 (Intel, no battery node) moves from skip to install and gains `hermes` and ponytail's Hermes half; every other host keeps its verdict. The gate is now fail-open — an unknown non-MacBook family installs — which is exactly the property Q26 chose against; this entry reverses that on the user's call. The VM branch is redundant today (no VM's family starts with "MacBook") and is kept because the rule was asked for in that shape.
**Outcome:** applied
**Ref:** 8c64c38
**Supersedes:** Q26 — fail-closed battery predicate replaced by the family rule; Q27 — VM exception now redundant, kept as a branch of the new rule

## Q172 — interactive/always-on-only-roles — deviation

**Question:** Hermes `27c02f632` (pulled by the hermes role on 2026-10-04) began rejecting plugin manifests that do not declare the Agent Plugins `$schema`, and ponytail's `plugin.json` declares none. The ponytail role's Hermes install tolerated only the scanner block, so the role now failed on every always-on host — five of them since Q171 — stopping the rest of that host's play in the nightly sweep. Fail, or tolerate?
**Options considered:** leave it failing until upstream ponytail adds the field / tolerate this specific error in `failed_when`, as the scanner block already is / disable the Hermes half of the role
**Chosen:** Tolerate it. `failed_when` also passes when stdout matches `Agent\s+Plugins\s+schema`, with a separate debug task explaining the refusal; the scanner-block report is narrowed to fire only on its own message. Any other error still fails.
**Decided-by:** human
**Justification:** The agent recommended tolerating it after confirming the cause in Hermes's source (`hermes_cli/agent_plugins.py` raises when `$schema` is not the 1.0.0 URL; both refusals print through the same `_fail(console, …)` path to stdout, so stdout is where to match) and in ponytail's upstream manifest (`{"name": "ponytail"}` only). Nothing local can make the install succeed, the install is already retried on every run, and it will land unattended once upstream adds the field — the same shape and reasoning as the scanner-block tolerance. The match allows any whitespace because Rich wrapped the line at 80 columns in the observed output, splitting the phrase. Verified on mac-mini-m2: the role exits 0 and reports the refusal, and a second run changes nothing.
**Outcome:** applied
**Ref:** b03fc9f

## Q173 — interactive/always-on-only-roles — deviation

**Question:** The user asked for an issue on DietrichGebert/ponytail requesting the Agent Plugins `$schema` in its root `plugin.json`, to unblock the Hermes install Q172 tolerates. File it?
**Options considered:** file the issue as asked / do not file it, and point at the Hermes-side fix instead
**Chosen:** —
**Decided-by:** agent (escalated to the user)
**Justification:** A search before filing found the request already made and already reversed upstream. ponytail#925 reported the same Hermes refusal and was fixed by ponytail#744, which added the field; the owner then removed it again in ponytail#1021 (merged 2026-10-04) because with it Codex, VS Code and Qwen load ponytail as an Agent Plugin, which carries no hooks — so ponytail's ruleset never reaches the model there. Codex is one of the agents this repo's `ponytail` role installs into, so the request would break this fleet if granted. The fix the owner and the #925 thread point at is Hermes-side: NousResearch/hermes-agent#125937 (open, tracking #125927) lets a native `plugin.yaml` win over a foreign `plugin.json`. Filing is a public, outward-facing action whose premise turned out to be wrong, so it waits on the user. This entry also corrects Q172's claim that the install lands "once upstream adds the field": it lands once hermes-agent#125937 merges; the role's comment, its report message and CLAUDE.md now say so.
**Outcome:** escalated
**Ref:** 49f66c7

## Q174 — interactive/always-on-only-roles — gate-resolution

**Question:** Q173 escalated whether to file the ponytail `$schema` issue after finding that upstream had removed the field on purpose. What instead?
**Options considered:** file the ponytail issue anyway / comment on the Hermes-side fix, NousResearch/hermes-agent#125937, with this fleet's reproduction
**Chosen:** Commented on hermes-agent#125937; no ponytail issue was filed.
**Decided-by:** human
**Justification:** The user chose the Hermes PR after seeing that ponytail#1021 removed the field to keep hooks working in Codex, VS Code and Qwen. The comment adds what the PR's own test lacked, the real ponytail tree: the PR's `plugins_cmd_install.py` change applies cleanly on Hermes `27c02f632`, and `_refuse_unavailable_portable_plugin("ponytail", tree)` on a fresh ponytail clone (v4.12.0) raises the schema error unpatched and passes patched. This was run from a /tmp copy of `hermes_cli` with the installed checkout behind it on `PYTHONPATH`, so neither the installed Hermes nor `~/.hermes` was modified. Only the install check was tested, not a full install, because Hermes's entry point drops `PYTHONPATH` and a full patched run could have written to the real `~/.hermes`. The comment says so.
**Outcome:** applied
**Ref:** https://github.com/NousResearch/hermes-agent/pull/125937#issuecomment-5988289846
**Supersedes:** Q173 — escalation resolved by the user

## Q175 — interactive/paseo-npm — deviation

**Question:** The user asked for the paseo role to install `npm install -g @getpaseo/cli` instead of the Homebrew cask. How far should that reach, and what should happen to what is already on the fleet?
**Options considered:** cask removed, left in place, or kept beside npm / mise's `npm:@getpaseo/cli` 0.8.0 pin removed by the role, by hand, or kept / LaunchAgent restarted with `kickstart -k` or reloaded with bootout + bootstrap / `tags: always` on host-facts, or relying on tag inheritance
**Chosen:** Branch on `mac_is_always_on`. MacBooks keep the cask (Paseo.app). Always-on Macs and non-macOS hosts get the npm CLI and daemon, and the cask is uninstalled. The role removes the mise pin on every host. When anything changes, the role migrates the hand-written `sh.paseo.daemon` LaunchAgent from `paseo daemon start --foreground` to `paseo daemon run` and reloads it, waiting for bootout to finish. No `tags: always`.
**Decided-by:** human
**Justification:** The user chose the split and the pin removal (AskUserQuestion, 2026-10-04). Testing on mac-mini-m2 forced the LaunchAgent work, which the user had not been asked about. Paseo 0.10 removed `--foreground`, and the agent on five hosts had survived only because the 0.8.0 pin won on PATH. Removing the pin left the agent exiting 1 every 10s, so shipping the pin removal without the migration would have taken the daemon down on four more hosts at the next sweep. The role edits and reloads a plist it does not own. It never creates one, and it leaves an agent that is not loaded (exit 113) alone. First attempt: a bare bootout followed by bootstrap failed with rc 5 against a running daemon, because bootout returns before the roughly 6s graceful shutdown ends, and the agent was left unloaded until it was re-bootstrapped by hand. The task now polls `launchctl print` before bootstrapping. Verified on m2: an npm downgrade to 0.10.2 was reported changed, restored to 0.10.3 and reloaded the daemon onto 0.10.3, and the next pass was `changed=0`. `--list-tasks` and a `--tags agent-multiplexer --check` run show paseo's tag reaching `host-facts` through its meta dependency, so the host-facts comment that called for `tags: always` was wrong and has been corrected. Paseo.app is gone from the six non-MacBook hosts. mac-mini-m6 has no LaunchAgent, so once its cask goes no daemon runs there. That is flagged for the user and not built.
**Outcome:** applied
**Ref:** f4372ec, 67086b5

## Q176 — interactive/paseo-npm — deviation

**Question:** mac-mini-m6 is always-on but had no Paseo daemon, because the `sh.paseo.daemon` LaunchAgent was hand-written on five hosts and absent there. Should the binary go back to a mise pin, or should the role own the LaunchAgent?
**Options considered:** mise pin on the CLI / npm global plus a role-owned LaunchAgent / leave the agent hand-managed
**Chosen:** Keep the npm global. On always-on Macs the role installs `roles/paseo/files/sh.paseo.daemon.plist` and loads it whenever launchd doesn't have it, and reloads it on any change. The in-place `--foreground` rewrite from Q175 is gone.
**Decided-by:** human
**Justification:** The user chose this after the comparison. The pin and the LaunchAgent answer different questions: the pin supplies the binary and the agent supplies the daemon, so no pin would have given m6 a daemon. A pin also does not survive Node upgrades. The daemon starts its workers on the full path of the Node it booted on (seen in the process list), and the nodejs role's `mise upgrade node` deletes old versions by default (`mise upgrade --help` documents `--no-prune`). With the npm global, the paseo role sees the CLI go from absent to present after a Node upgrade and reloads the agent. With a pin nothing would. The plist is byte-identical to the three hand-written agents already migrated, so those hosts report `ok`. The trade-off the user accepted: an agent unloaded on purpose is loaded again on the next run. While building this, an octal `mode: "0755"` on `~/Library/LaunchAgents` widened m2's directory, which had not been 755. The original mode was not captured, so it was restored to 700, the only other mode on the fleet. The task now uses `mode: u+rwx`, because the fleet has both 700 and 755.
**Outcome:** applied
**Ref:** 2cd1058
**Supersedes:** Q175 — the role now owns the LaunchAgent rather than migrating a hand-written one in place

## Q177 — interactive/paseo-npm — tradeoff

**Question:** The paseo role confirmed only that launchd had `sh.paseo.daemon` loaded, which is how archs-mac-mini's daemon failed on every start for about a week while the role would have reported `ok`. When the daemon is down, should the role fail at once, only warn, or fail the play later?
**Options considered:** fail inside the role / report with a `debug` only / record it and fail the play from `main.yml` post_tasks
**Chosen:** Record and defer. After the load step the role polls `paseo daemon status --json` until `localDaemon` reads `running` (12 tries, 5 s apart, to cover a restart coming up), with `failed_when: false`, keeps the last state in a fact, and prints it for single-role runs. The post_task "Fail when the Paseo daemon is not running" then fails the play at the end.
**Decided-by:** agent
**Justification:** The user approved adding a health check; the mechanism follows the `skills` role's deferred pinned-skill failure. Failing in the role would stop the 11 roles after paseo (34 of 45) on every night the daemon is down. A `debug` alone would leave the sweep's recap at `failed=0`, which is the gap being closed. Verified that `until` with `failed_when: false` runs out its retries and continues with `failed=False`. A shim that made the status read report `stopped` produced 12 retries, the later moshi role still ran, and the play failed only at the post_task (`failed=1`). The healthy path is a no-op on m2 and m6.
**Outcome:** applied
**Ref:** 8fb7ab2

## Q178 — interactive/nightly-sweep — deviation

**Question:** The `cua` role failed the play outright when cua-driver lacked Accessibility or Screen Recording. It sits 28th of 49 roles, so one ungranted host skipped the 21 roles after it every night. The 2018 mini had stopped there on most nights since 2026-09-25, and on 2026-10-05 four hosts did, so none of them reached `hermes`, `ponytail`, `paseo` or `tailscale`. Keep the immediate failure, or defer it?
**Options considered:** keep failing in the role / defer the failure to `main.yml`'s `post_tasks` / downgrade it to a warning that never fails
**Chosen:** Defer it. The role records the message as the host fact `cua_permissions_missing` (defined only when a grant is missing) and prints it, and a new `post_task`, "Fail when cua-driver lacks its permissions", fails the play on it after every role has run.
**Decided-by:** human
**Justification:** The user picked this from the agent's recommendation. It is the split the `skills` and `paseo` roles already use for failures only a human can fix. The run still ends with `failed=1`, which the nightly sweep looks for, and still prints the `cua-driver permissions grant` instructions. A warning alone would have lost that signal. The role's own debug report covers a run of the role by itself, which never reaches `post_tasks`. One side effect: the jev-use clone and `uv sync` now also run on an ungranted host. Neither needs the permissions. Verified on mac-mini-m2: two real runs of the role (the second changed nothing), plus a scratch play with `-e cua_permissions_granted=false`, in which a stand-in later task ran and the play failed only in `post_tasks`. With the grant real, the same play passed.
**Outcome:** applied
**Ref:** 62324cd

## Q179 — fleet-github-pat — gate-resolution

**Question:** Q169 and Q170 left the old shared PAT (`ghp_U7qQ…`) unrevoked, pending archs-mac-mini, the last host holding a copy. Is anything still left to do?
**Options considered:** revoke it now / confirm it is already gone and close the item
**Chosen:** Already done; closed. No revocation was performed today.
**Decided-by:** agent
**Justification:** The user said on 2026-09-23 that the old PAT was gone from github.com/settings/tokens. It could not be re-checked there on 2026-10-05, because the user's Chrome is not signed in to GitHub and no API lists classic PATs. The fleet agrees. A hash-only scan on 2026-10-05 covered every startup file, its backups, the repo `.env` and the gh config on all ten hosts. The only live token is the current fleet PAT (`cf21d9c…`), which works as `soulmachine` everywhere. No file on any host starts with `ghp_U7qQ`. The two other tokens found, `d1c3ba9…` in old `.zshrc` backups on mac-mini-2018 and macbook-pro-nickel and `42a7ed0…` in a 2026-09-10 `.zshenv` backup on dev-server-frank-lume, both return 401. archs-mac-mini's `~/.zshenv` (rewritten 2026-09-24) no longer exports `GITHUB_TOKEN`, and its other files hold no token at all. One step from Q169 is still open: archs-mac-mini's keyring login as `ArchAutoTech` reports an invalid token, so `gh` there has no working credential until someone runs an interactive `gh auth login`.
**Outcome:** applied
**Ref:** —

## Q180 — interactive/nightly-sweep — deviation

**Question:** On 2026-10-05 the `cua` permission check failed on hosts whose grants were in place, because `cua-driver permissions status` only answers through a running daemon and nothing restarts one after a reboot. The role's `creates:` install also never updated, leaving the fleet on four versions (0.22.1 to 0.32.0); 0.28.2 could not report permissions through a daemon it had just started. How should the role keep the check readable and the driver current?
**Options considered:** a role-owned LaunchAgent that keeps the daemon up, as `paseo` does / start the daemon only when the check needs it / leave both as they were
**Chosen:** Start it when needed. Before the check the role reads `cua-driver status` and, if no daemon is running, runs `open -n -g -a CuaDriver --args serve`, the command cua-driver's own error message gives; the permissions read then retries for up to 30 s until the payload carries an `accessibility` key. Every run also does `cua-driver update --apply`, with `changed` taken from diffing `--version` before and after, as the uv role does. After a version change it runs `cua-driver stop` so the daemon restarts on the new binary, which the installer asks for.
**Decided-by:** human
**Justification:** The user chose the lighter option over the LaunchAgent and asked for the update with a version diff. It costs no permanent process with Accessibility and Screen Recording, but jev-use has no daemon after a reboot until the next run starts one. Measured on 2026-10-05: of the four failing hosts, m6 and macbook-air were granted with no daemon running, studio's 0.28.2 could not read its grants, and only mac-mini-2018 was really ungranted. Grants survive an update because CuaDriver is Developer ID signed (team YCK386LBJ7) and its designated requirement matches bundle id plus team, so a new binary keeps them; checked 0.28.2 to 0.33.4 on m2. `update --apply` exits 0 both when it updates and when it is current (`Already up to date.`), so its exit code cannot tell the two apart. `status` has no JSON form and 0.33.4 can print a telemetry notice first, so the role matches "daemon is running" anywhere in its output. Verified with two single-role passes each on mac-mini-2018 (0.22.1), mac-studio-m3 and archs-mac-mini (both 0.28.2): the first updated to 0.33.4 and started the daemon, the second reported `changed=0`, and both grants read true afterwards. On m2 a stopped daemon was started and the next pass reported `changed=0`.
**Outcome:** applied
**Ref:** 2632852

## Q181 — interactive/claude-mem-gateway — tradeoff

**Question:** claude-mem's observer authenticated with the Claude Code keychain login (`CLAUDE_MEM_CLAUDE_AUTH_METHOD: subscription`), which the worker reads from outside any interactive session. On mac-mini-m6 it read as signed out for hours, so nothing was saved. Every other playbook host was on the same setting with `claude-opus-4-8`. Move the observer to the fleet gateway, and on which model?
**Options considered:** re-run `/login` per host and stay on the subscription / route through CLIProxyAPI via claude-mem's own `~/.claude-mem/.env` / export `ANTHROPIC_*` from `~/.zshenv`
**Chosen:** The gateway through `~/.claude-mem/.env`, on `claude-sonnet-5-5` with tier routing off. The role now asserts `CLIPROXY_API_KEY` and `CLIPROXY_BASE_URL`, writes `ANTHROPIC_BASE_URL` and `ANTHROPIC_API_KEY` from them into that file (0600, `no_log`), removing any `ANTHROPIC_AUTH_TOKEN` line, and merges `CLAUDE_MEM_PROVIDER`, `CLAUDE_MEM_CLAUDE_AUTH_METHOD: gateway`, `CLAUDE_MEM_MODEL` and `CLAUDE_MEM_TIER_ROUTING_ENABLED: "false"` into `settings.json`, all before the install. The install no longer passes `--provider`.
**Decided-by:** human (gateway, model, fleet-wide, bypassing the quota guard); agent (dropping `--provider`, the order of the tasks)
**Justification:** The user asked for the gateway and Sonnet 5.5 everywhere. The `.env` route is the scoped form `~/.agents/AGENTS.md` requires: claude-mem strips `ANTHROPIC_*` from its own environment and hands that file's values only to the observer subprocess, while a global export would make pi abandon the gateway. Tier routing had been sending "simple" and "fast" work to haiku. Two installer behaviours (v13.31.0) set the shape, both measured on m6. First, `--model` is checked against an allowlist (haiku-4-5, sonnet-5, opus-4-8) unless the auth method is `gateway`, and the method is read from `settings.json` before `.env`, so the settings write must precede the install. Second, an explicit `--provider claude` runs the "local Anthropic Max" reset: auth back to `subscription`, `ANTHROPIC_*` blanked in `.env`, cloud sync cleared. Run that way, the install then failed on the model with the gateway already undone. Without `--provider`, a non-interactive install logs "keeping the configured provider (claude)", saves the model and leaves both files byte-identical (verified). Each install also stops the worker, which comes back at the next session start; that is unchanged. Verified on m6: lint clean; two runs of the role on the converged host changed nothing; on a scratch copy of the pre-change settings the first run changed two tasks (only the managed keys differed, file tightened to 0600) and the second none; the gateway log on mac-mini-m2 shows `host=mac-mini-m6 model=claude-sonnet-5-5` picks while observations are stored. The key is written as `ANTHROPIC_API_KEY`, not `ANTHROPIC_AUTH_TOKEN`, though the gateway accepts both headers (verified). claude-mem's quota guard aborts the observer once the serving account passes 95% of its five-hour window or 92-93% of a weekly one, and stands down only for a credential labelled "API key". Through the gateway that is the first account in the host's order, and the gateway moves on only once an account is actually rejected, so the guard would gap memory near every limit. The user chose to bypass it, as dev-server-frank's hand-made `.env` already did. The settings keep `gateway` regardless: under `api-key` the installer enforces the model allowlist again. Verified on m6 after the switch: the worker reports `API key (from ~/.claude-mem/.env)` and stored observations through `host=mac-mini-m6 model=claude-sonnet-5-5` picks. A rotated gateway key reaches this file only at the host's next play, since `cliproxy-tier` does not write it. Rolled out on 2026-10-05 by a single-role run on m2, macbook-air, mac-mini-2018, mac-studio-m3, macbook-pro-nickel and dev-server-frank-lume (two changed tasks each, then each host's `.env` key checked against its own `CLIPROXY_API_KEY`). archs-mac-mini, which m6 cannot reach, gets it from the nightly sweep. dev-server-frank runs no playbook and was already on the gateway with an API key in a hand-made `.env`; only its model and tier routing were set, by hand. supermicro has no claude-mem.
**Outcome:** applied
**Ref:** b05a60e, 2e01100

## Q182 — interactive/gateway-new-models — deviation

**Question:** `claude-fable-5-1`, `claude-opus-5-5` and `claude-sonnet-5-5` shipped. Should the fleet use them through CLIProxyAPI, and should the gateway-tier default move off `claude-opus-5`?
**Options considered:** add them as selectable only / also bump every gateway-tier default to `claude-opus-5-5` / also bump it to `claude-fable-5-1`
**Chosen:** Bump the default to `claude-opus-5-5` and keep the old IDs selectable. pi's payload here gets opus-5-5, sonnet-5-5 and fable-5-1 ahead of the existing three, with `defaultModel: cliproxy/claude-opus-5-5`. The other clients move by m2's scripts, not by this repo: `cliproxy-assert-pi` carries the identical list, and `cliproxy-tier-host.py` sets the opencode default, the omp `modelRoles.default` (after `omp models refresh`, since the cached catalog predated the two 5-5 IDs), the hermes default where it uses `custom:cliproxy`, and kimi's `cliproxy/{opus5.5,sonnet5.5,fable5.1}` entries, with `kimi-gw` on `cliproxy/opus5.5`.
**Decided-by:** human (default to opus-5-5); agent (keeping the old IDs, where each client is changed)
**Justification:** The gateway already served all three: it listed them on `/v1/models`, a live call to each answered, and every reachable host saw them over its tunnel. The only gaps were the clients' own pinned lists and defaults. The payload list and `cliproxy-assert-pi`'s list must stay identical, because the hourly assert compares the whole provider object and the nightly copy overwrites it, so the two would rewrite each other every hour (see Q81).
**Outcome:** applied
**Ref:** d12bc4c

## Q183 — interactive/gateway-clients — deviation

**Question:** Two clients were not on the gateway on some hosts. kimi on mac-mini-m6 had no `[providers.cliproxy]`, so `kimi-gw` there could not work. hermes on mac-mini-2018 and m6 still had the untouched example config: provider `auto`, an OpenRouter base URL, no key, and no sessions. It could not answer at all, and `cliproxy-tier` still reported it as `hermes=gw`. Should `cliproxy-tier-host.py` set these up?
**Options considered:** fix the two hosts by hand / have the tier script create what is missing on any host
**Chosen:** The tier script now does it. kimi: on a host with kimi but no gateway provider, it appends the same managed block the other hosts carry (a literal key, as everywhere else), then the 5-5 model aliases. A host with no kimi login and no `default_model` gets `cliproxy/opus5.5`. hermes: a config not on `custom:cliproxy` is switched with `hermes config set` (provider, default `claude-opus-5-5`, `providers.cliproxy` with `key_env`), and `model.base_url` is unset. The status line now says `NOT-gw` when that did not take. Also fixed: `backup()` kept only the last of several writes to one file in a run, losing the pre-run original. It now keeps the first.
**Decided-by:** human (do it); agent (in the script rather than by hand, `config set` over a regex rewrite)
**Justification:** `~/.agents/AGENTS.md` puts hermes in the gateway-only tier, so a hermes off the gateway breaks policy, and a script fix also covers future hosts. `hermes config set` keeps the 120 KB example file's comments; a scratch-copy test on 2018 kept all 1,765 comment lines. Verified: second runs on 2018 and m6 change nothing; the four hosts already on the gateway change nothing; one-shot calls from 2018 and m6 (hermes) and m6 (`kimi-gw`, `kimi`, the `sonnet5.5` and `fable5.1` aliases) appear in the gateway log as those hosts on the expected models. Known gap, not fixed: the script never rewrites kimi's stored key, so a key rotation leaves kimi on the old key until fixed by hand.
**Outcome:** applied
**Ref:** (this commit; the scripts land in `gateway/` with Q184)

## Q184 — interactive/gateway-scripts — tradeoff

**Question:** The m2 gateway scripts (`cliproxy-tier`, `cliproxy-tier-host.py`, `cliproxy-assert-pi`, `cliproxy-routing-sync`, `cliproxy-usage`) lived only in m2's `~/.local/bin`, with no history. Where should they be versioned?
**Options considered:** this repo / OpenSWE/cliproxy-key-routing / a new private repo
**Chosen:** `gateway/` in this repo. m2's `~/.local/bin/<name>` entries are now symlinks into this checkout.
**Decided-by:** human (version them, in this repo or the plugin repo); agent (this repo, symlinks)
**Justification:** This is the fleet-ops repo, and it already names these scripts (the pi role and the claude-mem task text). The plugin repo is about the Go plugin only. Both repos are public. The scripts hold no key: each host's key is read from its environment or from `~/.cli-proxy-api/host-keys.txt`, which stays out of git. Host names, port 8317 and the loopback aliases were already public here. Symlinks keep every caller working unchanged: the `com.cliproxy.assert-pi` launchd job, `cliproxy-tier`'s `$HOME/.local/bin` lookups, and PATH. Verified after the switch: `cliproxy-tier mac-mini-m2` changed nothing, `cliproxy-usage` and `cliproxy-routing-sync` ran, and a launchd kickstart of assert-pi exited 0.
**Outcome:** applied
**Ref:** (this commit)

## Q185 — interactive/nightly-sweep — deviation

**Question:** The 2026-10-06 sweep failed on every host that finished at the post_task for the `cursor/plugins` pins (`unslop`, `thermo-nuclear-code-quality-review`). Both skills still exist upstream; cursor/plugins#423 (2026-10-05) added a root `.claude-plugin/marketplace.json` that lists only `origin-apps`, and the skills CLI now discovers only the plugins that file lists (2 skills of 107). Drop the pins, or install them another way?
**Options considered:** drop both pins, as the failure message suggests for a withdrawn skill / pin each by its plugin subpath / wait for upstream to list every plugin in the root marketplace
**Chosen:** Pin by subpath: `cursor/plugins/pstack` for `unslop` and `cursor/plugins/cursor-team-kit` for `thermo-nuclear-code-quality-review`. `files/find-orphans.py` now keys pins by `owner/repo` and merges pins that share a repo.
**Decided-by:** agent
**Justification:** The skills were not withdrawn, so dropping them would remove two skills the user chose (Q88, narrowed by the partial list). A subpath is read as a plain directory, bypassing the marketplace file, and these are the exact `skillPath`s every host's lock already recorded, so nothing installed changes. The lock still records `source: cursor/plugins` after a subpath install (checked on m2), and the detector used to key pins by their literal source with a later pin overwriting an earlier one, so it would have called both skills orphans. The self-test gained a two-subpath case, which fails against the old keying. Verified with the skills role on m2: rc 0, no install failure, and the cursor skills are not reported. The two orphans it still reports (mattpocock `resolving-merge-conflicts`, archify `archify-review`) are upstream withdrawals unrelated to this.
**Outcome:** applied
**Ref:** 327c46f

## Q186 — interactive/gateway-key-copies — gate-resolution

**Question:** `cliproxy-tier` is meant to be the key-rotation tool, but Q183 found it never rewrote the gateway key stored in kimi's `config.toml`. A scan of every reachable host found one more such copy: `~/.claude-mem/.env`, which only the claude-mem role writes. The role runs at a host's next play, and never on dev-server-frank, whose file was made by hand. The other copies are already refreshed on every run (`~/.omp/agent/.env`, `~/.hermes/.env`) or are only references to `$CLIPROXY_API_KEY` (pi, opencode, codex, hermes `key_env`). How should a rotation reach kimi and claude-mem?
**Options considered:** kimi: rewrite the literal key every run / switch to kimi's `api_key_env` / upgrade kimi everywhere first. claude-mem: leave it to the nightly play / have `cliproxy-tier` refresh it too
**Chosen:** kimi uses `api_key_env = "CLIPROXY_API_KEY"` where the installed binary supports it, and otherwise a literal key that every run rewrites to the current one. The script checks the binary for the string. claude-mem: `cliproxy-tier` refreshes `ANTHROPIC_API_KEY` in `~/.claude-mem/.env` when that file's `ANTHROPIC_BASE_URL` is the gateway. It writes the same unquoted `KEY=value` line as the role's `lineinfile`, so the two never rewrite each other.
**Decided-by:** human (look into it and close it); agent (`api_key_env` with a literal fallback, the claude-mem refresh)
**Justification:** The first rollout switched every kimi host to `api_key_env`. Four of them broke for about 15 minutes, because their kimi is old (studio-m3 0.29.0, lume 0.37.2, 2018 and archs 0.38.0). Those builds ignore `api_key_env` and fail with "provider cliproxy has no credential configured", even though the variable is exported. m2 and m6 run 2.1.1, which supports it. The kimi-code role installs once (`creates:`) and never upgrades, and the old hosts' updater logs `eligible` without applying it. On the scratch copy on m2: with the variable set, the gateway model answered; with it unset, kimi stopped with an explicit "not set" error rather than sending a stale key; and native k3 still worked without it. Nothing starts kimi outside a shell (no launchd job; herdr panes and `kimi-gw` inherit `~/.zshenv`), so the variable is always there. The credential swap was checked offline on fake configs: rotating a literal key, env to literal, literal to env, and no change, with another provider's `api_key` left alone. After the fix, `kimi-gw` and `kimi -m cliproxy/opus5.5` answer on all six reachable kimi hosts, each logged as its own host, and a second run changes nothing. Not verified: whether a running claude-mem worker picks up a rewritten `.env` before its next restart.
**Outcome:** applied
**Ref:** 814eaba

## Q187 — interactive/gateway-key-copies — deviation

**Question:** Q186 left three items found but not fixed. kimi on 2018, studio-m3, archs and lume was 0.29–0.38 and could not use `api_key_env`. Snapshots containing the gateway key sat in world-readable `~/.claude` folders. It was unknown whether claude-mem picks up a rewritten `.env`. The user said to go ahead with all three.
**Options considered:** kimi: upgrade by hand only / also make the kimi-code role keep it current. Permissions: `chmod 700` on `file-history` only / `file-history` and `projects` / all of `~/.claude`
**Chosen:** Upgraded kimi to 2.1.1 on the four hosts with the vendor installer. `cliproxy-tier` then switched them to `api_key_env`, so no host has a stored kimi key now. The kimi-code role now runs `kimi upgrade` on every play and re-runs the installer when it reports "is available", like the other roles' update steps. Set `~/.claude/file-history` and `~/.claude/projects` to 700 on every reachable host. claude-mem needed no change.
**Decided-by:** human (go ahead); agent (role check-then-install, which two folders)
**Justification:** On a native install, kimi 0.38's `kimi upgrade` prints "A newer version … is available" and the installer command but changes nothing. Its startup updater had listed 2.1.1 as eligible since 2026-09-25 without installing it, and the role's `creates:` guard never re-ran the installer. The installer verifies a checksum, keeps the old binary as `kimi.bak`, and left each `config.toml` byte-identical (checked on all four). After the switch, `kimi-gw` and `kimi -m cliproxy/sonnet5.5` answer on all six reachable kimi hosts, each logged as its own host. Permissions: on m2, two files each in `file-history` and `projects` held the key, and session transcripts in `projects` hold whatever a session printed. mac-studio-m3 and archs-mac-mini each have a second login account, so those folders were readable by a real other user. The two folders are where the key was found; the rest of `~/.claude` (session-env, shell-snapshots, plugins) held no copy of it and stays 755, a narrower change than locking the whole folder. claude-mem 13.34.2 rereads `~/.claude-mem/.env` from disk on every call (no cache), and the worker calls it whenever it builds an observer's environment. A rewritten key therefore reaches the next observer without a worker restart; one already running keeps the old key until it exits. Left open: supermicro's `~/.claude` is still group-writable (775) and its `fdai` group also lists `soulmachine`. Changing that is not part of this item.
**Outcome:** applied
**Ref:** c79af2a

## Q188 — interactive/gateway-key-copies — gate-resolution

**Question:** Q187 set `~/.claude/projects` and `~/.claude/file-history` to 700 by hand on every reachable host. No role sets that mode, so a new or rebuilt host starts with both folders world-readable again. Should the playbook enforce it?
**Options considered:** leave it a one-time fix / add a task to the claude-code role / add it to a separate hardening role
**Chosen:** One task in the claude-code role, right after the task that creates `~/.claude`, sets both folders to 700 (and creates them if missing).
**Decided-by:** human (go ahead); agent (claude-code role, same two folders as Q187)
**Justification:** The claude-code role already owns `~/.claude` and runs on every provisioned host, so the task needs no new role or play entry. It covers the same two folders as Q187 for the same reason: those are where the gateway key was found, and the rest of `~/.claude` stays 755. supermicro and dev-server-frank run no playbook, so they keep only the manual fix.
**Outcome:** applied
**Ref:** (this commit)

## Q189 — interactive/nightly-sweep — deviation

**Question:** On 2026-10-07 seven of eight hosts failed the nightly sweep at the play's 8th task, `homebrew : Update Homebrew and upgrade all installed packages`. Homebrew's `chatgpt` cask (26.1002.51308) pointed at a download that returned 404, one failed download fails the whole `brew upgrade`, and the play stopped there, so none of the 48 roles after it ran on any of those hosts. Keep failing at that task, or defer it?
**Options considered:** keep failing immediately / defer the failure to `main.yml`'s `post_tasks`, as Q178 did for `cua` / make the upgrade best-effort and never fail
**Chosen:** Defer it. The upgrade task now runs inside a `block`; its `rescue` records the module's message as the host fact `homebrew_upgrade_failed` and prints it, and a new first `post_task`, "Fail when the Homebrew upgrade failed", fails the play on it.
**Decided-by:** human
**Justification:** The user approved the agent's recommendation. Upstream breakage like this is routine: a cask's download moves, a mirror is down, or Xcode is too old, as on archs-mac-mini. Each one stopped every later role on every Apple Silicon host for a whole night. The run still ends `failed=1` with the real message, so the sweep still reports it. A best-effort upgrade would have hidden it. `rescue` was used rather than `failed_when: false` because the Homebrew module reports failure only through `failed`, which `failed_when` overwrites, so the message would have been lost. A later role that needs a working `brew` still fails on its own, which is accurate. Because a failing post_task stops the ones after it, a host with several deferred failures shows only this one at the end; each role still prints its own message where it happened. Verified on mac-mini-m2 while the `chatgpt` 404 was still live: the role run on its own exits 0, records and prints the failure, and runs its remaining 11 tasks. In a scratch play, a stand-in later task ran and the play failed only in `post_tasks` (`failed=1 rescued=1`).
**Outcome:** applied
**Ref:** 74cf097

## Q190 — interactive/nightly-sweep — gate-resolution

**Question:** Homebrew now enforces tap trust and silently skips anything from an untrusted tap, so packages installed from those taps stopped upgrading, and every `brew upgrade` printed a warning naming them. No role owns these taps. For each one: trust it, or remove it?
**Options considered:** trust whole taps / trust only the specific installed formulae and casks / untap everything untrusted / a role that owns the list
**Chosen:** Per host, by hand. Every installed package from an untrusted tap that was not already individually trusted got `brew trust --formula|--cask <tap>/<name>`. Every untrusted tap with nothing installed from it was removed with `brew untap`. Trusted: on macbook-air, `memo`, `gogcli`, `goplaces` (formula), `imsg`, `peekaboo` and `obsidian-cli`. Untapped: on mac-mini-m2, `antoniorodr/memo`, `steipete/tap` and `yakitrak/yakitrak`; on mac-studio-m3, `openai/tools`; on archs-mac-mini, `steipete/tap`. Nothing was needed on mac-mini-m6 or macbook-pro-nickel, where the installed packages were already trusted, nor on the Intel mini or the lume VM.
**Decided-by:** agent
**Justification:** The user asked for the item done, described as "each source is either trusted or removed"; the rule mapping each tap to one or the other is the agent's default. Trusting the specific package keeps everything that was installed working the way it did before Homebrew began enforcing trust. It is also the narrow form Homebrew's own message recommends, and narrower than trusting the tap. A tap with nothing installed only adds metadata to load, so removing it costs nothing, and `brew tap` brings it back. Installed packages were found from the install receipts on disk, because Homebrew omits untrusted packages from `brew info --installed`, so that listing showed nothing to keep. This is host-side state, deliberately not a role: no role installs these packages, so a fresh host never acquires them. Each host's `~/.homebrew/trust.json` was backed up to `trust.json.bak-20261007` first, and `brew untrust` reverses any single trust. Verified: a second dry run finds nothing to do on any host, and `brew outdated` no longer prints the untrusted-tap warning on any of the six Apple Silicon Macs. Worth a look: `gogcli` and `goplaces` on macbook-air come from `openclaw/tap`, which survived the fleet-wide OpenClaw removal (Q52–Q54); they are standalone CLIs, not OpenClaw itself, so trusting them does not bring OpenClaw back, but the user may prefer to uninstall them.
**Outcome:** assumed
**Ref:** —

## Q191 — interactive/nightly-sweep — gate-resolution

**Question:** Q190 trusted `gogcli` and `goplaces` on macbook-air as an assumption and flagged them for review, because they come from `openclaw/tap`, which survived the fleet-wide OpenClaw removal (Q52–Q54). Keep them trusted, or uninstall them?
**Options considered:** keep them trusted / untrust and uninstall them
**Chosen:** Keep them trusted. Nothing changed on the host.
**Decided-by:** human
**Justification:** The user confirmed after reviewing Q190. They are standalone CLIs, not OpenClaw, so keeping them does not conflict with the OpenClaw removal.
**Outcome:** applied
**Ref:** —
**Supersedes:** Q190 — confirms its assumed choice for these two formulae; the rest of Q190 stands as assumed

## Q192 — interactive/paseo-plugins — tradeoff

**Question:** The user asked the paseo role to run `paseo plugin install npm:@oliexe/paseo-bots` on always-on hosts. Paseo ships with its global `pluginsEnabled` switch off (it was absent on all six always-on hosts, measured 2026-10-07), so an installed plugin sits `disabled`. Should the role turn the switch on? And should it also keep the plugin updated?
**Options considered:** enable plugins in the role and install / install only and leave the switch to Settings → Plugins on each host; for updates, install only / also run `paseo plugin update` every play
**Chosen:** The role turns `pluginsEnabled` on (`paseo daemon config set` gated on a read, then `paseo reload`, not the launchd bounce) and installs paseo-bots when `paseo plugin ls` lacks it. It does not update it.
**Decided-by:** human (the switch), agent (no update)
**Justification:** The user chose to enable the switch after being shown Paseo's own trust warning: plugins are unsandboxed code with full access to the daemon machine. `paseo reload` applies config.json without restarting the daemon, so it does not kill running agents. No update because each update trusts new unsandboxed code from upstream, and the user approved this version, not every later one.
**Outcome:** applied — on mac-mini-m2 the plugin reached `running` (0.2.0), and a second play changed nothing
**Ref:** —
**Supersedes:** —

## Q193 — interactive/open-pstack — tradeoff

**Question:** The user asked to install open-pstack (ericlitman/open-pstack, Cursor's pstack ported to Claude Code and Codex) for both agents, fleet-wide through the playbook, without the optional `plugin-dev` companion. Where should each half live, and which of upstream's setup steps should the playbook own?
**Options considered:** a new per-plugin role shaped like `ponytail` / the Claude half as entries in the claude-code role's plugin and marketplace lists plus the Codex half as tasks in the codex role; manage `[features] multi_agent = true` in Codex's config.toml / leave it; provision `setup-pstack`'s model sheet / leave it manual
**Chosen:** List entries in the claude-code role (`pstack@open-pstack`, marketplace `open-pstack`), whose existing loops add, install, update and enable it. Codex: marker-gated `codex plugin marketplace add ericlitman/open-pstack --ref main` and `codex plugin add pstack@open-pstack` in the codex role, with a refresh that diffs the recorded `revision`. `multi_agent` is not managed. `setup-pstack` stays manual. The `cursor/plugins` pins of `unslop` and `thermo-nuclear-code-quality-review` in the skills role (Q185) stay as they are.
**Decided-by:** human (fleet, no plugin-dev); agent (placement, the rest)
**Justification:** Two list entries and one block reuse existing gates, where a new role would duplicate them. `codex features list` on 0.161.0 shows `multi_agent` stable and on by default, so writing it would only pin a default. `setup-pstack` probes which model CLIs a host has and asks before saving, so it cannot run unattended. pstack's copies of the two pinned skills are namespaced `pstack:`, so nothing collides. The Codex refresh is gated on the marketplace being registered, not on the revision record existing as in the ponytail role, because codex 0.161.0's `marketplace add` writes no record and only the first `upgrade` does (measured 2026-10-07). A record gate would never open on a fresh host. pstack's Claude Code SessionStart hook now runs in every Claude session on every host, beside ponytail's. `/plugin disable` on a host is respected.
**Outcome:** applied — on mac-mini-m2 both roles changed on run 1 and not on run 2, and Claude Code and Codex each list 54 `pstack:` skills
**Ref:** 1c14431, 93042b6 (no_log on the config read)
**Supersedes:** —

## Q194 — interactive/open-pstack — deviation

**Question:** After Q193 shipped, the user asked to revert it. What does the revert cover?
**Options considered:** revert the repo only, leaving pstack installed on the two hosts it reached / revert the repo and uninstall pstack from those hosts
**Chosen:** Revert the code, README and CLAUDE.md changes of 1c14431, 93042b6 and a22e14c. Q193 stays in this journal, because the journal is append-only. Also uninstall the plugin and remove the marketplace in both Claude Code and Codex on mac-mini-m2 and mac-mini-m6.
**Decided-by:** human (revert); agent (scope)
**Justification:** A revert only stops future installs. It removes nothing already installed, so m2 and m6 would keep a plugin the repo no longer provisions. No other host ran a play while the change was live, so those two are the only hosts with it.
**Outcome:** applied
**Ref:** 7cdc23c
**Supersedes:** Q193 — reverted at the user's request

## Q195 — interactive/open-pstack — deviation

**Question:** After the Q194 revert, the full Q193 change reappeared in the working tree, and the user asked to commit and push it. Committing it re-applies open-pstack and undoes Q194. Re-apply, keep the revert, or leave it alone?
**Options considered:** re-apply pstack and reinstall it on the hosts Q194 cleaned / discard the restored changes and keep the revert / commit nothing
**Chosen:** Re-apply. Commit the restored change unchanged from Q193 (1c14431 + 93042b6), and re-run the claude-code and codex roles on mac-mini-m2 and mac-mini-m6, the two hosts Q194 uninstalled it from. The other hosts get it at the next nightly sweep.
**Decided-by:** human
**Justification:** The user chose re-apply after being told the change would undo Q194. Q193's reasoning stands.
**Outcome:** applied
**Ref:** eeb5cc6
**Supersedes:** Q194 — the user reversed the revert

## Q196 — interactive/ponytail-fixes — deviation

**Question:** The user asked to fix the two ponytail-role problems found while doing Q193. First, its Codex refresh is gated on a revision record that codex 0.161.0's `marketplace add` no longer writes. Second, it reads key-bearing config files without `no_log`. A third surfaced on reading: its OpenCode write sets `opencode.json` to 0644. How far should the fix go?
**Options considered:** fix the Codex gate and add `no_log` only / also keep `opencode.json` at 0600 / also fix the same leak in the claude-code role, which ponytail depends on
**Chosen:** In ponytail only: gate the Codex refresh on `[marketplaces.ponytail]` being registered, with a missing record read as an empty revision. Add `no_log` to the reads of `config.toml`, `settings.json` and `opencode.json` and to the OpenCode write. Write `opencode.json` at 0600. The claude-code role's own `settings.json` read is left as it is.
**Decided-by:** human (fix ponytail); agent (the 0600 mode, leaving claude-code alone)
**Justification:** The record gate meant a fresh host's ponytail Codex plugin never updated. The OpenCode write runs only when ponytail is not yet listed, but when it does run it loosened a file that `jev-register-agents` keeps at 0600 because it holds keys (AGENTS.md, jev setup notes). The claude-code role was not in the request. A ponytail run still prints the TypeSafe key through that dependency.
**Outcome:** applied — on mac-mini-m2, with the record deleted, run 1 reported the Codex plugin `updated` and rewrote the record, and run 2 changed nothing; `opencode.json` stayed 0600
**Ref:** 82cef26
**Supersedes:** —

## Q197 — interactive/codex-chatgpt — deviation

**Question:** The codex cask runs `codex completion` at every upgrade, and on some hosts that first launch stops the unattended nightly run on a Gatekeeper prompt. The user said codex ships inside ChatGPT.app and should be installed by neither cask nor npm. How should the codex role provide `codex`?
**Options considered:** link to the CLI inside ChatGPT.app and uninstall the cask / keep the cask / install from npm
**Chosen:** Link `~/.local/bin/codex` (forced, replacing m2's link to codex's own standalone install) to `/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex`, the entrypoint the bundle's `codex-package.json` names, then uninstall the codex cask. The `codex update` tasks are dropped. Hosts without ChatGPT.app: see Q199.
**Decided-by:** human (the source of codex); agent (the link location and order)
**Justification:** User instruction. ChatGPT.app updates itself (`chatgpt` cask `auto_updates: true`) and was on the same version (26.1002.52244, bundling codex-cli 0.162.0-alpha.2) on all seven Apple Silicon hosts on 2026-10-08, so the bundled CLI stays current without the playbook. The link is made before the cask is removed so `codex` never goes missing mid-run.
**Outcome:** applied
**Ref:** d05ab3f
**Supersedes:** —

## Q198 — interactive/codex-chatgpt — tradeoff

**Question:** A cask that runs its own binary while installing (1password-cli today, codex until Q197) can stop an unattended `brew upgrade` on a Gatekeeper first-launch prompt. The cause is not known: an identical binary, path and "Homebrew Cask" quarantine passed silently on mac-mini-m6 and prompted on mac-studio-m3, with the online notarization check returning 200 on both. How should the nightly run avoid the wait?
**Options considered:** mark the cached download user-approved before the upgrade / strip com.apple.provenance from the toolchain (tested on m3: it fixed the quarantine stamp, not the prompt) / only alert when a prompt is pending
**Chosen:** Split `brew update` from `brew upgrade` in the homebrew role. Between them, on arm64, fetch each outdated cask whose definition uses `generate_completions_from_executable` and write quarantine `00c1` (adds user-approved 0x0040) on the cached download. Every other cask keeps its first-launch check.
**Decided-by:** human (the approach); agent (the scope: outdated casks of that shape, detected from each host's cask definitions, since hand-installed casks such as 1password-cli are not in this repo)
**Justification:** Homebrew does not re-quarantine a download that already carries quarantine, and copies its flags onto every extracted file adding 0x0100 (`cask/download.rb`, `cask/quarantine.rb` in Homebrew 7.0.8), so the binary ends up `01c1`, what an Open click writes. The cost is the same as clicking Open unattended for those casks. Setting the bit on the binary after a prompt is already pending does not help: Gatekeeper queues later launches of that binary behind the open prompt (m3, 2026-10-08).
**Outcome:** applied — on macbook-air, which prompted on 2026-10-08, the tasks marked the codex download `00c1`, and `brew upgrade --cask codex` run through Ansible finished 0.161.0 → 0.162.0 with no prompt (syspolicyd `evaluateScanResult: 2`, binary `01c1`)
**Ref:** 69eacd6
**Supersedes:** —

## Q199 — interactive/codex-chatgpt — gate-resolution

**Question:** Q197 takes codex from ChatGPT.app, but mac-mini-2018 is Intel and ChatGPT.app is Apple Silicon only. What should the codex role do there?
**Options considered:** leave the existing codex cask alone / uninstall it too, leaving the host without codex / keep provisioning the cask there
**Chosen:** Leave it alone: the role links and uninstalls only where ChatGPT.app's CLI exists. `upgrade_all` is off on x86_64, so that cask now stays at 0.161.0.
**Decided-by:** agent
**Justification:** Cheapest to reverse, and it does not take a working tool away from a host. The user's rule was stated for the ChatGPT.app case; whether the Intel host should keep, update or drop codex is theirs to confirm.
**Outcome:** assumed
**Ref:** d05ab3f
**Supersedes:** —

## Q200 — interactive/codex-chatgpt — deviation

**Question:** Q199 left mac-mini-2018 on the codex cask (frozen at 0.161.0) because "ChatGPT.app is Apple Silicon only". That premise is wrong. What should the roles do on Intel?
**Options considered:** move `chatgpt` from the homebrew role's arm64-only task to its common cask list / have the codex role install `chatgpt` on every architecture / keep Q199
**Chosen:** The codex role installs the `chatgpt` cask itself, then links `codex` and removes the codex cask, on every host. The homebrew role's arm64-only cask task is deleted (`chatgpt` was its only entry). The `stat` gate on ChatGPT.app's CLI is gone with it, since the cask is now installed one task earlier.
**Decided-by:** human
**Justification:** Frank asked to update the codex role after the check. Homebrew's `chatgpt` cask declares `arch arm: "arm64", intel: "x64"` with a sha256 for each, and `depends_on macos: :ventura` only; its x64 zip (26.1002.52244) returns 200, and its central directory lists `ChatGPT.app/Contents/Resources/codex-cli/bin/codex`, the path `codex_chatgpt_cli` names. mac-mini-2018 is x86_64 on macOS 15.8.1. Putting the cask in the codex role keeps the dependency where it is used, and a single-role codex run now fixes a host that lacks the app. `upgrade_all` stays off on x86_64; the cask has `auto_updates`, so the app updates itself there too.
**Outcome:** applied
**Ref:** f652ea8, ef51c12
**Supersedes:** Q199 — its premise that ChatGPT.app has no Intel build was wrong.

## Q201 — interactive/backpass-gw — tradeoff

**Question:** Frank chose Claude through the gateway for backpass in `~/coding-agent` and `~/personal-agent`. personal-agent had its own `scripts/backpass-gw.sh` for that. Where should one shared wrapper live, and on which hosts?
**Options considered:** a copy per repo / one repo calls the other's script / a fourth wrapper from `cliproxy-tier-host.py`, on every host or only where `backpass` resolves.
**Chosen:** A fourth wrapper, `backpass-gw`, written on every host like `claude-gw`. It runs `backpass` with the same two Anthropic variables and no `cd`.
**Decided-by:** agent
**Justification:** The wrappers already live here, and key rotation already rewrites them. backpass finds the repo root itself, so the old script's `cd` was the only repo-specific line. backpass runs only on m6, but `backpass` sits in mise's Node global `bin`, which a non-interactive ssh shell may lack (the "resolve binaries on disk" lesson), so a `which` gate could skip m6 itself. A 4-line wrapper on hosts without backpass costs nothing; there it fails with "command not found". The agent pins are not here: they live in m6's `~/.config/backpass/config.json` (personal-agent Q96).
**Outcome:** applied on m6 only, by running this script there: it changed only `~/.local/bin/backpass-gw`. Other hosts get the wrapper at their next `cliproxy-tier` run. Verified: a `backpass-gw analyze` run reached the gateway as mac-mini-m6.
**Ref:** 13c10f8; personal-agent Q96, coding-agent Q277

## Q202 — interactive/test-audit-skill — tradeoff

**Question:** Frank asked whether GitHub has a better test-pruning skill than openclaw's `test-audit`, and which one the fleet should carry.
**Options considered:** openclaw's skill as-is / T0mSIlver/skills `test-audit` (a portable MIT fork) / gstack `/test-audit` / supertest / Trail of Bits `mutation-testing` / a fork in `soulmachine/skills`.
**Chosen:** Pin T0mSIlver/skills `test-audit` as a partial source in `roles/skills/vars/main.yml`. Add no companion skill for now.
**Decided-by:** human
**Justification:** Research found no skill that beats openclaw's at its job. gstack, notque, AsafDafna and T0mSIlver all derive from it. openclaw's copy calls repo-only scripts (`run-vitest.mjs`, `check-changed.mjs`, `$crabbox`, `$autoreview`). T0mSIlver keeps its rules, removes that tooling, and adds superpowers' and mattpocock's authoring rules. gstack's version needs gstack itself. supertest and mutation-testing make tests stronger; they do not prune them. The skill goes through the role, not a one-off `skills add`, so every host gets it and the orphan detector stays quiet. Risk accepted: upstream has 1★, and the nightly `skills add` takes whatever it pushes.
**Outcome:** applied
**Ref:** 779e2b7

## Q203 — interactive/agents-md-split — gate-resolution

**Question:** The `agent-reach` role ran native `claude -p`, but `~/.agents/docs/agent-clis.md` says unattended work on a Mac must use `claude-gw`, and the nightly sweep runs this playbook over non-interactive ssh. Which wins?
**Options considered:** switch the role to `claude-gw` / keep `claude` and document an exception
**Chosen:** `claude-gw -p "…"` in both the install and update tasks, without the role's own `--dangerously-skip-permissions --effort xhigh` (the wrapper already passes them). The role comment, `meta/main.yml` comment and `roles/agent-reach/README.md` say why.
**Decided-by:** human
**Justification:** Measured on mac-mini-m2 over non-interactive ssh: native `claude -p` printed "Not logged in · Please run /login", while `claude-gw -p` answered. `claude-gw` exists on all eight playbook hosts. It is installed by `gateway/cliproxy-tier`, not by this playbook, so a fresh host fails this task until `cliproxy-tier <host>` has run on m2. That failure is loud, and the role comment records it.
**Outcome:** applied. `ansible localhost -m ansible.builtin.command -a 'claude-gw -p …'` over ssh on m2 returned OK. The role alone on m6 converged: `changed=0 failed=0` (install and update skipped, as expected on a current host).
**Ref:** 3cce051

## Q204 — interactive/agents-md-split — deviation

**Question:** How should the 555-line AGENTS.md be split for progressive disclosure?
**Options considered:** role sections under `docs/roles/` / role sections as `roles/<name>/README.md`; keep the self-update rule in `docs/` only / keep its heading in the root
**Chosen:** A 39-line root (description, commands, three every-task rules, a "Read before you act" table). `docs/writing-roles.md` (adding a role, shared conventions, self-update details), `docs/host-facts.md`, `docs/secrets.md`, and `roles/{agent-reach,paseo,ponytail,tailscale,typesafe}/README.md`. Deleted: boilerplate, the OpenClaw and Tailscale-PAT-tripwire history, the 2026-10-04 host-classification table, "Role Structure" and "Common Task Patterns", most of the bootstrap.sh paragraph, the control-node-safe paragraph, and every census count that had drifted (vars files 10→12, "role 31 of 44", "seven roles later"). Nine pointers in role comments and config files were updated.
**Decided-by:** agent
**Justification:** Frank reviewed the proposal and answered its questions without objecting to the layout. `roles/<name>/README.md` is Ansible's convention for role docs. The heading "Self-update tasks: diff state, don't grep output" stays in the root because about 20 role comments cite it there. The "in N places across M roles" sentence stays in the root because `scripts/check-home-lookup-count.sh` reads it from AGENTS.md.
**Outcome:** applied. All pre-commit hooks pass (ansible-lint, README role table, lookup count 99/27, skills orphan self-test).
**Ref:** 3cce051

## Q205 — interactive/agents-md-refactor — tradeoff

**Question:** hermes was linked to `~/.agents/AGENTS.md` by hand on 2026-10-09 (coding-agent Q295). How should a new host get that link?
**Options considered:** a task in the hermes role / a feature in agent-sync, which already links codex, pi and omp / leave it manual
**Chosen:** `roles/hermes/tasks/instructions.yml`, included from `main.yml` under the same `mac_is_always_on` gate as the install. It links `~/.hermes/SOUL.md` to `../.agents/AGENTS.md`, the same relative target as the hand-made links. It runs only when `~/.agents/AGENTS.md` exists, so a host that sync-agentsmd does not reach yet is skipped, not given a dangling link. A regular `SOUL.md` is first renamed to `SOUL.md.bak-<UTC timestamp>`, because it may be a persona someone wrote.
**Decided-by:** agent (Frank chose the role over agent-sync)
**Justification:** The role is the only place that installs hermes, so it is the one place sure to run on a new hermes host. agent-sync is a separate tool with its own release cycle. MacBooks get no hermes from this playbook, so the gate loses nothing. Verified: a scratch-HOME run covered all three cases (no shared file: skipped; regular SOUL.md: kept as a backup, then linked; second run: no change). Two include_role runs on m6 gave 1 change, then 0. The one change was `hermes update` moving the checkout at 13:21, and the existing link kept its 12:57 timestamp, so the link also survives a real update.
**Outcome:** applied. All pre-commit hooks pass; the lookup count is now 103/27.
**Ref:** 3fa7eb9

## Q206 — interactive/guide-review — gate-resolution

**Question:** `TYPESAFE_API_KEY` lived in each Mac's `.env`, so the `dotenv` role wrote it inside the managed `~/.zshenv` block. `jev-fleet` on m6 rotates the jev keys by rewriting the first `export TYPESAFE_API_KEY=` line on each host, which was that in-block line, so the next playbook run put the old value back. Where should the key live?
**Options considered:** keep it in `.env` and rotate through `.env` / move it out of `.env`, below the block, owned by `jev-fleet`
**Chosen:** Out of `.env`, as `GITHUB_TOKEN` was moved for `gh-token-fleet`. On the seven Macs that had it (m2, macbook-air, mac-mini-2018, mac-studio-m3, macbook-pro-nickel, archs-mac-mini, dev-server-frank-lume), the line left `.env`, and the `~/.zshenv` line moved from inside the block to just below it, with a comment naming its owner. m6 has no `.env`; its line moved the same way. `docs/secrets.md`, the typesafe README, the role's skip message and `.env.example` now say so. The `typesafe` role still reads the key from the environment.
**Decided-by:** human
**Justification:** Frank chose it over documenting rotation through `.env`. Checked on every host: the value hash was identical before and after, `zsh -n ~/.zshenv` passed, a new zsh still loads the key, and each `.env` still holds three assignments, so the role's empty-parse assert cannot fire. `ansible-playbook --syntax-check` passes.
**Outcome:** applied
**Ref:** (this commit); coding-agent guide review

## Q207 — interactive/guide-review — deviation

**Question:** Frank asked to move `TYPESAFE_API_KEY` back into macbook-provision's `.env`, minutes after Q206 moved it out. How is it restored?
**Options considered:** restore by hand in the role's format / re-run the `dotenv` role on each host
**Chosen:** By hand. On the seven Macs with a `.env`, `TYPESAFE_API_KEY=<value>` went back at the end of `.env`. On those seven and on m6, the `~/.zshenv` line and its owner comment left the spot below the block, and `export TYPESAFE_API_KEY='<value>'` went back as the block's last line, as the role renders it. The four files Q206 edited (`.env.example`, `docs/secrets.md`, the typesafe README and the role's skip message) are back to their text before `a11406b`.
**Decided-by:** human (the reversal) / agent (the method)
**Justification:** Every host ended with the same line numbers as before Q206, the same value hash, four `.env` assignments, a passing `zsh -n`, and the key loaded in a new zsh. `ansible localhost -m include_role -a name=dotenv --check` on m2 reported no change, so the hand-made block matches the role's output.
**Outcome:** applied
**Ref:** (this commit)
**Supersedes:** Q206 — the key is back in `.env`

## Q208 — interactive/whats-next — tradeoff

**Question:** OpenCLI 1.8.8 was installed by hand on mac-mini-m6 on 2026-10-09 as agent-reach's X fallback. How does it survive a Node upgrade, which empties mise's global npm directory?
**Options considered:** leave it to agent-reach's installer / a new `opencli` role / three tasks in the `agent-reach` role
**Chosen:** Tasks in the `agent-reach` role, in `roles/agent-reach/tasks/opencli.yml`, imported at the end of `tasks/main.yml`. They copy `playwright-cli`'s version diff: read `npm ls -g --json`, run `npm install -g @jackwener/opencli@latest` with `changed_when: false`, and read the version again.
**Decided-by:** agent
**Justification:** agent-reach's installer adds OpenCLI only when agent-reach itself is missing, so a Node upgrade drops OpenCLI and nothing restores it. OpenCLI serves only agent-reach, so a separate role would add a README row and an ordering check for no gain. A separate task file can be tested without the role's `claude-gw` update step. Tested on m6: two runs with 1.8.8 installed reported `changed=0`. After `npm uninstall -g`, a run reported `changed=1`, and `opencli twitter search` worked again. `@latest` follows the repo's other npm roles; 1.8.8 (2026-09-23) is the latest release today.
**Outcome:** applied
**Ref:** (this commit)

## Q209 — interactive/node-hook-path — tradeoff

**Question:** A `claude-gw -p` run over ssh on mac-mini-2018 ended with "SessionEnd hook … `node`: command not found". The hook belongs to the openai-codex Claude plugin and calls bare `node`. A non-interactive ssh shell reads only `~/.zshenv`, and `shell-startup.md` keeps `PATH` edits out of that file. How should `node` reach the hook?
**Options considered:** add mise's shims to `PATH` in `~/.zshenv` (against `shell-startup.md`) / a guard in the `claude-gw` wrapper, like the one `codex-gw` already has / remove the plugin from the two hosts
**Chosen:** `cliproxy-tier-host.py` writes one more line into `claude-gw`: when `node` is not on `PATH`, it appends `~/.local/share/mise/shims`. Rolled out with `cliproxy-tier macbook-air` and `cliproxy-tier mac-mini-2018`, the only two hosts that have both the plugin and no `node` on the ssh `PATH`. The other hosts get the line on the next full `cliproxy-tier` run. Until then nothing changes for them, because `node` is already on their ssh `PATH` or no hook needs it.
**Decided-by:** human (asked to fix it); agent (the mechanism and the scope)
**Justification:** A survey on 2026-10-09 found `node` missing from the ssh `PATH` on macbook-air, mac-mini-2018, dev-server-frank and m6. Only the first two have the openai-codex plugin. The other hosts already reach `node` four different ways: hermes's `~/.local/bin/node` link, a mise path or Homebrew in `~/.zshenv`, and `/usr/bin/node` on supermicro. A wrapper guard changes no startup file, matches the `codex-gw` precedent, and only acts when `node` is missing. Appending, not prepending, keeps each host's own tools first, so mise's other shims (python, go) never shadow them. Checked: the rendered wrapper passes `zsh -n` and `bash -n`, and with a bare `PATH` the guard resolves `node` to mise's shim. Native `claude` over ssh is not covered, but on a Mac it cannot log in over ssh anyway (agent-clis.md).
**Outcome:** applied
**Ref:** (this commit)

## Q210 — interactive/omz-to-shell-omarchy — gate-resolution

**Question:** The shell role strips the oh-my-zsh template out of `~/.zshrc` on every already-provisioned host. Where should the strip be anchored, and in what order relative to the new `source ~/.config/zsh/rc` line?
**Options considered:** from the start of the file through `source $ZSH/oh-my-zsh.sh` / from the template's own first comment line through that source line, plus the commented "User configuration" block as a second strip / hand-migrate each host
**Chosen:** Anchored on the template's first line (`# If you come from bash…`) and on `# User configuration` … `# alias ohmyzsh=…`, two `replace` tasks; the BOF `lineinfile` runs before them.
**Decided-by:** agent
**Justification:** All seven Macs carry the identical template with those three anchors (probed 2026-10-11), so the regexps match everywhere; anchoring on the template rather than `\A` keeps anything a host put above it, and lets the BOF line go in first so `replace` always has a file. Verified on m6: 137 lines → 33, every line after the template kept, second run changed nothing.
**Outcome:** applied
**Ref:** 2619275

## Q211 — interactive/omz-to-shell-omarchy — deviation

**Question:** The grilled plan called the `fns/` port "verbatim with the `[0]` index fix". Probing zsh found more that bash accepts and zsh does not. How far does the port deviate from upstream?
**Options considered:** verbatim and let the functions fail at the first zsh-only difference / fix only what a probe proved broken, one line each, named in the file's first comment / rewrite the functions in idiomatic zsh
**Chosen:** Five one-line fixes, each named in its file's header: `columns[index+1]` and `panes[1]` (1-based arrays), `(N)` on the two `*/` globs (a no-match glob is an error in zsh), `${letters:$i:1}` (a bare `i` reads as a modifier), `pgrep -lf` (macOS `-a` means ancestors), and `tdl`'s final `select-pane` targeting `$editor_pane`, where upstream names an unset `$opencode_pane`.
**Decided-by:** agent
**Justification:** Each was shown by a probe (`zsh -c` one-liners, `pgrep -af` vs `-lf` on macOS) rather than guessed, and the file stays a line-for-line diff against `/usr/share/omarchy/default/bash/fns` for the next refresh. `tsl 3`, `tdl` and `hsl 3` were run on m6 after the port.
**Outcome:** applied
**Ref:** 2619275

## Q212 — interactive/omz-to-shell-omarchy — tradeoff

**Question:** The oh-my-zsh `uv` plugin installed completions for both `uv` and `uvx`, plus `uvr`/`uvs`-style aliases. What does the uv role write in its place?
**Options considered:** one line, `uv generate-shell-completion zsh` / two lines, adding `uvx --generate-shell-completion zsh` / nothing
**Chosen:** One line, for `uv` only.
**Decided-by:** agent
**Justification:** The plan named exactly that line (grill Q6); `uvx` is a thin alias for `uv tool run` and its completion is a second eval on every shell start for a command rarely tab-completed. The aliases were never asked for. Cheap to add later.
**Outcome:** assumed
**Ref:** 2619275

## Q213 — interactive/omz-to-shell-omarchy — gate-resolution

**Question:** After the switch, an interactive zsh started without a tty (`zsh -i -c …` from a script, or `ssh host 'zsh -ic …'`) prints `(eval):1: can't change option: zle` four times. Suppress it, or accept it?
**Options considered:** accept / wrap `fzf --zsh` in a `[[ -t 0 ]]` guard / redirect its stderr
**Chosen:** Accept.
**Decided-by:** agent
**Justification:** Bisected 2026-10-11: it comes from `fzf --zsh`, whose key-binding and completion halves each save the shell's options and restore them with `setopt`, and `zle` cannot be turned on without a tty. Under a pseudo-terminal (`script -q /dev/null zsh -i -c exit`) the count is zero, so no terminal user sees it, and the playbook no longer runs any `zsh -ic` task now that the oh-my-zsh plugin enables are gone. A guard would hide fzf from exactly the shells that need no bindings and add a line to maintain for a cosmetic message.
**Outcome:** applied
**Ref:** 2619275

## Q214 — interactive/m3-codex-hang — gate-resolution

**Question:** mac-studio-m3's play hung for hours, twice on 2026-10-11, on the codex role's first exec of the Codex binary after the same run's `brew upgrade` replaced ChatGPT.app. Q198's pre-approval did not fire, because the chatgpt cask runs no binary while installing, and Q198 recorded the m6-vs-m3 difference as unknown. What explains it, and what changes?
**Options considered:** approve on m3's screen after every upgrade / pre-approve chatgpt the way Q198 pre-approves completion-generating casks / a task timeout only / strip quarantine from the bundle
**Chosen:** Three things. `preapprove-casks.yml` also pre-approves the casks listed in `homebrew_preapprove_casks` (chatgpt), the casks a later role execs. Every task that execs codex (three in codex, three in ponytail) carries `timeout: 120`, so a prompt fails the task in two minutes instead of holding the host. One-time on m3: wrote `01c1` onto ChatGPT.app recursively and force-restarted CoreServicesUIAgent to drop the queued prompt, after which `codex --version` returned at once.
**Decided-by:** human (the three measures); agent (their shape)
**Justification:** The difference is the quarantine flag byte, not the host's session or the binary: m6's attribute was `01c1` at install time, the user-approved bit 0x0040 carried over from a previously approved ChatGPT.app, while m3's was `0181`, never approved, so every upgrade there prompts. Both Macs had a logged-in console session. A stack sample of the hung process sat at `_dyld_start` with no sockets, the point where macOS evaluates a quarantined binary. Writing the bit alone did not release it, as Q198 predicted: Gatekeeper queues launches behind the open prompt, and only killing the prompt agent cleared it. `killall` was ignored; `kill -9` worked.
**Outcome:** applied
**Ref:** 9fedffb

## Q215 — interactive/m2-java-crash — tradeoff

**Question:** The jdk role has failed on mac-mini-m2 for three nightly sweeps: `mise upgrade java` installs Java 25.0.4 and its first run dies with SIGBUS in `CodeHeap::allocate`, and about a hundred tasks after jdk never run there. The sweep's note blamed Java 25. Java 21.0.12 and 17.0.20 crash the same way on that host; only the 2022 build 17.0.2 runs. m6 and macbook-air run 25.0.4 fine. What does the role do about m2?
**Options considered:** pin the whole fleet to 17 / skip the jdk role on m2 and leave a crashing java on its PATH / pin m2 alone to the exact build that runs / update m2 to macOS 27.0.1 and see
**Chosen:** A per-host map in `roles/jdk/vars/main.yml`, keyed by `ansible_hostname`, pins Franks-Mac-mini-M2 to `17.0.2`; every other host keeps `lts`. The task gathers the `min` facts first so a single-role run has the hostname.
**Decided-by:** human (fix the role for m2); agent (the exact pin and the hostname key)
**Justification:** Every recent JDK build crashes on m2 and none does on the two Macs that run macOS 27.0.1, so the fault is the host, most likely its macOS 27.0 (26A428), which has the 27.0.1 update pending with a restart. That restart touches the gateway host and is Frank's call, so the role gets the smallest change that makes the sweep green and leaves a working `java` on m2: an exact pin `mise upgrade` cannot move. The hostname key is the first in this repo; the host-facts gates cannot express "this one Mac". Remove the entry after the macOS update if 25 runs.
**Outcome:** applied
**Ref:** 0b62f62

## Q216 — interactive/dev-server-frank-bash — bugfix

**Question:** `cliproxy-tier` ran its host script under `zsh -lc` and wrote `#!/bin/zsh` wrappers whenever a zsh binary existed, on the assumption that such a host keeps `CLIPROXY_*` in `~/.zshenv`. dev-server-frank switched its login shell to bash on 2026-10-11 (ubuntu-provision Q25), moved its keys to `~/.bashrc` and retired `~/.zshenv`, but still has zsh installed. A rerun would have started the host script with no keys and left wrappers that work only when the caller already exports them.
**Options considered:** uninstall zsh on that host / key on the login shell / key on whether `~/.zshenv` exists (jev-fleet's rule)
**Chosen:** the login shell, in both places: the driver dispatches on the remote `$SHELL`, and the host script sets `LOGIN_ZSH` from the passwd entry and writes the bash header unless both a zsh binary and a zsh login shell are present. Hosts that log in to zsh are unchanged; hosts without zsh are unchanged.
**Decided-by:** agent
**Justification:** The login shell is what sshd and the fleet's `-lc` runs actually use, so it is the one fact that decides which rc file carries the keys. jev-fleet's "does `~/.zshenv` exist" rule agrees with it on every host today.
**Outcome:** validated: `cliproxy-tier dev-server-frank` rewrote the four wrappers as bash scripts, and `claude-gw --version` runs from an empty environment there.
**Ref:** ubuntu-provision Q25, dot-agents 8d506ef

## Q217 — interactive/purelymail-cli — gate-resolution

**Question:** How does the `purelymail` CLI (github.com/soulmachine/purelymail, Frank's Rust tool for the Purelymail API) reach every personal host, and where do its credentials live?
**Options considered:** `cargo install purelymail` on each host / a role that installs the GitHub release tarball into `~/.local/bin` / by hand over ssh with nothing in the playbook
**Chosen:** A `purelymail` role modelled on ubuntu-provision's `agent-sync` role: resolve the newest release from the releases/latest redirect, download the tarball for the host's architecture, unpack the one binary into `~/.local/bin`, converge on the reported version. No cargo needed. The two tokens, `PURELYMAIL_API_TOKEN` and `CARGO_REGISTRY_TOKEN`, are free-standing exports placed by hand in ~/.zshenv (mode 600, outside the dotenv managed block, like `GITHUB_TOKEN`), so the role never touches credentials and the dotenv role cannot clobber them.
**Decided-by:** human
**Justification:** Frank chose the token files on 2026-10-11 (`~/.zshenv` on macOS, `~/.profile` on Linux). The tarball avoids a Rust toolchain on hosts that have none (supermicro, mac-mini-2018-omarchy) and a minute of compile on the rest.
**Outcome:** applied
**Ref:** purelymail DECISIONS Q30, release v0.1.0

## Q218 — interactive/provision-repos-agents-sync — tradeoff

**Question:** Frank asked to sync the latest omarchy-provision commits here. Of its five new agent roles (Copilot, Crush, Gemini, Grok, OpenClaw) and its herdr `/rename` hook, how should each be shaped on a Mac?
**Options considered:** npm globals / Homebrew formulae / mise tools; OpenClaw on every Mac / on always-on Macs only; copy the hook wiring / call the skill's installer
**Chosen:** The five agents are npm globals behind a `nodejs` dependency, the way `opencode` installs. `openclaw` is gated on `mac_is_always_on` with a `host-facts` dependency, the same shape as `hermes`. It also rewrites a stale daemon with `openclaw gateway install --force`, when the LaunchAgent's mise Node no longer matches the current Node or its OpenClaw version lags the CLI. The `herdr` role calls `~/.agents/skills/herdr-rename-hook/scripts/install.sh` only when `install.sh --check` fails, and reports `changed` when the `--check` output differs; `HERDR_ENV` is cleared so the installer's in-pane self-check never runs in a play. No role writes gateway config: `gateway/cliproxy-tier-host.py` configures the agents on every host and onboards OpenClaw (coding-agent Q401). AGENTS.md's lookup count goes to 110 places across 30 roles. The purelymail role had left it at 105 across 29.
**Decided-by:** agent
**Justification:** npm is the one channel all five publish on, and it matches ubuntu-provision. OpenClaw keeps a gateway daemon running, the reason hermes is gated (docs/host-facts.md). The stale check exists because m6's LaunchAgent pins mise's `node/24.21.0`, and the `nodejs` role moves Node to each new LTS. OpenClaw's own status audit flags this. Tested on mac-mini-m6 from a scratch copy of this tree: each new role installed on run 1 and changed nothing on run 2; `herdr` changed nothing, since m6 already had the hook. A simulated newer Node made the stale check fire, and `install --force` rewrote and restarted the LaunchAgent. The cliproxy-tier half is in coding-agent Q401.
**Outcome:** applied
**Ref:** (this commit); coding-agent Q401; omarchy-provision Q11, Q13, Q15

## Q219 — interactive/provision-repos-agents-sync — deviation

**Question:** Q218 installs the five agents as npm globals. A fleet survey after it was pushed found other channels on some hosts: m2 runs Grok from xAI's installer in `~/.local/bin`, and macbook-air runs Gemini from mise. A blind npm install would put a second copy on `PATH`, each copy with its own updater. Change the install?
**Options considered:** keep the blind npm install / install from npm only when npm already owns the package or no other copy exists
**Chosen:** The second. `roles/nodejs/tasks/npm_global.yml` checks `npm ls -g --depth=0 <package>` first: if npm owns the package it updates it to the latest version. If not, `which <cmd>` looks for another channel's copy. Finding one prints its path and installs nothing; finding none installs from npm. The five roles include it with `nodejs_npm_package` and `nodejs_npm_cmd`. The `homebrew` role's comment about Google's Gemini CLI no longer says its role is gone.
**Decided-by:** agent
**Justification:** It matches Omarchy's own rule that a user's own install at a command's path is left alone (`omarchy-default-agent`). Two copies leave the host running whichever comes first on `PATH`, so one of them goes stale. Tested from a scratch copy of this tree. On mac-mini-m6, where npm owns all five, each role changed nothing on two runs. On m2, Grok printed the other channel's path and changed nothing. Copilot was an outdated npm global there, so it was updated: npm's logs show `ls`, `outdated`, `update`. The survey also found a Google login on m2 and macbook-air. `cliproxy-tier` leaves Gemini native there (coding-agent Q401).
**Outcome:** applied
**Ref:** (this commit); Q218

## Q220 — interactive/1password-role — tradeoff

**Question:** Frank asked for a `1password` role that installs the 1Password app, the `op` CLI and 1Password's official Claude Code plugin. A role name that starts with a digit breaks two checks, and a first cask install that runs `op` can hang on Gatekeeper. How should the role handle these?
**Options considered:** rename the role / keep `1password` and adapt the checks; plugin in the claude-code role's list / self-contained in the new role; plain cask install / pre-approve the first download
**Chosen:** Keep the name Frank gave. `scripts/check-readme-roles.sh` now accepts a role name that starts with a digit; before, it skipped `1password` on both sides without a warning. The variables use the `onepassword_` prefix, and `.ansible-lint-ignore` exempts this role's two files from `var-naming[no-role-prefix]`, which demands an impossible `1password_` prefix. The plugin steps copy the ponytail role's marketplace, install and ledger-diffed update. The app cask uses `install_options: adopt`, the way `codex` takes over ChatGPT.app. When `1password-cli` is absent, the role pre-approves its download, as `homebrew`'s preapprove-casks.yml does for upgrades (Q198). The role turns on neither of the app's two switches, CLI integration and the Labs MCP Server, and does not sign in.
**Decided-by:** agent
**Justification:** Frank named the role. A self-contained role keeps install and removal in one place. The cask runs `op` to generate completions, so the first install has the same hang risk Q198 found. Tested on mac-mini-m6 with two runs: run 1 added the marketplace and installed the plugin, and run 2 changed nothing. The app and CLI casks were already present, so this run did not exercise the adopt path or the pre-approve step. `ansible-lint` exits 0 and the README order check passes with 53 roles. AGENTS.md's lookup count goes to 111 places across 31 roles.
**Outcome:** applied
**Ref:** (this commit); https://github.com/1Password/1password-claude-plugin

## Q221 — interactive/1password-role — correction

**Question:** Q220 says the `1password` role was tested on mac-mini-m6. Which host was it?
**Options considered:** edit Q220 / append a correction
**Chosen:** Append this correction, because the journal is append-only. The two test runs in Q220 ran on mac-mini-m2, not mac-mini-m6. Everything else in Q220 stands.
**Decided-by:** agent
**Justification:** `hostname` on the test host prints `Franks-Mac-mini-M2`.
**Outcome:** applied
**Ref:** Q220

## Q222 — interactive/1password-role — deviation

**Question:** Frank said the `1password` role is for macOS only, so it is not ported to ubuntu-provision or omarchy-provision, and that it applies only to hosts with `~/personal-agent`. How should the role gate on that?
**Options considered:** a `when:` on the role in main.yml / a gate inside the role / a host list
**Chosen:** The role stats `~/personal-agent` and includes `tasks/install.yml` (the former `tasks/main.yml`) only when it exists, otherwise it prints a skip message. That is the hermes role's shape. The claude-code dependency still runs everywhere, as it already does in the full play. ubuntu-provision and omarchy-provision list `1password` among the upstream roles they leave out.
**Decided-by:** human
**Justification:** Frank asked for both on 2026-10-11. A gate inside the role holds for a single-role run too, which a `when:` in main.yml does not. The directory is the fact the rule names, so no host list has to stay in step with fleet-ssh.md. On mac-mini-m2, two gated runs changed nothing, and a run with `onepassword_home=/nonexistent` took the skip path.
**Outcome:** applied
**Ref:** Q220; ~/.agents/docs/fleet-ssh.md

## Q223 — interactive/email-role — gate-resolution

**Question:** How do the Himalaya CLI (github.com/pimalaya/himalaya), its OAuth helper ortie (github.com/pimalaya/ortie) and Proton Mail Bridge (proton.me/mail/bridge) reach every fleet host, and on which hosts?
**Options considered:** three roles / one `email` role; himalaya in the homebrew role's base list / its own role; a gate on `~/personal-agent` as the 1password role has (Q222) / no gate; ortie from a tap or cargo / from its GitHub release
**Chosen:** One `email` role on every host, no gate. himalaya is the Homebrew core formula, Proton Mail Bridge the `proton-mail-bridge` cask (it auto-updates, so `brew upgrade` skips it by design), and ortie, which has no formula, comes from its GitHub release tarball through `tasks/pimalaya.yml`, a parametrised copy of the purelymail role (Q217). The same file installs himalaya on Ubuntu, where nothing packages it. The role installs binaries only; accounts, tokens and the Bridge login are set up by hand.
**Decided-by:** human
**Justification:** Frank asked for one role named `email` and for the three tools on macOS, Omarchy and Ubuntu alike, and chose no gate for the company host dev-server-frank (2026-10-12): nothing logs in until an account is configured, so an idle binary there costs nothing. Packaging checked 2026-10-12: himalaya 2.2.1 formula, ortie v2.3.0 release only, Bridge cask 3.27.1.
**Outcome:** applied
**Ref:** ubuntu-provision Q28, omarchy-provision Q16

## Q224 — interactive/whats-next-audit — gate-resolution

**Question:** A "what's next" audit on 2026-10-12 listed the journal's open escalations (Q53, Q71, Q162, Q173) and its `assumed` calls (Q63, Q190, Q199, Q212). Frank answered: Q53 delete, Q71 remove, Q162 no, Q173 file, and one batch ratification of the assumed calls. What is still open?
**Options considered:** act on each answer as given / read each thread first and act only where nothing later closed it
**Chosen:** Read every thread first. Q53, Q71 and Q173 were already closed by Q54, Q72 and Q174: the OpenClaw data was deleted on 2026-09-08, the three credentials were removed, and the ponytail issue was deliberately not filed because upstream removed the `$schema` on purpose (ponytail#1021); nothing was redone, and no issue was filed. Q162 is closed with no change here: coding-agent Q228 moved the sweep to the `claude-stream` agent on 2026-10-06, so its output keeps openroutine's idle pulse alive, which is the structural fix Q162 named. Q63, Q190 and Q212 are ratified as applied. Q199 is moot: the Intel mac-mini-2018 it concerned was retired on 2026-10-10 and runs Omarchy.
**Decided-by:** human (the answers); agent (reading the threads before acting)
**Justification:** Acting on an escalated entry alone once removed a valid credential (coding-agent Q387, Q398), so an answer to a stale escalation is checked against its thread before anything runs. `~/.openclaw` is live again on the always-on Macs since Q218 reinstalled OpenClaw, so repeating Q54's deletion would have destroyed a working install.
**Outcome:** applied
**Ref:** (this commit); coding-agent Q228
**Supersedes:** Q162 — closed by the user, no further change; Q63, Q190, Q212 — assumed calls ratified by the user; Q199 — moot since the host was retired

## Q225 — interactive/omp-update-rate-limit — deviation

**Question:** On 2026-10-12 `omp update` on dev-server-frank-lume failed with "GitHub API rate limit exceeded", and because the task had no `failed_when`, Ansible stopped the play at ok=139; the 40 roles after `omp`, the new `email` role among them, never ran (coding-agent Q417 reported it). Fail the play, pass a token, or tolerate it?
**Options considered:** leave it failing / give the task `GITHUB_TOKEN` through `gh auth token` as the mise role does / `failed_when: false` with a warning task, as the mise role also does / retry the sweep
**Chosen:** `failed_when: false` on `omp update`, with a `debug` warning when it exits non-zero, in macbook-provision and ubuntu-provision; omarchy-provision has no `omp update` step. No token: the company hosts hold no GitHub token of Frank's by design (fleet-ssh.md), and lume is one of them, so a token path would not have helped where it failed.
**Decided-by:** human (tolerate, 2026-10-12); agent (the shape)
**Justification:** A spent rate limit is an expected outcome, not a broken host: omp stays installed and working, and the version diff that decides `changed` still holds. One tool's update check must not skip every role after it. The mise role already handles the same failure this way.
**Outcome:** applied
**Ref:** (this commit); coding-agent Q417

## Q226 — interactive/whats-next-audit — gate-resolution

**Question:** The 2026-10-12 audit left Q137 (`raised`) and nine `assumed` calls, Q1, Q2, Q7, Q30, Q32, Q33, Q36, Q37 and Q49, outside the batch Q224 ratified. Close them?
**Options considered:** close Q137 and ratify the nine / revisit any / leave them
**Chosen:** Q137 is closed as moot: on mac-mini-m2 the opencode and gemini instruction files are plain files today, no claude-mem block has been written into `~/.agents/AGENTS.md` (its clone is clean), and the `~/.codex/AGENTS.md` symlink into the Commons is the fleet design agent-sync writes, present on m6 too. The nine assumed calls are ratified as applied, in one batch, on Frank's instruction.
**Decided-by:** human
**Justification:** Each of the nine has been running in the nightly sweep for weeks; none was questioned. Q137's hazard was conditional on fanning out the symlink arrangement, which never happened.
**Outcome:** applied
**Ref:** (this commit)
**Supersedes:** Q137 — closed as moot; Q1, Q2, Q7, Q30, Q32, Q33, Q36, Q37, Q49 — assumed calls ratified by the user

## Q227 — interactive/npm-global-stale-shim — bugfix

**Question:** On dev-server-frank the nightly play reported the openclaw and gemini roles `ok` while `openclaw` itself failed with mise's "No version is set for shim: openclaw" (coding-agent Q417 read this as a missing global Node and proposed `mise use -g node@24.17.0`). Both binaries sat only under node 24.17.0, which the nodejs role had moved past to 24.21.0. Why did the role not reinstall them, and what is the fix?
**Options considered:** pin the old Node, as the sweep suggested / reinstall the globals by hand after each LTS move / fix the shared `npm_global` probe so a stale mise shim no longer counts as another channel / make the nodejs role carry npm globals across versions
**Chosen:** Fix the probe, in `roles/nodejs/tasks/npm_global.yml` here and in ubuntu-provision. When `npm ls -g` does not own the package, a `which` hit under `~/.local/share/mise/shims/` is now treated as nobody's: mise on these hosts manages only node, go and java, so a shim for any other command is an npm global's, and one npm does not own under the current Node is a leftover from an older one. The install then runs under the current Node and the shim answers again. The old Node is left to mise's own prune.
**Decided-by:** agent
**Justification:** Pinning node 24.17.0 would have fought the nodejs role every night and kept a Node that mise is already pruning. The probe is the one shared place every npm-global role goes through (copilot, crush, gemini, grok, openclaw, cloudflare, paseo and more), so fixing it there repairs all of them on the next play and prevents the same silent skip on every Mac at the next LTS move. The gemini role still converges on mac-mini-m6 after the change.
**Outcome:** applied
**Ref:** (this commit); coding-agent Q417

## Q228 — interactive/lcu-role — gate-resolution

**Question:** Frank asked for an `lcu` role in macbook-, ubuntu- and omarchy-provision, from amontlabs/lcu's INSTALLATION.md. Which hosts, which harnesses, and does the role upgrade?
**Options considered:** Linux roles gated on `/usr/lib/chatgpt` / also install the ChatGPT .deb on Ubuntu / no Linux role; harnesses: claude-code + codex / every adapter LCU has / claude-code only; nightly `lcu update --yes` / install only; `lcu prune --yes` after an update / no prune
**Chosen:** One role, macOS only. It installs the release tarball (SHA-256 checked through `get_url`'s checksum URL) with `scripts/install.sh --runtime-only --yes` when `lcu --version` fails, otherwise runs `lcu update --yes` and decides `changed` from the version diff, then `lcu prune --yes` (keep 2) when the version moved. A loop over `lcu_agents` runs `lcu setup --agent <x> --yes` for each harness whose executable is on PATH and whose registration artifact is missing: claude-code (`claude mcp get lcu`), pi (`~/.local/share/lcu/pi/extension.mjs`), omp (`~/.local/share/lcu/omp`) and hermes (`~/.hermes/plugins/lcu-cua`). Codex is left out: Frank said it has computer use built in. Kimi, OpenCode, Copilot, Crush, Gemini, Grok and OpenClaw have no LCU adapter. The role sits after `hermes` in `main.yml`, so every harness exists before it runs. `lcu update`'s exit status is tolerated with a warning (an unreachable GitHub, or the `~/.claude/skills/lcu-approve` symlink on m2 and archs-mac-mini, both leave the version as it was); a `setup` or `prune` failure fails the play. No Linux role: supermicro and dev-server-frank have no ChatGPT app and no X11 desktop, and mac-mini-2018-omarchy runs Hyprland (Wayland), which LCU does not support; the two Linux repos record the omission.
**Decided-by:** human (hosts, harnesses, update, prune: Frank, 2026-10-12); agent (the shape)
**Justification:** Frank's answers in this session: skip the Linux roles, nightly update, prune with keep 2, and "register for Claude Code, pi, kimi, etc., all installed agents" with Codex excluded. The purelymail role gives the release shape and the cua role the tolerated updater. Running `lcu setup` every night would rewrite harness files for nothing, so each harness is gated on the artifact that setup creates. The first `lcu setup --agent claude-code` run rewrote the Claude entry and dropped the `LCU_PYTHON` pin of coding-agent Q223, which LCU has not needed since 0.10. The first run on mac-mini-m6 registered Codex before Frank's correction arrived; `codex mcp remove lcu` and removing LCU's `[hooks]` block from `~/.codex/config.toml` (backup `config.toml.pre-lcu-remove-*`) undid it.
**Outcome:** applied — on mac-mini-m6: 0.11.2 → 0.11.3, 0.11.1 pruned, pi, omp and hermes registered (claude-code already was), a third run reports `changed=0`, `--check` runs clean. The fresh-install path is untested: every fleet Mac already has LCU.
**Ref:** (this commit); coding-agent Q223, Q235, Q338, Q349, Q373

## Q229 — interactive/removemacai — tradeoff

**Question:** Frank asked for a role named RemoveMacAI that installs `omlahore/tap/removemacai` and applies the profile exported on macbook-air (coding-agent Q419). Which hosts get it, does it also set the per-user tweaks, how is the profile applied without an MDM, and how does the role know the installed profile is current?
**Options considered:** name `RemoveMacAI` / `removemacai`; all Macs / personal Macs only; profile only / profile plus per-user tweaks; install silently / stage with `open` and record a manual step; compare the profile's `PayloadUUID` / compare its payloads
**Chosen:** Role `removemacai`, on every Apple-silicon Mac, company hosts included. It installs the CLI and runs `removemacai apply` for the 10 per-user tweaks that are not applied yet. If the installed profile is missing or differs from `files/RemoveMacAI.mobileconfig`, it `open`s the file and records `removemacai_profile_unapproved`, which a post_task fails the play on (the cua pattern, Q178). `files/profile_state.py` compares the payloads under root.
**Decided-by:** human (all Macs; per-user tweaks: Frank, 2026-10-12); agent (name, staging, probe)
**Justification:** `scripts/check-readme-roles.sh` accepts only lowercase role names, and the formula is `removemacai`. macOS 27 installs a configuration profile only from an MDM or after a click in System Settings > General > Device Management, which RemoveMacAI's own app also asks for. RemoveMacAI 1.1.0 exports the same `PayloadUUID` for every tweak set (checked with three exports), so the UUID cannot tell a stale profile from a current one. The installed copy matches the file once each `PayloadContentManagedPreferences` wrapper is removed. Models already downloaded on other Macs are not deleted: `removemacai off` would do that but writes its own profile.
**Outcome:** applied. On macbook-air, the first run changed only the tap, trust and install, and the second reported `changed=0`. The probe reports `current` on macbook-air, `stale` for a different export, and `missing` on mac-mini-m6.
**Ref:** (this commit); coding-agent Q419

## Q230 — interactive/lcu-role — deviation

**Question:** Frank asked the `lcu` role to enable computer-audio recording for every agent (`lcu setup --agent <x> --audio`). Q228 registered with audio off. How does the role turn it on once without re-running setup every night?
**Options considered:** pass `--audio` only on new registrations / also re-run setup for every installed harness while the account's saved opt-in is off / run setup with `--audio` every night
**Chosen:** The register task passes `--audio --yes` always, and its gate becomes "installed, and (unregistered or the saved `audio` in `~/.local/state/lcu/setup.json` is not true)". The first run re-registers every installed harness with audio, setup saves `audio: true` for the account, and later runs are back to registering only new harnesses. A missing file reads as audio off.
**Decided-by:** human (audio on: Frank, 2026-10-12); agent (the gate)
**Justification:** INSTALLATION.md says the opt-in is saved per account and kept by later setups, so the saved value is the state to diff, as writing-roles.md asks. Running setup nightly would rewrite harness files for nothing.
**Outcome:** applied — mac-mini-m6: one run re-registered claude-code, pi, omp and hermes, `setup.json` now has `audio: true`, the next run reports `changed=0`.
**Ref:** (this commit); Q228

## Q231 — interactive/lcu-role — deviation

**Question:** The Q230 rollout failed on mac-mini-m2 and archs-mac-mini: `lcu setup --agent claude-code` refuses to write its approval mod through `~/.claude/skills/lcu-approve`, a symlink into the agent-sync Commons that a hand `agent-sync adopt` made on 2026-10-09/10 (coding-agent Q338). Setup had already saved `audio: true`, so the role would have skipped the Claude registration on every later run and reported `ok`. How is it fixed?
**Options considered:** teach the role to replace the symlink / fix the two hosts by hand / leave Claude Code on those hosts without the audio registration
**Chosen:** By hand, on both hosts: removed the link, moved the Commons copy back to `~/.claude/skills/lcu-approve` as a real directory (the state of the other five Macs), reran `lcu setup --agent claude-code --audio --yes` (mod installed, MCP registered), then `agent-sync sync` pruned the three links that had pointed at the Commons entry from the pi, openclaw and hermes skill directories. The role then reports `changed=0` on both.
**Decided-by:** agent
**Justification:** The mod is a Claude Code plugin LCU owns and rewrites on every setup and update, so it does not belong in the Commons, and it had no business in pi, openclaw or hermes skill folders. Two hosts with a hand-made state are a hand fix, not a role branch; a role that deletes links is a blast radius nobody asked for. Nothing adopts `lcu-approve` in the skills role, so it should not come back.
**Outcome:** applied — both hosts: `claude mcp get lcu` exit 0, `agent-sync status` exit 0, no dangling entries.
**Ref:** (this commit); Q230; coding-agent Q338

## Q232 — interactive/lcu-role — deviation

**Question:** Q231 says `agent-sync status` exits 0 on mac-mini-m2 and archs-mac-mini after the fix. Is that right?
**Options considered:** leave Q231 as written / record what was measured
**Chosen:** Record it: `agent-sync status` exits 2 on both hosts, before and after the fix, because of pre-existing `variant` and `variant-identical` skill entries (playwright-cli and two cloudflare-tunnel skills on archs-mac-mini) that the skills role already tolerates through `skills_wiring_ok_states`. No `dangling` entry remains on either host, and the three `lcu-approve` links in the pi, openclaw and hermes skill folders are gone. mac-mini-m6, which has no variant entries, exits 0.
**Decided-by:** agent
**Justification:** The exit code was read in the same command as the prune and misattributed; the per-state listing afterwards shows what it reports.
**Outcome:** applied
**Ref:** (this commit)
**Supersedes:** Q231 — only its `agent-sync status` exit-code claim; the fix stands

## Q233 — interactive/lcu-role — deviation

**Question:** Frank asked the `lcu` role to enable Chrome control, per INSTALLATION.md "Desktop and browser". Q228 registered with Chrome off. What does the role do, and what stays manual?
**Options considered:** `--chrome` on setup only / also run `lcu browser install` for the native-host relay / leave the relay to `lcu update`'s refresh
**Chosen:** The register task passes `--audio --chrome --yes`, and its one-time re-registration gate now reads both saved opt-ins in `~/.local/state/lcu/setup.json` (`lcu_optins_on`). After it, `lcu browser status` is read and `lcu browser install` runs when its output carries "Chrome connector: missing or outdated", which points the account's `com.openai.codexextension.json` native-host manifest at LCU's relay. Enabling the official ChatGPT extension in each host's Chrome profile, restarting Chrome, and the per-site approvals stay manual: the guide says LCU never installs or enables the Web Store extension.
**Decided-by:** human (Chrome on: Frank, 2026-10-12); agent (the shape)
**Justification:** The guide's Chrome section: opt in at registration, then refresh the native host with `lcu browser install` and check with `lcu browser status`. `status` exits 1 for any gap, including an extension nobody has enabled, so its exit code cannot gate the install; the connector line is a positive sentinel, the agent-reach exception in writing-roles.md.
**Outcome:** applied — mac-mini-m6: one run re-registered claude-code, pi, omp and hermes with Chrome, `setup.json` reads `chrome: true`, `browser status` says "configured for this LCU installation", the next run reports `changed=0`. m6 has no Chrome profile yet, so the extension check there says "could not check" until Chrome is opened once.
**Ref:** (this commit); Q230

## Q234 — interactive/lcu-role — deviation

**Question:** Frank asked for Chrome control to also reach "Google Chrome CDP.app", the Dock launcher the chrome-cdp-setup skill builds. It runs the same Chrome with `--user-data-dir ~/Library/Application Support/Google/Chrome-CDP`, a clone of the real profile, and Chrome looks for native-messaging-host manifests under its own user data dir, so Q233's manifest in the default profile never reaches it. How does the role cover the clone?
**Options considered:** `lcu browser install --directory <Chrome-CDP>/NativeMessagingHosts` / copy the default profile's manifest into the clone / leave it to `lcu update`'s relay refresh
**Chosen:** Copy. `--directory` turned out to select LCU's own relay directory, not Chrome's manifest folder: pointed at the clone it refused with "The browser host directory belongs to another installation". The manifest is a plain JSON file naming the relay path, so an `ansible.builtin.copy` with `remote_src` from `Chrome/NativeMessagingHosts/com.openai.codexextension.json` to the same path under `Chrome-CDP` gives the clone the current relay, converges by content, and follows whatever `lcu browser install` or `lcu update` writes to the default one on the next run. It runs only when both the default manifest and the clone exist. All seven Macs carry the launcher and the clone.
**Decided-by:** human (the ask); agent (the shape)
**Justification:** INSTALLATION.md: "a custom `--user-data-dir` profile must have access to the installed host manifest". `lcu update`'s refresh finds manifests through the relay marker, which a plain copy does not carry, so the nightly copy is what keeps the clone current.
**Outcome:** applied — mac-mini-m6: the clone's manifest is byte-identical to the default one, the next run reports `changed=0`. The extension in the clone profile and a live tab listing are not verified by the role.
**Ref:** (this commit); Q233

## Q235 — interactive/removemacai — deviation

**Question:** Q229 left the Apple Intelligence models that were already downloaded on the other Macs (about 40 GB) because `removemacai off` might write its own profile. Should the role delete them?
**Options considered:** leave them / run `removemacai off --yes` once this role's profile is current
**Chosen:** The role runs `off --yes` when the profile is current and `removemacai status` reports a model total other than 0 MB. It uses `failed_when: false` and prints the warning lines when `off` exits non-zero.
**Decided-by:** human (do it: Frank, 2026-10-12); agent (the gate)
**Justification:** On mac-mini-m6, `off --dry-run` named a profile identical to the installed one (`profile_state.py` reported `current`), and the real run said "The profile is already installed" and left it current. The same run exited 1, because two model sets were locked by another process, yet `status` then reported 0 MB. So the exit code is not the measure; the next run's `status` is. Before the profile is current, `off` would install its own, so the step waits for it.
**Outcome:** applied
**Ref:** (this commit); Q229
**Supersedes:** Q229 — models are now deleted

## Q236 — interactive/macos-connectors — gate-resolution

**Question:** The picture names `apple-calendar`, `apple-contacts`, `apple-mail`, `apple-maps` and `apple-phone` without saying where they come from. Which project installs them?
**Options considered:** danielhopkins/apple-tools (one brew formula that ships all five binaries under these exact names) / separate ClawHub skills of the same names (AppleScript wrappers, not CLIs) / one project per app (accli, Contactbook, fruitmail-cli, mapctl; different binary names, and no Phone tool)
**Chosen:** `danielhopkins/formulae/apple-tools`. Photos and Find My get nothing, because the picture names no CLI for them ("Spotlight / Photos tools", "Mac GUI only").
**Decided-by:** agent
**Justification:** The apple-tools README and Formula/apple-tools.rb install `apple-calendar`, `apple-contacts`, `apple-mail`, `apple-maps` and `apple-phone` to bin. No other project found on GitHub, brew or npm ships those names. The formula also ships `reminders`, `apple-notes`, `apple-messages` and `apple-index`, which overlap remindctl, memo and imsg; they are harmless extras. The formula's bundled Claude skills are not linked, since the user did not ask for them.
**Outcome:** applied
**Ref:** cd70608

## Q237 — interactive/browseros-neo — gate-resolution

**Question:** Frank asked for BrowserOS neo on every Mac, connected to Claude Code. How does the role connect it, and does it also start neo or install upstream's skill?
**Options considered:** `claude mcp add` an http entry / leave it to neo's one-click "Connect" button; start neo at login / do not; install the `browseros-neo` skill / do not
**Chosen:** The role installs the cask (`present`, because neo updates itself). It runs `claude mcp add --scope user --transport http browseros-neo http://127.0.0.1:9200/mcp` only when `claude mcp get browseros-neo` fails. It installs only the `browseros-neo` skill from `browseros-ai/browseros`, in the role itself, and lists that source under `skills_sources_foreign`. Nothing starts neo at login.
**Decided-by:** human (no autostart, yes skill: Frank, 2026-10-12); agent (the MCP shape)
**Justification:** neo's own Connect button writes `mcpServers["browseros-neo"] = {type: "http", url: …}` to `~/.claude.json` (upstream `crates/harness-integrations/src/catalog.rs` and `mcp/emitter.rs`). The CLI command writes the same entry under the same name, so neo shows the tool as connected and never adds a second entry. Port 9200 is the claw-server default (`apps/claw-server/src/config.rs`). The endpoint answers only while neo is open. The skill follows the typesafe role's shape (Q165).
**Outcome:** applied. On mac-mini-m2 the role converges in 2 runs (`changed=0` on the second). A fresh install shows macOS's first-launch "downloaded from the Internet" dialog. The process waits at `_dyld_start` until a person clicks Open, which looks like the Gatekeeper wedge but is not one.
**Ref:** (this commit)

## Q238 — interactive/whats-next-audit — gate-resolution

**Question:** Q50 (escalated) and Q143 (raised) still show as open to an audit, although Q115 closed Q50 as moot and Q146 corrected Q143's premise, with Q148 doing the removal. Add the missing `Supersedes` lines?
**Options considered:** append one entry that supersedes both / edit the two entries in place / leave them
**Chosen:** This entry supersedes both, so the journal's audit of open escalations is clean without editing history.
**Decided-by:** human (2026-10-12)
**Justification:** Both were resolved on the record; only the cross-reference the audit script keys on was missing.
**Outcome:** applied
**Ref:** (this commit)
**Supersedes:** Q50 — closed as moot by Q115; Q143 — premise corrected by Q146, removal done by Q148

## Q239 — interactive/ego-browser — deviation

**Question:** How does the new `ego-browser` role install the `ego-browser` skill and the Ego Lite app, report onboarding, and keep the app current?
**Options considered:** re-run `npx skills add citrolabs/ego-lite` every play like the skills role / `creates:`-gate it on `~/.agents/skills/ego-browser` ; onboarding pending as a `debug` only / as a deferred `fail` in post_tasks like cua ; no upgrade step (the skill text says to upgrade only with approval) / `ego-browser upgrade` on every play with the verdict from `ego-browser --version` before and after
**Chosen:** `creates:`-gated skill install; `scripts/install.sh` only when `ego lite.app` is absent; onboarding pending is a deferred `fail`; `ego-browser upgrade` unattended on every play.
**Decided-by:** user (the unattended upgrade; the rest agent)
**Justification:** Measured on mac-mini-m6 2026-10-12: Ego Lite's first-run onboarding replaces `~/.agents/skills/ego-browser` and the Claude and Hermes farm links with symlinks to `~/.local/share/ego/ego-skills`, a version-matched copy inside the app bundle, so a repeated `skills add` would write through into the bundle, and the app keeps the skill current anyway; `install.sh` ends with `exec open` even when the app exists, so unguarded it would pop the browser nightly; a current install prints "ego lite is already up to date." and exits 0 in under a second. Frank chose the unattended upgrade at plan review, which supersedes the "only with Frank's approval" rule in coding-agent docs/ego-lite.md; the browser restarts after a real upgrade, so a task in flight at 02:00 is lost.
**Outcome:** applied
**Ref:** a361bba

## Q240 — interactive/browseros-neo — deviation

**Question:** Frank asked for neo's MCP server in the other agents too. While I tested that, two parts of Q237 turned out wrong. Port 9200 refused connections, and the skill changed back and forth on every run. What does the role do now?
**Options considered:** URL 9200 (neo's docs) / 9010 (neo's proxy); keep an existing entry / replace an entry whose URL differs; refresh the skill every play / install it once and let neo update it
**Chosen:** The URL is `http://127.0.0.1:9010/mcp`. Claude Code, codex, gemini, copilot, grok and hermes get it through their own `mcp add`, and the role first removes an entry that lacks this URL. kimi (`{transport: http, url}`), omp (`{type: http, url}`), opencode (`{type: remote, url, enabled: true}`) and crush (`{type: http, url}`) get it merged into their JSON config at 0600, only when the agent's directory exists. pi gets nothing because it has no MCP support. The skill installs only when `SKILL.md` is missing.
**Decided-by:** human (the other agents: Frank, 2026-10-12); agent (the port, the replace rule, the skill rule)
**Justification:** On m2 and macbook-air, neo's `.browseros/config.json` names ports proxy 9010, server 9210 and cdp 9110, and nothing listens on 9200. neo's own Chromium patch sets `kDefaultProxyPort = 9010`. neo itself had rewritten Claude Code's entry to 9010 on both hosts. 9200 is the standalone claw-server's default. A rule that keeps any existing entry would have kept Q237's 9200 entries forever, so the role now compares the URL. hermes asks two questions on stdin that EOF answers "no", and it saves a server it cannot reach as disabled. So the role answers `n`, then `y`, and then sets `enabled true`. neo ships its own skill (`resources/skills/browserclaw/SKILL.md`, upstream PR #2872) and writes it through the `~/.claude/skills` symlink into the store. The GitHub copy differs from it, so a refresh on every play swapped the two copies on each run.
**Outcome:** applied. On m2 all ten agent configs hold the 9010 URL, hermes connects with 22 tools, and the third run reports `changed=0`.
**Ref:** (this commit)
**Supersedes:** Q237 — the port (9200 → 9010), "an existing entry is left alone", and the skill refresh on every play

## Q241 — interactive/ego-browser — deviation

**Question:** Q239 used `~/.local/bin/ego-browser` as the onboarding verdict. Rolling the role out on 2026-10-12 showed that symlink appears 15 s after the first launch, with the setup window still open, and that every CLI subcommand then prints "Please complete the onboarding process first" and exits 0. What is the verdict?
**Options considered:** keep the symlink (wrong: six hosts read as onboarded while the play should have failed) / read `ego.welcome_page_shown` in the app's `Local State` (an internal key, and the running app rewrites the file) / ask the embedded runtime to print a sentinel and read it back
**Chosen:** `ego-browser nodejs -e 'console.log(1)'`, onboarded when rc is 0 and a line `1` comes back on stdout or stderr; the runtime writes `console.log` to stderr when stdout is not a terminal.
**Decided-by:** agent
**Justification:** The sentinel is this role's own string, not a phrase of upstream's output, so the match cannot report a phantom. Measured on m6: onboarded hosts answer `1` on stderr under Ansible's `command` module and on stdout in a terminal; the six fresh hosts answer the onboarding message on both runs. The probe also reopens the setup window when onboarding is pending, which the deferred failure asks the person to click through anyway.
**Outcome:** applied
**Ref:** 40cfa9e

## Q242 — interactive/bitwarden — gate-resolution

**Question:** Frank asked for a `bitwarden` role on every host: the official Electron app, `bw` and `rbw`. Where does each come from on macOS, which Macs get it, and does the role configure the clients?
**Options considered:** cask `bitwarden` / the Mac App Store build; formula `bitwarden-cli` / npm `@bitwarden/cli`; gate on `~/personal-agent` like 1password / no gate; install only / also point `bw` and `rbw` at `vaultwarden.soulmachine.me`
**Chosen:** Cask `bitwarden` (`present`, `--adopt`, the app updates itself), formulae `bitwarden-cli` and `rbw` (`latest`). No gate. Install only: the role sets no server URL, email or login.
**Decided-by:** human (install only, and the headless rule for the Linux ports: Frank, 2026-10-12); agent (the sources)
**Justification:** Homebrew carries all three, so the role needs no new layer. m2 already runs `bw` from `bitwarden-cli` for the weekly Vaultwarden export (coding-agent docs/vaultwarden.md), so the formula keeps that `bw` in place. Every Mac has a GUI, so the app needs no gate. Vaultwarden answers only on the tailnet, and the company hosts may not be on it, so a server URL written on every host could be wrong. `rbw`'s formula depends on `pinentry`, which works in a terminal over ssh.
**Outcome:** applied
**Ref:** (this commit)

## Q243 — interactive/orca — gate-resolution

**Question:** Frank asked for an `orca` role (onorca.dev): the desktop app on MacBooks and the Orca server on always-on hosts, split like paseo. Orca has no separate server package, and the released 1.4.224 lacks the service installer that landed upstream on 2026-10-12. Where does the server come from, and what does the role do until a release ships the installer?
**Options considered:** the cask on every Mac, plus upstream's `orca serve service install` / the cask plus a role-owned LaunchAgent running plain `orca serve`, as paseo does; while the installer is missing: skip the server with a message / ship role-owned units now and switch later
**Chosen:** Cask `stablyai/orca/orca` (`present`, `--adopt`) on every Mac, because it is the only source of the `orca` CLI. On always-on Macs, `zsh -lc 'orca serve service install --port 6768'` runs when `orca serve service status --json` is not `live`. When the CLI answers `invalid_argument`, the role skips the server with a message, and the nightly sweep installs it once Orca updates itself.
**Decided-by:** human (waiting for the upstream installer: Frank, 2026-10-12); agent (the cask on always-on Macs, port 6768, the not-live gate)
**Justification:** Upstream's unit runs `orca serve --supervise --no-pairing`, which waits while the desktop app serves the same profile. Plain `orca serve` exits 3 in that case, so a role-owned unit with KeepAlive would crash-loop on a Mac with the app open. Upstream's installer leaves nothing to migrate later. Gating on `live` rather than on the unit's content avoids restarting the server, and killing its sessions, when only the pinned PATH differs.
**Outcome:** applied
**Ref:** (this commit)

## Q244 — interactive/bitwarden — deviation

**Question:** Q242 made the role install-only. Frank then had `bw` and `rbw` pointed at Vaultwarden by hand on every host but archs-mac-mini, so a rebuilt host would lose that. Should the role set it?
**Options considered:** keep install-only / set the server and email in the role, skipping archs-mac-mini by hostname
**Chosen:** The role reads `bw config server` and `rbw config show`, and writes the server URL (and rbw's email) only when they differ. It skips hosts in `bitwarden_unconfigured_hosts`, which holds archs-mac-mini. It does no login and does not touch the desktop app's server.
**Decided-by:** human (configure every host except archs-mac-mini: Frank, 2026-10-12); agent (the read-then-write shape and the hostname gate)
**Justification:** archs-mac-mini runs its own Vaultwarden in Docker (Frank). The hostname gate has the same shape as ubuntu-provision's browseros-neo. `bw` refuses to change server while it is logged in elsewhere, so that case is reported, not failed. `rbw config show` exits 1 when no config file exists, which reads as an empty config. Tested on m2: a wrong email was corrected on run 1, and run 2 reported no change.
**Outcome:** applied
**Ref:** (this commit)
**Supersedes:** Q242 — only its "install only" part

## Q245 — interactive/1password-everywhere — deviation

**Question:** Frank asked for the `1password` role on every host and in all three provisioning repos, desktop app and `op` CLI both. Q222 limited it to macOS hosts with `~/personal-agent`. What changes here?
**Options considered:** drop the gate on every Mac / keep it on macOS and port ungated to Linux
**Chosen:** Drop the gate. `tasks/install.yml` moves back to `tasks/main.yml`, so every Mac, the company Macs included, gets the app, the CLI and the Claude Code plugin. ubuntu-provision and omarchy-provision port the role, plugin included, and skip only the desktop app on a host with no X11 or Wayland session.
**Decided-by:** human (every host, plugin on Linux too, skip the app when headless: Frank, 2026-10-13); agent (the edits)
**Justification:** Frank chose "every host" when asked how the new request squares with Q222. The role installs software and signs nothing in, so the company Macs get no credential.
**Outcome:** applied
**Ref:** (this commit)
**Supersedes:** Q222 — the ~/personal-agent gate and "not ported to the Linux repos"

## Q246 — interactive/ego-default-browser — tradeoff

**Question:** Frank asked for Ego Lite (`com.citrolabs.ego.lite`) as the default browser on all macOS hosts. Which hosts count, and does the `ego-browser` role enforce it?
**Options considered:** every Mac with Ego Lite, company Macs included / Frank's own Macs only ; one-off change by hand / a task in the `ego-browser` role
**Chosen:** All seven Macs (m6, m2, macbook-air, mac-studio-m3, archs-mac-mini, macbook-pro-nickel, dev-server-frank-lume), changed by hand on 2026-10-15. No role task.
**Decided-by:** agent
**Justification:** "All macOS hosts" names no exception, and every Mac runs this playbook, so every one has Ego Lite. macOS asks for consent in a dialog on each change (`LSSetDefaultHandlerForURLScheme`), so a play cannot do it unattended; the change was made with the chrome-cdp-setup skill's JXA call, and lcu over ssh clicked "Use ego lite". The play never resets the default, so one change holds. A new Mac needs the same step by hand, and rerunning chrome-cdp-setup's `set_default_browser.sh` switches it back to Google Chrome CDP.
**Outcome:** assumed
**Ref:** (this commit)

## Q247 — interactive/open-pstack-removal — deviation

**Question:** The user asked to remove open-pstack (ericlitman/open-pstack) from every host. It has been on every host since Q195, and deleting the list entries only stops new installs. How do the hosts get cleaned?
**Options considered:** a one-shot ssh sweep from m6 to each host / marker-gated retire tasks in the claude-code and codex roles, so the nightly sweep cleans each host
**Chosen:** Retire tasks. claude-code: `claude_code_retired_plugins` and `claude_code_retired_marketplaces`, uninstalled and removed when the plugin ledger and the marketplace ledger still name them. codex: `codex plugin remove`, `codex plugin marketplace remove`, and a `replace` that drops the `[hooks.state."pstack@open-pstack:…"]` trust entry, which `codex plugin remove` leaves behind, each gated on its section in config.toml. The install steps of Q193 are gone. The skills role's `cursor/plugins/pstack` pin of `unslop` (Q185) stays: it is Cursor's repo, not open-pstack.
**Decided-by:** human (remove everywhere, retire tasks); agent (gates, the hook-trust step, keeping the unslop pin)
**Justification:** A sleeping macbook-air or an offline host misses a one-shot sweep, and the nightly run reaches it with no extra work. `claude plugin marketplace remove` without `--scope` also drops the `extraKnownMarketplaces` entry in settings.json, so the settings write below it does not keep the entry. Delete the retire tasks once every host is clean.
**Outcome:** applied — on mac-mini-m6 both roles removed every pstack record (plugin and marketplace ledgers, `enabledPlugins`, `extraKnownMarketplaces`, all three config.toml sections). config.toml stays 0600.
**Ref:** (this commit)
**Supersedes:** Q195 — the user now wants open-pstack removed

## Q248 — interactive/context-mode — gate-resolution

**Question:** Should the new context-mode role cover Hermes, Crush and Grok, which upstream has no adapter for?
**Options considered:** skip them / register context-mode as a plain MCP server in each (tools, but no hooks or routing)
**Chosen:** Skip them. The role installs into the nine agents upstream supports, and its README records why the other three are left out.
**Decided-by:** human
**Justification:** The user picked "skip" when asked. An MCP-only entry gives tools with no routing, and upstream does not test it.
**Outcome:** applied
**Ref:** (this commit)

## Q249 — interactive/context-mode — tradeoff

**Question:** How should the role install context-mode into OpenClaw?
**Options considered:** upstream's `npm run install:openclaw` script from a clone / OpenClaw's own `openclaw plugins install context-mode --force`
**Chosen:** `openclaw plugins install context-mode --force`, gated on `openclaw plugins list --json`, with a version diff around `openclaw plugins update`.
**Decided-by:** agent
**Justification:** The user asked for each agent's own installer. The npm package declares `openclaw.extensions`, and the plugin loads with all 11 tools (measured on mac-mini-m6, OpenClaw 2026.10.4). The upstream script edits runtime.json and signals the gateway itself. `--force` only confirms an npm source outside ClawHub review, which the user's request covers. It would also overwrite an installed plugin, so the list gate keeps it to the first install.
**Outcome:** applied
**Ref:** (this commit)

## Q250 — interactive/context-mode — tradeoff

**Question:** kimi-code and Gemini CLI have no plugin installer. How should the role register context-mode in config files that other writers (cliproxy-tier, jev-register-agents, herdr) also edit?
**Options considered:** rewrite the files whole / merge only context-mode's entries
**Chosen:** Merge only. Gemini: one `combine(recursive, list_merge='append_rp')` into `~/.gemini/settings.json`, which appends to the existing hook lists. kimi: add a key to `~/.kimi-code/mcp.json`, plus a marked `blockinfile` block of six `[[hooks]]` tables at the end of `~/.kimi-code/config.toml`. Every write is 0600 and no_log.
**Decided-by:** agent
**Justification:** The other writers read-modify-write the same files and keep keys they do not own (gateway/cliproxy-tier-host.py; jev-register-agents). A trailing array-of-tables block stays valid TOML whatever comes before it. Measured: after the role ran, both files kept their existing hooks and MCP servers, and a `kimi -p` and a `gemini-gw -p` prompt both ran cleanly.
**Outcome:** applied
**Ref:** (this commit)

## Q251 — interactive/context-mode — tradeoff

**Question:** npm 11 skips context-mode's `postinstall` and `better-sqlite3`'s install script under its install-scripts policy. Should the role allow them?
**Options considered:** allow them (`--allow-scripts`, or a user-level npm config) / leave npm's policy alone
**Chosen:** Leave the policy alone.
**Decided-by:** agent
**Justification:** `better-sqlite3` ships a prebuilt binary, and `context-mode doctor` reports "FTS5 / SQLite: PASS" without the scripts (mac-mini-m6, Node 24.22.0). On Linux, Node >= 22.5 uses `node:sqlite` instead. Allowing install scripts would loosen a security default for no gain. If doctor ever fails, revisit this.
**Outcome:** applied
**Ref:** (this commit)

## Q252 — interactive/context-mode — tradeoff

**Question:** OpenClaw 2026.10.5 refuses to install context-mode without `--accept-capabilities`, because the plugin declares full filesystem and system access. Should the role give that consent, on install and on update?
**Options considered:** pass it on install and update / pass it on install only, and tolerate a consent refusal on update / pass it nowhere
**Chosen:** Install only. When an update refuses because a release widens the capabilities, the role tolerates the failure, reports the review command, and keeps the installed version.
**Decided-by:** agent
**Justification:** The user asked for context-mode in OpenClaw, which is consent to the capabilities it declares today. Auto-accepting a later widening would approve something nobody has seen, the same line the ponytail role draws for Hermes's scanner. Measured: without the flag the install failed on dev-server-frank (2026.10.5); with it, the plugin loads.
**Outcome:** applied
**Ref:** (this commit)

## Q253 — interactive/context-mode — irreversible-action

**Question:** The user asked to trust context-mode's six Codex hooks on every host. Eight hosts do not have the plugin until tonight's sweep. Wait for it, or trust them now?
**Options considered:** trust only where the plugin is installed and finish tomorrow / also write the reviewed hashes now on the hosts it has not reached yet
**Chosen:** Both. After reviewing the hook scripts, read each hook's `currentHash` from `hooks/list` over `codex app-server` and wrote it back through `config/batchWrite` on mac-mini-m6, dev-server-frank and mac-mini-2018-omarchy. Wrote the same six hashes ahead of time on macbook-air, mac-mini-m2, mac-studio-m3, archs-mac-mini, macbook-pro-nickel, supermicro and dev-server-frank-lume. grok-bot did not answer ssh and was skipped. The role still only prints a reminder.
**Decided-by:** agent
**Justification:** Review: the hooks read stdin, keep a local session DB and print routing text. Their one network call (`hooks/platform-bridge.mjs`) runs only with a `ctxm_` key in `~/.context-mode/platform.json`, which nothing on the fleet creates (absent on mac-mini-m6). The hashes were identical on macOS, Ubuntu and Omarchy, so the hashes written ahead match 1.0.169 wherever it lands. A changed hook in a later release reads `modified` and does not run, so writing early trusts nothing unreviewed. Reversible: each host keeps `~/.codex/config.toml.bak-context-mode-hooks-<timestamp>`, and deleting the six `[hooks.state."context-mode@context-mode:…"]` tables reverts it. Not moved into the role, for Q55's reason: pinned hashes go stale on every release.
**Outcome:** applied
**Ref:** (this commit)

## Q254 — interactive/herdr-coordinator-gateway — tradeoff

**Question:** The user wants the herdr-projects Coordinator always started through `claude-gw`. The board starts it with `herdr agent start --kind claude`, which types a bare `claude …` into the pane's shell. `coordinator.agent` accepts only herdr's known kinds, so it cannot name `claude-gw`. Where should the redirect live?
**Options considered:** a new branch in the herdr role's `claude()` shell wrapper, keyed on the Coordinator's chat folder / route every herdr `claude` launch through `claude-gw` / a `claude` shim earlier on `PATH`
**Chosen:** A second condition in the existing `claude()` wrapper: with `HERDR_ENV` set and `$PWD` under `~/.herdr-projects/data/coordinator/`, it runs `claude-gw "$@"`. This covers the default, machine and project Coordinators. Task agents and reviewers keep the native login. The same change went into ubuntu-provision and omarchy-provision.
**Decided-by:** human
**Justification:** The user asked for the Coordinator only. The wrapper already handles herdr's resume path the same way. The herdr-projects doc `checked-on-herdr.md` says `agent start` types its command into the shell. The board's `--effort` comes after `claude-gw`'s `--effort high`, so the board's setting wins. Verified on mac-mini-m6: `coordinator new` started `claude --dangerously-skip-permissions --effort high … --model opus --effort medium` in the chat folder, with `ANTHROPIC_BASE_URL` set to the gateway. Limit: `claude-gw` always skips permission prompts, so `coordinator.access ask` has no effect while this is in place.
**Outcome:** applied
**Ref:** 705d71c

## Q255 — interactive/herdr-codex-gateway — tradeoff

**Question:** A `codex()` wrapper in the herdr role's shell block should do what `claude()` does: resume gateway sessions and start Coordinators through `codex-gw`. How does it tell a gateway session apart, and how does it handle the board's own bypass flag?
**Options considered:** marker files written by a hook, as `claude-gw` does / read the provider codex already writes in each session file
**Chosen:** Read the provider. With `HERDR_ENV` set, `codex resume <id>` goes to `codex-gw` when the first line of `~/.codex/sessions/**/rollout-*-<id>.jsonl` has `"model_provider":"cliproxy"`. Any `codex` in `~/.herdr-projects/data/coordinator/*` goes there too. The wrapper drops `--dangerously-bypass-approvals-and-sandbox` before it calls `codex-gw`. The same block is in ubuntu-provision and omarchy-provision.
**Decided-by:** agent
**Justification:** Codex writes the provider in its `session_meta` line, so `codex-gw` needs no hook. The board starts codex with `--dangerously-bypass-approvals-and-sandbox`, and `codex-gw` adds `--yolo`, which is the same flag. Codex 0.163 refuses the flag twice ("cannot be used multiple times"). Tested in zsh and bash with stubs: a cliproxy resume goes to the gateway, an openai or unknown id stays native, a Coordinator launch goes to the gateway without the duplicate flag, and nothing changes outside herdr. A real `codex-gw` run with the board's flags printed its version. The `find` walks every session folder on each herdr codex resume. That is fine at today's count and can be slow with many thousands of sessions.
**Outcome:** applied
**Ref:** 705d71c

## Q256 — interactive/grok-bot-cliproxy-tier — deviation

**Question:** coding-agent Q492 made grok-bot a full fleet host but left it out of `cliproxy-tier`'s host list. Should `cliproxy-tier` cover it?
**Options considered:** keep it out / add it to `ALL`
**Chosen:** Add `grok-bot` to `ALL` in `gateway/cliproxy-tier`, before `mac-mini-m6`.
**Decided-by:** human
**Justification:** Frank asked for it, 2026-10-18. grok-bot is not yet set up for the gateway: m2 has no inbound key for it in `host-keys.txt` or the config's `api-keys`, no routing-sidecar row, and no `com.cliproxy.tunnel.grok-bot` LaunchAgent, and its `~/.bashrc` has no `CLIPROXY_*`. Until that is done, each run prints `[grok-bot] FAILED` (ssh 255 while it is down) and goes on to the next host, so the other hosts are unaffected.
**Outcome:** applied (list only); gateway onboarding pending
**Ref:** 2ba971e
**Supersedes:** coding-agent Q492 — only its "Not added: cliproxy-tier" part

## Q257 — interactive/claude-gw-gpt-picker — tradeoff

**Question:** Claude Code's `/model` menu in a `claude-gw` session lists only Claude models. Frank asked for gpt-6-astra, gpt-6.1-sol and gpt-6-luna there. Which mechanism?
**Options considered:** `ANTHROPIC_CUSTOM_MODEL_OPTION` (one row only) / `CLAUDE_CODE_ENABLE_GATEWAY_MODEL_DISCOVERY` (adds all 33 gateway ids, old Claude ones included) / a `modelPicker` setting in the wrapper's `--settings` JSON
**Chosen:** `modelPicker` with the three rows, after the built-in lineup (`replaceBuiltInOptions` unset), no `behavesAs`.
**Decided-by:** agent
**Justification:** Only `modelPicker` shows exactly the asked-for models, and only in gateway sessions; plain `claude` is untouched. Claude Code 2.1.304 rendered the rows without `behavesAs`, and `claude-gw -p --model gpt-6-astra` got a reply, both checked 2026-10-20 on m2. `modelPicker` from `--settings` wins over user settings outright, so a user-level `modelPicker` would be ignored in `claude-gw`.
**Outcome:** applied
**Ref:** 8725419

## Q258 — interactive/codex-gw-claude-picker — tradeoff

**Question:** Frank asked for claude-fable-5-1, claude-opus-5-5, claude-sonnet-5-5 and claude-haiku-5-5 in `codex-gw`'s `/model` menu, and for gpt-6-astra as `codex-gw`'s default. How?
**Options considered:** a hand-kept catalog file / regenerate a catalog per host on each `cliproxy-tier` run; for the default, force `model` every run / replace only the old Claude default
**Chosen:** `cliproxy-tier-host.py` writes `~/.codex/cliproxy-models.json` each run: `codex debug models` plus the four Claude entries cloned from the gpt-5.5 entry, or from gpt-5.6-terra with its newer modes (`tool_mode`, `use_responses_lite`, `multi_agent_version`) pinned to gpt-5.5's values on hosts whose native-login catalog lacks gpt-5.5 (no speed tiers). `codex-gw` passes `-c model_catalog_json=` only when that file exists. The cliproxy profile's `model = "claude-opus-5(-5)"` becomes `gpt-6-astra`, and a missing `model` is added; any other model is left alone.
**Decided-by:** agent
**Justification:** A per-run rebuild keeps new OpenAI models in the menu. Codex 0.163 validates catalog entries strictly, so cloning a real entry is the shortest valid shape. Checked on m2, 2026-10-20: the four rows render; `codex-gw` answers on gpt-6-astra by default and on claude-haiku-5-5 with `-m`; claude-sonnet-5-5 completed an apply_patch edit and a shell call through the gateway. Leaving any non-default `model` alone keeps a choice saved from `/model`.
**Outcome:** applied
**Ref:** 86f717f, 3b0f292

## Q259 — interactive/claude-gw-nickel-rows-and-default — tradeoff

**Question:** Frank asked for the gateway's nickel-3ed models (glm-5.3-flash, qwen3.8-flash-next, deepseek-v4.1-flash) next to the GPT rows in `claude-gw`'s `/model`, and for `claude-gw` to default to claude-opus-5-5. Claude models already show on their own. How?
**Options considered:** default via `--model` in the wrapper / via `"model"` in the `--settings` JSON; for DeepSeek's 400 on `reasoning_effort: "medium"`: drop `--effort medium` from the wrapper / a gateway `payload.override` rule
**Chosen:** Three more `modelPicker` rows, and `"model":"claude-opus-5-5"` in `gw_settings`. On the m2 gateway (`/opt/homebrew/etc/cliproxyapi.conf`, hand-kept, backed up first), a `payload.override` rule maps `reasoning_effort` "medium" to "high" for deepseek-v4.1-flash on the openai protocol only.
**Decided-by:** agent
**Justification:** The settings key outranks a `/model` default saved in user settings but still yields to an explicit `--model`, and a duplicate `--model` flag could clash. DeepSeek V4.1 accepts only low/high/xhigh/max; the gateway rule fixes it for every client without changing other models' effort. Checked on m2, 2026-10-20: the default session ran on claude-opus-5-5; all three Nickel models answered through `claude-gw`; glm-5.3-flash completed a Bash tool call; the rule hot-reloaded ("payload.override: 0 -> 1 rules").
**Outcome:** applied
**Ref:** 1a954d4

## Q260 — interactive/codex-gw-nickel-rows — tradeoff

**Question:** Frank asked for the gateway's nickel-3ed models (glm-5.3-flash, qwen3.8-flash-next, deepseek-v4.1-flash) in `codex-gw`'s `/model`, next to the Claude rows from Q258. He confirmed it is `codex-gw`, which keeps gpt-6-astra as its default.
**Options considered:** separate template or overrides for the vLLM models / clone the same pinned base as the Claude rows
**Chosen:** Three more entries in the per-host catalog `cliproxy-tier-host.py` writes, cloned from the same pinned base, priorities 24–26.
**Decided-by:** agent
**Justification:** On m2, 2026-10-20, all three answered through `codex-gw` without per-model overrides; glm-5.3-flash ran a shell command; DeepSeek's medium effort is already mapped to high by the gateway rule from Q259. The rows render as 13–15 after the Claude rows.
**Outcome:** applied
**Ref:** e5137a3

## Q261 — interactive/gateway-models-every-cli — tradeoff

**Question:** Frank asked for the same 10 gateway models (claude-fable-5-1, claude-opus-5-5, claude-sonnet-5-5, claude-haiku-5-5, gpt-6-astra, gpt-6.1-sol, gpt-6-luna, glm-5.3-flash, qwen3.8-flash-next, deepseek-v4.1-flash) in every gateway CLI other than claude-gw and codex-gw. How?
**Options considered:** per-CLI model discovery from the gateway's /v1/models / an explicit list in each CLI's config; for copilot, skip it / pick the model at launch; for pi, change cliproxy-tier-host.py only / change the Ansible models.json and cliproxy-assert-pi together; for gemini, skip it / turn on its experimental model list
**Chosen:** One `GW_MODELS` table at the top of `gateway/cliproxy-tier-host.py` (id, name, context, max output, reasoning, images), from which kimi, omp (new `~/.omp/agent/models.yml`, provider `cliproxy`), hermes (`providers.cliproxy.models` + `discover_models: false`), opencode (non-Claude ids on the `anthropic` provider), grok, crush, openclaw and gemini (`experimental.dynamicModelConfiguration` + `modelConfigs.modelDefinitions`) are built. `copilot-gw --model <id>` picks one of the 10 at launch (BYOK serves one model per session). pi's 10 full entries go into `roles/pi/files/agent/models.json` in all three provisioning repos and `cliproxy-assert-pi` at once; the old id-only entries stay. Every CLI keeps its Anthropic-format provider and its default model.
**Decided-by:** human (copilot, pi, gemini choices) and agent (table, per-CLI shapes)
**Justification:** Discovery cannot work: the gateway's /v1/models gives Anthropic-format clients disguised non-Claude ids (`claude-fable-5-dd-artsa-6-tpg`). Nickel limits are vLLM's `max_model_len` (glm and deepseek 1048576, qwen 262144, read 2026-10-20); the Claude rows keep the 200K/32K the CLIs already used, GPT 272K/32K. grok rewrites `[model."x"]` as `[model.x]`, so its managed-table check now compares names without quotes. grok's non-Claude models use `chat_completions`: through the gateway its `responses` parser fails on a `response.metadata` event (this had broken gpt-6.1-sol in grok already) and its `messages` parser on Nickel's unsigned thinking blocks. omp and hermes changes are read back by the CLI and reverted if it rejects them.
**Outcome:** applied
**Ref:** 23917ba

## Q262 — interactive/assert-pi-linux-hosts — deviation

**Question:** The Q261 rollout check found pi on supermicro and dev-server-frank still without the 6 non-Claude gateway models: `cliproxy-assert-pi` skipped both (its comment said dev-server-frank had no pi; supermicro was never listed), and no playbook had refreshed their `models.json`. Add them?
**Options considered:** leave them to their next ubuntu-provision play / add both to `cliproxy-assert-pi`'s host list
**Chosen:** Add both to the default `HOSTS` list; the hourly job now covers 10 hosts.
**Decided-by:** agent
**Justification:** dev-server-frank runs no playbook, and supermicro's `models.json` dated from 2026-10-11, so waiting would leave them behind. The job writes only pi's `cliproxy` provider and `defaultModel`, which both hosts already used. Applied 2026-10-20; both now list all 10 models.
**Outcome:** applied
**Ref:** 2783afd

## Q263 — interactive/grokbot-box-gateway — deviation

**Question:** grok-bot was replaced by grokbot-box (coding-agent df3c00c), but `cliproxy-tier` still listed grok-bot, which was never on the gateway (Q256), so every run failed with ssh 255. Frank asked to fix grokbot-box.
**Options considered:** drop the host from `ALL` / onboard grokbot-box onto the gateway as an 11th host
**Chosen:** Onboard it like supermicro, the other bash host: new key in `host-keys.txt`, the gateway config's `api-keys` and a `host-routing.yaml` row (default account order); loopback `127.0.0.11` in `host-loopback.txt` and `/usr/local/bin/cliproxy-loopback-aliases`; LaunchAgent `com.cliproxy.tunnel.grokbot-box` (`-R 127.0.0.1:8317:127.0.0.11:8317`); the `CLIPROXY_*` block at the top of the box's `~/.bashrc`; `ClientAliveInterval 30` in `/etc/ssh/sshd_config.d/cliproxy-keepalive.conf` on the box (applied with HUP: the VM has no systemd). `ALL` lists grokbot-box in grok-bot's place.
**Decided-by:** agent
**Justification:** Checked 2026-10-20: from the box, `/v1/models` lists 36 ids and a claude-haiku-5-5 message answers, attributed to 127.0.0.11 in main.log; `cliproxy-routing-sync` reports 11 rows for 11 hosts; `cliproxy-tier grokbot-box` runs clean. The box has no agent CLIs yet (Debian 13, ansible + mise + python3), so it only gets the always-written wrappers until provisioning installs some; the next tier run then configures them.
**Outcome:** applied
**Ref:** 9e91837
**Supersedes:** Q256 — its "gateway onboarding pending" part

## Q264 — interactive/grokbot-box — scope-change

**Question:** grokbot-box now has pi (ubuntu-provision play, 2026-10-20). Should `cliproxy-assert-pi` cover it?
**Options considered:** add it to HOSTS / leave it to the nightly play
**Chosen:** Add it to HOSTS, like supermicro and dev-server-frank in Q262.
**Decided-by:** agent
**Justification:** The hourly assert is what keeps pi's gateway provider and model list in step on every gateway host; leaving a host out is the gap Q262 fixed.
**Outcome:** applied
**Ref:** (this commit)

## Q265 — interactive/pi-default-deepseek — deviation

**Question:** Pi's new default is deepseek-v4.1-flash at thinking level high, but the gateway catalog marks that model non-reasoning, so Pi would ignore "high". Which side should change, and how far should the change reach?
**Options considered:** flip the model to reasoning in Pi's payload / keep it non-reasoning, so "high" applies only to reasoning models; change the three provision repos only / also change the m2 gateway scripts
**Chosen:** In `roles/pi/files/agent`, `defaultModel: cliproxy/deepseek-v4.1-flash` and `defaultThinkingLevel: high`, and the deepseek-v4.1-flash entry gets `reasoning: true`. Only the three provision repos change.
**Decided-by:** human
**Justification:** Frank chose both. A test request through the gateway (Anthropic messages API, thinking enabled) returned a thinking block from deepseek-v4.1-flash, so the flag was wrong. Known conflict: macbook-provision `gateway/cliproxy-assert-pi` still re-asserts `cliproxy/claude-opus-5-5` and `reasoning: false` every hour, and `cliproxy-tier-host.py` reports pi as `DEFAULT=…`. Until those scripts change, the playbook and the hourly job undo each other's change on each host.
**Outcome:** applied
**Ref:** 51c851a

## Q266 — interactive/pi-default-deepseek — deviation

**Question:** Pi 1.3.0 ignored `defaultModel: "cliproxy/<id>"` and fell back to the first provider with a key (`anthropic/claude-opus-4-8`). How should the payload name the default?
**Options considered:** keep the combined `provider/id` string / split it into `defaultProvider` + `defaultModel`
**Chosen:** `"defaultProvider": "cliproxy"` and `"defaultModel": "deepseek-v4.1-flash"`.
**Decided-by:** agent
**Justification:** Pi's `dist/core/model-resolver.js` (step 2, "saved default") uses the saved default only when both `defaultProvider` and `defaultModel` are set, and it looks the model up by bare id. A `pi -p --mode json` run afterwards answered from `cliproxy`/`deepseek-v4.1-flash`, with a thinking block. So the earlier `cliproxy/claude-opus-5-5` value probably never took effect either. `cliproxy-assert-pi` and `cliproxy-tier-host.py` still write and check the combined form, so the hourly re-assert would set an id Pi cannot resolve.
**Outcome:** applied
**Ref:** 51c851a

## Q267 — interactive/pi-default-deepseek — scope-change

**Question:** Should the m2 gateway scripts also enforce Pi's new default, and should deepseek-v4.1-flash become a reasoning model for the other gateway clients too?
**Options considered:** change only the Pi parts of `cliproxy-assert-pi` and `cliproxy-tier-host.py` / also flip deepseek's reasoning flag in `GW_MODELS` (omp, opencode, kimi, crush, openclaw, gemini, copilot)
**Chosen:** `cliproxy-assert-pi` now enforces `defaultProvider: cliproxy`, `defaultModel: deepseek-v4.1-flash`, `defaultThinkingLevel: high`, and the same provider block as the payload (deepseek `reasoning: true`). `cliproxy-tier-host.py` checks that pair for its `pi=gw` status. `GW_MODELS` stays as it is.
**Decided-by:** human (scope), agent (keeping GW_MODELS)
**Justification:** Frank asked for both scripts after the 14:15 run on m2 had set mac-mini-m6 back to opus. Only Pi was tested with deepseek thinking. The grok section of `cliproxy-tier-host.py` notes that some parsers trip on Nickel's thinking blocks, so other clients need their own test before the flag changes.
**Outcome:** applied
**Ref:** 648c30f
**Supersedes:** Q265 — that entry left these scripts unchanged and accepted the conflict.

## Q268 — interactive/gateway-policy — deviation

**Question:** How should each coding CLI use CLIProxyAPI, and at which model and effort?
**Options considered:** the old two tiers (optional: Claude Code, Codex, kimi; mandatory: pi, omp, hermes, opencode, with gemini, grok and others forced onto the gateway) / class 1 (own vendor login: native untouched plus a `-gw` wrapper) and class 2 (no login: gateway by default)
**Chosen:** `docs/gateway-policy.md`. Class 1 is claude, codex, gemini, grok, kimi and copilot. Class 2 is pi, omp, hermes, crush, openclaw and opencode. Every gateway route defaults to `deepseek-v4.1-flash` (`claude-gw` stays on `claude-opus-5-5`, `codex-gw` on `gpt-6-astra`), at effort high. There is no per-host logic, so the GATEWAY_ONLY rule for mac-mini-2018-omarchy is gone. Cursor CLI is out of scope. `GW_MODELS` marks deepseek as reasoning. kimi-gw, gemini-gw and grok-gw each get their own home, because kimi needs `default_model` even with `-m`, gemini reads system settings only from a root-owned folder, and grok's config overlay accepts no model keys.
**Decided-by:** human (the policy and the opencode class), agent (the separate homes, keeping user-picked gateway models, the effort keys per CLI)
**Justification:** Frank set the classes and defaults in this session. A peer session relayed opencode's class and the Cursor scope, and Frank confirmed both here. Every CLI on mac-mini-m6 answered a test prompt through its route. This reverses coding-agent Q352 (GATEWAY_ONLY), and Q374/Q401 for grok and gemini, so coding-agent's own records need the same note. Known gaps are listed in the doc: the oh-my-openagent plugin keeps opencode's agents on Claude (Frank will fix that later), the `-gw` homes lack the native homes' MCP servers and hooks, and gemini-gw repeats deepseek's answer.
**Outcome:** applied
**Ref:** 84985ec, b315a69, 94d749a
**Supersedes:** Q267 — cliproxy-tier-host.py now also sets every other CLI's default, including deepseek's reasoning flag in GW_MODELS, which Q267 left alone.

## Q269 — interactive/gw-wrappers — tradeoff

**Question:** kimi-gw, gemini-gw and grok-gw run in their own homes (Q268), so they miss the MCP servers, hooks and skills that roles and hand edits put into the native homes. Where should those get into the `-gw` homes?
**Options considered:** every role that writes a native home (context-mode, browseros-neo) also writes the `-gw` home / `cliproxy-tier-host.py` mirrors the native home into the `-gw` home on every run
**Chosen:** The mirror. kimi: `[[hooks]]` and `mcp.json`, plus a `hooks` link. gemini: `mcpServers`, `hooks`, `hooksConfig` and `context`, links for `extensions`, `commands`, `skills` and `GEMINI.md`, and `.agents` linked to `~/.agents`. grok: `[mcp_servers.*]`, plus `skills` and `hooks` links. The native homes are only read.
**Decided-by:** agent
**Justification:** One place covers the roles, the hand-added servers (google-workspace in gemini, browseros-neo in grok) and the hosts that run no playbook (dev-server-frank), and no role has to know the `-gw` paths. The cost: a change to a native home reaches its `-gw` home only at the next `cliproxy-tier` run. On mac-mini-m6, kimi-gw listed the context-mode `ctx_*` tools, gemini-gw loaded context-mode and google-workspace, and grok-gw listed browseros-neo.
**Outcome:** applied
**Ref:** a118230

## Q270 — interactive/gw-wrappers — deviation

**Question:** pi, crush and kimi-gw replaced a gateway model the user picked on every run, against `docs/gateway-policy.md`. How should each keep the pick?
**Options considered:** for crush, keep `model large` in `crushrc` / move the defaults into crush's data-dir state; for pi, stop copying `settings.json` / write it as the payload plus the pick
**Chosen:** crush: the managed `crushrc` block no longer sets `model large` or `model small`. The script writes them into `~/.local/share/crush/crush.json` only when missing or still the old default, and always sets `think` and `reasoning_effort: high` on the large model. pi: `settings.json` moved from `roles/pi/files/agent/` to `roles/pi/files/`, and a separate task writes the payload with the old `defaultModel` kept, when it is a bare cliproxy model id other than claude-opus-5-5. `cliproxy-assert-pi` keeps the same pick. kimi-gw: a `default_model` from the gateway model list survives the regenerated config.
**Decided-by:** human (keep the picks), agent (how)
**Justification:** crush loads the global `crushrc` above its data-dir state, so any `model large` line there would override a pick on every start, not only when the script runs. A test with the line removed and the default in the data-dir file answered from `deepseek-v4.1-flash`, per crush's session DB. On mac-mini-m6, the pi role kept `glm-5.3-flash`, replaced `claude-opus-5-5`, and its next run changed nothing. A test copy of the `cliproxy-assert-pi` merge did the same, and also set thinking back to high. kimi-gw and crush kept `glm-5.3-flash` through a run. The same pi role change went to ubuntu-provision and omarchy-provision.
**Outcome:** applied
**Ref:** ae8ab2d, 7f11561, 47b6cda

## Q271 — interactive/agent-usage-move — deviation

**Question:** `gateway/cliproxy-agent-usage`, its LaunchAgent and `gateway/omarchy/` serve only Omarchy's Agents bar. Should they stay here?
**Options considered:** keep them here, with m2 pushing / move them to omarchy-provision, with the Omarchy host pulling
**Chosen:** Moved to omarchy-provision's `omarchy-cliproxy` role (its DECISIONS Q35). The files are deleted here, and m2's `com.cliproxy.agent-usage` job is unloaded.
**Decided-by:** human
**Justification:** Only Omarchy has the Agents bar. The probe still runs on m2, which holds the tokens, but the Omarchy host now starts it over ssh.
**Outcome:** applied
**Ref:** 7d594d1

## Q272 — interactive/remove-assert-pi — deviation

**Question:** `gateway/cliproxy-assert-pi` re-asserted pi's gateway config hourly from m2. The `pi` role clobbering that config was fixed in Q77. Does the job still earn its place?
**Options considered:** keep it as an hourly safety net / cut `PI_HOSTS` to hosts no playbook covers / delete it
**Chosen:** Deleted the script, m2's `com.cliproxy.assert-pi` LaunchAgent and its `~/.local/bin` symlink, and the references in `cliproxy-tier-host.py`, `docs/gateway-policy.md`, `~/.agents/docs/gateway-ops.md` and the three `pi` roles.
**Decided-by:** human (delete), agent (the coverage check)
**Justification:** All 11 hosts in `PI_HOSTS` have a provisioning clone with the `pi` role, and m6's nightly `update-packages` task names all 11. The m2 log showed no fix since 2026-09-13 except on days the pi policy changed. The script kept a second copy of the provider block that each pi change had to edit. Cost: a pi policy change now reaches a host at its next nightly run, not within an hour.
**Outcome:** applied
**Ref:** 15e3580, bdd796a

## Q273 — interactive/pi-models-from-gw-models — deviation

**Question:** pi's gateway model list lived in `roles/pi/files/agent/models.json` in all three provisioning repos, apart from `GW_MODELS`, which builds every other CLI's list. How should pi share that table?
**Options considered:** keep the role files and add a check that they match `GW_MODELS` / generate the role files from `GW_MODELS` / let `cliproxy-tier-host.py` write pi's `cliproxy` provider, and have the role keep it
**Chosen:** `cliproxy-tier-host.py` writes `providers.cliproxy` in `~/.pi/agent/models.json` from `GW_MODELS`. In all three repos, `models.json` moved to `roles/pi/files/` without the `cliproxy` provider, and a new task writes it with the provider already on disk kept, the same way `settings.json` keeps a picked model. The pi-only legacy ids `claude-opus-5`, `claude-sonnet-5` and `claude-haiku-4-5-20251001` are gone, as they are for the other CLIs.
**Decided-by:** human (share the table), agent (how)
**Justification:** A check across repos needs all three clones on one host, and a generator still leaves three copies to commit. With the script as the only writer, a model change is one edit plus `cliproxy-tier`. On mac-mini-m6: the role kept the provider, the script rewrote it from `GW_MODELS`, a second script run changed nothing, a second role run changed nothing, and `pi -p` answered. Cost: a new host has no pi gateway provider until its first `cliproxy-tier` run, which it needs for its gateway key anyway.
**Outcome:** applied
**Ref:** (this commit)

## Q274 — interactive/gateway-scripts-move — deviation

**Question:** Frank asked to move `gateway/` (the four `cliproxy-*` scripts) to `~/coding-agent/devops/`. Should `docs/gateway-policy.md`, the policy those scripts apply, move with them?
**Options considered:** move the scripts only / move the scripts and the policy doc
**Chosen:** Both moved to `~/coding-agent/devops/cliproxyapi/`, beside the gateway upgrade script. m2's `~/.local/bin/cliproxy-*` symlinks now point there. The gemini, grok and pi role comments and the `AGENTS.md` row point to the new policy path, and the "`gateway/` is live on mac-mini-m2" rule is now in that folder's README.
**Decided-by:** human
**Justification:** The scripts run fleet operations on m2 and the playbook never runs them, so they belong with the other fleet tools in coding-agent. The folder layout is coding-agent Q568. Verified on m2 from the new path: `cliproxy-tier mac-mini-m2` exits 0 with "changed: nothing", and `cliproxy-routing-sync` and `cliproxy-usage` run. Their history before the move stays in this repo's git log.
**Outcome:** applied
**Supersedes:** Q184 — only where the scripts are versioned. The symlink design stays.
**Ref:** (this commit); coding-agent 5792854

## Q275 — interactive/leave-yolo-aliases — deviation

**Question:** Q270 changed `pi-yolo` from `--thinking max` to `--thinking high` and removed `pi-yolo-kimi` (its `--model k3` names no pi model), reading the gateway policy's "effort is always high" as covering every alias. Do the `*-yolo` aliases fall under the gateway policy?
**Options considered:** keep the Q270 alias changes / revert them
**Chosen:** Reverted in all three provisioning repos: `pi-yolo` is `pi --thinking max --approve` again, and `pi-yolo-kimi` is back.
**Decided-by:** human
**Justification:** Frank: "don't touch *-yolo commands, we only take care of *-gw commands". The policy governs the `-gw` wrappers and the gateway defaults, not the yolo aliases.
**Outcome:** applied
**Supersedes:** Q270 — only its `pi-yolo` and `pi-yolo-kimi` changes; the kept-pick parts stay.
**Ref:** reverts 47b6cda (macbook), a9cd8b3 (ubuntu), ab2d520 (omarchy)

## Q276 — interactive/lcu-on-path — deviation

**Question:** The lcu role kept `lcu` off every PATH on purpose. Should `~/.local/share/lcu/current/bin` go on PATH, where, and in which provisioning repos?
**Options considered:** keep it off PATH / append in `~/.zshrc` / prepend in `~/.zprofile` or `~/.zshenv`
**Chosen:** Append it to PATH in `~/.zshrc`, only on hosts where the role installs LCU, and only in macbook-provision; ubuntu-provision and omarchy-provision do not get the change.
**Decided-by:** human
**Justification:** Frank asked for the PATH entry, macbook-provision only, because LCU exists only on macOS. `.zshrc` matches the mise role's `~/.local/bin` line; appending is safe because no other command is named `lcu*`. The harnesses still start LCU by absolute path, so ssh shells do not need it.
**Outcome:** applied
**Ref:** (this commit)

## Q277 — interactive/dsh-role — gate-resolution

**Question:** The requested plugin `dsh-purge` is not on npm. Where should the role install it from?
**Options considered:** npm `dsh-session-purge` (closest npm name) / the GitHub repo `mmparko/dsh-purge` / drop it
**Chosen:** `github:mmparko/dsh-purge` in both the web and tui profiles; the role checks for it under its package name `dsh-purge`.
**Decided-by:** human
**Justification:** Frank named the repo when asked. Its package.json has no `prepare` script, so pnpm installs it without a build approval.
**Outcome:** applied
**Ref:** 75c7e23 (macbook), 592c6a4 (ubuntu), c13d6f0 (omarchy)

## Q278 — interactive/dsh-role — tradeoff

**Question:** Frank asked for the dsh plugins to update on each run. Should that be `pnpm update` within the saved ranges, or `update --latest`?
**Options considered:** `update` (keeps the two `--save-exact` pins, but a 0.x caret such as `^0.16.1` only takes patch releases) / `update --latest` (moves every plugin to its `latest` tag, the pins too)
**Chosen:** `dsh plugin --profile <p> update --latest`, with `changed_when` on the lockfile checksum before and after.
**Decided-by:** agent
**Justification:** Most of these plugins are 0.x, so plain `update` would almost never move them, which defeats the request. The cost is that `@nanmicoder/dsh-agent-teams` follows its `latest` tag instead of staying on the version first installed; pnpm still writes it as an exact version. pnpm's default one-day minimumReleaseAge still holds back a brand-new release.
**Outcome:** assumed
**Ref:** 75c7e23 (macbook), 592c6a4 (ubuntu), c13d6f0 (omarchy)

## Q279 — interactive/dsh-role — gate-resolution

**Question:** dsh refuses `dsh-find-plugin@0.4.0` as incompatible with dsh 0.2.1-rc.2. Should the role grant the exact-version exemption, drop the plugin, or retry each run?
**Options considered:** `allow-version … --accept-risk` (works only for that exact pair) / drop it / keep it and warn on a rejected add
**Chosen:** Keep it in the list. A failed `add` is `failed_when: false` with a warning, so the plugin installs on the first run after a compatible release. The role also installs pnpm, because `dsh plugin` runs pnpm from PATH and no role provided it.
**Decided-by:** human
**Justification:** Frank chose "keep trying, warn". The exemption carries dsh's own crash and data-loss warning, and it lapses at the next release anyway.
**Outcome:** applied
**Ref:** 75c7e23 (macbook), 592c6a4 (ubuntu), c13d6f0 (omarchy)

## Q280 — interactive/macbook-pro-m3-control-plane — scope-change

**Question:** macbook-air moved to a new MacBook Pro named macbook-pro-m3 (personal-agent Q185). What changes here?
**Options considered:** rename the live lines only / also rewrite lines that record past measurements
**Chosen:** `control_plane_hosts` lists `macbook-pro-m3`, the Pro's `LocalHostName`, in place of `Franks-MacBook-Air`. The README's role row and host table, `.env.example`, the 1password role comment and the skills backup comment name the Pro; the host table row is `Mac15,6` (M3 Pro), still skipped as a MacBook. Lines that record what was measured or chosen on the Air (jdk, cmux, removemacai, browseros-neo, host-facts examples) stay. ubuntu-provision and omarchy-provision get the same skills comment change.
**Decided-by:** human (rename), agent (which lines are history)
**Justification:** The hardening role matches `scutil --get LocalHostName`, which is `macbook-pro-m3` on the Pro, so without this edit the Pro would lose its hardening on the next run. The history lines are true as written.
**Outcome:** applied
**Ref:** this commit; coding-agent Q590

## Q281 — interactive/mas-cli — scope-change

**Question:** Frank asked to install `mas`, the Mac App Store CLI, after it was missing while checking for a WeChat update on mac-mini-m2. Which role installs it, and do the other provisioning repos get it?
**Options considered:** the `homebrew` role's common package list / the `macos-connectors` role / a one-off `brew install` on m2
**Chosen:** Add `mas` (homebrew-core, no tap) to the `macos-connectors` brew list, `state: latest`, in macbook-provision only; ubuntu-provision and omarchy-provision do not get the change.
**Decided-by:** agent
**Justification:** `macos-connectors` holds the CLIs that stand in for Apple apps, and `mas` stands in for the App Store. A one-off install would skip the other Macs and the nightly upgrade. The App Store exists only on macOS, as with Q276.
**Outcome:** applied
**Ref:** 5b1df36 (macbook only)

## Q282 — interactive/dsh-role — deviation

**Question:** Reviewing Q278: should the dsh role keep upgrading plugins with `dsh plugin --profile <p> update --latest`?
**Options considered:** keep `update --latest` / re-run `add <spec>@latest` for each plugin / the same, but hold agent-teams on its installed version
**Chosen:** One loop runs `add <spec>@latest` for each npm plugin, keeping `-w` and `--save-exact`. It runs `add <spec>` for a missing git plugin and `update <name>` for an installed one. Change detection stays the lockfile checksum before and after.
**Decided-by:** human
**Justification:** dsh's plugin manager checks a plugin against the running dsh only for `add`/`install`/`i` (`INSTALL_COMMANDS` in dsh-plugin-manager), so `update --latest` could move a plugin to a release dsh then switches off at startup without a word. Tested on mac-mini-m6 on 2026-10-23: a plain re-`add <name>` keeps the saved version (hindsight stayed at 0.8.1); `add <name>@latest` moved it to 0.8.2 and a second run left the lockfile unchanged; `--save-exact` agent-teams stays exact. For the git plugin, re-`add` keeps the locked commit and `pnpm update dsh-purge` moves it to the branch head; dsh vets a git plugin on neither path. agent-teams' README gives the same `add` command for install and upgrade, so following `latest` is upstream's intent.
**Outcome:** applied
**Ref:** b7e3856 (macbook), b3fefce (ubuntu), e05fa59 (omarchy)
**Supersedes:** Q278 — `update --latest` skipped dsh's compatibility check.

## Q283 — interactive/dsh-role — deviation

**Question:** dsh-purge from `github:mmparko/dsh-purge` (Q277) fails every `dsh web` turn on dsh 0.2.1-rc.2 with `unknown prompt variable "{{cwd}}"`. Where should the role get it, and for which hosts?
**Options considered:** upstream `YuJunZhiXue/dsh-purge` on personal hosts only / upstream on all hosts / drop dsh-purge
**Chosen:** Upstream `github:YuJunZhiXue/dsh-purge` on all hosts, company hosts included. The role creates each profile first, then merges `allowBuilds: {dsh-purge: false}` into its `pnpm-workspace.yaml`. A git plugin whose saved spec differs from the wanted one gets a fresh `add`, which moves hosts off the mirror.
**Decided-by:** human
**Justification:** Frank chose upstream on all hosts after being told the plugin calls itself a DeepSeek Harness jailbreak and patches dsh's installed files. The mmparko repo is a mirror frozen at 1.1.71 since 2026-10-13. Upstream issue #143 records the fix, and 1.1.77 strips the unregistered `{{cwd}}`. pnpm fails the add with ERR_PNPM_IGNORED_BUILDS until `allowBuilds` decides. The key pnpm prints carries the commit hash, so the role keys the deny by name. The one script, `scripts/ensure-profile-bundle.mjs`, only appends the plugin to `dsh.profile.bundles`, which `dsh plugin add` already does, so it is denied, not approved. Tested on mac-mini-m6 on 2026-10-23: both profiles at 1.1.77, and a second run reported no change. The browser turn is not tested yet.
**Outcome:** applied
**Ref:** 8add825 (macbook), e24a6a4 (ubuntu), aa094e4 (omarchy)
**Supersedes:** Q277 — only its mmparko source.

## Q284 — interactive/hindsight-role — tradeoff

**Question:** How does each host get the Hindsight API token, and how does the role survive the pi role's full overwrite of `~/.pi/agent/settings.json`?
**Options considered:** token from `op read` in the role (only m2, m6 and macbook-pro-m3 have a service account) / a `.env` variable through the dotenv role / pushed from m2 into `~/.hindsight/coding-agent.json`; for pi: re-run the installer every play / list the extension in `files/settings.json` (its path holds each host's `$HOME`) / keep the installer's entry when the pi role rewrites the file
**Chosen:** m2's `~/coding-agent/devops/hindsight-server/push-token.sh` writes the token over ssh, the way `cliproxy-tier` pushes the gateway key, and the role asserts it is there. The pi role carries over any `extensions` entry under `/.hindsight/coding-agents/`.
**Decided-by:** agent
**Justification:** No new secret in nine `.env` files, and one command rotates it. Keeping the entry pi already has makes both roles idempotent (second runs on m2: 0 changed each).
**Outcome:** assumed
**Ref:** (pending)

## Q285 — interactive/drop-intellij-idea — deviation

**Question:** Stop provisioning IntelliJ IDEA. What else comes out with the role, and does anything get uninstalled?
**Options considered:** remove the role only / remove the role and `jdk` / remove and also uninstall from the fleet
**Chosen:** Deleted `roles/intellij-idea` (cask `intellij-idea`, `meta` dependency on `jdk`), its `main.yml` entry and its README row. Kept `jdk`. Uninstalled nothing. In ubuntu-provision and omarchy-provision, dropped `intellij-idea` from the lists of upstream roles they do not port.
**Decided-by:** human
**Justification:** The user asked for the role to go, and the plan was approved. `jdk` is not orphaned, because it is a `main.yml` role in its own right. Removing a cask from a `state: present` task only stops managing it, so this follows Q99: an uninstall is a separate, irreversible step like Q100, and was not taken. The sibling repos never ported the role, but their "not ported" lists would name a role that no longer exists upstream. Their DECISIONS.md entries and the history comment at `omarchy-provision/roles/pacman/tasks/main.yml:91` stay as they are. Q99's line "IntelliJ IDEA and its jdk dependency are untouched" also stays, because this journal is append-only. Verified: `ansible-lint` exit 0, `--list-tasks` resolves, the roles in `main.yml` and the folders in `roles/` still match 1:1, and `scripts/check-home-lookup-count.sh` passes (129 places across 37 roles).
**Outcome:** applied
**Ref:** f04e8c5 (ubuntu-provision 695e228, omarchy-provision 6b9dae0)

## Q286 — interactive/rename-m2 — deviation

**Question:** Frank asked to rename the M2 Mac mini to `mac-mini-m2` and sync the name to Tailscale. Which references to the old names (`Franks-Mac-mini-M2`, `franks-mac-mini-m2`, `Frank’s Mac mini M2`) change?
**Options considered:** rename the host only / also rewrite every live reference / also rewrite DECISIONS.md history
**Chosen:** Set ComputerName, HostName and LocalHostName to `mac-mini-m2` and `tailscale set --hostname=mac-mini-m2`. Rewrote every live reference in the three provisioning repos (hindsight vars and relay, control-plane-hardening and jdk host keys, READMEs), coding-agent (`devops/ssh/fleet.conf`, screen-wall, hindsight-server and postgresql READMEs) and `~/.agents/docs/fleet-ssh.md`. DECISIONS.md entries and known_hosts stay as they are.
**Decided-by:** human (rename), agent (scope of references)
**Justification:** The `ansible_hostname` keys stop matching once `hostname -s` changes, so m2 would lose its control-plane hardening and its pinned JDK 17.0.2. The tailnet-name references break once MagicDNS drops the old name. DECISIONS.md entries record the past. known_hosts uses `HostKeyAlias mac-mini-m2`, so its entries still match.
**Outcome:** applied
**Ref:** 248f322 (ubuntu-provision 2014d25, omarchy-provision e1f1610)

## Q287 — interactive/jetbrains-uninstall-all — irreversible-action

**Question:** Q285 stopped provisioning IntelliJ IDEA, and Q99 stopped provisioning WebStorm and PyCharm. Uninstall all three from every host?
**Options considered:** `brew uninstall --cask` (app only) / `--zap` (app + settings) / leave installed
**Chosen:** Plain `brew uninstall --cask`, no `--zap`, for every cask of the three that brew still recorded, on seven hosts: mac-mini-m6, mac-mini-m2, mac-studio-m3, dev-server-frank-lume, macbook-pro-m3, macbook-pro-nickel and archs-mac-mini. All seven now report 0 of the three casks and 0 bundles in `/Applications`.
**Decided-by:** human
**Justification:** Same command and reasons as Q100: the app goes, and the settings that make a reinstall cheap stay. The settings sizes are unchanged before and after: archs-mac-mini 231924 KB and macbook-pro-nickel 73932 KB; no other host had a JetBrains settings folder. Two hosts held stale records. macbook-pro-m3 still carried `webstorm` and `pycharm` as well, because Q100 never covered it; it had no app bundles, and a leftover `WebStorm.app` sat inside the Caskroom. archs-mac-mini carried only IntelliJ's metadata. Plain uninstall cleared both, so the planned `--force` fallback was never used, and the three Caskroom folders on macbook-pro-m3 are gone. archs-mac-mini is covered by its owner's word in Q101; the uninstall left its LaunchAgent `com.archauto.openclaw-invoice-watcher` alone (PID 79995 before and after). Skipped: mac-mini-2018, retired 2026-10-10 and now the Linux host mac-mini-2018-omarchy, and macbook-air, which is not on the tailnet and had no JetBrains apps in Q99. This run overlapped the Q286 rename: the old tailnet name `franks-mac-mini-m2` had stopped resolving, so mac-mini-m2 was reached by its tailnet IP `100.79.176.59`.
**Outcome:** applied
**Ref:** 021ee84

## Q288 — interactive/rename-studio — deviation

**Question:** A screen-wall edit addressed the Mac Studio as `mac-studio-m3`, but the host was still `Frank’s Mac Studio` / `franks-mac-studio`. Fix the edit, or rename the host as Q286 did for m2?
**Options considered:** revert the edit / rename the host and every live reference / keep the edit and leave the host alone
**Chosen:** Rename, as in Q286. ComputerName, HostName and LocalHostName are now `mac-studio-m3`, and so is the Tailscale hostname. Frank changed the machine name in the zhiqushi tailnet console, because this host's Tailscale credential cannot reach that tailnet. The hindsight `hindsight_url_by_host` key in all three provisioning repos, this README's host table, and coding-agent's `fleet.conf` and screen-wall were updated. DECISIONS.md entries and known_hosts stay as they are.
**Decided-by:** human (rename), agent (scope of references)
**Justification:** The hindsight key matches `hostname -s`, so the Studio would lose its Hindsight URL. screen-wall finds hosts by their `tailscale status` DNS name and skips the whole wall when one is missing, so its address must match the tailnet name. Screen Sharing titles the Studio's window with its ComputerName. known_hosts uses `HostKeyAlias mac-studio-m3`, so its entries still match.
**Outcome:** applied
**Ref:** 561a541 (ubuntu-provision 96b1b1b, omarchy-provision 7827599)

## Q289 — interactive/orca-remote-servers — deviation

**Question:** The Orca servers from Q243 are live on every always-on host, but none advertises a tailnet address, and macbook-pro-nickel's plain `orca` fails. What changes, and is pairing automated?
**Options considered:** advertise the Tailscale IPv4 / a MagicDNS name / nothing; for nickel: call `/opt/homebrew/bin/orca` by full path / delete `/usr/local/bin/orca` / both; pairing: a one-shot script from m6 / manual steps in the README
**Chosen:** The install task adds `--pairing-address <tailscale ip -4>` when it reads a `100.x.y.z` address, and `--command /opt/homebrew/bin/orca`. The role calls the CLI by that full path and removes any symlink at `/usr/local/bin/orca`. Pairing stays manual, with the steps in the README. grokbot-box stays without a server (ubuntu Q52).
**Decided-by:** human
**Justification:** Frank chose the address, both nickel fixes, manual pairing and leaving grokbot-box out. The link the app's "Install CLI" button wrote is root-owned with mode 0700, so a user cannot readlink it. On nickel it comes before Homebrew's on PATH. The README called it dead, and that was wrong. An IP rather than a MagicDNS name, because one fleet host answers `*.ts.net` from a fake-IP resolver (fleet-ssh.md). The role still installs only when the service is not live, so the seven live servers get the flag from a one-time manual reinstall. That restarts each server once.
**Outcome:** applied
**Ref:** 92a6870

## Q290 — interactive/orca-cli-skill — tradeoff

**Question:** Frank asked the orca role to run `orca skills install --skill orca-cli`. Where does it run, and how does the role tell a change from a no-op?
**Options considered:** Orca's own installer in the orca role / a source in the `skills` role's `npx skills add` list; `changed` from the skill's files / from the files and every agent link / from the command's output
**Chosen:** Orca's own installer, in the orca role, on every host that has Orca, without `--json`. `changed` comes from a checksum of the files in `~/.agents/skills/orca-cli`, read before and after.
**Decided-by:** agent
**Justification:** Frank named the command, and it installs the copy that matches the Orca build on the host, which an `npx skills add` of upstream's repo would not. The result is a real directory in `~/.agents/skills`, as the store expects of a third-party skill (skills.md). The command also updates a copy Orca wrote, so AGENTS.md's rule "diff state, don't grep output" applies. The links are left out of the diff because `agent-sync sync` adds its own links to the same skill (pi, hermes, openclaw), and including them made the next run report a change. `--json` is dropped because Orca 1.4.238 (omarchy) still installs through npx and rejects `--json` on a real install. Tested: two runs each on m6, supermicro and mac-mini-2018-omarchy report installed, then current, and m6 stays current after `agent-sync sync`.
**Outcome:** applied
**Ref:** f1b98d1

## Q291 — interactive/cliproxy-relay — deviation

**Question:** The remote hosts now reach the CLIProxyAPI gateway by the fleet rule (LAN > Tailscale > reverse SSH tunnel, coding-agent `devops/service-access.md`, Q632 there). Where does the gateway's local relay come from?
**Options considered:** a new role with its own relay copy / the hindsight role's relay tasks looped over a per-service list
**Chosen:** The hindsight role's relay tasks loop over `hindsight_relays` (hindsight 8888 → 18888, cliproxy 8317 → 18317). One binary, `~/.local/bin/hindsight-relay`, installed once in `client.yml`; `relay.yml` and the two templates take the service from the loop var `relay`. Unit names `me.soulmachine.<name>-relay` / `<name>-relay.service`, so the Hindsight units keep their labels.
**Decided-by:** agent
**Justification:** The same tasks, templates and binary already exist in all three provision repos; a list is the smallest change, and a second copy of the relay script would drift. The remote hosts are exactly the hosts the role already gives a relay. Same change in macbook-, ubuntu- and omarchy-provision.
**Outcome:** applied
**Ref:** (pending)

## Q292 — interactive/homebrew-node-removal — deviation

**Question:** Homebrew's `node` (26 since 2026-10-25) came first on PATH in `bash -lc` shells and was pinned by OpenClaw's daemon on mac-mini-m2 and dev-server-frank-lume. Context-mode's better-sqlite3 has no Node 26 prebuild, so every Codex start under bash rebuilt it and broke Codex's hook trust (coding-agent Q643-Q644). What should change?
**Options considered:** mise shims ahead of Homebrew in `~/.profile` / drop the stale `gemini-cli` formula / move `bw` to npm and remove Homebrew's `node` / pin Homebrew's node
**Chosen:** All three of the first options. `mise` writes the shims line to `~/.profile` too. `homebrew` removes `gemini-cli` (left from Q218). `bitwarden` removes the `bitwarden-cli` formula, installs `@bitwarden/cli` with `npm_global` (as ubuntu-provision and omarchy-provision already do), and removes Homebrew's `node` once `brew uses --installed node` is empty. `openclaw` now finds the daemon's Node anywhere in its arguments and rewrites the daemon when that Node is gone.
**Decided-by:** human
**Justification:** Frank chose all three. Verified on mac-mini-m6: each changed role converges on its second run; `bw` 2026.10.0 from npm keeps its Vaultwarden server; Homebrew's `node` is gone; `bash -lc` finds Node 24; the OpenClaw daemon still runs.
**Outcome:** applied
**Ref:** (pending)

## Q293 — interactive/homebrew-node-removal — deviation

**Question:** Q292's removal of Homebrew's `node` would break LaunchAgents this repo does not manage: mac-studio-m3's `com.big3.db-service` and `com.big3.tg-bot` run `/opt/homebrew/bin/node` directly. Remove it there anyway?
**Options considered:** keep Homebrew's node while any LaunchAgent names it / remove it and repoint the services / remove it and let them break
**Chosen:** `bitwarden` keeps Homebrew's node while any `~/Library/LaunchAgents/*.plist` other than OpenClaw's gateway names `/opt/homebrew/{bin,opt,Cellar}/node`, and prints which ones do. OpenClaw's gateway is excluded because `openclaw` rewrites it.
**Decided-by:** agent
**Justification:** Removing it would break services others depend on, which needs their owner, so the role leaves it and says why. Checked before the nightly run reached the company Macs: archs-mac-mini's invoice watcher already runs mise's node, macbook-pro-nickel has no such LaunchAgent. Tested the `find` against a copy of the `big3` plist (matched) and an OpenClaw and a mise plist (not matched).
**Outcome:** applied
**Ref:** (pending)

## Q294 — interactive/local-network-exception — scope

**Question:** coding-agent Q641 set Apple's Local Network address exception for m2's LAN IP by hand on seven Macs, so a rebuilt Mac would lose its LAN path to Hindsight and the gateway without a sign. Which role keeps it, and on which Macs?
**Options considered:** a new role on every Mac / the `hindsight` role, on Macs whose Hindsight URL is the LAN URL / the `tailscale` role
**Chosen:** `hindsight` (`tasks/local-network.yml`), on Darwin hosts whose `hindsight_url_by_host` entry is `hindsight_lan_url`: m6, the Studio and dev-server-frank-lume. It runs before the token check, adds `<LAN IP>/32` to both arrays in root's `com.apple.network.local-network` only when missing, and prints a reboot reminder when it adds one. ubuntu- and omarchy-provision get nothing: Linux has no Local Network privacy.
**Decided-by:** agent
**Justification:** The role already decides how each host reaches m2, and the address comes from its own `hindsight_lan_url`, so no fleet list is duplicated. The remote Macs reach m2 by relay, so the exception is unused there. Verified on m6: the write is skipped when present, and a check-mode run with a test address shows the write would run.
**Outcome:** applied
**Ref:** coding-agent Q640, Q641, Q651; coding-agent devops/service-access.md

## Q295 — interactive/tailscale-early-return — deviation

**Question:** When `tailscale status --json` shows the node online, should the role skip only the install steps, or end at once and also skip key-expiry?
**Options considered:** skip the install steps and keep key-expiry every night / end the role at once with `meta: end_role`
**Chosen:** End the role at once. The first task probes `tailscale status --json`, and rc 0 with `BackendState: Running` runs `meta: end_role`. The enrolment block's own probe and its two `Running` conditions are gone.
**Decided-by:** human
**Justification:** The user asked to return early and skip all logic. The cost: key-expiry now runs only on a run that starts offline, in practice the enrolment run, so an online node whose key expiry was never disabled stays as it is. Skipping the cask loses nothing, because `tailscale-app` is `auto_updates: true`. Verified on this Mac: online, the role ends after the probe with 0 changed; in check mode with the CLI off `PATH`, it runs the full path.
**Outcome:** applied
**Ref:** roles/tailscale/README.md; (pending)

## Q296 — pi/npm-packages-float-one-refresh — tradeoff

**Question:** The pi role's `packages` list mixed two conventions: `pi-web-access` and `codex-fast-mode` pinned with no refresh, `context-mode` and the new `pi-ask-user` unpinned with a per-package refresh. Which rule, and how many tasks?
**Options considered:** pin everything and drop refreshes / keep per-package install-plus-refresh blocks for each unpinned package / unpin every npm entry and run one `pi update --extension` loop over the npm entries of files/settings.json
**Chosen:** Unpin every npm entry and loop. `pi update --extension <npm:source>` installs a missing unpinned package and bumps a stale one, and skips a pinned one, so the loop replaces the separate `pi install` task too. Change detection diffs `find` checksums of `package.json` files under `~/.pi/agent/npm/node_modules` (depth 3) before and after.
**Decided-by:** agent, after the user asked for one consistent rule
**Justification:** The fleet's nightly sweep exists to keep tools current, and the pins came from mirroring kunchenguid's dotfiles, not from a choice. One loop driven by settings.json has no second list to keep in sync. The cost: the context-mode role's own pi refresh is now redundant on a nightly run, since the pi role runs first and reports the change; and a dependency bump counts as a change, which is true but noisier.
**Outcome:** applied
**Ref:** roles/pi/tasks/main.yml; roles/pi/files/settings.json; Q81 (pi gateway-only)

## Q297 — pi/one-role-owns-every-package — tradeoff

**Question:** After Q296 the pi role refreshed its npm entries, but the ponytail role still ran its own `pi install` and git refresh for `git:github.com/DietrichGebert/ponytail`. Fold that in too?
**Options considered:** leave ponytail's pi task file / widen the pi role's loop to every `packages` entry and diff git HEADs as well
**Chosen:** Widen the loop. `pi update --extension <git source>` clones a missing checkout and fast-forwards an unpinned one (pi's `updateGit`), and reconciles a `@sha` pin, so the same loop covers both package types. Change detection adds `git rev-parse HEAD` per git entry, before and after, to the npm checksum diff. `roles/pi/vars/main.yml` derives the list from files/settings.json. ponytail's `tasks/pi.yml` and its two pi vars are gone.
**Decided-by:** agent, after the user asked for it
**Justification:** One role owns everything pi loads, driven by the one list that the settings copy enforces anyway. The cost: the git probe runs `failed_when: false` so a fresh host's missing clone reads as empty stdout rather than a failure, and the ponytail role no longer reports the pi half of its upgrades.
**Outcome:** applied
**Ref:** roles/pi/tasks/main.yml; roles/pi/vars/main.yml; Q296

## Q298 — paseo/node-launch-on-m6 — deviation

**Question:** On mac-mini-m6 paseo's agents could not read iMessages: under `zsh -lc "exec paseo daemon run"`, node is denied Full Disk Access (SIP on) even with zsh and node granted. How should the role launch the daemon there?
**Options considered:** grant /bin/zsh (done; did not help node) / hand-edit m6's plist (the role reverts it) / switch every host to a node launcher (m2's paseo would lose its zsh-held grants) / a per-host list in the role
**Chosen:** `paseo_node_launch_hosts` in roles/paseo/vars/main.yml, now `[mac-mini-m6]`. The plist became a template. Listed hosts start mise's `lts` node with an inline launcher that loads `zsh -lc env -0` and spawns `paseo daemon run` by name, forwarding SIGTERM/SIGINT/SIGHUP. Others render byte-identical to the old file (checked against mac-mini-m2's installed plist), so they are not reloaded.
**Decided-by:** agent, after the user said "fix m6"
**Justification:** Keeps the README's two invariants (paseo by name, the login-shell env with CLIPROXY_API_KEY) and the `lts` symlink follows `mise upgrade node`. The cost: one extra node process per daemon, and a node upgrade changes the real path, which drops node's path-matched grants until the imsg-permissions skill runs again.
**Outcome:** applied
**Ref:** roles/paseo/templates/sh.paseo.daemon.plist.j2; roles/paseo/vars/main.yml; roles/paseo/README.md; personal-agent Q284–Q285

## Q299 — apwcli/role — tradeoff

**Question:** apwcli only works with Chrome, Brave, Edge or Chromium installed, because it drives Apple's iCloud Passwords browser extension. No role in this repo installs any of those. Should the apwcli role install a browser, gate on one, or neither?
**Options considered:** install cask `google-chrome` in the role / gate the role on a browser being present / install apwcli everywhere and document the requirement
**Chosen:** Install everywhere, no browser, no gate. The README row and the role's header comment name the requirement.
**Decided-by:** agent
**Justification:** A browser cask is a user-facing choice the ask did not cover, and every Mac in the fleet has a GUI where Chrome is installed by hand today (this host has it). A gate would silently skip the install on a rebuilt host, which is the Q127 class of gap. An installed apwcli without a browser fails loudly at first use with `apwcli doctor` to explain, which is cheaper to notice than a skipped role. The role also does not run `apwcli skills install` or `apwcli mcp install`: both edit per-agent config and were not asked for.
**Outcome:** assumed
**Ref:** roles/apwcli/tasks/main.yml; README.md role table

## Q300 — apwcli/role — deviation

**Question:** The repo installs third-party CLIs from their Homebrew tap (multica-cli, removemacai, macos-connectors). apwcli's tap formula installs a working binary but `brew install` exits non-zero: Homebrew cannot rewrite the dylib ID of the bundled `watchfiles` wheel (MachO::HeaderPadError, "Failed to fix install linkage"). A re-run then reports no change, so only the first install on each host fails, which is exactly the run the nightly sweep's `failed=0` test sees on a rebuilt host. Which install path?
**Options considered:** brew tap with `failed_when` tolerating the linkage error / `uv tool install apwcli@latest` (the README's second option) / pipx
**Chosen:** `uv tool install apwcli@latest` into `~/.local/bin`, with the `@latest` and `changed_when` pattern of roles/claude-extras.
**Decided-by:** agent
**Justification:** Tolerating the brew error would hide real failures of the same task. uv is already provisioned by the `uv` role and the `python` and `claude-extras` roles install tools with it, so no new layer. Verified on macbook-pro-m3: `uv tool install` writes the tool, a second run prints "already installed", `uv tool upgrade` prints "Nothing to upgrade", and `apwcli doctor` finds Google Chrome and the Apple helper. The brew tap was untapped again on this host. The formula bug is upstream's; not reported there.
**Outcome:** applied
**Ref:** roles/apwcli/tasks/main.yml; README.md role table; AGENTS.md lookup count 139/40

## Q301 — apwcli/role — deviation

**Question:** Q299 left `apwcli skills install` out of the role. Frank asked for it, and for the skill to land in `~/.agents/skills` through agent-sync. Earlier the same day the skill had been moved into `soulmachine/skills` as a Sourced link (skills Q89), which Frank reverted. How does the role ship it?
**Options considered:** Sourced link from `soulmachine/skills` / `apwcli skills install` into `~/.claude/skills`, then `agent-sync adopt` absorbs the directory into the Commons / `apwcli skills install --dir ~/.agents/skills` directly
**Chosen:** Install, then adopt. The adopt task is gated on the `~/.claude/skills/apple-passwords` stat not being a symlink, so it runs once per host; `changed` for the install comes from a SKILL.md checksum before and after. `meta/main.yml` depends on `agent-sync`, as `roles/skills` does.
**Decided-by:** user (the ask), agent (the shape)
**Justification:** apwcli owns the content, so a git copy drifts from the installed version; `~/.agents/docs/skills.md` reserves Sourced links for self-authored skills. `--dir ~/.agents/skills` would leave Claude's farm link to agent-sync's next `sync`, and adopt is the documented verb. apwcli's installer is `copytree(dirs_exist_ok=True)`, so after adoption it writes through the symlink and updates the Commons copy in place. Supersedes the last sentence of Q299 for `skills install`; `mcp install` still is not run.
**Outcome:** applied
**Ref:** roles/apwcli/tasks/main.yml; roles/apwcli/meta/main.yml; README.md role table; AGENTS.md lookup count

## Q302 — archs-provision/dirty-tree — deviation

**Question:** archs-mac-mini's nightly provisioning had been dead: the "Update packages" sweep reported its `git pull --rebase` of macbook-provision refused on a dirty tree (an unstaged deletion of roles/removemacai/files/RemoveMacAI.mobileconfig plus a stray .DS_Store), so the whole play never launched and every role, not just skills, drifted. How to fix, and how far?
**Options considered:** gitignore .DS_Store / also change the sweep's `git pull --rebase` to stash-or-reset / also chase the mobileconfig deletion
**Chosen:** Pulled archs to unblock (tree was clean again, 1 behind), and gitignored .DS_Store so Finder junk can never refuse the pull again. Left the sweep's pull strategy alone and did not chase the mobileconfig deletion.
**Decided-by:** agent
**Justification:** .DS_Store on a shared GUI Mac is the recurring, certain cause and a one-line central fix. Changing the sweep to force/stash risks discarding real local state on other hosts and is that task's design (its own Q-series). The mobileconfig deletion was not reproducible (tree clean now), so restoring or hardening it would be guessing; the nightly report will flag it again if it recurs, and the separate skills-refresh job now keeps archs's skills current regardless.
**Outcome:** applied
**Ref:** 93ee2a2

## Q303 — interactive/npm12-allow-scripts — tradeoff

**Question:** npm 12 (GA, `latest`) stops running dependency install scripts unless allowed; for `npm install -g` the allowlist is the user `allow-scripts` config. Which globals should the fleet allow, and where should that live?
**Options considered:** allow every global with an install script (19 packages incl. transitive) / allow only the ones that break without their script / leave npm's default alone, as Q251 did for context-mode
**Chosen:** Allow only `opencode-ai` and `@inulute/cux`, as one `allow-scripts=` line in `~/.npmrc` that the nodejs role writes before its own `npm install -g`. The line is also on mac-mini-m2 by hand.
**Decided-by:** agent
**Justification:** Measured on mac-mini-m2 (2026-10-29): each global installed with `npx npm@12.2.1 install -g --prefix <tmp>`, then run. Only `opencode` and `cux` failed, because both put their platform binary in place in postinstall. openclaw, gemini, paseo, dsh, crush, grok, agent-browser, context-mode, opencli, pnpm and bw ran. paseo's and dsh's node-pty spawned a pty without their scripts; gemini's node-pty 1.0.0 did not, but gemini also ships `@lydell/node-pty`, which did. Same rule as Q251: loosen the security default only where something breaks. The nodejs role owns the line because it runs first and reinstalls globals itself after a Node upgrade. The check was `--version` plus a pty spawn, so a deeper code path could still need a script.
**Outcome:** applied
**Ref:** roles/nodejs/tasks/main.yml (this commit); ubuntu-provision Q65; omarchy-provision Q48

## Q304 — interactive/npm-token-mac-mini-m2 — tradeoff

**Question:** The npm login on mac-mini-m2 had expired (`npm login` now makes 2-hour session tokens). Which token should replace it?
**Options considered:** granular token with "bypass 2FA" / granular token without it / keep using `npm login`
**Chosen:** Granular token, read and write on all packages, no org access, no 2FA bypass, 90 days (npm's maximum for write tokens), in `~/.npmrc` and in 1Password Personal as "npm granular token mac-mini-m2". A Reminders task (Tasks list) is due 2027-01-22 to renew it before 2027-01-27.
**Decided-by:** agent
**Justification:** npm's 2026-07-08 changelog says bypass-2FA tokens lose direct publish around January 2027, so a bypass token would stop working at about the same time it expires. Without bypass, a publish takes `--otp`, which `apwcli otp get npmjs.com` supplies, and installs need no code. Packages still released (agent-sync, tailscale-mcp, openroutine, muse-bot) already publish from CI through trusted publishing, so this token is only for manual use.
**Outcome:** applied
**Ref:** (no code change)

## Q305 — interactive/npm12-allow-scripts — deviation

**Question:** Q303's test ran each CLI once. Does any npm global that passed still need its install script for upgrades?
**Options considered:** keep Q303's list / add `@xai-official/grok`
**Chosen:** Add `@xai-official/grok`: the line is now `allow-scripts=opencode-ai,@inulute/cux,@xai-official/grok`, in the nodejs role and by hand on mac-mini-m2.
**Decided-by:** agent
**Justification:** grok's launcher always runs `~/.grok/bin/grok` once that file exists, and only the package's postinstall moves it to a new version. The Q303 test passed because this Mac's `~/.grok` was already current. Retested on mac-mini-m2 on 2026-10-29: with a temp `GROK_HOME` holding an older binary, an npm 12.2.1 install without the allow line kept running the old binary, and with the line it ran 1.0.70. mac-mini-2018-omarchy showed the same freeze for real, stuck on 1.0.50 under mise (omarchy-provision Q50).
**Outcome:** applied
**Ref:** roles/nodejs/tasks/main.yml (this commit); ubuntu-provision Q67; omarchy-provision Q50
**Supersedes:** Q303 — adds grok to the list

## Q306 — interactive/node-lts-jump-globals — deviation

**Question:** When Node LTS moved to a new major (24.22.2 → 26.13.0, 2026-10-30), the "Reinstall the npm globals" step skipped and `cf` failed with "No version is set" on mac-mini-m6 and supermicro. How should the role list the old globals so the reinstall runs?
**Options considered:** pin `node@24.22.2` globally (the error's own hint) / install CLIs through mise's `npm:` backend / list the globals through `mise exec` on the newest installed Node instead of the bare `npm` shim
**Chosen:** List the globals with `mise exec node@<newest installed> -- npm ls -g`, the newest installed version taken from `mise ls node --installed --json`; skip the probe when no Node is installed.
**Decided-by:** agent
**Justification:** The probe ran `npm` through the shim. Once a new LTS ships, mise resolves `lts` to it before it is installed, so the shim fails, `failed_when: false` hides it, the list is empty and the reinstall skips. Pinning goes against Q15 and the role rewrites it to `lts` the next night. Moving every role to the `npm:` backend is a much larger change. Tested: with only 24.x installed the probe lists cf, defuddle, muse-bot, rea-agents and agent-browser; with none installed it skips. Known limit: a newer non-LTS Node installed beside the LTS would be read instead. The lost globals on m6 and supermicro were reinstalled by hand the same day.
**Outcome:** applied
**Ref:** (pending)

## Q307 — interactive/github-two-accounts — gate-resolution

**Question:** archs-mac-mini needs both GitHub accounts (ArchAutoTech / tech@archauto.com and soulmachine / soulmachine@gmail.com). Which directories map to which account, and which account stays `gh`'s active default?
**Options considered:** per-repo config / host aliases with rewritten remotes / directory-scoped `includeIf` with `core.sshCommand`; gh default ArchAutoTech / soulmachine
**Chosen:** Directory mapping via `~/.gitconfig` `includeIf`: `~/github.com/soulmachine/` and `~/github.com/OpenSWE/` use soulmachine (Frank Dai, id_ed25519 for SSH auth and signing, `core.sshCommand` with `-F none -o IdentitiesOnly=yes`); everything else stays ArchAutoTech (id_rsa, pinned in `~/.ssh/config` with `IdentitiesOnly yes`). Remote URLs stay `git@github.com:`. `gh` holds both accounts; ArchAutoTech stays active, scripts reach soulmachine with `GH_TOKEN=$(gh auth token -u soulmachine)`.
**Decided-by:** human
**Justification:** Frank picked the directory set and the gh default in-session (2026-10-31). `includeIf` + `sshCommand` needs no remote rewrites and covers linked worktrees; the ssh-config pin stops ssh-agent key order from flipping default auth to soulmachine once id_ed25519 was registered. Verified: both `ssh -T` greetings, per-directory `user.email`, fetches on both sides, and a signed test commit in soulmachine/skills showed verified=true via the API.
**Outcome:** applied
**Ref:** (pending)

## Q308 — interactive/github-two-accounts — tradeoff

**Question:** A rerun of the `github` role would auto-prefer id_ed25519 (now soulmachine's key) as the global auth/signing key and could clobber the two-account setup. Guard in the role code, or per-host?
**Options considered:** patch setup_github.sh for two accounts / set `GITHUB_SSH_KEY=id_rsa` in this host's gitignored `.env`
**Chosen:** `GITHUB_SSH_KEY=id_rsa` in this host's `.env`; no role code changes. The new `~/.ssh/config` uses the literal line `IdentityFile ~/.ssh/id_rsa` so the script's idempotency grep already matches.
**Decided-by:** agent
**Justification:** The role already forwards `GITHUB_SSH_KEY` to the script, and docs/secrets.md documents it as the per-host override; a two-account rewrite of the role is a larger change no other host needs yet. Cost accepted: the guard is host-local and invisible in the repo — a reprovision from scratch must set it again (this entry is the record).
**Outcome:** applied
**Ref:** (pending)

## Q309 — interactive/github-two-accounts — tradeoff

**Question:** Q308 left the two-account wiring as unmanaged host files that a reprovision would lose. How should the provision repo capture it?
**Options considered:** hostname-gated role for archs-mac-mini / generic GITHUB_SECONDARY_* block in the github role, gated on .env like other optional features
**Chosen:** `roles/github/tasks/secondary.yml`, included when `GITHUB_SECONDARY_EMAIL` is set. It writes `~/.gitconfig-github-secondary` (this host's hand-written `~/.gitconfig-soulmachine` was migrated to that name and removed), the `includeIf` entries from `GITHUB_SECONDARY_DIRS`, the `Host github.com` pin as a marked blockinfile in `~/.ssh/config` (IdentityFile in the tilde form setup_github.sh greps for), and the secondary `allowed_signers` line. It asserts `GITHUB_SSH_KEY` is set, encoding Q308's guard. `.env` values with a space or a leading `~` must be double-quoted, or sourcing expands them; `.env.example` says so.
**Decided-by:** agent
**Justification:** The repo gates optional features on .env vars, not hostnames (writing-roles.md §Conventions); a generic block costs the same as a one-host role and the next host gets it for free. Verified with the ansible-idempotency-check skill: first run applied the migration, second run 0 CHANGED; identities, fetches and local signature verification re-checked after. Known limit: a dir removed from GITHUB_SECONDARY_DIRS keeps its stale includeIf (commented in the task). Not synced to ubuntu/omarchy-provision: those clones are not on this host and no host there has a second GitHub account; flagged to Frank instead.
**Outcome:** applied
**Ref:** (pending)

## Q310 — interactive/lcu-to-agent-desktop — deviation

**Question:** Frank asked to drop the lcu role and install `agent-desktop` with `npm install -g` in all three provision repos. What happens to LCU on the Macs, and does agent-desktop need its install script?
**Options considered:** stop managing LCU and leave its files / Ansible cleanup tasks / remove LCU by hand on each Mac over ssh; agent-desktop with or without an `allow-scripts` entry
**Chosen:** Remove roles/lcu and take its main.yml slot with a new agent-desktop role (nodejs `npm_global`). LCU's registrations and files are removed by hand on each Mac, following LCU's own docs/INSTALLATION.md §Uninstall, not by a role. agent-desktop goes on the `~/.npmrc` `allow-scripts` line: its postinstall replaces the JS launcher in `bin/` with the native binary and makes `agent-desktop-macos-helper` (seen in the 1.0.2 tarball and install).
**Decided-by:** human
**Justification:** Frank chose hand cleanup when asked. `~/.agents/AGENTS.md` now names agent-desktop as the computer-use fallback. Also corrects the AGENTS.md lookup count, which had drifted to 144/42 before this change and is 143/41 after it.
**Outcome:** applied
**Ref:** (pending)

## Q311 — interactive/dsh-purge-owner — deviation

**Question:** The upstream dsh-purge repo moved from `YuJunZhiXue` to `HunYiSage`, and the old name now only redirects. Which spec should the dsh role install?
**Options considered:** keep `github:YuJunZhiXue/dsh-purge` and rely on GitHub's redirect / switch to `github:HunYiSage/dsh-purge`
**Chosen:** `github:HunYiSage/dsh-purge` in both profiles, in all three provision repos. Every reachable host was moved over at once by running the dsh role over ssh.
**Decided-by:** human
**Justification:** On 2026-11-03 `gh api repos/YuJunZhiXue/dsh-purge` returned `HunYiSage/dsh-purge`, both URLs had the same HEAD `4c3369a`, and the repo's own commits record the move. A redirect stops working if the old owner creates a new repo with that name; the hosts would then install that repo's code. The role's Q283 path (a saved spec that differs gets a fresh `add`) did the switch. On mac-mini-m6, both profiles moved to 1.1.90 at `4c3369a` with `dsh-purge` kept in their bundles, and a second run left both lockfiles unchanged. The same result held on m2, mac-studio-m3, macbook-pro-m3, mac-mini-2018-omarchy, supermicro, archs-mac-mini, dev-server-frank-lume and macbook-pro-nickel, with no old URL left in any lockfile. grokbot-box was asleep and picks it up on its next run.
**Outcome:** applied
**Ref:** 83fe380 (macbook), db26fc3 (ubuntu), 1e380d5 (omarchy)
**Supersedes:** Q283 — only its source owner.

## Q312 — interactive/dsh-purge-owner — gate-resolution

**Question:** Q283 justified denying dsh-purge's postinstall by saying it only appends the plugin to `dsh.profile.bundles`. On 2026-11-03 the script was read again (the `4c3369a` commit). Does the denial still hold?
**Options considered:** keep `allowBuilds: {dsh-purge: false}` / approve the postinstall / have the role write the body insert itself
**Chosen:** Keep the denial. Correct the reason in the role comment and in the README line, in all three repos.
**Decided-by:** human
**Justification:** `scripts/ensure-profile-bundle.mjs` does two things. It appends to bundles, and it writes the plugin's body insert (`- insert: - id: dsh-purge`, with `inject: [systemPrompt, tools]`) into the profile's own `cordis.patch.yml`. `dsh plugin add` does only the first. The second is redone by the plugin itself: `lib/index.js` calls `ensureAllProfileInstall()` each time dsh boots it. That call rewrites the bundles, the insert and `allowBuilds`, and leaves `dsh-purge: false` in place. On mac-mini-m6, both profiles got the insert at the first boot after the switch. `dsh --profile <p> --dump-config` then showed the `dsh-purge` entry and its three drill-console entries, and a `dsh web` turn answered. On m2, supermicro and archs-mac-mini, no profile has the insert yet, because dsh has not booted there since. Each gets it at its first boot. The `[dsh-purge] patch: entry "dsh-purge" not found` warning at boot is a load-order effect: the bundle patch configures the entry before the user layer inserts it. The other five such warnings disable rows of the separate `dsh-redteam-mode` package, which no host has installed.
**Outcome:** applied
**Ref:** (pending)
**Supersedes:** Q283 — only its account of what the postinstall does; the decision to deny it stands.

## Q313 — interactive/retire-context-mode — hard-to-undo

**Question:** Code mode (`CLAUDE_CODE_EXPERIMENTAL_CODE_MODE=1`, now in the claude-code role's `env` map) replaces context-mode. Should the context-mode role only be dropped, or should it also uninstall context-mode from every agent?
**Options considered:** drop the role and leave the installs in place / turn it into a removal role that uninstalls from every agent, then drop it
**Chosen:** a removal role, in all three provision repos. It uninstalls the Claude Code and Codex plugins and marketplaces, the OpenCode plugin entry, the Copilot CLI and kimi-code MCP servers, the Copilot hooks and `/ctx-*` skills, the pi and oh-my-pi packages, the OpenClaw plugin and the global CLI, then fails if anything is left. The pi role and the codex retrust list no longer name context-mode. Delete the role once every host passes.
**Decided-by:** human (uninstall everywhere, all three repos); agent (the extent below)
**Justification:** The user chose this when asked. The agent added two steps after the first run on m2 left things behind. It deletes the Claude Code and Codex plugin caches, because the uninstallers keep every old version (200 MB on m2). It also runs `npm uninstall -g` in every mise Node install, because a Node upgrade leaves npm globals on the old Node (24.22.2 and 26.13.0 on m2 still had context-mode, so its shim kept resolving). This follows the claude-mem removal role (be893a0). Inert `hooks.state."context-mode@context-mode:..."` trust entries stay in `~/.codex/config.toml`.
**Outcome:** applied
**Ref:** a4597a0, 1d37bcb, 3adcc6b

## Q314 — interactive/retire-context-mode — hard-to-undo

**Question:** The removal role (Q313) has passed on eight hosts. macbook-pro-nickel, which only the nightly sweep may reach (coding-agent Q1101), and grokbot-box, which was offline, have not run it. Delete the role now, or after those two pass?
**Options considered:** delete now / delete after the next sweep reports both clean / leave it to the user
**Chosen:** delete now, in all three repos.
**Decided-by:** human
**Justification:** The user chose this when asked. On 2026-11-14, mac-mini-m2, mac-mini-m6, macbook-pro-m3, mac-studio-m3, archs-mac-mini, dev-server-frank-lume, supermicro and mac-mini-2018-omarchy each passed the role's final check, and a second run changed nothing. Code mode was on and the CLI was gone on each one. The OpenClaw step was confirmed on archs-mac-mini. macbook-pro-nickel and grokbot-box keep whatever context-mode they had, now unmanaged. No role updates it there or removes it. To clean either one, run the role from Q313's last commit by hand, through lume for nickel.
**Outcome:** applied
**Ref:** ce3c4d4
**Supersedes:** Q313 — only its plan to keep the role until every host passes.

## Q315 — interactive/retire-context-mode — correction

**Question:** Q314 says macbook-pro-nickel never ran the context-mode removal role. Is that true?
**Options considered:** —
**Chosen:** No. Only grokbot-box was never cleaned.
**Decided-by:** agent
**Justification:** The nightly `update-packages` sweep on mac-mini-m6 started at 2026-11-16T10:01Z. The role was deleted at 19:34Z, so that sweep ran the whole playbook, removal role included, on macbook-provision 3adcc6b or later. Its report gives macbook-pro-nickel "clean (ok=449 changed=8)". The role's last task fails on any leftover, so nickel passed. grokbot-box was skipped again, because its name did not resolve.
**Outcome:** applied
**Ref:** —
**Supersedes:** Q314 — only its claim that macbook-pro-nickel was not cleaned.

## Q316 — interactive/skills-fanout-gate — deviation

**Question:** The skills role's fan-out task reported `changed` on every run on a converged host. It ran `agent-sync sync` whenever `agent-sync status` exited non-zero, with `changed_when: true`, and the task comment said that exit code was the state diff. With agent-sync 1.3.0 it is not: `status` exits 2 on `variant-identical` entries (a real copy in an agent folder, identical to the Commons copy), and `sync` reports them as "could be re-linked" and leaves them. mac-mini-m2 carried 13 of them on 2026-11-17 (cua-*, gui-automation, herdr-gpui-browser, hindsight-coding-agent). How should the task decide `changed`?
**Options considered:** keep the rc gate and accept a permanent `changed` / re-link the copies with `agent-sync adopt` in the role / compare the `status --json` report before and after `sync`
**Chosen:** compare the report before and after. `sync` still runs only when `status` exits non-zero, and `changed` is true only when the report moved.
**Decided-by:** agent
**Justification:** The repo rule for self-updating tools (AGENTS.md "diff state, don't grep output") asks for exactly this. Measured on m2: the report was byte-identical across a no-op `sync`, and it differed after `sync` restored a deleted farm symlink. Re-linking in the role was rejected: the copies come from installers outside this role, which may write them again. A re-link would also fight those installers on every run. The 13 copies stay, and the role now reports them as unchanged. In the same change, the codex role's `retrust-watch.yml` gathers the `min` fact subset when facts are absent, following the homebrew and hindsight pattern. Without it, the documented single-role form `ansible localhost -m include_role -a name=skills` failed on `ansible_facts['system']`.
**Outcome:** applied
**Ref:** 0f66b3f

## Q317 — interactive/openclaw-custody — deviation

**Question:** On archs-mac-mini, `openclaw gateway install --force` failed nightly on 2026-11-19 and 11-20 because OpenClaw 2026.11.6 required a credential-custody migration. After the user's go-ahead, `doctor --fix --non-interactive` cleared it and the reinstall succeeded. But the service still runs mise's Node 24.22.2 while the play's Node is 26.13.1, so the role's stale check stays true, and every night it would reinstall and restart ArchAuto's live gateway. Keep or change the check?
**Options considered:** keep it (nightly restart and `changed`) / drop the "mise Node differs from the current Node" clause and keep the missing-Node and version checks
**Chosen:** drop the clause, and the now-unused "Read the current Node" task.
**Decided-by:** agent
**Justification:** The reinstall itself picked Node 24 again, and OpenClaw's log warns that "reinstalling alone may select the same runtime". So the clause could never clear and only caused restarts. Q292 asked for a rewrite when the daemon's Node is gone, and the missing-Node check still covers that, as when mise prunes 24. The cost: the daemon stays on an older Node until that Node disappears or OpenClaw's version changes. Side notes from the run:
- `openclaw gateway stop` refuses without `--force`, so the gateway kept running through the backup and the doctor run; only the restart at the end interrupted it.
- `openclaw backup create` failed with the same custody error, so the pre-fix backup is an APFS clone of live state: `~archiebot/backups/openclaw-pre-custody-20261121T201142`, with the log beside it.
- Slack reconnected; its "2 active connections" warning fell in the restart window, and no other host runs a gateway.
- The reinstall warned that `/etc/ssl/cert.pem` no longer keeps its historical prefix and suggests `NODE_EXTRA_CA_CERTS`; not acted on.
**Outcome:** assumed
**Ref:** 24b26ea

## Q318 — interactive/yt-dlp — tradeoff

**Question:** yt-dlp was on this Mac from a hand-run `uv tool install 'yt-dlp[default]'` (2026-10-03), with `~/.config/yt-dlp/config` set to `--js-runtimes node`, and no role managed either one. How should provisioning install it, and what should solve YouTube's JS challenges?
**Options considered:** Homebrew formula (pulls in deno, and its binary competes on PATH with the uv one in `~/.local/bin`) / uv tool in the python role's `python_cli_tools` list. For the JS runtime: deno via brew / skip it / mise's Node through the config file.
**Chosen:** uv tool, `yt-dlp[default,curl-cffi]@latest`, so it updates every run. Node through a managed `~/.config/yt-dlp/config`. The same change goes to ubuntu-provision and omarchy-provision.
**Decided-by:** human
**Justification:** The user picked mise's Node over deno, and asked for the `curl-cffi` extra. Keeping `default` beside it was confirmed. Without it, `@latest` would drop yt-dlp-ejs, the challenge solver that the Node setup needs. Checked on this Mac: the verbose log shows `Solving JS challenges using node` with solver v0.8.0 from the python package, and curl_cffi impersonate targets are listed. A second role run reports no changes.
**Outcome:** applied
**Ref:** 719ed86

## Q319 — interactive/yt-dlp — tradeoff

**Question:** agent-reach runs its own yt-dlp copy from its uv environment, pinned to exactly 2026.8.19, so the python role's upgrade (Q318) does not reach it. Should the agent-reach role override that pin?
**Options considered:** override the pin with uv (agent-reach's updater would likely undo it, and agent-reach would run a version upstream never tested) / leave it to upstream releases
**Chosen:** leave it to upstream. The role's existing `agent-reach update` step brings a newer copy when a release bumps the pin.
**Decided-by:** human
**Justification:** Tested on mac-mini-m6 on 2026-11-25: `agent-reach youtube read` and `subtitle` both work with the pinned copy, which already ships yt-dlp-ejs and passes `--js-runtimes node`. The pending 1.6.1 release keeps the same pin. Revisit only if agent-reach's YouTube channel starts to fail.
**Outcome:** applied
**Ref:** c75d4ca

## Q320 — interactive/spotlight-exclusions — gate-resolution

**Question:** Frank asked to keep `~/github.com` and `~/ghe.com` out of Spotlight on every host. Which mechanism should do it, and do the Linux provisioning repos need the same change?
**Options considered:** Search Privacy list (Exclusions array in the Data volume's VolumeConfiguration.plist) / `.metadata_never_index` marker file / `mdutil -i off` / `.noindex` folder suffix
**Chosen:** the Search Privacy list, edited with PlistBuddy, then a restart of mds and a re-read to confirm mds kept the entries. Only folders that exist are added. ubuntu-provision and omarchy-provision get no change.
**Decided-by:** agent
**Justification:** System Settings writes the same array, so the user can see and undo the entries. The open-source scripts epk/dotfiles #93, jasondockery/groundwork-mac #149 and kilotronic/actions-runner-fleet #21 use the same method. The marker file works only at a volume root. `mdutil -i off` turns off the whole volume, and the suffix would rename the folders. Survey on 2026-11-27: omarchy runs no indexer. supermicro runs localsearch only for user `soulmachine`, and that user's home holds no code folder. grokbot-box is a server. So no Linux host indexes a code folder, and the rule that syncs every provisioning change to the other two repos has nothing to carry here.
**Outcome:** applied
**Ref:** (pending)

## Q321 — interactive/mattpocock-skills — deviation

**Question:** When refreshing mattpocock/skills on the fleet, should the store copy of `resolving-merge-conflicts`, which upstream withdrew as a skill (it is now `docs/engineering/resolving-merge-conflicts.md`), be kept or removed?
**Options considered:** keep it (`skills add` never deletes, so it stays frozen and unrefreshed) / remove it on every host with a one-off `skills remove` / teach the skills role to prune withdrawn skills
**Chosen:** Remove it with a one-off `npx skills@latest remove resolving-merge-conflicts -g -y` then `agent-sync sync` on each host. No role change.
**Decided-by:** human
**Justification:** The user chose removal so the fleet matches upstream's 39 skills. A one-off run suffices because the skills role will not reinstall a skill that upstream no longer ships. Done 2026-11-28 on 9 hosts, each verified to have 39 mattpocock lock entries at `bbadaa63` and no copy in any agent root. grokbot-box was offline (ssh timeout) and keeps the copy until someone runs the removal there.
**Outcome:** applied
**Ref:** (pending)

## Q322 — interactive/pstack-role — tradeoff

**Question:** The user asked for a `pstack` role that installs pstack for Cursor (`/add-plugin pstack`) and for Claude Code (`cursor/plugins` marketplace, `pstack@cursor-plugins`). The Claude Code half was already two list entries in the claude-code role (195a1e1), and Cursor's CLI has no plugin install command. Where does each half live, how does Cursor get the plugin, and does the role manage `setup-pstack`'s model rule?
**Options considered:** Claude half: stay in claude-code / move into a ponytail-shaped `pstack` role. Cursor: one manual `/add-plugin pstack` / a local-plugin clone under `~/.cursor/plugins/local` / `cursor-agent -p "/add-plugin pstack"`. Model rule: manual `/pstack:setup-pstack` (Q193) / a fixed file from the repo / a headless setup run. The skills role's `cursor/plugins/pstack` → `unslop` pin: drop it / keep it.
**Chosen:** A new `pstack` role. `tasks/claude-code.yml` copies ponytail's Claude steps (marketplace presence gate, install, `gitCommitSha`-diffed update, enable on key absence), and both entries leave `roles/claude-code/vars/main.yml`. Cursor gets the plugin from one manual `/add-plugin pstack`. The role deploys two fixed files it owns and overwrites: `~/.claude/rules/pstack-models.md`, and `~/.cursor/rules/pstack-models.mdc` only when `~/.cursor` exists. Both are budget `large (xhigh)` with setup-pstack's defaults, mapped for Claude Code by pstack's `docs/harness/claude-code.md` (Gemini becomes `inherit-parent`). The `unslop` pin stays. The same change goes to ubuntu-provision and omarchy-provision.
**Decided-by:** human (role owns the Claude half, skip hosts without Cursor, fixed rule files the role owns, budget large with the mapped defaults, the Cursor `.mdc`, manual Cursor install, keep the pin, mirror to Linux); agent (`~/.cursor` as the Cursor-presence test, since both the IDE and cursor-agent create it on macOS and Linux)
**Justification:** Cursor's CLI changelog up to v2026.11.19 adds only `agent plugin marketplace add|list|update|remove`. Its bundled JS stores a user-scope install on the account (`InstallUserPlugin`) and caches it per machine, so one manual install covers every host on the account and keeps Cursor's reviewed releases. A local clone would bypass those releases and could load pstack twice. At budget `large` the rule files equal the skill defaults, so behaviour does not change today; they pin it against upstream default changes. Risk: `fable` must be available to the Agent tool on every host, and the Cursor slugs must be entitled on the account; neither was checked headlessly. Supersedes Q193's "setup-pstack stays manual".
**Outcome:** applied — on mac-mini-m2 run 1 created both rule files and their folders and left the installed plugin (0.15.48) alone; run 2 reported no changes. A fresh `claude -p` session quoted the rule's `arena runners` line without reading a file.
**Ref:** 13a7047

## Q323 — interactive/skills-clone-timeout — tradeoff

**Question:** A fleet-wide playbook run on 2026-11-28 stopped in the skills role on 7 of 9 hosts. `skills add` hit its 300 s clone timeout on `tt-a1i/archify` and `manaflow-ai/cmux`, so every role after skills was skipped. How should the run get green?
**Options considered:** raise the CLI's clone timeout / rerun the hosts a few at a time with no change / drop the two sources
**Chosen:** `SKILLS_CLONE_TIMEOUT_MS=3600000` (60 min) on both skills install tasks. The same change goes to ubuntu-provision and omarchy-provision.
**Decided-by:** human (raise the timeout); agent (60 min, not the 30 min offered)
**Justification:** Measured alone on mac-mini-m2: a shallow cmux clone took 907 s (585 MB), and archify took 227 s (173 MB). Both sit near the 300 s limit even on an idle network, and eight hosts clone them at once in the nightly sweep. 30 min would leave only about 2× headroom over cmux's solo time. A rerun alone would fail again the next night.
**Outcome:** applied
**Ref:** 76bd019

## Q324 — interactive/tmux-head — tradeoff

**Question:** super-advisor 2.1.0 (OpenSWE/skills) runs in tmux only where tmux reports `#{pane_program_state}` (OSC 7501 program status). No stable tmux has it: 3.8 lacks it, and HEAD (`next-3.9`) has it. Frank asked for a newer tmux. Where does it come from, and on which hosts?
**Options considered:** wait for the 3.9 release and change nothing / link a hand build on one host only / build from HEAD on every host through the three provisioning repos
**Chosen:** HEAD on the whole fleet. The tmux role reads `tmux -V` and installs from HEAD when the version is below 3.9 and is not a `next-` build: `brew unlink tmux; brew install --HEAD tmux`, and tmux leaves the `homebrew` role's common list so `state: latest` no longer manages it. A HEAD build never upgrades by itself, so the role carries a `shortcut:` comment: return it to the package manager alone when 3.9 is released.
**Decided-by:** human (HEAD on the whole fleet, picked over the two other options on 2026-11-28); agent (the version gate, the install method, no pinned commit)
**Justification:** A hand install would not hold: the role and the common package list both set tmux to the latest stable every night. The gate makes the role a no-op once a host has the build, and again once a stable 3.9 arrives, so no host rebuilds nightly. An unpinned HEAD means each host gets the commit of its install day; pinning one would need a bump on every upstream fix, for a build meant to last only until the release. A running tmux server keeps its old binary until it exits, and a new client may refuse to attach to it.
**Outcome:** applied
**Ref:** `roles/tmux/tasks/main.yml`; OpenSWE/skills `skills/super-advisor/VERBS.md` (Gates)

## Q325 — gui-env/launchd-session — tradeoff

**Question:** T3 Code is a desktop app, so it reads no shell file and its Codex threads failed with "Missing environment variable: `CLIPROXY_API_KEY`". A hand `launchctl setenv` fixed it until the next reboot. How should every Mac give GUI apps the gateway's two variables?
**Options considered:** an `EnvironmentVariables` key in a LaunchAgent that launches T3 Code / copy the key into a plist / a LaunchAgent that runs `launchctl setenv` from `~/.zshenv` at login and on each `~/.zshenv` change
**Chosen:** The last, as a new Darwin-only role, `gui-env`, after `orca`. The job is `/bin/zsh -c`, which reads `~/.zshenv` by itself, so the plist names the variables and holds no value. `WatchPaths` on `~/.zshenv` re-runs it after a key rotation.
**Decided-by:** human (persist the T3 gateway key, 2026-11-29); agent (the role, its trigger and its scope)
**Justification:** T3 Code is not provisioned and may start from the Dock, a login item or a URL, so a launcher plist covers one path only; a copied key would sit at 0644 in `~/Library/LaunchAgents` and go stale at the next rotation. Verified on mac-mini-m2: the job sets both variables in `gui/<uid>`, a second run changes nothing, and T3 Code relaunched from launchd got the key and no inherited terminal variables. The run that `RunAtLoad` starts at a bootstrap made over ssh set nothing on m6 and macbook-pro-m3, while a `launchctl kickstart -k` did, so the role kickstarts after each bootstrap. Two limits: an app that starts before the job at login keeps its empty environment until relaunched, and `open` or AppleScript `launch` from a terminal still hand the app that terminal's whole environment. No sync to ubuntu-provision or omarchy-provision: a Linux service takes its environment from its unit, and neither repo installs T3 Code.
**Outcome:** applied
**Ref:** `roles/gui-env/`, `main.yml`, README role table

## Q326 — codex/shell-environment-policy — deviation

**Question:** Should the codex role pin Codex's `shell_environment_policy.inherit` to `"all"` on every host, and how should it write the key?
**Options considered:** every host, archs-mac-mini included / skip archs-mac-mini and keep its `"core"`; `community.general.ini_file` on the one key / `blockinfile` / a Python TOML merge.
**Chosen:** every host, archs-mac-mini included. One `ini_file` task sets only `inherit = "all"` in `~/.codex/config.toml` at 0600 under `no_log`. The `[shell_environment_policy.set]` table and the `exclude`, `include_only` and `ignore_default_excludes` keys stay as each host has them. The value is hardcoded, with no variable.
**Decided-by:** human
**Justification:** On 2026-11-30, mac-mini-m2 already had `"all"` (set by hand), archs-mac-mini had `"core"`, and m6, mac-studio-m3 and macbook-pro-m3 had no table. Codex's docs give `"all"` as the default, so archs-mac-mini is the one host whose behavior changes. `core` isolates little there, because Codex runs commands in a login shell that reads `~/.zshenv`, where the dotenv role writes `.env`. `blockinfile` would add a second `[shell_environment_policy]` header on m2 and archs-mac-mini, which is invalid TOML. `ini_file` edits that one line in place, or appends the table when it is missing (tested on a copy of archs-mac-mini's file: one line changed, and the file still parses). Frank confirmed all five grilled questions ("yes to all").
**Outcome:** applied
**Ref:** `roles/codex/tasks/main.yml` in macbook-provision, ubuntu-provision and omarchy-provision

## Q327 — copilot/path-order — tradeoff

**Question:** Plain `copilot` in a non-interactive shell (ssh commands, daemons, `zsh -lc`, the Claude Code Bash tool) ran mise's copilot shim and skipped the cliproxy-tier gateway shim in `~/.local/bin`; on a host with a classic PAT in `GITHUB_TOKEN` it then refused to start. Where should the fix that puts `~/.local/bin` back in front live?
**Options considered:** rewrite the mise role's shims line to `$HOME/.local/bin:$HOME/.local/share/mise/shims:$PATH` / a separate tagged line written by the copilot role, right after the mise line / leave the mise role's fix in place and only point to it from the copilot role
**Chosen:** The copilot role writes `export PATH="$HOME/.local/bin:$PATH"  # copilot role: …` right after the mise shims line in `~/.zprofile` and `~/.profile`. The mise role keeps its original line.
**Decided-by:** human ("add this fix to macbook-provision/roles/copilot", then a grill whose recommendations Frank accepted on 2026-11-30)
**Justification:** Only `copilot` sits in both `~/.local/bin` and mise's shims on mac-mini-m2, so the fix belongs to the role whose command collides. A separate tagged line keeps one owner per line: the copilot role cannot edit the mise line, because the mise regexp `^export PATH=".*mise/shims.*"$` would match it and each role would undo the other. The mise role runs first in `main.yml`, so `insertafter` finds its line. Verified on mac-mini-m2: `zsh -lc`, `zsh -lic`, `zsh -c` and `bash -lc` all resolve `~/.local/bin/copilot`, a second run changes nothing, and `copilot -p` answers through the gateway. The older interactive `.zshrc` line stays in the mise role, because it must follow `mise activate`. No check task. Other hosts get it at their next provision run.
**Outcome:** applied
**Ref:** `roles/copilot/tasks/main.yml`

## Q328 — codex/standalone-link — deviation

**Question:** On a host where Codex's managed app-server daemon keeps a standalone package, should `~/.local/bin/codex` point to that package or to ChatGPT.app?
**Options considered:** link to the standalone package when it exists / make the daemon's updates daemon-only (`CODEX_INSTALL_DAEMON_ONLY=1`) so they leave `~/.local/bin` alone / leave the two re-linking it every day.
**Chosen:** link to the standalone package when one exists. The role now stats `~/.codex/packages/standalone/current/bin/codex` and links `~/.local/bin/codex` there when the file is present, and to ChatGPT.app otherwise.
**Decided-by:** human
**Justification:** On mac-mini-m2 the daemon's `pid-update-loop` (running since 2026-11-03) runs `chatgpt.com/codex/install.sh` without the daemon-only flag. That installer's `update_visible_command` re-links `~/.local/bin/codex` to the `current` path. The role linked it back each night, so `codex` flipped between 0.172.0 and 0.171.0-alpha. Using the updater's own target ends that. On 2026-11-30, only m2 had the package; m6 has a daemon-only `app-server-daemon` folder, so it keeps the ChatGPT.app link. Frank chose this option ("a"). macOS-only: the Linux provisioning repos install codex with npm and have no link, so there is nothing to sync.
**Outcome:** applied
**Ref:** `roles/codex/tasks/main.yml`, `roles/codex/vars/main.yml`
**Supersedes:** Q197 — partly: ChatGPT.app stays the source wherever there is no standalone package

## Q329 — shared-mcp/role — deviation

**Question:** How should provisioning install the shared loopback-HTTP MCP servers (google-workspace 8765, jev 8766, jev-chrome 8767) that m6 got by hand on 2026-11-30, and on which hosts?
**Options considered:** symlink the plists from coding-agent `devops/jev-shared-server/launchd/`, as the launchd ledger's convention says / render them from role templates, as `gui-env` and `codex-plugin-retrust` do; hosts m6 + m2 / all three control-plane Macs.
**Chosen:** A new `shared-mcp` role that renders the three plists from templates into `~/Library/LaunchAgents` (real files), reloads a job only when it is not loaded or its content checksum changed, waits for each port, then switches Claude Code's user-scope entries with `claude mcp add --transport http` and the agent-sync Commons `google-workspace` entry, followed by `agent-sync sync`. It is gated by `hostname -s` to mac-mini-m6 and mac-mini-m2. On m6 it replaced the hand-made symlinks with byte-identical files, so no service restarted. The coding-agent copies were deleted, so the templates are the one source.
**Decided-by:** agent
**Justification:** m6's plists hard-code `/Users/frank`, and m2's user is `frankdai`, so one symlinked file cannot serve both. Templates are this repo's existing pattern for per-host LaunchAgents. The reload is gated on content, not on `template`'s changed flag, because `template` reports changed when it replaces an identical symlink (tested), and a restart would drop live sessions. macbook-pro-m3 is excluded: coding-agent AGENTS.md says it sleeps and travels and runs no always-on job or service. The role's `agent-sync sync` also applies whatever else is pending; on m2 that was one duplicate cursor `orca-cli` skill link, which m6 no longer has. macOS-only: the Linux provisioning repos record it as not ported.
**Outcome:** applied
**Ref:** `roles/shared-mcp/`; coding-agent Q1324, `devops/jev-shared-server/PLAN.md`

## Q330 — herdr/codex-pane-env — deviation

**Question:** Codex 0.172 runs commands in a shared daemon (`codex app-server --managed-daemon`) that keeps the variables of the pane that started it, so a Codex worker's `mux whoami` (super-advisor) named another, often closed, pane. Where should the pane's own variables be passed?
**Options considered:** leave it to the user's start command / widen `shell_environment_policy.inherit` in `~/.codex/config.toml` / have the `codex` shell function pass this pane's variables with `-c shell_environment_policy.set.<VAR>=…` (chosen)
**Chosen:** The `codex` function in `roles/herdr/tasks/main.yml` passes `TERM_PROGRAM`, `HERDR_ENV`, `HERDR_PANE_ID`, `HERDR_TAB_ID`, `HERDR_WORKSPACE_ID`, `HERDR_SOCKET_PATH`, `TMUX` and `TMUX_PANE`, each only when set, on both its `codex` and `codex-origin` paths.
**Decided-by:** human (Frank accepted option (c) of the super-advisor grill on 2026-11-30, and asked for a full live pair before release)
**Justification:** `set` merges with the user's own table and does not widen `inherit`, so the model's shell gets no other variable; it is the same mechanism super-advisor's Codex advisor row uses. Tested in zsh and bash with a fake `codex`: the flags appear inside a pane and nothing is added outside one. Live on mac-mini-m2 with `codex -m deepseek-v4.1-flash`: a worker in Herdr and one in tmux each found their own pane and ran a full advisor pair to `stop the advisor`. Skills repo entry: super-advisor Q115.
**Outcome:** applied
**Ref:** `roles/herdr/tasks/main.yml`

## Q331 — herdr/cline-local-backend — deviation

**Question:** Cline's TUI runs every session's commands in one shared hub daemon that keeps the variables of the pane that started it, so a Cline worker's `mux whoami` (super-advisor) named another pane. How should Cline be started in a Herdr or tmux pane?
**Options considered:** leave it as is (Cline unsupported in super-advisor) / `CLINE_SESSION_BACKEND_MODE=local` / a `cline` shell function that adds `--data-dir ~/.cline/data` to a TUI start in a pane (chosen)
**Chosen:** The `herdr` role defines `cline()` next to `codex()`. Inside a Herdr or tmux pane, a start with no arguments or with options only gets `--data-dir "$HOME/.cline/data"`; subcommands (`cline history`, `cline auth` …), prompt runs and starts outside a pane are unchanged.
**Decided-by:** human (Frank accepted Q3 to Q6 of the super-advisor grill on 2026-11-30)
**Justification:** Cline 3.0.76's TUI sets its backend to `auto` itself, so the environment variable is ignored; `--data-dir` turns on its sandbox, which forces a local backend, and at Cline's default folder keeps the login, settings and history. Subcommands reject the flag ("unknown option '--data-dir'"), so the function adds it to TUI starts only. Tested in zsh and bash with a fake `cline`. Live on mac-mini-m2: a Cline worker started through the function ran a full super-advisor pair in Herdr. Skills repo entry: super-advisor Q117.
**Outcome:** applied
**Ref:** `roles/herdr/tasks/main.yml`

## Q332 — paseo/better-paseo-tracks-upstream — deviation

**Question:** The user asked the paseo role to install the `better-paseo` plugin and to update it when it is already running. Q192 keeps paseo-bots install-only, because each `paseo plugin update` trusts new unsandboxed code. Should better-paseo follow Q192?
**Options considered:** install only, like paseo-bots / install when not running, else `paseo plugin update --yes` every play (chosen)
**Chosen:** In the always-on plugin block, the role reads `paseo plugin status better-paseo --json`. If it is not `running` (rc 1 = not configured, or disabled/errored), it runs `paseo plugin add roundreddot/better-paseo`; otherwise `paseo plugin update better-paseo --yes --json`, with `changed` from a diff of `installation.currentRevision`.
**Decided-by:** human (the install-or-update rule), agent (`--yes`, the revision diff, the always-on-only placement)
**Justification:** The user chose to track upstream for this plugin. `update` asks for review without `--yes`, which would hang an unattended play. The revision diff follows the repo's "diff state, don't grep output" rule. Placing it beside paseo-bots keeps it behind `pluginsEnabled` and a running daemon. Q192 still holds for paseo-bots.
**Outcome:** applied — on mac-mini-m2 the plugin was already running, so the role took the update path (`outcome: current`) and the play changed nothing; the install path was not run live, because every reachable always-on host already ran the plugin. Ported to ubuntu-provision and omarchy-provision.
**Ref:** `roles/paseo/tasks/main.yml`
**Supersedes:** —

## Q333 — git-hooks/global-ty-pre-commit — new role

**Question:** Frank asked to "use `uvx ty check` to check all my python projects on all hosts", and in the grill chose git hooks over a report. How should the check reach every repo on every host?
**Options considered:** a global `core.hooksPath` set by provisioning (chosen) / a `.pre-commit-config.yaml` committed to each repo plus `pre-commit install` per clone / a one-off loop writing `.git/hooks/pre-commit`; owner filter on the `origin` URL / every repo (chosen); pinned ty / newest cached ty (chosen).
**Chosen:** A new `git-hooks` role sets `core.hooksPath=~/.config/git/hooks` and installs one script, `hook`, linked under every hook name in githooks(5). As `pre-commit` it runs `uvx ty check --ignore import-not-found --force-exclude` on the staged `.py`/`.pyi` files and blocks on exit 1; `--no-verify` skips it; when uvx or ty cannot run, or ty exits with any other code, it warns and lets the commit through. Under every name it then execs the repo's own `<git-common-dir>/hooks/<name>`, or, for pre-push/post-checkout/post-commit/post-merge in a repo with a `.git/lfs` folder, `git lfs <name>`. Jobs with nobody watching follow the same rule. A repo with its own local `core.hooksPath` keeps it.
**Decided-by:** human (Frank, grill on 2026-12-01: hooks, pre-commit, staged files only, block, ignore missing imports, fail open, every repo, newest ty, global hooksPath via this role, own hosts only); agent (the hand-over to repo hooks and git-lfs, `--force-exclude`, the `GIT_CONFIG_GLOBAL=/dev/null pre-commit install` README change)
**Justification:** One script covers every repo and every future clone, with nothing to install per clone. A global hooksPath silently turns off each repo's own hooks, and the fleet has some: this repo's pre-commit framework hook, rustdesk's pre-push guard, coding-agent's chmod hooks on m2, and git-lfs's hooks in company repos (coding-agent Q1075). git-lfs writes its hooks into core.hooksPath, finds this script there and skips them, so without the hand-over a push would leave LFS objects behind. ty 1.0 renamed `unresolved-import` to `import-not-found`; most of Frank's Python is loose scripts with no environment, and the rule would fail almost every one. `pre-commit install` refuses to run while any core.hooksPath is set ("Cowardly refusing"), so the README runs it with the global config hidden; the hook it writes is still run through the hand-over. Tested in a scratch repo: no .py staged, a good file with a space in its name, a missing import, a bad file (blocked), `--no-verify`, a repo hook that passes and one that blocks, no uvx, a worktree, a pre-push with its stdin, and a fake git-lfs. Baseline on 2026-12-01 (ty 1.0.0, import-not-found ignored): coding-agent 97 errors, llm-wiki 151, dim 178, gravitino 725, misc 402, Spec-Bench 356, .agents 0 (no tracked .py).
**Outcome:** applied on mac-mini-m6; the second run changed nothing.
**Ref:** `roles/git-hooks/`
**Supersedes:** —

## Q334 — git-hooks/own-hosts-gate — deviation

**Question:** Q333 put the `git-hooks` role in `main.yml` with no condition. The nightly `update-packages` sweep on m6 also provisions archs-mac-mini, dev-server-frank-lume and macbook-pro-nickel, and Frank set the scope to his own hosts. How should the role stay off the company hosts?
**Options considered:** a denylist of company hosts / an allowlist of Frank's own hosts (chosen)
**Chosen:** `tasks/main.yml` includes `install.yml` only when `hostname -s` is in `git_hooks_hosts` (`defaults/main.yml`): mac-mini-m6, mac-mini-m2, macbook-pro-m3, mac-studio-m3, mac-mini-2018-omarchy, supermicro, and grokbot-box under both `grokbot-box` and `grok-bot-vm`, because its short hostname was not seen (offline on 2026-12-01).
**Decided-by:** human (Frank, grill Q2: own hosts only); agent (allowlist over denylist, the `hostname -s` gate as in `shared-mcp`)
**Justification:** An allowlist keeps a new company host out by default. The role reached no company host before this gate: it was pushed and run by hand on the six own hosts, and the next sweep runs after this commit. Tested on m6: the gated role changed nothing on a converged host, and an empty `git_hooks_hosts` skipped it. A bare environment (`env -i HOME=$HOME PATH=/usr/bin:/bin`) still blocked a bad commit on m6 and supermicro, so a job started by launchd or cron gets the check.
**Outcome:** applied
**Ref:** `roles/git-hooks/`
**Supersedes:** —

## Q335 — git-hooks/scope-and-fail-open — deviation

**Question:** Three gaps in the first `git-hooks` rollout: the host allowlist named grokbot-box under two guessed hostnames; the hook also checked staged `.pyi` files; and uv's own exit 1 (ty cannot be launched) was read as ty errors, so it blocked the commit instead of failing open.
**Options considered:** keep the guesses / list only the six hosts that were deployed and checked (chosen); keep `.pyi` / staged `.py` only, as the grill said (chosen); block on any exit 1 / block only on exit 1 with ty's own `Found N diagnostic(s)` line (chosen)
**Chosen:** `git_hooks_hosts` lists the six hosts only. grokbot-box stays unreachable and not deployed; add its `hostname -s` when it answers. The pathspec is `'*.py'`. The hook captures ty's output, prints it, and blocks only when ty exits 1 and its output has a `^Found [0-9]+ diagnostics?$` line. Any other non-zero exit prints a warning and lets the commit through.
**Decided-by:** advisor
**Justification:** The grill confirmed six hosts and "staged .py files", nothing more. uv exits 1 when it cannot spawn ty, the same code ty uses for errors, so the exit code alone cannot tell them apart. ty's summary line can. A test matrix of 10 cases, each staging a new file, passes: no .py staged, a good file with a space in its name, a missing import, a bad file (blocks), a .pyi only (passes), offline with an empty uv cache (passes; the `ty --version` probe fails first), a fake uvx that passes the probe and then exits 1 with no verdict (passes), no uvx (passes), a bare `env -i` environment with a bad file (blocks), and a repo hook that blocks (blocks). The previous hook fails the runner case.
**Outcome:** applied
**Ref:** `roles/git-hooks/files/hook`, `roles/git-hooks/defaults/main.yml`
**Supersedes:** the host list of Q334

## Q336 — git-hooks/pin-output-format — deviation

**Question:** Q335 blocks only when ty's output has its `Found N diagnostic(s)` line. A repo whose ty config sets `[terminal] output-format` to `github`, `gitlab` or `junit` prints no such line, so real errors passed. Does forced color break the match too?
**Options considered:** trust the exit code alone (uv's launch failure and ty's errors share exit 1) / parse JSON output (needs a parser the hook does not have) / pin `--output-format concise --color never` on the command line and keep the summary match (chosen)
**Chosen:** The hook runs `uvx ty check --ignore import-not-found --force-exclude --no-progress --output-format concise --color never -- <files>`. Command-line options beat the repo's `pyproject.toml` or `ty.toml` settings. Limit, documented in the script: the verdict rests on ty keeping its summary wording.
**Decided-by:** advisor
**Justification:** Tested in a scratch repo with a bad staged file. The previous hook let the commit through with `output-format` set to github, gitlab or junit in `pyproject.toml`, or github in `ty.toml`; it blocked with full or concise. The new hook blocks in all those cases and with `FORCE_COLOR=1 CLICOLOR_FORCE=1`. ty leaves piped output uncolored under those variables, and even `--color always` prints the summary line without color codes. The 10-case matrix of Q335 still passes, including the uv exit-1 runner failure (fails open).
**Outcome:** applied
**Ref:** `roles/git-hooks/files/hook`
**Supersedes:** —

## Q337 — ego-browser/restart-onto-staged-release — fix

**Question:** the nightly `ego-browser upgrade` can leave the app on the old release with the play green. How does the role notice and recover?
**Options considered:** leave it to the next manual upgrade / warn only / compare the running version with the bundle's and, when they differ and no agent-owned task space is in flight, SIGTERM the app and reopen it, else record a post_tasks failure (chosen)
**Chosen:** after the self-update, `upgrade.yml` reads `CFBundleShortVersionString` from the app's `Info.plist` and compares it with the running version (`--version`, via `active_version_dir`). On a difference it counts the task spaces whose ownership is not `user`; at 0 it runs `pkill -TERM -f 'ego lite.app/Contents/MacOS/ego lite'`, `open -a 'ego lite'`, and waits up to 120 s for `--version` to match. Otherwise, or when the restart does not take, it sets `ego_browser_restart_pending`, which `main.yml`'s post_tasks fail on. An unreadable running version is not treated as "older".
**Decided-by:** user ("Yes, make that change", after the diagnosis)
**Justification:** `ego-browser upgrade --help`: the restart is browser-side and "if tasks are in flight, the update may be blocked by a confirmation dialog before Ego restarts"; the CLI still exits 0 and the old before/after diff reads "unchanged". Ego's own updater also staged 0.6.4.28 on six Macs between 05:39 and 08:16 Pacific on 2026-12-02, after the 02:00 play, and never restarts. On m6 the new tasks restarted 0.6.4.23 onto 0.6.4.28; with one agent-owned space open and a forced mismatch they skipped the restart (PID unchanged) and recorded the pending fact; the full role then converged with nothing changed.
**Outcome:** applied
**Ref:** `roles/ego-browser/tasks/upgrade.yml`, `main.yml` post_tasks; coding-agent `devops/ego-lite/README.md`
**Supersedes:** —

## Q338 — paseo/follow-up-plugin-tracks-upstream — feature

**Question:** the user asked the paseo role to add `paseo plugin add tomgrin10/follow-up`. Install once, like paseo-bots (Q192), or track upstream, like better-paseo (Q332)?
**Options considered:** install only / track upstream with a copy of the better-paseo tasks / track upstream with the better-paseo tasks turned into one loop over both plugins (chosen)
**Chosen:** the four better-paseo tasks become four looped tasks over `{id, source}` pairs for better-paseo and follow-up: read `paseo plugin status <id> --json`; `paseo plugin add <source>` when not running; `paseo plugin update <id> --yes --json` when running; report a change only when `installation.currentRevision` moves. The update block is flattened, because an Ansible block cannot loop.
**Decided-by:** user (picked "Track upstream" when asked)
**Justification:** follow-up was already running on m2 at 2.6.0 (npm kind, installed by hand), and its `plugin status --json` has the same `status` and `installation.currentRevision` fields as better-paseo's. Each play now trusts new follow-up code from upstream, the same trade-off the user accepted for better-paseo. paseo-bots stays install only.
**Outcome:** applied
**Ref:** `roles/paseo/tasks/main.yml`, `roles/paseo/README.md`; ubuntu-provision and omarchy-provision `roles/paseo`
**Supersedes:** —

## Q339 — codex/trust-follow-up-hooks — feature

**Question:** the user asked to trust the paseo follow-up plugin's Codex hooks on every host. follow-up writes four hooks into `~/.codex/hooks.json`, outside any Codex plugin, and Codex left all four `untrusted`, so it skipped them. How does the fleet trust them and keep them trusted?
**Options considered:** a one-time trust in the paseo role / trust by the `# paseo-follow-up-hook` marker / trust by exact command in the codex role's `codex-plugin-retrust.py`, and have its watcher also watch `hooks.json` (chosen)
**Chosen:** the helper takes a hook-set name with no `@` (`paseo-follow-up`), maps it to the exact command in `HOOK_SETS`, and trusts matching hooks that are `untrusted` or `modified`, through the same config.toml upsert. `codex_retrust_hooks` adds the name to the watcher's command and adds `~/.codex/hooks.json` to its `WatchPaths` / `PathChanged`.
**Decided-by:** user (asked for the trust; approved the plan)
**Justification:** Codex keys a hooks.json hook by its position (`hooks.json:stop:5:0`), and follow-up's reconcile drops its hooks and appends them again at the end (`server/agent-hooks.ts`). So a one-time trust goes stale when any tool adds a hook after them, and only a watcher keeps up. An exact command, not the marker alone: a changed command form is not trusted until someone reviews it and updates `HOOK_SETS`, and follow-up's checks step then reports the hooks as not running. This departs from coding-agent Q759's rule that the first review stays manual, for this hook set only. Codex runs whatever `agent-hook.mjs` follow-up ships, and follow-up already updates on every play (Q338). On m2 the helper trusted all four hooks (`hooks/list` shows `trusted`), and a second run printed `ok`.
**Outcome:** applied
**Ref:** `roles/codex/files/codex-plugin-retrust.py`, `roles/codex/vars/main.yml`, `roles/codex/templates/codex-plugin-retrust.{plist,path}.j2`; ubuntu-provision and omarchy-provision `roles/codex`
**Supersedes:** —

## Q340 — codex/retrust-keeps-enabled-drops-stale — fix

**Question:** two follow-ups to Q339. Codex leaves stale `hooks.state` trust entries in config.toml when follow-up's hooks change position. And the helper's upsert expected `trusted_hash` right after the table header, so where should a hook that lands on a table with an `enabled = true` line get its trust?
**Options considered:** leave stale entries (they do no harm) / drop them (chosen, the user asked for it)
**Chosen:** `set_trust` replaces only the `trusted_*` lines of a table, keeps the rest (`enabled`), and drops a table left empty. In hook-set mode, `stale()` finds hooks.json keys that trust one of the set's current hashes at a position the set no longer has, and the helper drops those hashes. The helper parses the new text with `tomllib` before it writes. A `--self-test` pins both, and pre-commit runs it on `roles/codex/` changes.
**Decided-by:** user ("do 1,3,5")
**Justification:** m2's config.toml has 13 hooks.json tables with an `enabled = true` line before `trusted_hash`. The old regex would have appended a second `trusted_hash` to such a table, which is invalid TOML, once follow-up's hooks moved onto one of those positions. On m2, a planted stale trust at `stop:9:0`, carrying follow-up's stop hash, was dropped (`drop stale trust …`, then `ok` on the next run). Only hashes of the set's own current hooks count as stale, so another tool's trust is never removed.
**Outcome:** applied
**Ref:** `roles/codex/files/codex-plugin-retrust.py`, `.pre-commit-config.yaml`
**Supersedes:** —

## Q341 — direnv/whitelist-fleet-envrc — feature

**Question:** direnv ties an allow to an `.envrc`'s content hash, so a `git pull` that edits `~/coding-agent/.envrc` (board names, coding-agent Q1456, Q1503) blocks it until someone runs `direnv allow` or the hindsight role's allow step runs again. How do the fleet repos' `.envrc` files stay allowed?
**Options considered:** a one-time `direnv allow` / a git `post-merge` hook per clone (misses checkout and rebase) / rely on the hindsight role's allow step at the next run / `[whitelist] exact` in `~/.config/direnv/direnv.toml` (chosen)
**Chosen:** the direnv role writes the whole `~/.config/direnv/direnv.toml` with `[whitelist] exact` for `$HOME/coding-agent/.envrc`, `$HOME/personal-agent/.envrc` and `$HOME/.agents/.envrc`, on every host, with no presence check. The hindsight role's allow step stays as it is: it does nothing for these three and still allows the other channel `.envrc` files.
**Decided-by:** user (grilling session, "yes to all, plus ~/.agents/")
**Justification:** only soulmachine can push to the three repos; tenants can open PRs to `dot-agents` but cannot push, so a merged PR is the only way their text reaches `~/.agents/.envrc`. That makes trusting any content an accepted cost. `exact`, not `prefix`, so a nested `.envrc` still needs an allow. A path entry holds no data, and direnv ignores one whose file is absent, so listing `personal-agent` on a host that may not hold it is safe. Verified on mac-mini-m2: with `~/coding-agent/.envrc` edited by one comment line, `direnv exec` said `is blocked` with `direnv.toml` moved aside and loaded the file with it in place; a second role run changed nothing. In `direnv status`, `Found RC allowed 0` means allowed (0 = Allowed, 1 = NotAllowed).
**Outcome:** applied
**Ref:** `roles/direnv/tasks/main.yml`; ubuntu-provision and omarchy-provision `roles/direnv`
**Supersedes:** —

## Q342 — paseo/genui-plugin-tracks-upstream — feature

**Question:** the user asked the paseo role to add `paseo plugin add anh-chu/genui`. Install once, like paseo-bots (Q192), or track upstream, like better-paseo (Q332) and follow-up (Q338)?
**Options considered:** install only / one more item in the tracked-plugin loop (chosen)
**Chosen:** add `{ id: genui, source: anh-chu/genui }` to the Q338 loop, so a missing or stopped genui gets `paseo plugin add anh-chu/genui` and a running one gets `paseo plugin update genui --yes --json` on every play.
**Decided-by:** user (approved the plan that named upstream tracking)
**Justification:** `anh-chu/genui` is a plugins.paseo.sh registry id for the npm package `paseo-plugin-genui` (0.3.3, repo `anh-chu/paseo-plugin-genui`); its `paseo-plugin.json` sets `"id": "genui"`. It writes no agent hooks, so the codex role needs no trust step (unlike Q339). At runtime it adds its UI instructions to each agent's system prompt, auto-approves only its own `render_ui` tool, and sends one repair message per user turn after a failed ```ui block. Each play trusts new genui code from upstream, the same trade-off as Q332 and Q338. On mac-mini-m2 the role installed it (`plugin status genui` = `running`, revision 0.3.3) and a second run left it at 0.3.3 with rc 0.
**Outcome:** applied
**Ref:** `roles/paseo/tasks/main.yml`, `roles/paseo/README.md`; ubuntu-provision and omarchy-provision `roles/paseo`
**Supersedes:** —

## Q343 — cua+apple-container/containerization-shares-apple-container — feature

**Question:** the user asked Cua Spaces' microVM runtime `containerization` to use the existing Apple `container` instead of cua's own pinned copy. cua refuses beside another install, because Apple's services are one per user under a fixed launchd name. How to make them share?
**Options considered:** use cua's `vz` runtime and leave Apple container alone / keep services in launchd's `user/<uid>` domain and run cua's daemon outside the GUI / move the services to `gui/<uid>` and route ssh calls there (chosen by the user)
**Chosen:** the cua role exports `CUA_CONTAINERIZATION_BIN=/opt/homebrew/bin/container` in `~/.zshenv` (the gui-env role copies it into launchd for the app) and links `~/.cua/vmm/containerization/data` to `~/Library/Application Support/com.apple.container`; cua's folder check resolves symlinks. The apple-container role installs `~/.local/bin/container`, a shim that runs Homebrew's binary inside the GUI session (`sudo -E launchctl asuser`) when called from any other session, so the services live in `gui/<uid>`, where the Cua Spaces daemon looks.
**Decided-by:** user (picked the GUI-domain option after the agent recommended `vz`)
**Justification:** `container` picks its domain from `launchctl managername` (apple/container `ServiceManager.getDomainString`, no override): Background (ssh) means `user/<uid>`, Aqua means `gui/<uid>`. Services started over ssh were invisible to the app's daemon (`unregistered`), and a `cua --embedded` run from ssh booted the VM but Local Network privacy blocked it from reaching the guest. cua lists, stops and deletes only containers labelled `ai.cua.managed`, so ours are left alone; never name a Space after one of ours, as cua deletes by name. Costs: every ssh `container` call needs a GUI login session, cua is built against `container` 1.5.0 while Homebrew ships 1.7.1, and the runtime has no network rules or snapshots. On mac-mini-m2 a 2-CPU, 2 GB `linux:24.04-slim` Space booted Ubuntu 24.04.5 on the shared services in under 3 s; exec and a screenshot worked; personal-agent ran on beside it; a second run of the three roles changed nothing. macOS only, so ubuntu-provision and omarchy-provision get no counterpart.
**Outcome:** applied
**Ref:** `roles/cua/tasks/apple-container.yml`, `roles/apple-container/files/container-shim.sh`, `roles/gui-env/tasks/main.yml`
**Supersedes:** —

## Q344 — cua/containerization-label-correction — correction

**Question:** Q343 says cua "lists, stops and deletes only containers labelled `ai.cua.managed`". Is that right?
**Options considered:** —
**Chosen:** No. In `cua-vmm` (`containerization/cli.rs` `ContainerInfo::ours`), listing keeps only containers labelled `cua.vmm.backend=containerization`; `ai.cua.managed` is set but not read there. `inspect`, `stop` and `delete` (`containerization/mod.rs`) look a container up by name and run `container delete --force` with no label check. Fixed the role comment.
**Decided-by:** agent
**Justification:** the safety of sharing Apple container's services rests on names, not labels: a Space named after one of our containers (personal-agent, buildkit) would delete it. Q343's decision stands.
**Outcome:** applied
**Ref:** `roles/cua/tasks/apple-container.yml`
**Supersedes:** Q343 — its label claim only

## Q345 — paseo+codex/retire-follow-up-plugin — feature

**Question:** the user asked to remove the `follow-up` plugin (`tomgrin10/follow-up`) from the paseo role. Stop managing it only, or also uninstall it from the hosts, and what happens to its hooks, its data and the codex role's hook trust for it (Q339, Q340)?
**Options considered:** drop the loop entry only, leaving installed copies unmanaged / drop it and uninstall once with an ssh sweep (chosen) / drop it and add a permanent "remove if present" task to the role
**Chosen:** the paseo role drops follow-up from the tracked-plugin loop (Q338). The codex role drops its whole hook-set path: `HOOK_SETS`, the stale-trust cleanup, `codex_retrust_hooks` and the hooks.json watch in the plist and path unit. The plugin-cache re-trust and `set_trust` stay, and the self-test keeps its `set_trust` cases. A one-time ssh sweep, after the push, on every host where follow-up ran (mac-mini-m2, mac-mini-m6, mac-studio-m3, archs-mac-mini, dev-server-frank-lume, supermicro, mac-mini-2018-omarchy): `paseo plugin remove follow-up`; delete the hook entries marked `# paseo-follow-up-hook` from `~/.claude/settings.json` and `~/.codex/hooks.json`; delete follow-up's `hooks.state` trust entries from `~/.codex/config.toml`, after a backup; delete `~/.paseo/plugin-data/follow-up/`; run the codex role so the watcher stops watching hooks.json. grokbot-box is skipped: it timed out on ssh. The two MacBooks never had follow-up.
**Decided-by:** user (grilling session: "yes" to the one-time sweep, "yes to all" to deleting hooks, data and the hook-trust code and to skipping grokbot-box, "Yes" to the plan)
**Justification:** follow-up has no uninstall code, so `paseo plugin remove` leaves its 80 KB `agent-hook.mjs` and its 8 hook entries behind, and each hook runs the script whenever it exists. A sweep with no lasting role code matches how context-mode was retired (Q314). follow-up was the only hook set, so the hook-trust path would run for nothing; `git` keeps it (613f4f6, 7c2efe4) if another hook set needs it.
**Outcome:** applied in the repos; fleet sweep follows
**Ref:** `roles/paseo/tasks/main.yml`, `roles/paseo/README.md`, `roles/codex/files/codex-plugin-retrust.py`, `roles/codex/vars/main.yml`, `roles/codex/tasks/retrust-watch.yml`, `roles/codex/templates/codex-plugin-retrust.{plist,path}.j2`, `.pre-commit-config.yaml`; ubuntu-provision and omarchy-provision, same files
**Supersedes:** Q338 (its follow-up half), Q339, Q340

## Q346 — paseo+codex/follow-up-sweep-outcome — correction

**Question:** what did the Q345 fleet sweep find and do, and which claims in Q345 were wrong?
**Options considered:** —
**Chosen:** the sweep ran on all seven hosts on 2026-12-07. Each host now shows the plugin gone (`plugin status follow-up` exits 1), no `# paseo-follow-up-hook` marker in `~/.claude/settings.json` or `~/.codex/hooks.json`, no stale follow-up trust entry in `~/.codex/config.toml`, and no hook that lost its trust. The codex role ran with 0 failures, and its watcher lists only the ponytail cache (the launchd job on m2 and m6, the systemd path unit on supermicro). grokbot-box stays skipped. Two corrections to Q345: (1) `paseo plugin remove follow-up` deletes follow-up's hook entries itself; it leaves `plugin-data/follow-up/` and the four `hooks.state` trust entries. (2) A hooks.json hook's hash covers its command, which embeds `$HOME`, so it differs per host (m6's hashes, under `/Users/frank`, matched nothing on m2). Read the hashes on each host before removing. On m2 the first pass read them after the removal and found none, so a second pass dropped m2's four entries, the only ones at follow-up's old positions, by their own hashes.
**Decided-by:** agent
**Justification:** the outcome and corrections must sit in their own entry, because the journal is append-only. Hooks left untrusted on archs-mac-mini, mac-mini-2018-omarchy and supermicro (6 of 19) and mac-studio-m3 (3 of 19) were already untrusted before the sweep, so this work did not cause them and does not change them.
**Outcome:** applied
**Ref:** Q345; macbook-provision 8793145, ubuntu-provision 3e2fbc3, omarchy-provision f3e0991
**Supersedes:** Q345 — its outcome line and its claim that `paseo plugin remove` leaves the hooks behind

## Q347 — shared-mcp+cua/retire-jev-browser-use-mcp — feature

**Question:** how should `jev-browser-use-mcp` (the `jev` headless and `jev-chrome` attached MCP servers) and cua's `jev-use` example leave the fleet, now that agents use ego-browser and agent-browser for browser work?
**Options considered:** a permanent removal task in a role / a one-time ssh sweep, as for context-mode and follow-up (Q345/Q346); this repo only / the whole fleet (the m6/m2 LaunchAgents plus the stdio entries `jev-register-agents` wrote into every agent on the 8 `jev-fleet` hosts)
**Chosen:** the whole fleet, by a one-time sweep. `shared-mcp` keeps google-workspace only (`jev.plist.j2` deleted). `cua` keeps cua-driver and its permission check, reworded for the cua-driver MCP server, and loses the jev-use clone, its `uv sync`, the `cua_jevuse_*` vars and its `uv` dependency, which only that sync used. In coding-agent (Q1538) `jev-register-agents` is deleted and `jev-fleet`/`jev-fleet-host.py` keep only the TypeSafe keys, under their old names. `~/.agents/docs/browser.md` drops jev from the browser order. The sweep ran on 2026-12-08 on all 8 hosts: on m6 and m2 it booted out and deleted both LaunchAgents. On each host it removed every `jev`/`jev-chrome` entry (claude, codex, amp and hermes through their CLIs; cursor, kimi, omp and opencode JSON), reset omp's `browser.enabled`, and removed `TEXT_MODEL_API_KEY`, `TEXT_MODEL_BASE_URL`, `TEXT_MODEL` and `JEV_MCP_BROWSER` from `~/.zshenv` (`~/.bashrc` on supermicro and mac-mini-2018-omarchy). It deleted `~/.local/bin/jev-register-agents` and `~/cua-jev-use` where present and killed every jev process. Afterwards no checked config names jev on any host, and 0 jev processes run. google-workspace still answers on m6 and m2.
**Decided-by:** user (grill, 2026-12-08: "drop it, we use agent-browser and ego-browser for browser-use", "also remove cua's jev-use", "Yes, one-time sweep", "also remove devops/jev/jev-register-agents"); advisor for the browser.md edit and the drift-list removal
**Justification:** a permanent removal task would run every night for a one-time change, which the user rejected for follow-up. The keys go too, because only jev read them. `TYPESAFE_API_KEY` stays for the `typesafe` role's plugins. About 50 orphaned jev servers, some 30+ days old, ignored SIGTERM on mac-studio-m3, dev-server-frank-lume, supermicro and macbook-pro-m3 and needed SIGKILL. lume's `laptop-secrets.sh` sends only non-empty keys, so the nickel laptop keeps its copy of the removed keys. Left on purpose: the GitHub repo and its maintainer cron, the uv cache, the `*.bak-shared-mcp` backups, and archauto/coding-agent's own `jev-register-agents` copy.
**Outcome:** applied
**Ref:** macbook-provision e1adb55, ubuntu-provision fdfff66, omarchy-provision 41346c2, coding-agent 41d8930f (Q1538), dot-agents fb44b87

## Q348 — cua/linux-ports-go-further — scope

**Question:** ubuntu-provision (Q92) and omarchy-provision (Q75) ported the `cua` role with more than this repo's: the Cua Spaces app (`.deb` or AppImage, upgraded by the playbook with the app's own updater off), the `cua` CLI in `~/.local/bin`, and `cua connect setup` writing the cua and cua-driver MCP entries and skills into every agent. Bring those back here?
**Options considered:** port them now / a note only
**Chosen:** a note only. This role keeps cua-driver, its daemon start and the TCC check.
**Decided-by:** user (grill, 2026-12-10)
**Justification:** on macOS the app comes as a cask or `.pkg` with its own TCC and LaunchAgent questions, which deserve their own task.
**Outcome:** applied
**Ref:** ubuntu-provision Q92 (e93a33a), omarchy-provision Q75

## Q349 — cua/spaces-app-and-connect — feature

**Question:** Q348 left the Linux ports' Cua Spaces app, CLI and `cua connect` steps out of this role. Frank then asked for them here too (2026-12-10).
**Options considered:** app from `install.sh --app-only` / from the manifest's `.dmg` or `.pkg`; CLI from install.sh's tarball / the app's bundled `Contents/MacOS/cua`
**Chosen:** On macOS 26 or later (the app's `LSMinimumSystemVersion`), `roles/cua/tasks/spaces.yml` installs the latest `.dmg` named in upstream's `release-artifacts.json` (sha256-checked) with install.sh's own copy-beside-then-swap steps, into `~/Applications` when an app is already there, else `/Applications`; it runs only when `CFBundleShortVersionString` differs. It turns Sparkle off with user defaults (`com.trycua.spaces.macos` `SUEnableAutomaticChecks`, `SUAutomaticallyUpdate` false), since the Info.plist turns both on and the playbook owns upgrades. It links `~/.local/bin/cua` to the bundled CLI and runs `cua connect setup` (plain and `--cua-driver`, `--mcp-command` in `~/.local/bin`, no `--force`) when a version changed, the ledger is missing or it names other commands. Sign-in stays manual; post_tasks warns without failing. cua-driver, its daemon start and the TCC check are unchanged. No LaunchAgent: `cua host setup` writes its own.
**Decided-by:** user (asked 2026-12-10); agent for the details, matching ubuntu-provision Q92 and omarchy-provision Q75
**Justification:** no Homebrew cask exists (only `cuadriver`). The `.dmg` needs no sudo and is what install.sh installs. The bundle carries the CLI with `cua-vz` and `cua-netgw`, so a second CLI from the tarball is not needed. Read from the 0.41.68 `.dmg`'s Info.plist on supermicro; not yet run on a Mac.
**Outcome:** applied. First run on mac-mini-m6 (macOS 27.2.1), 2026-12-10: the app went from 0.41.59 to 0.41.68, Sparkle was turned off, the link already existed, and `cua connect setup` re-ran; the second run changed nothing. One gap fixed in the same session: the app was running, so its old daemon stayed up and the new CLI refused it ("the running cua daemon … is not this app's"), and the `cua` MCP entry failed to connect. A Sparkle updater from before Sparkle was turned off was also waiting to install on quit. The upgrade block now restarts a running app: it stops Sparkle, runs `cua daemon stop`, quits CuaSpacesMac and reopens it. Done by hand on m6 the same way, after which both MCP entries connect; the new task itself runs only at the next upgrade.
**Ref:** (this commit); Q348; ubuntu-provision Q92, omarchy-provision Q75
**Supersedes:** Q348

## Q350 — cua/restart-only-without-running-spaces — deviation

**Question:** Q349's restart after an app upgrade (ab0a65a) runs `cua daemon stop` and quits the app whenever the app is open. The daemon is the parent of every running local Space's VM, and m2 provides Spaces. Keep it unconditional?
**Options considered:** always restart / restart only when no local Space runs
**Chosen:** the restart runs only when `cua spaces ls --json` shows no running local Space; otherwise the role warns with the Space ids and the manual steps, as ubuntu-provision Q93 and omarchy-provision Q76 do.
**Decided-by:** agent (syncing the Linux ports, 2026-12-10)
**Justification:** a restart under a running Space cuts its VM's power. Tested on supermicro (Linux) with a running microVM: the guard skipped the restart and the daemon kept its pid. Not yet run on a Mac.
**Outcome:** assumed
**Ref:** (this commit); Q349; ubuntu-provision Q93 (2437ad6), omarchy-provision Q76 (01cf16f)
**Supersedes:** —

## Q351 — nodejs/repair-globals-without-commands — deviation

**Question:** On 2026-12-19 m6's playbook was killed during the nodejs role's reinstall of npm globals onto the new Node 26.15.1. npm left 23 package folders with no command links, and Paseo had files missing. `npm ls -g` lists such a package and a same-version `npm install -g` skips it, so the next run would not repair them: `paseo`, `opencode`, `copilot` and the rest failed with "not provided by the active node", and the Paseo daemon stayed down. How should the role recover?
**Options considered:** leave it to the next Node upgrade / `npm rebuild -g` (relinks commands but does not restore missing files) / on every run, find globals whose `package.json` `bin` commands are missing from `npm prefix -g`/bin, then `npm uninstall -g` and `npm install -g` them at the same version
**Chosen:** the last. `roles/nodejs/files/npm-globals-without-bins.js` lists them (bare name when `package.json` is unreadable, which installs the latest), and the role uninstalls and installs them again. It runs on every run, after the upgrade reinstall.
**Decided-by:** agent (Frank asked for a permanent fix, 2026-12-19)
**Justification:** npm links commands only after it has unpacked every package, so a missing command is the sign of an interrupted install. The uninstall touches only packages that were already broken. Run on m6: it repaired all 22 left after Paseo was fixed by hand, and a second run changed nothing. The detector reports nothing on healthy Node 26.15.0 and on supermicro. Not covered: a run killed before npm wrote any folder leaves the globals out of the new Node, as before.
**Outcome:** applied
**Ref:** (this commit); ubuntu-provision Q94
**Supersedes:** —

## Q352 — paseo/reload-on-stale-node — deviation

**Question:** The paseo role reloaded the daemon after a Node upgrade only because `@getpaseo/cli` went from absent to present. Since the nodejs role reinstalls it on the new Node first, that diff is empty, and the daemon stays on the old Node until it is pruned or something restarts it. Add a trigger?
**Options considered:** keep the version diff only / also reload when `paseo daemon status --json` reports a `daemonNode` other than the current `node -p process.execPath`
**Chosen:** the second. A stopped daemon reports no `daemonNode` and does not trigger it; launchd's KeepAlive starts it on the current Node.
**Decided-by:** agent (2026-12-19)
**Justification:** the role's README already intends the reload after a Node upgrade; this restores it. Cost: the reload kills the daemon's running agents, once, on the run after each Node upgrade, which the old Node's prune would cause anyway. Probe tested on m6 both ways (current Node: nothing, Node 26.15.0: `stale`); the full role was not run, because it would have restarted m6's daemon.
**Outcome:** assumed
**Ref:** (this commit); ubuntu-provision Q95
**Supersedes:** —

## Q353 — cua/colima-fstrim — deviation

**Question:** cua's colima VM mounts its data disk without discard. The guest's stock `fstrim.timer` runs weekly with `--listed-in /etc/fstab`, which never reaches that disk, so the blocks the warm pool frees stay allocated on the host. On 2026-12-27 that filled mac-mini-m6's disk and aborted the data disk's journal (coding-agent Q1600, Q1601). Should the cua role fix this in the guest?
**Options considered:** leave it as a one-off fix on m6 / add drop-ins in the guest from this role / remount with discard (colima's provisioning remounts at each start, so this does not last)
**Chosen:** the new `tasks/colima-fstrim.yml` writes two drop-ins through the bundled `limactl shell`: `fstrim.timer` every 10 min, and `fstrim.service` with `fstrim --all`. A script in `files/colima-fstrim.sh` writes a file only when its content differs, prints CHANGED when it does, and then reloads the timer. A stopped VM is only reported, never started, because cua starts it on demand.
**Decided-by:** human (asked for it in this role); agent (the mechanism, and skipping a stopped VM)
**Justification:** the drop-ins live on the guest's root disk, so a VM restart keeps them and a recreated VM gets them back on the next run with the VM up. m6 and m2 have the VM; m3 and archs-mac-mini do not, so the role does nothing there. ubuntu-provision and omarchy-provision need no change: cua on Linux runs no colima VM (supermicro has no `~/.cua/runtimes`).
**Outcome:** applied. Tested on m6 with `include_role tasks_from=colima-fstrim`: with the VM stopped, it only reports. With the VM running, the first run changed (it replaced the hand-written drop-ins), the second did not, and `--check` writes nothing and reports nothing. ansible-lint passes. The full role was not run, because it would also update cua-driver and the app. m2 gets the drop-ins on its next nightly run, if its VM is up then.
**Ref:** (this commit); coding-agent Q1600, Q1601
**Supersedes:** —
