# Repository Guidelines

## CI and Local Lint Guardrails

Before committing changes to shell scripts (`scripts/*.sh`) or GitHub Actions workflows (`.github/workflows/*.yml`), run the following checks locally (these match `.github/workflows/lint.yml`):

```sh
# 1. POSIX shell syntax check
for script in scripts/*.sh; do
  sh -n "$script"
done

# 2. ShellCheck (strict warning threshold, POSIX sh dialect)
shellcheck -s sh -S warning scripts/*.sh

# 3. GitHub Actions workflow linter (runs ShellCheck on inline run: blocks too)
actionlint -shellcheck shellcheck
```

## Shell Script Conventions

- Keep scripts in `scripts/` compatible with POSIX `#!/bin/sh` and `set -eu`.
- Quote variable expansions and use POSIX flags (for example, `head -n 40` instead of `head -40`).
- Avoid fragile `find | head -1` pipelines without verifying match counts and file existence.
