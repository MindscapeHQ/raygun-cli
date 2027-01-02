# Migrate Raygun CLI from 2.x to 3.0

Before upgrading, review your CI logs and [check the deployment target](#keep-or-change-your-deployment-target).
A missing API key can now send a deployment to the application configured for
uploads. If you call Raygun commands directly from Dart, also
[update your command calls](#update-dart-integrations).

## Check retained logs for credentials

If you ran 2.x with `-v` or `--verbose`, review who can access the saved output.
Verbose logs could include full command lines, external access tokens, personal
access tokens and API keys, even when you supplied credentials through the
environment. Upgrading doesn't remove secrets from existing logs.

Restrict access to affected logs, rotate any credentials that may have been
exposed and update the CI secrets that use them. Revoke obsolete tokens.

## Replace external access tokens for ProGuard and dSYM

`proguard` and `dsym` now use Raygun API v3. An external access token won't
work even if you rename the flag.

1. Create a [personal access token](https://app.raygun.com/user/tokens) with
   `cr.symbols:write` and access to the target application. If you already use
   a personal access token, check that it has this scope.
2. Set `RAYGUN_TOKEN` in your CI secret store and `RAYGUN_APP_ID` to the
   application ID. For local use, you can put both in an ignored `.env` file.
3. Remove `--external-access-token` from every invocation. Leaving it in place
   causes exit `2` even when you supply a valid `RAYGUN_TOKEN`.

With those settings in place, use the command for your build:

```sh
raygun-cli proguard --version=1.2.3 --path=mapping.txt
raygun-cli dsym --path=app.dSYM.zip
```

Use your application's version for ProGuard. In 2.1.0, `--no-overwrite`
mistakenly enabled replacement. In 3.0, omitting the flag or passing
`--no-overwrite` preserves the existing mapping. If the version already exists,
Raygun rejects the duplicate and the CLI exits with `1`. Use `--overwrite`
only when you intend to replace the mapping. Neither flag takes a value.

## Update scripts that distinguish failure codes

If your script treats every nonzero exit as failure, keep that check. If it
branches on `1` or `2`, use the same meanings for every command in 3.0:

| Exit | Meaning | What to do |
| --- | --- | --- |
| `0` | Success, help or version output | Continue. |
| `1` | Operation failed or the CLI couldn't confirm success | Inspect the error. Check Raygun before retrying a write. |
| `2` | Invalid arguments, configuration or local input | Correct the input before running the command again. |

For example, `sourcemap` and `symbols` returned `2` for server errors in 2.x.
In 3.0 a missing token returns `2`, but an HTTP 401 returns `1`. A bulk
upload with partial failures returns `1` and leaves successful files in place.
Raygun can also reject a dSYM or Breakpad upload on HTTP 200. Use the CLI
exit code rather than matching status codes or diagnostic text.

## Check arguments and configuration

- Define each Raygun key only once per `.env` file, even if a value is blank.
  Nonblank command-line values still override the environment, which overrides
  the file. Keep credentials out of paths, identifiers and deployment metadata.
- Remove stray positional arguments. Use `--name=value` if a value starts
  like an option, for example `--comment=--help`. Use `raygun-cli --version`
  on its own. Put the application version after `deployments`, `proguard`
  or `symbols upload`.
- For single-file and Flutter web source maps, `--uri` no longer accepts
  relative paths or FTP URLs. Use the full HTTP(S) URL or absolute app or
  file URI from the stack trace, such as `https://example.com/app.js` or
  `app:///app.js`. Invalid URIs cause exit `2` before upload. For Flutter web,
  you can pass the directory as `--base-uri` instead of `--uri`.
- Remove `--src` or `-s`, which previously had no effect. To upload sources
  alongside maps, use [bulk upload](README.md#bulk-source-map-upload) with a
  unique basename and HTTP(S) URL for each file. Remove symlinks from the ZIP.
- For Flutter symbols, use `--path` and `--version` only with `upload` and
  `--id` only with `delete`. Supply readable regular files, not named pipes.

## Keep or change your deployment target

**Check jobs that rely on an API key.** In 2.1.0, a missing key stopped the
job before it sent a request. In 3.0, if no key is available, the CLI can
record a deployment using `RAYGUN_APP_ID` instead. An empty `--api-key=`
doesn't disable this fallback. This matters if another step uses a different
Raygun application for uploads.

Both routes need a personal access token with `deployments:write`. If a job
must use an API key from CI, validate it before invoking the CLI. Run this
Bash step with shell tracing disabled so the key stays out of the log. It
stops if the key is unset, empty or all whitespace:

```bash
if [[ ! ${RAYGUN_API_KEY:-} =~ [^[:space:]] ]]; then
  echo 'Missing deployment API key' >&2
  exit 2
fi
export RAYGUN_API_KEY
raygun-cli deployments --version=1.2.3
```

To use an application ID, remove any `--api-key` argument and replace `APP_ID`
with the intended application ID. This lets the CLI compare the ID in Raygun's
response with the one you requested. The API-key route checks for a nonempty
ID but doesn't look up which application owns the key.

```sh
raygun-cli deployments --app-id=APP_ID --version=1.2.3
```

Without a nonblank target flag, `RAYGUN_API_KEY` takes precedence over
`RAYGUN_APP_ID`, even when the key comes from `.env` and the ID comes from
the environment. Clear the key in both places to use the configured ID.
The CLI never retries a failed deployment through the other route.

## Update Dart integrations

In the Dart project that imports the CLI, change the `raygun_cli` constraint
in `pubspec.yaml` from a 2.x range to `^3.0.0`. Installing a global executable
doesn't change your project's dependencies. Resolve the new version and add
`args` if you use the parser in this example:

```sh
dart pub get
dart pub add args
```

`execute()` now returns `Future<bool>` and leaves the process running. Await
the result, handle `false` for an operation failure and catch `UsageException`
for invalid command input. Pass the arguments after `symbols`, such as
`['list']`, to this function:

```dart
import 'package:args/args.dart' show ArgParserException;
import 'package:raygun_cli/raygun_cli.dart';

Future<int> runSymbols(List<String> arguments) async {
  try {
    final options = symbolsCommand.buildParser().parse(arguments);
    final success = await symbolsCommand.execute(options, false);
    return success ? 0 : 1;
  } on ArgParserException {
    return 2; // Argument parsing failed.
  } on UsageException {
    return 2; // The command rejected the input or configuration.
  }
}
```

Handle unexpected exceptions at your application's error boundary. If you
call commands or API clients directly, also check these changes:

| Call | 2.1.0 | 3.0 |
| --- | --- | --- |
| `symbolsCommand.run()` without the ID for `delete` | Returns `false` | Throws `UsageException` |
| `sourcemapCommand.run()` with missing bulk options or an unknown platform | Returns `false` | Throws `UsageException` |
| `uploadSourcemap()` or `uploadBulkSourcemaps()` with a missing input file | Returns `false` | Throws `UsageException` |
| `sourcemapCommand.run()` with `--help` | Prints help and returns `false` | Prints help and returns `true` |
| `uploadProguardMapping()` or `uploadDsym()` | Takes `externalAccessToken:` | Takes `token:` with a personal access token |

## Verify the upgrade without uploading files

Follow the [installation instructions](README.md#install), then run:

```sh
raygun-cli --version
raygun-cli proguard --help
raygun-cli dsym --help
```

For this release, the first command prints `raygun-cli version: 3.0.0`.
Both help screens list `--token`. These checks don't contact Raygun or
verify the token's permissions.
