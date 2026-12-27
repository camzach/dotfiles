---
name: ci-retry
description: Watch a GitHub Actions PR run, retry failed jobs on a schedule (e.g. overnight or in the background), and stop on real errors vs flakes.
---

# CI Retry Skill

Use this skill whenever you need to:
- Monitor a running GitHub Actions pipeline for a PR.
- Repeatedly retry failed jobs on a schedule (e.g. "retry flakes every 4 hours overnight" or "retry up to 5 times").
- Distinguish between flakes/infra errors (safe to retry) and real regressions in the PR's own code (must stop and report).

## Supporting script

This skill comes with `scripts/ci-retry.sh`, an executable helper that handles polling, retrying GitHub 502s, stale branch detection, macOS notifications, and the sleep loop.

Location: `~/.config/opencode/skills/ci-retry/scripts/ci-retry.sh` (global, works in any repo).

### Usage

```bash
# Long sleep (e.g. overnight every 4 hours, up to 3 retries):
nohup caffeinate -i ~/.config/opencode/skills/ci-retry/scripts/ci-retry.sh \
  --run <RUN_ID> \
  --interval 14400 \
  --max 3 \
  --own "pattern-for-my-files" \
  > /dev/null 2>&1 &

# Rapid retry (e.g. watch in subagent, retry flakes immediately up to 10 times):
~/.config/opencode/skills/ci-retry/scripts/ci-retry.sh \
  --run <RUN_ID> \
  --interval 0 \
  --max 10 \
  --own "my-changed-file\.ts|src/pages/my-page"
```

### Options

| Flag | Meaning | Default |
|---|---|---|
| `--run <ID>` | GitHub Actions workflow run ID (**required**) | |
| `--repo <O/R>` | `owner/repo` | detected from git |
| `--interval <SECS>` | Sleep between re-runs in seconds | `14400` (4h) |
| `--max <N>` | Maximum number of re-runs | `5` |
| `--own <REGEX>` | Stop immediately without retrying if failed logs match this regex | `""` |
| `--log <FILE>` | Path to write progress log | `/tmp/ci-retry-<RUN_ID>.log` |
| `--no-notify` | Disable macOS notification on exit | notification on |

### Exit codes

| Code | Meaning |
|---|---|
| `0` | Run completed with conclusion `success` |
| `2` | A failure matched `--own` (likely caused by the PR); not retried |
| `3` | Max retries reached and the run is still failing |
| `4` | Run is stale: branch head moved (new push) or run cancelled |
| `5` | Setup/CLI error (e.g. `gh` not found or run not readable) |
| `6` | Timed out waiting for an attempt to complete (>3h) |

---

## Agent Workflow

When the user asks you to monitor or retry a pipeline:

1. **Find the run ID**:
   ```bash
   gh run list --branch <branch-name> --limit 1 --json databaseId,headSha,status,conclusion
   ```
2. **Build the `--own` pattern from the PR diff**:
   ```bash
   # Files changed by this PR (escape dots and join with |):
   git diff origin/main...HEAD --name-only
   ```
   Combine changed test specs, source files, and linters into a regex.
3. **Choose the execution mode**:
   - **Interactive / subagent mode** (user is waiting): Spawn a `general` subagent using the script with `--interval 0` or a short interval, or run the subagent loop directly.
   - **Overnight / detached mode** (user is leaving): Run `caffeinate -i ~/.config/opencode/skills/ci-retry/scripts/ci-retry.sh` in the background with `nohup` and report the log path and PID.
4. **Log file**: Always tell the user where the log is written (`/tmp/ci-retry-<RUN_ID>.log`) and how to check on it (`tail -f <log>`).
