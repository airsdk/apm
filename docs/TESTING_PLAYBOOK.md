# Testing Playbook

This repository currently uses fixture-heavy manual/integration testing. This guide standardizes a repeatable validation flow for contributors.

## Test assets in this repo

- Integration fixtures and sample apps: `tests/`
- Older fixtures and historical cases: `tests-old/`
- Standalone test packages (`.airpackage`) near `tests/` root

## Build prerequisite

1. Ensure `build.config` exists and points `air.sdk` to an AIR SDK installation.
2. Build from repository root:

```bash
ant
```

Expected output artifacts:

- `client/out/apm`
- `client/out/apm.bat`
- `client/out/apm.swf`
- `client/out/apm.xml`

## Running the local build

Use either:

- Direct binary: `client/out/apm <args>`
- Or set `AIR_TOOLS` to `client/out` and call `apm <args>`

## Regression checklist for command changes

Run these before submitting command-related changes:

1. `client/out/apm help`
2. `client/out/apm -v`
3. `client/out/apm init` inside a temporary fixture directory
4. Target command basic success path
5. Target command invalid argument path
6. Target command missing-project path (if project-required)
7. `client/out/apm -l debug <command>` and inspect log clarity

## init create smoke tests

These validate the `apm init create` workflow end-to-end. Run them against a temporary
working directory to avoid polluting existing fixtures.

### Setup

```bash
TMPDIR=$(mktemp -d)
```

### 1. Help and usage

```bash
client/out/apm help init create
# Expected: shows repository package, version, local .airpackage, and --include-prerelease
```

### 2. Missing package argument (error path)

```bash
cd "$TMPDIR" && client/out/apm init create
# Expected: usage output, exit code 1
```

### 3. Unknown option (error path)

```bash
cd "$TMPDIR" && client/out/apm init create --unknown
# Expected: "Unknown option: --unknown" error, exit code 1
```

### 4. Build and initialise from local template `.airpackage`

```bash
client/out/apm build tests/template_helloworld
# Produces com.example.helloworld_1.0.0.airpackage in the current directory

cd "$TMPDIR" && printf "com.my.demo\nMy Demo\n1.0.0\n" | /path/to/client/out/apm init create /path/to/com.example.helloworld_1.0.0.airpackage
# Expected:
#   - template files copied: src/Main.as, assets/common/hello.txt, config/sample.cfg, README.md
#   - excluded package metadata NOT copied: package.json, CHANGELOG.md, LICENSE.md
#   - standard apm init prompts run and create project.apm
#   - template package is NOT listed in project.apm or stored in apm_packages/
#   - any dependencies listed in the template's package.json are installed
#   - exit code 0
```

### 5. Non-template package rejection (error path)

```bash
cd "$TMPDIR" && /path/to/client/out/apm init create /path/to/tests/com.distriqt.IDFA_5.0.31.airpackage
# Expected: error stating package type is 'ane', expected 'template'; exit code 1
```

### 6. Template conflict protection (error path)

```bash
# Re-running in a directory where src/Main.as already exists:
cd "$TMPDIR" && /path/to/client/out/apm init create /path/to/com.example.helloworld_1.0.0.airpackage
# Expected: "Template would overwrite an existing path" error, exit code 1
```

### 7. Raw GitHub repository template

```bash
cd "$TMPDIR" && printf "com.my.ghapp\nMy GH App\n1.0.0\n" | /path/to/client/out/apm init create github:<owner>/<repo>
# Also accepts github:<owner>/<repo>#<ref> or https://github.com/<owner>/<repo>[/tree/<ref>]
# Expected:
#   - downloads zipball from GitHub (using githubToken if set)
#   - unwraps top-level <repo>-<sha>/ folder and copies files into $TMPDIR
#   - if repo has project.apm: prompts for id/name/version while keeping platforms/dependencies/config, then installs dependencies
#   - if repo has no project.apm: runs standard apm init
#   - exit code 0
```

### 8. Repository template package

Replace `<package>` with a real `template`-type package identifier published to the repository.

```bash
cd "$TMPDIR" && client/out/apm init create <package>
# Expected:
#   - resolves and downloads to user cache (no apm_packages/<package> created)
#   - extracts template files to $TMPDIR
#   - runs standard apm init prompts and installs declared dependencies
#   - exit code 0
```

### 9. Regression: existing init command unaffected

```bash
cd "$TMPDIR" && client/out/apm init
# Expected: interactive project creation prompt, no change from previous behaviour
```

### Fixture package (local reference)

- `tests/template_helloworld/` — buildable `template`-type package with `src/`, `assets/`, `config/`, and `README.md`

## Fixture strategy

When adding behavior:

- Reuse an existing fixture in `tests/` where possible
- Add a minimal new fixture only when current cases do not cover the scenario
- Keep fixture names scenario-based (for example issue number or feature)

## Suggested extension for automated checks

If you want to introduce automation incrementally, start with a lightweight script that:

1. builds via ant
2. runs a fixed set of smoke commands against `tests/inittest` and `tests/apm-test-application`
3. fails on non-zero exit code

This can later be moved into CI once stable.

## Debugging tips

- Use `-l debug` to enable richer logs.
- Validate environment assumptions (`JAVA_HOME`, network, platform shell env).
- Confirm command flags in help output after adding or changing options.
- For process chains, inspect queue ordering and failure callbacks.
