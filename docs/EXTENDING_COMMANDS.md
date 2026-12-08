# Extending APM Commands

This guide provides a practical pattern for adding a new command.

## 1. Choose command shape

Decide whether your command is:

- Top-level (example: `apm mycommand`)
- Sub-command style (example: `apm package add-dependency`)

Sub-commands are registered as `group/subcommand` names and matched in `APM` by combining adjacent CLI args.

## 2. Add the command class

Create a class in the appropriate family:

- `client/src/com/apm/client/commands/general`
- `client/src/com/apm/client/commands/project`
- `client/src/com/apm/client/commands/packages`
- `client/src/com/apm/client/commands/airsdk`

Implementation checklist:

- Implement `Command`
- Add `NAME` constant
- Implement metadata and usage text
- Parse options in `setParameters()` or helper methods
- Dispatch `CommandEvent.COMPLETE` with `APM.CODE_OK` or `APM.CODE_ERROR`

Use `InitCommand` and `InstallCommand` as references for small and larger workflows.

## 3. Register in command map

Update `APM` constructor in `client/src/com/apm/client/APM.as`.

Add import and registration:

- `addCommand( MyCommand.NAME, MyCommand );`
- For subcommands: `addCommand( "group/subcommand", MyGroupSubCommand );`

Registration order controls default help listing order.

## 4. Build process pipelines when logic grows

If a command needs multiple operations (read, validate, fetch, write), use `ProcessQueue`.

Recommended pattern:

1. Build queue in `execute()`
2. Add reusable process classes under a nearby `processes` folder
3. Use queue success/failure callbacks to finish command cleanly

This keeps command classes readable and improves reuse across commands.

## 5. Respect runtime guarantees

Set these correctly:

- `requiresProject = true` if command depends on `project.apm`
- `requiresNetwork = true` if command hits network APIs

`APM` enforces these constraints before command execution.

## 6. Keep help and UX quality high

Good command quality rules:

- Usage string includes examples and options
- Errors include actionable next step
- Normal output is concise
- Debug detail is available with `-l debug`

## 7. Manual verification checklist

From repo root:

1. Build: `ant`
2. Run local output: `client/out/apm help`
3. Check command usage: `client/out/apm help <command>`
4. Exercise success path
5. Exercise at least one failure path
6. Verify output and exit code are correct

## Package template lifecycle scripts

`apm init create <package>` resolves a package from the configured repository,
downloads its `.airpackage`, and extracts its contents into the current working
directory. A template can include optional lifecycle commands in `package.json`:

```json
{
    "type": "bin",
    "scripts": {
        "init": "./bin/setup.sh",
        "compile": "./bin/compile.sh"
    }
}
```

The commands run in order (`init`, then `compile`) from the extracted template
directory. They are skipped unless the user passes `--allow-scripts`; package
authors must treat these commands as executable code that will run with the
user's permissions. Without that flag, APM prints a notice and still extracts
the template and creates `project.apm`.

The `bin` package type is intended for bootstrap templates and requires both
`src/` and `bin/` to contain ActionScript files. APM includes both directories
in the airpackage. The `init` and `compile` script values are optional shell
command strings; package creators can enter them during `apm create` or edit
the `scripts` object in `package.json` afterward.

Local schema fixtures are under `tests/bin_template_*`. They can be validated
and packaged with `client/out/apm build tests/bin_template_no_scripts` (and the
other fixture directory names). `init create` itself currently resolves
repository packages, so end-to-end template execution tests require a published
or otherwise available repository package.

## Example skeleton

```actionscript
package com.apm.client.commands.general
{
    import com.apm.client.APM;
    import com.apm.client.commands.Command;
    import com.apm.client.events.CommandEvent;

    import flash.events.EventDispatcher;

    public class MyCommand extends EventDispatcher implements Command
    {
        public static const NAME:String = "mycommand";

        private var _parameters:Array;

        public function setParameters( parameters:Array ):void
        {
            _parameters = parameters;
        }

        public function get name():String { return NAME; }
        public function get category():String { return ""; }
        public function get requiresNetwork():Boolean { return false; }
        public function get requiresProject():Boolean { return false; }
        public function get description():String { return "describe what the command does"; }
        public function get usage():String { return "apm mycommand"; }

        public function execute():void
        {
            dispatchEvent( new CommandEvent( CommandEvent.COMPLETE, APM.CODE_OK ) );
        }
    }
}
```

## Template Packages (`type: "template"`) & GitHub Templates

Application starter templates are initialised via `apm init create`:

```bash
apm init create <package> [version] [--include-prerelease]
apm init create <path/local.airpackage>
apm init create github:<owner>/<repo>[#<ref>]
apm init create https://github.com/<owner>/<repo>[/tree/<ref>]
```

Repository / local `.airpackage` authoring contract:
- Must declare `"type": "template"` in `package.json`.
- Must include `README.md` and at least one `.as` file under `src/`.
- Any additional directories (`assets/`, `config/`, etc.) and files included in the package directory are bundled by `apm build` and copied into the target working directory on `apm init create`.
- Package metadata files (`package.json`, `CHANGELOG.md`, `LICENSE.md`) are excluded from the initialised application directory (`README.md` is kept).
- After template files are copied, `apm init create` runs the standard interactive `apm init` prompts and installs any `dependencies` listed in the template's `package.json`.

GitHub repository template contract:
- Downloads the repository zipball via GitHub API (using `githubToken` if configured, supporting private repositories), unwraps the top-level `<repo>-<sha>/` folder, and strips `.git/`, `apm_packages/`, and `project-lock.apm`.
- If the repository includes a `project.apm`, `apm init create` prompts for Application Identifier, Name, and Version (preserving the template's `platforms`, `dependencies`, `configuration`, `deployOptions`, `buildTypes`, and `repositories`) and installs the declared dependencies.
- If the repository has no `project.apm` but contains an APM `package.json` with `"type": "template"`, `apm init create` treats it identically to an `.airpackage` template (installs its `dependencies`, prompts for any custom `parameters`, and strips `package.json`/`CHANGELOG.md`/`LICENSE.md`/`*.airpackage`), so a single repo can serve as both a published `.airpackage` and a direct `github:` template.
- If neither is present, standard `apm init` runs.
- In all pathways, the template itself is never added to `project.apm` or `apm_packages/`.

Template placeholders (`{{...}}`):
- Supported in text file contents, filenames, and directory names (binary files containing null bytes are skipped automatically).
- Built-in variables populated from the init prompts: `{{applicationId}}`, `{{applicationName}}`, `{{applicationFilename}}`, `{{version}}`, and `{{packagePath}}` (e.g. `com/my/app` — expands into nested directories when used in a directory name).
- Custom placeholders: `.airpackage` templates can declare entries in `package.json`'s `parameters` array (`name`, `defaultValue`, `description`); users are prompted for each parameter and values are substituted for `{{<name>}}`.
- Unknown `{{...}}` tokens and GitHub Actions `${{ ... }}` expressions are left untouched.
