## Raygun CLI

[![GitHub Release](https://img.shields.io/github/v/release/MindscapeHQ/raygun-cli)](https://github.com/MindscapeHQ/raygun-cli/releases)
[![Pub Version](https://img.shields.io/pub/v/raygun_cli)](https://pub.dev/packages/raygun_cli)

Command-line tool for [raygun.com](https://raygun.com).

### Install

You can install this tool in different ways.

**Install binary**

Pre-compiled binaries for Linux, MacOS and Windows are avaible for download
in the [releases section](https://github.com/MindscapeHQ/raygun-cli/releases).

_Installing through system package managers will be available in the future!_

**Install from pub.dev**

To install from [pub.dev](https://pub.dev), Dart SDK setup is necessary.

You can get the Dart SDK here: https://dart.dev/get-dart or as part of your Flutter SDK installation.

Note: `$HOME/.pub-cache/bin` must be in your path.

```
dart pub global activate raygun_cli 
```

**Install from sources**

Compile and install this tool with the following command:

```
dart pub get --enforce-lockfile
dart pub global activate -s path .
```

The committed `pubspec.lock` is part of the source build contract. It pins the
exact dependency graph and package content hashes used by CI and release builds,
so keep it committed and use `dart pub get --enforce-lockfile` when building
from a checkout.

#### Reproducible builds and dependency updates

This repository is a CLI application that produces release binaries, so
`pubspec.lock` is intentionally tracked. Dependency updates should be isolated
to dependency-specific PRs, usually from Dependabot, and the matching
`pubspec.lock` changes should be reviewed alongside any `pubspec.yaml` changes.

CI and release builds install dependencies with:

```
dart pub get --enforce-lockfile
```

This fails the build if the lockfile is missing, out of sync with
`pubspec.yaml`, or if resolved package content does not match the hashes in the
lockfile.

Release archives include the platform binary, `pubspec.lock`, a build manifest,
and `SHA256SUMS`. To rebuild a released binary from source, check out the
release tag and run:

```
dart pub get --enforce-lockfile
dart compile exe bin/raygun_cli.dart -o raygun-cli
```

When installing `raygun_cli` as a dependency or global package from pub.dev,
Dart resolves dependencies in the consuming environment. The lockfile policy
above applies to this repository's development, CI, and release artifacts.

### Usage

Call to `raygun-cli` with a command and arguments.

```
raygun-cli <command> <arguments>
```

Or use directly from sources:

```
dart bin/raygun_cli.dart <command> <arguments>
```

#### Built-in help

Using the `--help` argument will usually output a list of command-specifc arguments and their meanings.

Example:

```
raygun-cli deployments --help
```

#### Exit codes (next major release)

The unreleased exit-code contract applies to every command:

| Code | Meaning | Examples |
| --- | --- | --- |
| `0` | Success or informational output | Completed upload, help, version |
| `1` | Operation failure or unexpected error | Rejected dSYM archive, network failure, partial bulk upload, malformed server response |
| `2` | Invalid input or configuration | Missing credentials, unknown option, missing or unreadable file, invalid bulk sourcemap ZIP or URL-map JSON |

A missing token or a bearer token containing a newline returns `2`. If Raygun
rejects the supplied token, the CLI returns `1`.

Keep tokens out of application IDs, symbol IDs and API keys. These values go
in request URLs. The CLI rejects identifiers containing a token from the command
line, environment or config file, even if another token takes precedence.
The CLI omits unknown option names from errors because a missing `=` can make
a token part of the name.

The CLI rejects HTTP redirects with exit code `1` instead of forwarding
credentials or treating a different endpoint's response as confirmation.
It also returns `1` if a response confirms a different application ID,
deployment version, Flutter symbols file or version, or sourcemap file or URI.
Check Raygun before retrying because the server might have processed the write.

File uploads time out after 15 minutes without progress. Each chunk the HTTP
client reads from the upload restarts that timer, so a large upload can take
longer than 15 minutes. Other requests allow 60 seconds of inactivity before
response headers arrive. All responses allow 60 seconds between chunks.

On timeout, the CLI exits with `1` without retrying. For embedded Dart callers,
the CLI signals cancellation of the individual request and leaves the shared
client open. Custom HTTP clients must support `http.Abortable` to stop the transfer.
Check Raygun before repeating a write because the server may have applied it.

Use `raygun-cli --version` on its own to print the CLI version. Only
`deployments`, `symbols upload` and `proguard` accept an application version.
Application IDs, symbol IDs and API keys must each fit in one URL path segment.
Use readable files or symlinks to readable files for uploads and configuration.
The CLI rejects named pipes with exit code `2` without waiting for a writer.

The CLI validates `sourcemap bulk-upload` archives locally. Invalid input causes
the CLI to exit with `2` before sending a request. Raygun validates the contents
of dSYM archives, so `dsym` exits with `1` if Raygun rejects a readable ZIP,
even on HTTP 200.

If a value looks like an option, use `=` to pass it explicitly. For example,
`--comment=--help` sets a deployment comment. `--comment --help` reports a
missing value rather than treating the next option as the comment.

This is a breaking change from 2.x, where sourcemap and symbols operation failures
return `2`, and some validation failures in other commands return `1`. Scripts
that distinguish `1` from `2` must adopt the new meanings when upgrading to the
next major version. Scripts that treat any nonzero code as failure need no change.

For Dart integrations, `execute()` now returns `Future<bool>` instead of exiting
the process. Invalid input and missing configuration throw `UsageException`;
operation failures return `false` or propagate an unexpected exception. The CLI
entry point alone maps these outcomes to process exit codes.

#### Configuration parameters

All commands require a [personal access token](https://app.raygun.com/user/tokens).
Use the application ID for all commands. [Deployment tracking](#deployment-tracking)
also supports the application API key as an alternative to the ID.

The CLI resolves each parameter in this order:

1. **CLI argument** — e.g. `--app-id=<id>`
2. **Environment variable** — e.g. `RAYGUN_APP_ID=<id>`
3. **`.env` config file** — see [Config file](#config-file) below

| Parameter | Argument  | Environment Variable / `.env` key |
|-----------|-----------|-----------------------------------|
| App ID    | `app-id`  | `RAYGUN_APP_ID`                   |
| Token     | `token`   | `RAYGUN_TOKEN`                    |
| API key   | `api-key` | `RAYGUN_API_KEY`                  |

##### Config file

`raygun-cli` looks for a `.env` in the current working directory, then searches
parent directories up to your home directory. It uses `$HOME` or, if that's
unset or blank, `%USERPROFILE%`. If both are unset or blank, the CLI checks
only the current directory. Use `--config-file=<path>` to select a file
directly. The CLI follows symlinks in that path before resolving `..` on Unix.

> ⚠️ A `.env` typically contains secrets — make sure to add it to your
> `.gitignore` to avoid committing tokens to source control.

Define `RAYGUN_APP_ID`, `RAYGUN_API_KEY` and `RAYGUN_TOKEN` at most once each
per config file. The CLI exits with `2` before sending a request if a setting
appears twice, even if one value is blank or both values are identical.

Empty (`RAYGUN_TOKEN=`) and whitespace-only (`RAYGUN_TOKEN="   "`) values are
treated as **unset** at every tier (CLI argument, environment variable, and
`.env` file) and fall through to the next source. This way, copying
[`example/.env.example`](example/.env.example) and forgetting to fill in a
value — or fat-fingering an env var to whitespace — surfaces a friendly
`Error: Missing "..."` instead of an opaque HTTP error from the Raygun API.
Use `-v` or `--verbose` to see which source supplied each credential. The CLI
logs the source without printing the token or API key.

Example `.env`:

```env
# Raygun CLI configuration
RAYGUN_APP_ID=your-app-id
RAYGUN_TOKEN=your-personal-access-token
```

See the [sample `.env` file](example/.env.example) for the token scopes each
command needs. Grant only the scopes you use.

#### Sourcemap Uploader

Upload sourcemaps to [raygun.com](https://raygun.com).

```
raygun-cli sourcemap <arguments>
```

Where the arguments are:

- `uri` is the full script URI shown in stack traces. Single-file and Flutter
  uploads accept hosted HTTP(S) URLs and absolute app or file URIs, including
  `capacitor://localhost/app.js`, `app:///app.js`, `webpack:///src/index.js`,
  and `file:///app/main.js`. Relative paths, FTP URLs and unresolved host
  placeholders such as `https://<host>/app.js` are invalid.
- `input-map` is the map file to upload.

```
raygun-cli sourcemap --input-map=path/to/map/index.js.map --uri=https://example.com/index.js --app-id=APP_ID --token=TOKEN
```

The command can be used to upload any single sourcemap.

##### Bulk source map upload

Upload a ZIP of source maps and source files in one request. Use a personal
access token with the `cr.source-maps:write` scope.

```bash
raygun-cli sourcemap bulk-upload \
  --path=dist/source-maps.zip \
  --url-map=dist/urlmap.json \
  --app-id=APP_ID \
  --token=TOKEN
```

`--path` is the ZIP file to upload. `--url-map` is a JSON file containing an
array of filenames and their full hosted HTTP(S) URLs, for example:

```json
[
  {"filename": "app.js.map", "url": "https://example.com/assets/app.js.map"},
  {"filename": "app.js", "url": "https://example.com/assets/app.js"}
]
```

You can omit `--app-id` and `--token` when `RAYGUN_APP_ID` and `RAYGUN_TOKEN`
are set in the environment or a `.env` file. The usual configuration precedence
applies: CLI argument > environment variable > `.env` file.

- Include only `.map`, `.js`, `.jsx`, `.mjs`, `.cjs`, `.ts`, and `.tsx` files.
  Folders are allowed; encrypted entries and symbolic links are not.
- Raygun matches files by basename, ignoring ZIP folders. Every file must have
  exactly one URL map entry using its basename, and every entry must match a
  file. Duplicate filenames are rejected even when they are in different folders.
- Give each file its own URL. If two entries contain the same URL string, the
  CLI exits with `2` before uploading any files.
- The limits are 100 MB for the complete multipart request (ZIP, URL map, and
  multipart overhead), 1,000 ZIP entries including folders, 128 MB uncompressed
  total, and 65 MB per file. The CLI uses conservative decimal MB limits
  (1 MB = 1,000,000 bytes) and checks declared ZIP sizes without extracting files.
- Uploading a file to an existing URL replaces the stored source map/source file.
- The command counts each failed file once by basename and prints every error.
  If Raygun reports two errors for one file, the summary might read
  `Uploaded: 2; failed: 1; errors: 2`. If any error lacks a filename,
  `failed (named files)` counts only the files Raygun identified.
- HTTP 200 can still contain partial failures. Under the
  next-major exit-code contract, `0` means complete success; `1` means an
  HTTP/network error, invalid response, or any partial failure; and `2` means
  invalid input or configuration. To confirm success, Raygun must report each
  ZIP filename exactly once, with no failures. Raygun doesn't roll back
  successful uploads when other files fail.

Use `raygun-cli sourcemap bulk-upload --help` for usage. Bulk upload does not
accept `--platform`, `--input-map`, `--uri`, or `--base-uri`. To upload source
files, include them in the ZIP. The CLI rejects `--src` (`-s`), which previously
had no effect. The CLI doesn't automatically retry or split archives.

##### Flutter Sourcemaps

To upload Flutter web sourcemaps to [raygun.com](https://raygun.com), navigate to your project root and run the `sourcemap` command and set the `platform` argument (or `-p`) to `flutter`.

The `input-map` argument is optional for Flutter web projects. 
`raygun-cli` will try to find the `main.dart.js.map` file in `build/web/main.dart.js.map` automatically.

Choose one: `--uri` for the full script URI or the Flutter-only `--base-uri`
for the directory that contains `main.dart.js`. For example, `--base-uri=https://example.com/web`
and `--base-uri=https://example.com/web/` both select
`https://example.com/web/main.dart.js`.

```
raygun-cli sourcemap -p flutter --uri=https://example.com/main.dart.js --app-id=APP_ID --token=TOKEN
```

##### NodeJS Sourcemaps

_Not available yet!_

#### Native symbol uploads (next major release)

`proguard` and `dsym` now use Raygun API v3. To migrate from 2.x:

1. Create a [personal access token](https://app.raygun.com/user/tokens) with
   the `cr.symbols:write` scope and access to your application.
2. Store it as `RAYGUN_TOKEN` in your CI secrets or local `.env` file, or pass
   it with `--token`. An external access token won't work as a personal access token.
3. Remove `--external-access-token` from your scripts. The CLI rejects this
   option with exit code `2` before sending a request, even if you set `RAYGUN_TOKEN`.

If Raygun returns HTTP 401, check the token. For HTTP 403, check its scope and
your access to the application. Both responses cause the CLI to exit with `1`.

##### Android ProGuard/R8

With `RAYGUN_TOKEN` set, upload the [ProGuard or R8 mapping file](https://raygun.com/documentation/language-guides/android/crash-reporting/proguard/)
for your build. The CLI requires an explicit `--version`.

```sh
raygun-cli proguard --app-id=APP_ID --version=1.2.3 --path=mapping.txt
```

Use `--overwrite` to replace an existing mapping. Omit the flag or use
`--no-overwrite` to keep the existing mapping. Neither flag takes a value.
The CLI reports success only when Raygun returns HTTP 200 with the JSON
boolean `true`. Any other response causes the CLI to exit with `1`.

Example outputs:

```
Success:

Uploading: <somewhere>/mapping.txt
Success uploading Proguard/R8 mapping file: 200
Result: true

Mapping file for version already exists:

Uploading: <somewhere>/mapping.txt
Error uploading Proguard/R8 mapping file: 400
File 1.2.3.5 already exists. Use --overwrite to replace it.

Invalid file extension:

Uploading: <somewhere>/mapping.map
Error uploading Proguard/R8 mapping file: 400
Response: File must have .txt extension
```

##### Apple dSYM

With `RAYGUN_TOKEN` set, upload a [zipped dSYM](https://raygun.com/documentation/language-guides/apple/crash-reporting/advanced-setup/#symbolication)
for your build:

```sh
raygun-cli dsym --app-id=APP_ID --path=app.dSYM.zip
```

The upload succeeds only when Raygun returns HTTP 200 with `Status` set to
`Success` and a string `Message`. If Raygun rejects the archive or returns
duplicate JSON keys, the CLI exits with `1` even on HTTP 200.

Example outputs:

```
Success:

Uploading: <somewhere>/app.dSYM.zip
Success uploading dSYM file: 200

Invalid dSYM file:

Uploading: <somewhere>/invalid.zip
Error uploading dSYM file: 200
No dSYM file found
```

##### Breakpad and PDB

Use `breakpad` to upload one Breakpad `.sym` file, portable PDB or Windows PDB.
Set `RAYGUN_APP_ID` and `RAYGUN_TOKEN` or pass `--app-id` and `--token`.
The personal access token needs `cr.symbols:write`.

```sh
raygun-cli breakpad --path=app.sym
raygun-cli breakpad --path=app.pdb
```

Upload the file directly, without a ZIP archive, `--version` or `--overwrite`.
For Flutter `.symbols` files, use `symbols upload` instead.

If you repeat `--app-id` or `--path`, the values for that option must match.
Keep tokens and API keys out of the application ID and file path. The CLI
checks both for configured credentials before it opens the file.

The CLI checks that the file is readable, nonempty and has a `.sym` or `.pdb`
extension (case-insensitive). The entire multipart request, including the
filename and form headers, must fit within 2,001 MB. Local validation failures
exit with `2` before upload. Raygun checks the file contents.

The CLI exits with `1` if Raygun rejects the file or returns an ambiguous
confirmation, such as duplicate `Status` keys, even on HTTP 200. If the
connection closes before confirmation, check the file size, credentials and
network connection. The CLI doesn't retry the upload automatically.

#### Flutter obfuscation symbols

Manages obfuscation symbols to [raygun.com](https://raygun.com).

```
raygun-cli symbols <subcommand> <arguments>
```

**Subcommands**

- `upload`: Upload a symbols file.
- `list`: List uploaded symbols files.
- `delete`: Delete an uploaded symbols file.

Only `upload` accepts `--path` and `--version`. Only `delete` accepts `--id`.
If you mix these options, the CLI exits with `2` before sending a request.

**Upload subcommand**

Upload a symbols file.

Provide the path to the symbols file (e.g. `app.android-arm64.symbols`), as well as the application version (e.g. `1.0.0`).

```
raygun-cli symbols upload --path=<path to symbols file> --version=<app version> --app-id=APP_ID --token=TOKEN
```

**List subcommand**

List the uploaded symbols file.

```
raygun-cli symbols list --app-id=APP_ID --token=TOKEN
```

Example output:

```
List of symbols:

Symbols File: app.android-arm64.symbols
Identifier: 2c7a3u3
App Version: 0.0.1

Symbols File: app.android-x64.symbols
Identifier: 2c7a3u4
App Version: 0.0.1

Symbols File: app.android-arm.symbols
Identifier: 2c7a7k6
App Version: 0.0.1
```

**Delete subcommand**

Delete an uploaded symbols file.

Provide the identifier (`id`) of the symbols file (e.g. `--id=2c7a3u3`). You can obtain the identifier with the `list` subcommand.

```
raygun-cli symbols delete --id=<id> --app-id=APP_ID --token=TOKEN
```

#### Deployment tracking

To [record a deployment](https://raygun.com/documentation/product-guides/deployment-tracking/overview/),
set `RAYGUN_TOKEN` to a personal access token with the `deployments:write`
scope. For new integrations, use the same application ID as the other commands:

```sh
raygun-cli deployments --app-id=APP_ID --version=1.2.3
```

Raygun also supports `--api-key` so pipelines that used the original deployment
endpoint can keep using their API key without looking up an application ID.
Both routes require the personal access token. Store credentials in CI secrets
or a local `.env` file.

To use a configured target, omit both flags:

```sh
raygun-cli deployments --version=1.2.3
```

An explicit `--app-id` or `--api-key` overrides configured targets. If you
provide neither, the CLI looks for `RAYGUN_API_KEY` first, then `RAYGUN_APP_ID`.
This preserves existing pipelines even when the API key comes from `.env` and
the ID comes from the environment. Blank values count as missing. Use `-v`
before `deployments` to see the selected setting without printing its value.

Pass each target flag only once. Repeating a flag with a different value,
including a blank, exits with `2` before any request. Identical repeats work.
The CLI also exits with `2` before logging or sending an application ID or
deployment metadata that contains a token or API key. It checks credentials
from the arguments, environment and `.env` file, including overridden values.

On success, the CLI prints the deployment identifier and exits with `0`.
If a request fails, the CLI doesn't retry with the other identifier.

| Result | Exit code | What to check |
| --- | --- | --- |
| Missing token or target, or conflicting target flags | `2` | Supply a token and one target. The CLI hasn't sent a request. |
| HTTP 401 | `1` | Raygun rejected the supplied token. Check that it's valid. |
| HTTP 404 | `1` | Check the selected application ID or API key and your access to the application. |

## Development

### Testing Breakpad and PDB uploads against Raygun

Use a **disposable application** and samples without private data. The test
checks all three sample headers and multipart request sizes before the first
upload. It then uploads the samples and checks that Raygun rejects an invalid file.
The API has no documented delete operation for these uploads. Assume the
symbols will remain in Raygun.

Set `RAYGUN_LIVE_APP_ID` and `RAYGUN_LIVE_TOKEN` (with `cr.symbols:write`)
in the environment. Set `RAYGUN_LIVE_SYM`, `RAYGUN_LIVE_PORTABLE_PDB` and
`RAYGUN_LIVE_WINDOWS_PDB` to the paths of the corresponding sample files.
From the repository root, run:

```sh
RAYGUN_LIVE_BREAKPAD=1 dart test integration_test/breakpad_live_test.dart
```

### Testing deployments against Raygun

The default `dart test` suite doesn't contact Raygun. To test both deployment
routes live, use a **disposable application**. The test creates two deployments,
one at a time, and can trigger notifications or integrations.

Set `RAYGUN_LIVE_APP_ID` and `RAYGUN_LIVE_API_KEY` for the **same application**.
Set `RAYGUN_LIVE_TOKEN` to a personal access token with `applications:read`,
`deployments:read` and `deployments:write`. Only the test needs the read scopes.
Supply these through the environment, not a `.env` file.
From the repository root, run:

```sh
RAYGUN_LIVE_DEPLOYMENTS=1 dart test integration_test/deployments_live_test.dart
```

Before either write, the test looks up the application by API key. It stops
unless the lookup confirms both the expected ID and API key and the deployments
endpoint returns a JSON array. An empty array is valid. The test runs the CLI
once with only the ID and once with only the key as the target.
The test reads each deployment back and deletes it only if the application ID,
deployment ID and unique version match. If the test stops before cleanup, use
the version printed by the test to find the record in Raygun.

### Compiling a binary

Compile a self-contained exec:

```
dart compile exe bin/raygun_cli.dart -o raygun-cli
```

Note: The binary is compiled for the architecture and host system. To compile for macOS and Windows we must setup CI VMs. See: https://dart.dev/tools/dart-compile#known-limitations
