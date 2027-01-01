import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:mockito/mockito.dart' show Fake;
import 'package:path/path.dart' as p;
import 'package:raygun_cli/src/config_file.dart';
import 'package:raygun_cli/src/core/command_input.dart';
import 'package:test/test.dart';

/// Simulates an editor replacing the file immediately after a read.
class _ReplacingFile extends Fake implements File {
  _ReplacingFile(this.file, this.replacement);

  final File file;
  final String replacement;

  @override
  File get absolute => this;

  @override
  String get path => file.path;

  @override
  bool existsSync() => file.existsSync();

  @override
  RandomAccessFile openSync({FileMode mode = FileMode.read}) =>
      file.openSync(mode: mode);

  @override
  String resolveSymbolicLinksSync() => file.resolveSymbolicLinksSync();

  @override
  List<String> readAsLinesSync({Encoding encoding = utf8}) {
    final lines = file.readAsLinesSync(encoding: encoding);
    file.writeAsStringSync(replacement);
    return lines;
  }
}

void main() {
  group('ConfigFile', () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('raygun_cli_cfgfile_test_');
      ConfigFile.resetForTest();
    });

    tearDown(() {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      ConfigFile.resetForTest();
    });

    /// Writes a `.env` file in [dir] with the given [contents] and returns
    /// the absolute path.
    String writeEnv(Directory dir, String contents) {
      final file = File(p.join(dir.path, ConfigFile.fileName));
      file.writeAsStringSync(contents);
      return file.absolute.path;
    }

    group('discovery', () {
      test('returns empty when no .env exists anywhere', () {
        final cfg = ConfigFile.load(
          startDir: tempDir.path,
          stopDir: tempDir.path,
        );
        expect(cfg.path, isNull);
        expect(cfg['ANYTHING'], isNull);
      });

      test('loads .env from current directory', () {
        final envPath = writeEnv(tempDir, 'RAYGUN_APP_ID=abc123\n');
        final cfg = ConfigFile.load(
          startDir: tempDir.path,
          stopDir: tempDir.path,
        );
        expect(cfg.path, envPath);
        expect(cfg['RAYGUN_APP_ID'], 'abc123');
      });

      test('walks up parent directories to find .env', () {
        final envPath = writeEnv(tempDir, 'RAYGUN_TOKEN=tok\n');
        final nested = Directory(p.join(tempDir.path, 'a', 'b', 'c'))
          ..createSync(recursive: true);

        final cfg = ConfigFile.load(
          startDir: nested.path,
          stopDir: tempDir.path,
        );
        expect(cfg.path, envPath);
        expect(cfg['RAYGUN_TOKEN'], 'tok');
      });

      test('does not escape stopDir boundary when walking up', () {
        // .env lives in a sibling above stopDir — must NOT be discovered.
        writeEnv(tempDir, 'RAYGUN_API_KEY=secret\n');
        final stopDir = Directory(p.join(tempDir.path, 'project'))
          ..createSync();
        final start = Directory(p.join(stopDir.path, 'sub'))..createSync();

        final cfg = ConfigFile.load(
          startDir: start.path,
          stopDir: stopDir.path,
        );
        expect(cfg.path, isNull);
        expect(cfg['RAYGUN_API_KEY'], isNull);
      });

      test('discovers .env exactly at stopDir boundary', () {
        final envPath = writeEnv(tempDir, 'RAYGUN_APP_ID=at-boundary\n');
        final start = Directory(p.join(tempDir.path, 'sub', 'sub2'))
          ..createSync(recursive: true);

        final cfg = ConfigFile.load(
          startDir: start.path,
          stopDir: tempDir.path,
        );
        expect(cfg.path, envPath);
        expect(cfg['RAYGUN_APP_ID'], 'at-boundary');
      });

      test('finds the closest .env when multiple exist in the chain', () {
        writeEnv(tempDir, 'RAYGUN_APP_ID=outer\n');
        final inner = Directory(p.join(tempDir.path, 'inner'))..createSync();
        writeEnv(inner, 'RAYGUN_APP_ID=inner\n');

        final cfg = ConfigFile.load(
          startDir: inner.path,
          stopDir: tempDir.path,
        );
        expect(cfg['RAYGUN_APP_ID'], 'inner');
      });
    });

    // -----------------------------------------------------------------
    // Discovery when HOME / USERPROFILE is unset (sandboxed containers,
    // some CI runners). Without a home boundary, an unbounded walk would
    // pick up a stray /.env or /etc/.env — we deliberately restrict
    // discovery to the start directory only in that case.
    // -----------------------------------------------------------------
    group('discovery without HOME', () {
      test('finds .env in start directory when HOME/USERPROFILE unset', () {
        final envPath = writeEnv(tempDir, 'RAYGUN_APP_ID=cwd-only\n');
        final cfg = ConfigFile.load(
          startDir: tempDir.path,
          environmentOverride: const {}, // simulate no HOME / USERPROFILE
        );
        expect(cfg.path, envPath);
        expect(cfg['RAYGUN_APP_ID'], 'cwd-only');
      });

      test(
        'does NOT walk to parent directories when HOME/USERPROFILE unset',
        () {
          // .env lives one level above start dir. With no home boundary,
          // discovery must NOT find it (regression for the unbounded-walk
          // bug flagged in PR #62 review).
          writeEnv(tempDir, 'RAYGUN_APP_ID=parent-leaks\n');
          final start = Directory(p.join(tempDir.path, 'sub'))..createSync();

          final cfg = ConfigFile.load(
            startDir: start.path,
            environmentOverride: const {},
          );
          expect(cfg.path, isNull);
          expect(cfg['RAYGUN_APP_ID'], isNull);
        },
      );

      test('empty HOME string is treated the same as unset', () {
        writeEnv(tempDir, 'RAYGUN_APP_ID=parent-leaks\n');
        final start = Directory(p.join(tempDir.path, 'sub'))..createSync();

        final cfg = ConfigFile.load(
          startDir: start.path,
          environmentOverride: const {'HOME': ''},
        );
        expect(cfg.path, isNull);
      });

      test('USERPROFILE is honored as a fallback for HOME', () {
        // Simulating Windows: only USERPROFILE is set. Discovery should
        // still walk up to that boundary.
        final envPath = writeEnv(tempDir, 'RAYGUN_APP_ID=found\n');
        final start = Directory(p.join(tempDir.path, 'a', 'b'))
          ..createSync(recursive: true);

        final cfg = ConfigFile.load(
          startDir: start.path,
          environmentOverride: {'USERPROFILE': tempDir.path},
        );
        expect(cfg.path, envPath);
      });

      for (final home in ['', '  ']) {
        test('uses USERPROFILE when HOME is "$home"', () {
          final envPath = writeEnv(tempDir, 'RAYGUN_APP_ID=found\n');
          final start = Directory(p.join(tempDir.path, 'sub'))..createSync();
          final cfg = ConfigFile.load(
            startDir: start.path,
            environmentOverride: {'HOME': home, 'USERPROFILE': tempDir.path},
          );
          expect(cfg.path, envPath);
        });
      }

      test(
        'verbose mode prints the "restricting to current directory" hint',
        () {
          final logs = <String>[];
          runZoned(
            () {
              ConfigFile.load(
                startDir: tempDir.path,
                environmentOverride: const {},
                verbose: true,
              );
            },
            zoneSpecification: ZoneSpecification(
              print: (_, _, _, line) => logs.add(line),
            ),
          );
          expect(
            logs.any(
              (l) => l.contains(
                'HOME/USERPROFILE not set; restricting .env discovery '
                'to current directory',
              ),
            ),
            isTrue,
          );
        },
      );
    });

    group('explicit --config-file path', () {
      test('honors explicit path even if a closer .env exists', () {
        // closer .env in CWD has different value
        writeEnv(tempDir, 'RAYGUN_APP_ID=from-cwd\n');
        // explicit override file elsewhere
        final overrideDir = Directory.systemTemp.createTempSync('cfgoverride_');
        try {
          final overridePath = p.join(overrideDir.path, 'custom.env');
          File(overridePath).writeAsStringSync('RAYGUN_APP_ID=from-override\n');

          final cfg = ConfigFile.load(
            explicitPath: overridePath,
            startDir: tempDir.path,
            stopDir: tempDir.path,
          );
          expect(cfg.path, p.absolute(overridePath));
          expect(cfg['RAYGUN_APP_ID'], 'from-override');
        } finally {
          overrideDir.deleteSync(recursive: true);
        }
      });

      test('follows a symlink before resolving the parent directory', () {
        final target = Directory(p.join(tempDir.path, 'target'))..createSync();
        final nested = Directory(p.join(target.path, 'nested'))..createSync();
        final link = Link(p.join(tempDir.path, 'link'))
          ..createSync(nested.path);
        writeEnv(tempDir, 'RAYGUN_APP_ID=wrong');
        writeEnv(target, 'RAYGUN_APP_ID=expected');

        final path = p.join(link.path, '..', '.env');
        expect(File(path).readAsStringSync(), 'RAYGUN_APP_ID=expected');
        expect(
          ConfigFile.load(explicitPath: path)['RAYGUN_APP_ID'],
          'expected',
        );
      }, skip: Platform.isWindows);

      test('exits with code 2 when explicit path is missing', () async {
        final result = await Process.run(Platform.resolvedExecutable, [
          'run',
          'bin/raygun_cli.dart',
          '--config-file=/definitely/does/not/exist.env',
          'deployments',
          '--version=1.0.0',
        ]);
        expect(result.exitCode, 2);
        expect(result.stdout, contains('Error: --config-file points to'));
      }, timeout: const Timeout(Duration(seconds: 60)));
    });

    group('parsing', () {
      const original = 'RAYGUN_API_KEY=original-key\n';
      const duplicate = '${original}RAYGUN_API_KEY=\n';

      ConfigFile loadDuringReplacement(String first, String second) {
        final path = writeEnv(tempDir, first);
        final file = _ReplacingFile(File(path), second);
        return IOOverrides.runZoned(
          () => ConfigFile.load(explicitPath: path),
          createFile: (_) => file,
        );
      }

      test('rejects duplicates even if the file changes after reading', () {
        expect(
          () => loadDuringReplacement(duplicate, original),
          throwsA(
            isA<UsageException>().having(
              (e) => e.message,
              'message',
              contains('Define RAYGUN_API_KEY only once'),
            ),
          ),
        );
      });

      test('uses the validated contents if the file changes after reading', () {
        final config = loadDuringReplacement(original, duplicate);
        expect(config['RAYGUN_API_KEY'], 'original-key');
      });

      test('returns null for unknown keys', () {
        writeEnv(tempDir, 'RAYGUN_APP_ID=abc\n');
        final cfg = ConfigFile.load(
          startDir: tempDir.path,
          stopDir: tempDir.path,
        );
        expect(cfg['NOT_PRESENT'], isNull);
      });

      test('reads double-quoted values with spaces', () {
        writeEnv(tempDir, 'RAYGUN_TOKEN="tok with spaces"\n');
        final cfg = ConfigFile.load(
          startDir: tempDir.path,
          stopDir: tempDir.path,
        );
        expect(cfg['RAYGUN_TOKEN'], 'tok with spaces');
      });

      test('reads single-quoted values with spaces', () {
        writeEnv(tempDir, "RAYGUN_TOKEN='single quoted value'\n");
        final cfg = ConfigFile.load(
          startDir: tempDir.path,
          stopDir: tempDir.path,
        );
        expect(cfg['RAYGUN_TOKEN'], 'single quoted value');
      });

      test('ignores whole-line # comments', () {
        writeEnv(
          tempDir,
          '# this is a comment\nRAYGUN_APP_ID=abc\n# another comment\n',
        );
        final cfg = ConfigFile.load(
          startDir: tempDir.path,
          stopDir: tempDir.path,
        );
        expect(cfg['RAYGUN_APP_ID'], 'abc');
      });

      test('ignores blank lines', () {
        writeEnv(tempDir, '\n\nRAYGUN_APP_ID=abc\n\n\nRAYGUN_TOKEN=tok\n\n');
        final cfg = ConfigFile.load(
          startDir: tempDir.path,
          stopDir: tempDir.path,
        );
        expect(cfg['RAYGUN_APP_ID'], 'abc');
        expect(cfg['RAYGUN_TOKEN'], 'tok');
      });

      test('tolerates `export KEY=value` syntax', () {
        writeEnv(tempDir, 'export RAYGUN_APP_ID=exported-app\n');
        final cfg = ConfigFile.load(
          startDir: tempDir.path,
          stopDir: tempDir.path,
        );
        expect(cfg['RAYGUN_APP_ID'], 'exported-app');
      });

      test('preserves UTF-8 / multibyte characters', () {
        writeEnv(tempDir, 'RAYGUN_TOKEN=héllo-世界-🎉\n');
        final cfg = ConfigFile.load(
          startDir: tempDir.path,
          stopDir: tempDir.path,
        );
        expect(cfg['RAYGUN_TOKEN'], 'héllo-世界-🎉');
      });

      test('parses multiple keys from a realistic .env', () {
        writeEnv(tempDir, '''
# Raygun config
RAYGUN_APP_ID=app-id-123
RAYGUN_TOKEN="pat_xyz with spaces"
export RAYGUN_API_KEY=apikey-789
''');
        final cfg = ConfigFile.load(
          startDir: tempDir.path,
          stopDir: tempDir.path,
        );
        expect(cfg['RAYGUN_APP_ID'], 'app-id-123');
        expect(cfg['RAYGUN_TOKEN'], 'pat_xyz with spaces');
        expect(cfg['RAYGUN_API_KEY'], 'apikey-789');
      });

      test('lines without `=` are silently ignored', () {
        writeEnv(tempDir, 'NOT_A_KV_LINE\nRAYGUN_APP_ID=valid\n');
        final cfg = ConfigFile.load(
          startDir: tempDir.path,
          stopDir: tempDir.path,
        );
        expect(cfg['NOT_A_KV_LINE'], isNull);
        expect(cfg['RAYGUN_APP_ID'], 'valid');
      });

      test('empty value `KEY=` is passed through as empty string', () {
        // dotenv stores empty strings; ConfigFile is a thin wrapper and
        // returns them faithfully. The "empty == missing" rule lives in
        // ConfigProp.load (see config_props_test.dart) so callers can still
        // distinguish "key absent from file" (null) from "key present but
        // blank" ('').
        writeEnv(tempDir, 'RAYGUN_APP_ID=\n');
        final cfg = ConfigFile.load(
          startDir: tempDir.path,
          stopDir: tempDir.path,
        );
        expect(cfg['RAYGUN_APP_ID'], '');
      });
    });

    group('singleton + setInstance', () {
      test('setInstance overrides discovery', () {
        writeEnv(tempDir, 'RAYGUN_APP_ID=from-disk\n');

        final injected = ConfigFile.load(
          startDir: tempDir.path,
          stopDir: tempDir.path,
        );
        ConfigFile.setInstance(injected);

        expect(ConfigFile.instance['RAYGUN_APP_ID'], 'from-disk');
      });

      test('resetForTest clears the cached singleton', () {
        ConfigFile.setInstance(ConfigFile.empty());
        expect(ConfigFile.instance['ANY'], isNull);
        ConfigFile.resetForTest();
        // Subsequent access triggers fresh discovery; with no .env, returns
        // an empty instance again. We don't assert on path because it
        // depends on the test runner's CWD.
        expect(ConfigFile.instance, isA<ConfigFile>());
      });

      test('empty() instance has no values and null path', () {
        final cfg = ConfigFile.empty();
        expect(cfg.path, isNull);
        expect(cfg['ANY'], isNull);
      });
    });
  });
}
