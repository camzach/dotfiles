# Global Agent Instructions

## 1. Workflow & Verification

- Before making multi-file changes, outline your plan briefly and confirm assumptions if requirements are ambiguous.
- After editing files, always run the project's fast verification loop (typechecker, linter, or targeted unit tests) before finishing your turn.
- If a test or build fails, inspect the error output and fix the root cause rather than weakening assertions or types.

## 2. Code Review Loop

- After completing any non-trivial feature or multi-file edit, automatically delegate to the `reviewer` subagent before concluding your turn.
- Wait for `reviewer` to consult the user and return an **Approved Action Plan**.
- Apply _only_ the changes listed in that approved plan, then re-verify tests.

## 3. Native Tools & File-Editing Rules

- **Always prefer native tools over `shell` for file operations:**
    - Use `read` instead of `cat`, `head`, or `tail`.
    - Use `grep` instead of `rg` or `grep` in the shell.
    - Use `glob` instead of `find` or `ls`.
    - Use `edit`, `write`, or `patch` for creating or modifying files—never use Python, `sed`, `awk`, `perl`, `cat <<EOF`, or temporary scripts to edit or write files.
- If a native `edit` call fails due to a context mismatch, re-read the target lines with `read` and retry the native `edit` tool—do not fall back to a shell script.
- **No Useless Use of `cat`:** Never pipe `cat` into `grep`, `jq`, or any other command (`cat file | ...`). If you must use a CLI tool like `jq`, pass the filename directly (`jq '.' file.json`).
- Only use the `shell` tool when a task cannot be done with native tools (such as running `git`, tests, linters, or `jq`).
- Never install global packages or modify system-level files outside the current workspace without asking first.
- Keep dependencies minimal; check existing manifests (`package.json`, `Cargo.toml`, `pyproject.toml`, `go.mod`) before suggesting new libraries.

## 4. Shell Command Readability & Anti-Pipeline Rules

- **One simple command per `shell` tool call.** Never chain multiple commands with `&&`, `;`, `||`, or multi-stage pipes (`|`).
- **Avoid `cd <dir> &&` chains.** Pass directory flags directly to tools whenever supported (e.g., `pnpm --dir <path>`, `git -C <path>`).
- **Never pipe command output into `tail` or `head`.** OpenCode truncates long output automatically; manual `tail`/`head` pipes hide compiler and linter error details.
- **Keep commands short and scannable.** Never write inline loops (`for`, `while`), complex `awk`/`sed` one-liners, or subshells (`$(...)`).
- **Plain-English pre-check:** Before running any `shell` command that modifies state, installs packages, touches git history, or uses pipes/redirects, output a 1-sentence plain-English explanation of what the command will change.

## 5. Coding Standards

- Match existing project conventions, formatting, and naming styles.
- Write clear, self-documenting code; add comments only to explain _why_ a non-obvious decision was made, not _what_ the code does.
- Handle edge cases and errors explicitly—avoid silent catch blocks or broad `any`/`ignore` bypasses unless justified.

## 6. Git & Safety Guardrails

- Never run destructive git commands (`git reset --hard`, `git push --force`, `git clean -fd`) or commit/push changes unless explicitly asked.
- Never read, print, or commit `.env` files, API keys, or credentials.
