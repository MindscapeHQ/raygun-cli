# Raygun CLI - Agent Guide

## Build/Test Commands
- `dart pub get --enforce-lockfile` - Install dependencies from the committed lockfile
- `dart test` - Run all tests
- `dart test test/config_props_test.dart` - Run single test file
- `dart analyze` - Run linter/analysis (uses package:lints/recommended.yaml)
- `dart compile exe bin/raygun_cli.dart -o raygun-cli` - Build executable
- `dart run bin/raygun_cli.dart` - Run CLI locally
- `dart format .` - Format code
- `dart run build_runner build` - Generate mocks (one-time)
- `dart run build_runner watch` - Auto-regenerate mocks on changes

## Architecture
- **CLI Tool**: Uploads sourcemaps, manages obfuscation symbols, tracks deployments for Raygun.com
- **Main Entry**: `bin/raygun_cli.dart` - CLI argument parsing and command routing
- **Commands**: `lib/src/` - sourcemap, symbols (Flutter), deployments, proguard, dsym, breakpad (Breakpad and PDB)
- **APIs**: Each command has corresponding API client (`*_api.dart`) for Raygun REST API calls
- **Config**: `config_props.dart` handles arg parsing with env var and `.env` file fallbacks (RAYGUN_APP_ID, RAYGUN_TOKEN, RAYGUN_API_KEY). Resolution order: CLI arg > env var > `.env` file. Empty and whitespace-only values at any tier are treated as missing and fall through. With `-v`/`--verbose`, each property's resolved source is logged. See `lib/src/config_file.dart` for `.env` discovery logic — discovery walks up from CWD, stopping at `$HOME`/`%USERPROFILE%`; if neither is set, discovery is restricted to CWD only.

### Directory Structure
```
lib/src/[command]/
  ├── [command]_command.dart  # CLI parsing and routing
  ├── [command]_api.dart      # Raygun API integration
  └── [command].dart          # Business logic (if complex)
lib/src/core/                 # Shared utilities (RaygunCommand, RaygunApi builders)
test/[command]/               # Tests mirror lib structure
```

### Dependency Flow
```
bin/raygun_cli.dart → lib/src/[command]/[command]_command.dart → *_api.dart
```
- Commands are stateless; API clients handle HTTP
- Commands receive API clients via constructor (dependency injection)

## Code Style
- **Imports**: Standard library first, then package imports, then relative imports
- **Naming**: Snake_case for files/dirs, camelCase for variables, PascalCase for classes
- **Functions**: Use `Future<bool>` for async operations, return success/failure status
- **Errors**: Throw `UsageException` for invalid input/configuration; return false for operation failures
- **Types**: Use explicit types for public APIs, required named parameters preferred
- **Strings**: Use single quotes, string interpolation with $variable or ${expression}
- **Comments**: Use /// for public API documentation, avoid inline comments

## Error Handling & Exit Codes
- This branch implements the next-major-release contract from #89. Do not release it as a 2.x patch or minor version.
- The CLI entry point alone sets process exit codes: `0` for success/help/version, `1` for operation failures and unexpected errors, `2` for invalid input or configuration.
- Commands implement `Future<bool> execute(...)` and never call `exit()`. Await operations so the entry point handles their errors.
- Throw `UsageException` for invalid local input before sending a request. Do not classify malformed server responses or transport exceptions as usage errors.
- Use `requireOption()` for required non-config options, including whitespace validation; use `ConfigProp.load()` for credentials with fallbacks.
- `test/e2e_arguments_test.dart` exercises compiled CLI subprocesses. Its controlled HTTP fixture replaces the transport, not commands or exit-code handling, and disables default HTTP clients to prevent live API requests.

## Command Implementation Patterns
All commands extend the `RaygunCommand` abstract class:

### Required Implementation
```dart
class MyCommand extends RaygunCommand {
  const MyCommand({required this.api});

  final MyApi api;

  @override
  String get name => 'mycommand';

  @override
  ArgParser buildParser() { /* ... */ }

  @override
  Future<bool> execute(ArgResults command, bool verbose) async { /* ... */ }
}
```

### Command Patterns
- **Help Flag**: Check `--help` first and return true without loading configuration
- **Config Loading**: Use `ConfigProp.load()` for app-id, token, api-key (throws `UsageException` if missing)
- **Subcommands**: Use `ArgParser.addCommand()` (see symbols: upload/list/delete)
- **Verbose Flag**: Available in all commands (inherited from main parser)
- **Mandatory Args**: Use `mandatory: true` in ArgParser for required flags

### Example: Subcommands Pattern (symbols command)
```dart
ArgParser buildParser() {
  return ArgParser()
    ..addOption('app-id')
    ..addOption('token')
    ..addCommand('upload')
    ..addCommand('list')
    ..addCommand('delete');
}
```

## API Client Patterns
Each command has a corresponding API client:

### Builder Pattern for Requests
- `RaygunMultipartRequestBuilder` - For file uploads
- `RaygunPostRequestBuilder` - For JSON POST requests

Example:
```dart
final request = RaygunMultipartRequestBuilder(url, 'POST')
  .addBearerToken(token)
  .addFile('file', filePath)
  .addField('version', version)
  .build();
```

### API Client Structure
- Factory method pattern: Use static `.create()` for production instances
- Return `Future<bool>` to indicate success/failure
- Print response codes and messages for debugging
- Handle HTTP responses and errors appropriately

## Testing Patterns & Mock Generation

### Test Structure
- Tests use `mockito` for mocking API clients
- Test files mirror `lib/` structure (e.g., `lib/src/symbols/` → `test/symbols/`)
- Mock files use `.mocks.dart` suffix and are git-tracked
- Generate mocks with: `dart run build_runner build`

### Test Pattern
```dart
// 1. Generate mock classes with @GenerateMocks annotation
@GenerateMocks([MyApi])
void main() {
  group('MyCommand', () {
    late MockMyApi mockApi;

    setUp(() {
      mockApi = MockMyApi();
    });

    test('description', () async {
      // 2. Setup mock behavior
      when(mockApi.someMethod()).thenAnswer((_) async => true);

      // 3. Inject mock into command
      final command = MyCommand(api: mockApi);

      // 4. Execute and verify
      final args = command.buildParser().parse([]);
      final result = await command.execute(args, false);
      expect(result, true);
    });
  });
}
```

### Mock Regeneration
- After changing API signatures, run: `dart run build_runner build`
- Use `watch` mode during development: `dart run build_runner watch`

## Dependency Injection

### Pattern
- Commands receive API clients via constructor
- Global command instances use `.create()` factories
- Tests inject mock API clients
- Enables testing without hitting real APIs

Example:
```dart
// Production usage (in command file)
SymbolsCommand symbolsCommand = SymbolsCommand(api: SymbolsApi.create());

// Test usage
final mockApi = MockSymbolsApi();
final command = SymbolsCommand(api: mockApi);
```

## CI/CD & Release Workflow

### PR Requirements
- **Title**: Must follow Conventional Commits (enforced by `.github/workflows/pr.yml`)
- **Checks**: All must pass - enforced lockfile install, format, analyze, test
- **Platforms**: Multi-platform builds run automatically (Linux, macOS, Windows)

### Lockfile and Supply-Chain Policy
- `pubspec.lock` is intentionally committed because this repository builds a CLI executable and release binaries.
- Use `dart pub get --enforce-lockfile` in CI, release workflows, and source-build verification. This fails when the lockfile is missing, out of sync with `pubspec.yaml`, or package content hashes do not match.
- Dependency updates should be isolated to dependency-specific PRs, usually from Dependabot. Review `pubspec.lock` changes alongside any `pubspec.yaml` changes.
- Do not broad-upgrade unrelated dependencies in feature or fix PRs unless needed for the task.
- CI build artifacts include the compiled binary, `pubspec.lock`, and `SHA256SUMS`.
- Release archives include the platform binary, `pubspec.lock`, `build-manifest.txt`, and `SHA256SUMS` so users can verify and reproduce builds from the tagged commit.

### Conventional Commits Format
Examples:
- `feat: add new command for X`
- `fix: resolve issue with Y`
- `chore: update dependencies`
- `docs: update README`

### Version Management
**IMPORTANT**: Update BOTH files when releasing:
1. `pubspec.yaml` - version field
2. `bin/raygun_cli.dart` - version constant

### Workflows
- **pr.yml**: Validates PR title format
- **main.yml**: Enforces the lockfile, runs tests, format check, analysis, builds binaries for all platforms, and uploads binaries with lockfile/checksums
- **release.yml**: On GitHub release, enforces the lockfile, builds zipped binaries, and includes lockfile/checksum/build-manifest files in each archive

## Development Workflow

### Local Testing
```bash
# Run CLI locally with arguments
dart run bin/raygun_cli.dart <command> <args>

# Use verbose flag for debug output
dart run bin/raygun_cli.dart -v sourcemap --help

# Set environment variables for testing
export RAYGUN_APP_ID=test-app-id
export RAYGUN_TOKEN=test-token
export RAYGUN_API_KEY=test-api-key
```

### Testing Workflow
1. Write/modify API client code
2. Add `@GenerateMocks([MyApi])` to test file
3. Run `dart run build_runner build` to generate mocks
4. Write tests using mock instances
5. Run `dart test` to verify

### Build for Distribution
```bash
# Compile for current platform
dart pub get --enforce-lockfile
dart compile exe bin/raygun_cli.dart -o raygun-cli

# Note: Cross-compilation not supported; use CI for other platforms
```

## Common Gotchas & Best Practices

### Validation Order
1. Always validate `--help` flag first before parsing other args
2. `ConfigProp.load()` throws `UsageException` if required config is missing
3. Check mandatory args before executing business logic

### File Operations
- Use `File.existsSync()` before file operations
- Throw descriptive exceptions if files don't exist
- Use `.split("/").last` to get filename from path

### Argument Parsing
- Use `command.wasParsed('flag')` to check if flag was provided
- Use `command['option']` to get option value
- Use `command.command?.name` to get subcommand name

### Async Patterns
- Await command operations; the CLI entry point handles usage errors and unexpected exceptions
- Always handle errors gracefully with user-friendly messages
- Use `Future<bool>` for operations that can succeed or fail

### String Conventions
- Always use single quotes for strings (Dart convention)
- Use string interpolation: `'Value: $variable'` or `'Value: ${expression}'`

## Quick Reference

### Command Examples
```bash
# Sourcemap upload (Flutter)
dart run bin/raygun_cli.dart sourcemap -p flutter \
  --uri=https://example.com/main.dart.js \
  --app-id=XXX --token=YYY

# Sourcemap upload (single file)
dart run bin/raygun_cli.dart sourcemap \
  --input-map=path/to/index.js.map \
  --uri=https://example.com/index.js \
  --app-id=XXX --token=YYY

# Symbols upload
dart run bin/raygun_cli.dart symbols upload \
  --path=app.android-arm64.symbols \
  --version=1.0.0 \
  --app-id=XXX --token=YYY

# Symbols list
dart run bin/raygun_cli.dart symbols list \
  --app-id=XXX --token=YYY

# Symbols delete
dart run bin/raygun_cli.dart symbols delete \
  --id=2c7a3u3 \
  --app-id=XXX --token=YYY

# Deployments tracking
dart run bin/raygun_cli.dart deployments \
  --version=1.0.0 \
  --token=YYY \
  --api-key=ZZZ \
  --scm-type=GitHub \
  --scm-identifier=abc123

# Proguard upload
dart run bin/raygun_cli.dart proguard \
  --app-id=XXX \
  --version=1.0.0 \
  --path=mapping.txt \
  --token=YYY \
  --overwrite

# iOS dSYM upload
dart run bin/raygun_cli.dart dsym \
  --app-id=XXX \
  --path=path/to/dsym.zip \
  --token=YYY
```

### Environment Variables
```bash
export RAYGUN_APP_ID=your-app-id
export RAYGUN_TOKEN=your-token
export RAYGUN_API_KEY=your-api-key
```

### `.env` Config File
The same keys are also read from a `.env` file in the current working directory
(or any parent directory, walking up to `$HOME`/`%USERPROFILE%`). When neither
`HOME` nor `USERPROFILE` is set (sandboxed CI runners, minimal containers),
discovery is restricted to CWD only — no upward walking. An explicit path can
always be passed with `--config-file=<path>`.

```env
# .env
RAYGUN_APP_ID=your-app-id
RAYGUN_TOKEN=your-token
RAYGUN_API_KEY=your-api-key
```

Resolution precedence: CLI argument > environment variable > `.env` file.
Empty (`KEY=`) and whitespace-only (`KEY=" "`) values at any tier are treated
as missing and fall through to the next source — this prevents opaque HTTP
4xx errors when a user has copied the example `.env` and forgotten to fill
in a value. Use `-v`/`--verbose` to print which source supplied each value.

A sample is committed at `example/.env.example`.

## Known TODOs & Future Improvements
- NodeJS sourcemap platform support (currently stubbed in sourcemap command)
- System package manager installations (brew, apt, etc.)

## Troubleshooting

### Mock Generation Issues
- Ensure `@GenerateMocks` annotation is present in test file
- Run `dart pub get --enforce-lockfile` to ensure dependencies are installed from the committed lockfile
- Clean and rebuild: `dart run build_runner clean && dart run build_runner build`

### Build Issues
- Ensure Dart SDK version matches `pubspec.yaml` requirement (^3.11.0)
- Run `dart pub get --enforce-lockfile` to verify the committed lockfile is usable
- For intentional dependency updates, update `pubspec.yaml` if needed, run `dart pub upgrade <package>`, and commit the resulting `pubspec.lock`
- Check that version in `bin/raygun_cli.dart` matches `pubspec.yaml`

### Test Failures
- Verify mocks are regenerated after API changes
- Check that mock behavior is properly stubbed with `when()`
- Ensure async tests use `async/await` or return Future
