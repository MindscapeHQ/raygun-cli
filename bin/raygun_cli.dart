import 'dart:io';

import 'package:args/args.dart';
import 'package:raygun_cli/raygun_cli.dart';
import 'package:raygun_cli/src/config_file.dart';
import 'package:raygun_cli/src/core/command_input.dart';
import 'package:raygun_cli/src/core/raygun_command.dart';

const String version = '2.1.0';

final List<RaygunCommand> commands = [
  sourcemapCommand,
  symbolsCommand,
  deploymentsCommand,
  proguardCommand,
  dsymCommand,
  breakpadCommand,
];

ArgParser buildParser() {
  final parser = ArgParser()
    ..addFlag(
      'help',
      abbr: 'h',
      negatable: false,
      help: 'Print this usage information.',
    )
    ..addFlag(
      'verbose',
      abbr: 'v',
      negatable: false,
      help: 'Show additional command output.',
    )
    ..addFlag('version', negatable: false, help: 'Print the tool version.')
    ..addOption(
      'config-file',
      help:
          'Path to a .env config file. If omitted, the CLI will look for a '
          '.env file in the current directory and parent directories.',
    );
  for (final command in commands) {
    parser.addCommand(command.name, command.buildParser());
  }
  return parser;
}

void printUsage(ArgParser argParser) {
  print('Raygun CLI: $version');
  print('');
  print('Usage: raygun-cli <command> <arguments>');
  print(argParser.usage);
  print('');
  print('Commands:');
  for (final command in argParser.commands.keys) {
    if (command == breakpadCommand.name) {
      print(
        '  $command    Upload Breakpad .sym, portable PDB or Windows PDB files',
      );
    } else {
      print('  $command');
    }
  }
  print('');
}

Future<void> main(List<String> arguments) async {
  final ArgParser argParser = buildParser();
  final ArgResults results;
  try {
    results = argParser.parse(arguments);
  } on ArgParserException catch (e) {
    // A missing separator can put the credential in the option name itself.
    final parsers = [argParser];
    for (final name in e.commands) {
      parsers.add(parsers.last.commands[name]!);
    }
    final known = parsers
        .expand((parser) => parser.options.values)
        .any(
          (option) =>
              e.argumentName == '--${option.name}' ||
              (option.abbr != null && e.argumentName == '-${option.abbr}'),
        );
    print(
      'Error: Invalid argument: ${known ? e.argumentName : 'unknown option'}',
    );
    if (e.argumentName == '--external-access-token') {
      print(
        'ProGuard, dSYM and Breakpad uploads require a personal access token with '
        'cr.symbols:write. Use --token or RAYGUN_TOKEN instead.',
      );
    }
    print('');
    printUsage(argParser);
    exitCode = 2;
    return;
  }

  final verbose = results.flag('verbose');
  if (results.flag('help') || arguments.isEmpty) {
    printUsage(argParser);
    return;
  }
  try {
    final command = results.command;
    if (results.flag('version')) {
      if (command != null || results.rest.isNotEmpty) {
        throw const UsageException('Use the global --version flag on its own.');
      }
      print('raygun-cli version: $version');
      return;
    }
    if (command == null) {
      throw const UsageException('Unknown or missing command.');
    }
    if (!command.flag('help')) {
      validateOptionValues(results);
      ConfigFile.setInstance(
        ConfigFile.load(
          explicitPath: results.option('config-file'),
          verbose: verbose,
        ),
      );
    }

    final handler = commands.firstWhere(
      (handler) => handler.name == command.name,
    );
    exitCode = await handler.execute(command, verbose) ? 0 : 1;
  } on UsageException catch (e) {
    print('Error: ${e.message}');
    print('');
    printUsage(argParser);
    exitCode = 2;
  } catch (e) {
    print('Error: $e');
    exitCode = 1;
  } finally {
    for (final client in [
      sourcemapCommand.api.httpClient,
      symbolsCommand.api.httpClient,
      deploymentsCommand.api.httpClient,
      proguardCommand.api.httpClient,
      dsymCommand.api.httpClient,
      breakpadCommand.api.httpClient,
    ]) {
      client.close();
    }
  }
}
