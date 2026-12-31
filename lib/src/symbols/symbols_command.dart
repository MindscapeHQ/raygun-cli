import 'package:args/args.dart';
import 'package:raygun_cli/src/config_props.dart';
import 'package:raygun_cli/src/core/command_input.dart';
import 'package:raygun_cli/src/core/raygun_command.dart';
import 'package:raygun_cli/src/symbols/symbols_api.dart';

/// Default Flutter symbols command wired to the production Raygun API client.
final SymbolsCommand symbolsCommand = SymbolsCommand(api: SymbolsApi.create());

/// CLI command that uploads, lists, and deletes Flutter obfuscation symbols.
class SymbolsCommand extends RaygunCommand {
  /// Creates a symbols command that sends requests through [api].
  const SymbolsCommand({required this.api});

  /// API client used to manage symbols files.
  final SymbolsApi api;

  /// Name used to invoke this command from the top-level CLI parser.
  @override
  String get name => 'symbols';

  /// Executes the symbols command without terminating the process.
  @override
  Future<bool> execute(ArgResults command, bool verbose) async {
    if (command.wasParsed('help')) {
      print('Usage: raygun-cli $name (upload|list|delete) <arguments>');
      print(buildParser().usage);
      return true;
    }
    return run(
      command: command,
      appId: ConfigProp.appId.load(command, verbose: verbose),
      token: ConfigProp.token.load(command, verbose: verbose),
    );
  }

  /// Runs the selected symbols subcommand and returns whether it succeeded.
  Future<bool> run({
    required ArgResults command,
    required String appId,
    required String token,
  }) async {
    validateArguments(command);
    // Embedders can pass an app ID directly without resolving ConfigProp.appId.
    ConfigProp.validateIdentifier(appId, command);
    final subcommand = command.command?.name;
    final options = command.options;
    if (subcommand != 'delete' && options.contains('id')) {
      throw const UsageException('--id requires symbols delete');
    }
    if (subcommand != 'upload' &&
        (options.contains('path') || options.contains('version'))) {
      throw const UsageException('--path and --version require symbols upload');
    }
    if (subcommand == 'upload') {
      final path = requireOption(command, 'path');
      final version = requireOption(command, 'version');
      return api.uploadSymbols(
        appId: appId,
        token: token,
        path: path,
        version: version,
      );
    }

    if (subcommand == 'list') {
      return api.listSymbols(appId: appId, token: token);
    }

    if (subcommand == 'delete') {
      final id = requireOption(command, 'id');
      ConfigProp.validateIdentifier(id, command);
      return api.deleteSymbols(appId: appId, token: token, id: id);
    }

    throw const UsageException(
      'Specify a symbols subcommand: upload, list or delete',
    );
  }

  /// Builds the argument parser for symbols upload, list, and delete options.
  @override
  ArgParser buildParser() {
    return ArgParser()
      ..addFlag(
        'help',
        abbr: 'h',
        negatable: false,
        help: 'Print $name usage information.',
      )
      ..addOption('app-id', help: 'Raygun application ID')
      ..addOption('token', help: 'Raygun access token')
      ..addOption('path', help: 'Path to symbols file, used in upload')
      ..addOption('version', help: 'App version, used in upload')
      ..addOption('id', help: 'Symbol ID, used in delete')
      ..addCommand('upload')
      ..addCommand('list')
      ..addCommand('delete');
  }
}
