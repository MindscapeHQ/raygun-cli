## 3.0.0

See the [2.x to 3.0 migration guide](MIGRATION.md) before upgrading CI jobs
or Dart integrations.

### Breaking changes

- `proguard` and `dsym` use Raygun API v3. Replace `--external-access-token`
  with a personal access token scoped to `cr.symbols:write`. Supply it through
  `RAYGUN_TOKEN` or `--token`. The old flag now exits with `2`.
- All commands exit with `0` for success, help or version output, `1` for
  operation failures or unexpected errors, and `2` for invalid input or
  configuration. Partial bulk uploads exit with `1`.
- If a deployment API key is missing or blank, the CLI can now use a configured
  application ID instead of stopping. An empty `--api-key=` still allows this
  fallback. [Check the target in CI](MIGRATION.md#keep-or-change-your-deployment-target).
- Dart command methods `execute()` now return `Future<bool>` instead of
  terminating the process. Invalid input throws `UsageException`. Some
  `run()` and source map upload calls that returned `false` now throw it too.
  `sourcemapCommand.run()` returns `true` for help. See the [Dart migration
  steps](MIGRATION.md#update-dart-integrations), including how to replace
  `externalAccessToken:` with `token:` in native uploads.
- Single-file and Flutter web uploads reject relative paths and FTP URLs in
  `--uri`. ProGuard `--no-overwrite` now preserves existing mappings instead
  of replacing them, so duplicate uploads fail.
- The CLI rejects duplicate Raygun settings in `.env`, conflicting deployment
  targets, misplaced `--version` flags, unexpected positional arguments,
  incompatible `symbols` and `sourcemap` options, and the unused `--src` flag.
  Use `--name=value` for values that look like options.

### New commands and options

- Upload Breakpad `.sym`, portable PDB and Windows PDB files with
  `raygun-cli breakpad --path=<file>`. Use an application ID and a personal
  access token with `cr.symbols:write`.
- Record deployments with `--app-id` or `RAYGUN_APP_ID`. Existing API-key
  integrations still work. Without an explicit target, the CLI prefers the
  configured API key to the application ID.

### Uploads and error handling

- Check returned files, versions and script URIs against the request. Compare
  application IDs when the requested ID is known. Deployments by API key
  require a nonempty application ID but don't look up the key's owner.
- Reject incomplete bulk results and count failed files separately from errors.
- Treat dSYM and Breakpad rejections as failures even on HTTP 200. Require
  `Status: Success`, a string `Message` and no duplicate JSON keys. ProGuard
  requires JSON `true` and rejects values on overwrite flags.
- Validate HTTP(S) hosts, reject repeated bulk URLs and symbolic links in ZIP
  files, and accept absolute app URIs for single-file and Flutter uploads.
  Flutter base URIs now work with or without a trailing slash.
- Cancel stalled requests without retrying writes or closing a shared client.
  Uploads can run longer than 15 minutes while data keeps moving. Release
  connections after failed Flutter symbol list and delete requests.

### Credentials and configuration

- If you used `--verbose` in 2.x, [review retained logs](MIGRATION.md#check-retained-logs-for-credentials)
  and rotate any tokens or API keys that may have been exposed.
- Reject authenticated redirects, malformed bearer tokens and unsafe URL
  identifiers. Check for credentials in deployment metadata and Breakpad
  paths, including credentials overridden by other configuration sources.
- Omit unknown option names, parser source excerpts, raw HTTP error bodies
  and verbose application IDs from diagnostics.
- Reject named pipes as input files. Follow symlinks before resolving `..`
  in Unix config paths and fall back to `USERPROFILE` when `HOME` is blank.

### Builds and dependencies

- Update the locked versions of `archive` to 4.8.3, `http` to 1.7.0,
  `build_runner` to 2.17.2 and `test` to 1.34.0. The package still supports
  Dart 3.11. Building with the committed lockfile requires Dart 3.13 or later.

## 2.1.0

- Add `sourcemap bulk-upload --path=<zip> --url-map=<json>` with input validation,
  streamed uploads, and nonzero exit status for partial failures.
- Fix top-level argument errors returning exit code 0 (success). Unknown commands,
  unknown options, missing option values, and invalid option values now return
  exit code 2. Existing command-level failure codes remain unchanged.

## 2.0.4

- chore(deps): update build_runner to 2.16.2 and test to 1.33.0 (#81, #82)
- chore(deps): update async to 2.13.1, source_span to 1.10.2, and crypto to 3.0.8 (#84)
- ci: strengthen dependency review, vulnerability scanning, and minimum-version checks (#80)
- ci: update and pin GitHub Actions and add weekly Dependabot coverage (#83)
- Source builds using the committed lockfile require Dart 3.13 or newer. The package SDK constraint remains `^3.11.0`.

## 2.0.3

- chore(deps): bump build_runner from 2.16.0 to 2.16.1 (#77)
- chore(deps): bump test from 1.31.2 to 1.32.0 (#78)

## 2.0.2

- ci: Update and pin the GitHub Actions checkout action to remove the Node.js 20 deprecation warning (#73)
- chore(deps): bump test from 1.31.1 to 1.31.2 (#70)
- chore(deps): bump build_runner from 2.15.0 to 2.16.0 (#72)
- chore(deps): bump mockito from 5.7.0 to 5.8.1 and regenerate mocks (#71)

## 2.0.1

- docs: Add dartdoc comments to the exported public command API to improve pub.dev documentation scoring.

## 2.0.0

- BREAKING: Require Dart SDK `^3.11.0` after dependency updates pulled in packages that no longer support Dart 3.10 (#67)
- chore: Enforce the committed `pubspec.lock` in CI and release builds, and include lockfiles/checksums in build artifacts (#65)
- chore: Rename `AGENT.md` to `AGENTS.md` and document the lockfile/release process (#65)
- chore(deps): bump mockito from 5.6.4 to 5.7.0 (#64)

## 1.3.0

- feat: #5 add .env config file support (#62)
- chore(deps): bump build_runner from 2.11.1 to 2.13.1 (#56)
- chore(deps): bump test from 1.30.0 to 1.31.0 (#57)
- chore(deps): bump mockito from 5.6.3 to 5.6.4 (#58)
- chore(deps): bump build_runner from 2.13.1 to 2.15.0 (#59)
- chore(deps): bump test from 1.31.0 to 1.31.1 (#60)
- chore(deps): bump mockito from 5.6.4 to 5.6.5 (#61)

## 1.2.1

- chore(deps): bump test from 1.29.0 to 1.30.0 (#53)
- chore(deps): bump build_runner from 2.10.5 to 2.11.1 (#54)

## 1.2.0

- chore(deps): bump lints from 6.0.0 to 6.1.0, use null-aware elements (#46)
- chore(deps): bump test from 1.28.0 to 1.29.0 (#47)
- chore(deps): bump build_runner from 2.10.4 to 2.10.5 (#48)
- chore(deps): bump mockito from 5.6.1 to 5.6.3 (#49)
- chore: upgrade transitive dependencies (#50)

## 1.1.0

- feat: dSYM support (#40)
- test: Refactor and Test Deployment command (#28)
- test: Refactor and Test Proguard command (#27)
- test: Refactor and tests Sourcemap command (#26)
- test: Refactor and tests Symbols command (#25)

## 1.0.0

- feat: #8 Proguard/R8 (#14) (2025-01-27)
- feat: #7 Support for new deployment command.
- feat: #6 Support Environment variables.
- perf: #5 refactor config props (#15) (2025-01-27)
- fix: #2 improve pubdev scores (#16) (2025-01-28)
- ci: #3 Add binaries to Releases (#17) (2025-01-27)
- chore(deps): bump lints from 4.0.0 to 5.1.1 (#9) (2025-01-16)
- chore(deps): bump args from 2.5.0 to 2.6.0 (#10) (2025-01-16)
- chore(deps): bump test from 1.25.8 to 1.25.14 (2025-01-16)
- chore: Moved project to https://github.com/MindscapeHQ/raygun-cli

## 0.0.2

- Adds the `symbols` command to upload/list/delete Flutter symbols files on Raygun.com

## 0.0.1

- Adds the `sourcemap` command to upload JavaScript sourcemaps to Raygun.com
