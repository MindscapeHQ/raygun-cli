# Migrate Raygun CLI from 2.x to 3.0

Before upgrading, check how your pipeline authenticates native uploads and
handles failures. If you call Raygun commands directly from Dart, also
[update your command calls](#update-dart-integrations).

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

Use your application's version for ProGuard. To replace a mapping for that
version, add `--overwrite`. Omit the flag or use `--no-overwrite` to keep the
existing mapping. Neither flag takes a value.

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
- For Flutter web, pass either `--uri` or `--base-uri`. Remove `--src` or
  `-s`, which previously had no effect. To upload sources alongside maps,
  use [bulk upload](README.md#bulk-source-map-upload) with a unique basename
  and HTTP(S) URL for each file. Remove symlinks from the archive.
- For Flutter symbols, use `--path` and `--version` only with `upload` and
  `--id` only with `delete`. Supply readable regular files, not named pipes.

## Keep or change your deployment target

Existing API-key deployments still work. Both routes need a personal access
token with `deployments:write`. To switch to an application ID, pass it
explicitly and remove any `--api-key` argument. Replace `APP_ID` with your
application ID:

```sh
raygun-cli deployments --app-id=APP_ID --version=1.2.3
```

Without a nonblank target flag, `RAYGUN_API_KEY` takes precedence over
`RAYGUN_APP_ID`, even when the key comes from `.env` and the ID comes from
the environment. Clear the key in both places to use the configured ID.
The CLI never retries a failed deployment through the other route.

## Update Dart integrations

`execute()` now returns `Future<bool>` and leaves the process running. Await
the result, handle `false` for an operation failure and catch `UsageException`
for invalid command input. This example uses the `args` package to distinguish
parser errors from command errors. Add `args` to your dependencies with
`dart pub add args` and pass the arguments after `symbols`, such as `['list']`:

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
call `uploadProguardMapping()` or `uploadDsym()` directly, replace the named
argument `externalAccessToken:` with `token:` and supply a personal access token.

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
