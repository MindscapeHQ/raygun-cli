## Unreleased

- Upload Breakpad `.sym`, portable PDB and Windows PDB files with
  `raygun-cli breakpad --path=<file>`. The command requires a personal access
  token with `cr.symbols:write` and an application ID. It rejects conflicting
  `--path` or `--app-id` values and configured credentials in either option.
- Reject duplicate JSON keys in dSYM and Breakpad upload confirmations. Report
  interrupted uploads without guessing the HTTP status or retrying the request.
- Record deployments with `--app-id` or `RAYGUN_APP_ID`. Existing `--api-key`
  and `RAYGUN_API_KEY` configurations still work. Without an explicit target,
  the CLI uses the configured API key first, then the application ID.
- Reject conflicting repeated deployment targets. Check application IDs and
  deployment metadata for configured tokens and API keys before logging or
  sending them.
- Reject duplicate `RAYGUN_TOKEN`, `RAYGUN_API_KEY` or `RAYGUN_APP_ID`
  definitions in config files, including blank values.
- Omit unknown option names from errors and keep overridden tokens out of
  request URLs.
- Release shared HTTP connections after failed Flutter symbol lists and deletes.
- Reject invalid HTTP(S) hosts and repeated bulk sourcemap URLs before upload.
- Fail if Raygun confirms a different application, file, version or script URI
  than the one requested.
- Reject incompatible `symbols` and `sourcemap` options, named pipes as input
  files, and symbolic links in bulk sourcemap ZIPs created on macOS.
- Follow symlinks before resolving `..` in Unix config paths. Fall back to
  `USERPROFILE` when `HOME` is blank.
- Cancel stalled requests without closing a Dart caller's shared HTTP client.
  Uploads can continue past 15 minutes while data keeps moving. On timeout,
  the CLI exits with `1` and doesn't retry writes automatically.
- Reject ambiguous request targets and misplaced global `--version` flags
  before sending requests. Require complete bulk results and valid fields in
  sourcemap and Flutter symbol responses before reporting success.
- Reject HTTP redirects on authenticated requests. Omit parser source excerpts,
  raw HTTP error bodies and verbose application IDs from diagnostics. Reject
  request identifiers that contain the bearer token, including `.env` expansions.
- Clarify which credential flags can use configuration defaults and which
  sourcemap platforms are available.
- BREAKING (next major release): `proguard` and `dsym` now use Raygun API v3.
  Remove `--external-access-token` and supply a personal access token with
  `cr.symbols:write` via `RAYGUN_TOKEN` or `--token`. The CLI rejects the old
  flag with exit code `2`. Dart callers of `uploadProguardMapping()` and
  `uploadDsym()` must replace `externalAccessToken:` with `token:`.
- BREAKING (next major release): Normalize every command to exit `0` on success
  or informational output, `1` on operation failures or unexpected errors, and
  `2` on invalid input or configuration. Partial bulk uploads return `1`.
  Scripts that distinguish `1` from `2` must update their mappings; zero/nonzero
  checks remain compatible.
- BREAKING: Command `execute()` methods now return `Future<bool>` without
  terminating the process. Invalid local inputs and missing configuration throw
  `UsageException` instead of returning `false` or calling `exit()`.
- Reject unexpected positional arguments, missing option values, and malformed
  bearer tokens without printing credentials. Use `--name=value` for values
  that look like options.
- Reject application and symbol IDs that can change the target of `symbols delete`.
- Honor `proguard --no-overwrite` and reject values attached to the flag.
  Require a string `Message` as well as `Status: Success` for dSYM uploads.
- Count each failed file once in bulk sourcemap uploads, even when Raygun
  reports multiple errors for that file. The CLI still prints every error.
- Check upload and deployment responses before reporting success, including
  dSYM rejections that return HTTP 200.
- Check HTTP(S) URLs consistently across sourcemap uploads. Single-file and
  Flutter uploads also accept hostless app URIs such as `app:///app.js`.
- Validate Flutter base URIs before appending `main.dart.js` and handle base
  paths with or without a trailing slash.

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
