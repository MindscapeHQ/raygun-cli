import 'package:args/args.dart';
import 'package:raygun_cli/src/config_props.dart';
import 'package:raygun_cli/src/core/command_input.dart';
import 'package:raygun_cli/src/core/raygun_command.dart';
import 'package:raygun_cli/src/sourcemap/flutter/sourcemap_flutter.dart';
import 'package:raygun_cli/src/sourcemap/node/sourcemap_node.dart';
import 'package:raygun_cli/src/sourcemap/sourcemap_api.dart';
import 'package:raygun_cli/src/sourcemap/sourcemap_single_file.dart';

/// Default sourcemap command wired to the production Raygun API client.
final SourcemapCommand sourcemapCommand = SourcemapCommand(
  api: SourcemapApi.create(),
);

/// CLI command that uploads JavaScript sourcemaps to Raygun.
class SourcemapCommand extends RaygunCommand {
  /// Creates a sourcemap command that sends requests through [api].
  const SourcemapCommand({required this.api});

  /// API client used to upload sourcemaps.
  final SourcemapApi api;

  /// Name used to invoke this command from the top-level CLI parser.
  @override
  String get name => 'sourcemap';

  /// Builds the argument parser for sourcemap upload options.
  @override
  ArgParser buildParser() {
    return ArgParser()
      ..addFlag(
        'help',
        abbr: 'h',
        negatable: false,
        help: 'Print sourcemap usage information.',
      )
      ..addOption('app-id', help: 'Raygun application ID')
      ..addOption('token', help: 'Raygun access token')
      ..addOption(
        'platform',
        abbr: 'p',
        help: 'Specify project platform. Supported: flutter',
      )
      ..addOption(
        'uri',
        help: 'Application URI (e.g. https://localhost:3000/main.dart.js)',
      )
      ..addOption(
        'base-uri',
        help:
            'Flutter only: directory containing main.dart.js instead of --uri',
      )
      ..addOption('input-map', abbr: 'i', help: 'Single sourcemap file')
      ..addOption('src', abbr: 's', hide: true)
      ..addCommand(
        'bulk-upload',
        ArgParser()
          ..addOption('path', help: 'Path to the source maps/source files ZIP')
          ..addOption(
            'url-map',
            help: 'Path to the JSON filename-to-URL array',
          ),
      );
  }

  /// Executes the sourcemap command without terminating the process.
  @override
  Future<bool> execute(ArgResults command, bool verbose) =>
      run(command: command, verbose: verbose);

  /// Runs the sourcemap upload workflow and returns whether it succeeded.
  Future<bool> run({required ArgResults command, required bool verbose}) async {
    if (command.wasParsed('help')) {
      _printUsage(command);
      return true;
    }

    validateArguments(command);
    final bulkCommand = command.command;
    if (bulkCommand?.name == 'bulk-upload') {
      for (final option in [
        'platform',
        'uri',
        'base-uri',
        'input-map',
        'src',
      ]) {
        if (command.wasParsed(option)) {
          throw UsageException('--$option cannot be used with bulk-upload');
        }
      }
      final path = bulkCommand!.option('path');
      final urlMapPath = bulkCommand.option('url-map');
      if (path == null ||
          path.trim().isEmpty ||
          urlMapPath == null ||
          urlMapPath.trim().isEmpty) {
        throw const UsageException('bulk-upload requires --path and --url-map');
      }
      return api.uploadBulkSourcemaps(
        appId: ConfigProp.appId.load(command, verbose: verbose),
        token: ConfigProp.token.load(command, verbose: verbose),
        path: path,
        urlMapPath: urlMapPath,
      );
    }

    final platform = command.option('platform');
    if (platform == 'node') {
      return SourcemapNode(
        command: command,
        verbose: verbose,
        api: api,
      ).upload();
    }
    if (command.wasParsed('src')) {
      throw const UsageException(
        'Use bulk-upload to include source files instead of --src',
      );
    }
    switch (platform) {
      case null:
        if (command.wasParsed('base-uri')) {
          throw const UsageException('--base-uri requires --platform=flutter');
        }
        return SourcemapSingleFile(
          command: command,
          verbose: verbose,
          api: api,
        ).upload();
      case 'flutter':
        if (command.wasParsed('uri') && command.wasParsed('base-uri')) {
          throw const UsageException(
            'Choose either --uri or --base-uri, not both',
          );
        }
        return SourcemapFlutter(
          command: command,
          verbose: verbose,
          api: api,
        ).upload();
      default:
        throw const UsageException('Unsupported platform');
    }
  }

  void _printUsage(ArgResults command) {
    final parser = buildParser();
    if (command.command?.name == 'bulk-upload') {
      print(
        'Usage: raygun-cli sourcemap bulk-upload --path=<zip> '
        '--url-map=<json> [--app-id=<id>] [--token=<token>]',
      );
      print(parser.commands['bulk-upload']!.usage);
      print(
        'Use --app-id and --token, RAYGUN_APP_ID and RAYGUN_TOKEN, '
        'or a .env file. The token needs cr.source-maps:write.',
      );
    } else {
      print('Usage: raygun-cli sourcemap [bulk-upload] <arguments>');
      print(parser.usage);
      print('Subcommands: bulk-upload (upload a ZIP and JSON URL map)');
    }
  }
}
