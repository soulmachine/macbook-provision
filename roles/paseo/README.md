# paseo role

`paseo` branches on `mac_is_always_on` instead of skipping. A MacBook gets the `paseo` cask
(Paseo.app, which bundles its own daemon). An always-on Mac, or a non-macOS host, gets upstream's
server install, `npm install -g @getpaseo/cli`, and has the cask **removed**, because nobody sits at
those boxes to use a desktop app. The npm install is diffed with `npm ls -g`, the same gate as
`obsidian` and `playwright-cli`. A hand-written `"npm:@getpaseo/cli" = "0.8.0"` pin in mise's global
config had been shadowing both installs on five hosts, and the role removes it everywhere.

Its `tags: [agent-multiplexer]` reaches `host-facts` with no `tags: always`, because a role's tags are
inherited by its meta dependencies.

## The daemon on always-on Macs

The role owns the `sh.paseo.daemon` LaunchAgent (DECISIONS Q176), so every such host runs the daemon.
It installs `templates/sh.paseo.daemon.plist.j2`, which runs `zsh -lc "exec paseo daemon run"`, and loads the
agent whenever launchd does not have it, including one someone unloaded on purpose. It also turns on
the relay (`daemon.relay.enabled`, off by default). The daemon listens on 127.0.0.1 only, so the relay
is the only way a paired device reaches it. The exception is `paseo_open_port_hosts` (mac-mini-m6,
mac-mini-m2): there the role sets `daemon.listen 0.0.0.0:6767` and `daemon.hostnames`, with no
password, so `ask-always-on-agent` reaches them over the LAN and tailnet (coding-agent Q1140, Q1142). `paseo daemon config set` only saves the file, so a change
goes through the same reload. Pairing (`paseo daemon pair`) stays manual, because the pairing link is
a per-host secret.

Seven things are easy to get wrong:

- **macOS privacy grants follow the program launchd starts.** On a host in `vars/main.yml`'s
  `paseo_node_launch_hosts` (mac-mini-m6), launchd starts mise's `lts` node, which loads
  `zsh -lc env` and starts `paseo daemon run` by name. There, with SIP on, node under a zsh job is
  denied Full Disk Access even with zsh and node granted, so paseo's agents could not read
  iMessages. Every other host renders byte-identical to the zsh line, so it is not reloaded. Grant
  that node through the `imsg-permissions` skill.

- **0.10 removed `--foreground`.** The old hand-written agents survived only because the 0.8.0 pin won
  on PATH. Once the pin was gone they exited 1 in a loop every ThrottleInterval. The role's plist
  replaces that line.
- **`paseo` is launched by name, through a login shell, on purpose.** The nodejs role's
  `mise upgrade node` deletes the old Node version, and the npm global with it. The daemon's workers
  run on the full path of the Node they started on, so even a running daemon breaks. The nodejs role
  reinstalls `@getpaseo/cli` on the new Node first, so the version diff sees no change. The paseo role
  therefore also reloads when `paseo daemon status` reports a `daemonNode` other than the current
  `node`. A mise pin would not help: a Node upgrade breaks it the same way.
- **A Node upgrade cut short leaves Paseo broken on the new Node.** On m6 on 2026-12-19 the playbook
  was killed during the nodejs role's reinstall. npm left `@getpaseo/cli` with files missing and no
  `paseo` command, and the daemon then failed with `ERR_MODULE_NOT_FOUND`. The nodejs role now checks
  on every run for npm globals without their commands, and reinstalls them.
- **Every change leaves the daemon stopped or on deleted code.** The cask's uninstall stanza runs
  `paseo daemon stop --force`, an npm install replaces its files, and the pin removal prunes the tree
  it was launched from. `mise unuse` only edits the config, so `mise prune` follows it. So any change,
  or a new plist, reloads the agent.
- **Reload means bootout plus bootstrap, with a wait between them.** `kickstart -k` would restart the
  cached old command line. `bootout` returns before the daemon finishes its roughly 6 s graceful
  shutdown, and a `bootstrap` in that window fails with rc 5 and leaves the agent unloaded (measured
  2026-10-04). The task polls `launchctl print` until the service is gone.
- **A loaded agent is not a running daemon.** archs-mac-mini's daemon failed on every start for about
  a week (a stale, empty `~/.paseo/paseo.pid`) while `launchctl print` still found the agent. So after
  loading, the role asks `paseo daemon status --json` for up to 60 s. If the daemon is not `running`,
  it sets the host fact `paseo_daemon_down`, and a `main.yml` post_task fails the play on it, so the
  sweep's `failed=0` check sees it while the roles after paseo still run. On this ansible-core,
  `until` with `failed_when: false` does not fail the task when the retries run out (verified
  2026-10-04). The post_task is tagged `agent-multiplexer`, because untagged post_tasks are skipped in
  a tag-limited run.

## The paseo-bots plugin on always-on Macs

The role installs `npm:@oliexe/paseo-bots` (DECISIONS Q192). Paseo ships with its global
`pluginsEnabled` switch off, and an installed plugin stays `disabled` until it is on, so the role turns
it on first. That was the user's choice, made after reading Paseo's warning that plugins are
unsandboxed code. It applies the switch with `paseo reload`, not the launchd bounce, because a bounce
kills the daemon's running agents. Both steps wait for the daemon to be running. The role installs the
plugin only when `paseo plugin ls` lacks it and never runs `paseo plugin update`, because each update
trusts new code. Run that by hand.

## The better-paseo and genui plugins on always-on Macs

The role also manages `better-paseo` (DECISIONS Q332) and `genui` (Q342), in the same block, after
paseo-bots, with one loop over both. `follow-up` (Q338) was retired in Q345. It reads `paseo plugin status <id> --json`. If a plugin is not
`running` (absent, disabled or errored), it runs `paseo plugin add` with its source
(`roundreddot/better-paseo`, `anh-chu/genui`). If it is running, it runs
`paseo plugin update <id> --yes`, and reports a change only when `installation.currentRevision`
differs after the update. Unlike paseo-bots, both track upstream, by the user's choice. So each
play trusts whatever new code upstream has pushed.

`~/Library/LaunchAgents` is 700 on some hosts and 755 on others. The task that ensures the directory
exists uses `mode: u+rwx`, so it changes neither.
