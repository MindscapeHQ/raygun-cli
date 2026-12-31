import 'package:args/args.dart';
import 'package:raygun_cli/src/core/raygun_command.dart';
import 'package:raygun_cli/src/proguard/proguard.dart';
import 'package:raygun_cli/src/proguard/proguard_api.dart';

/// Default ProGuard/R8 command wired to the production Raygun API client.
final ProguardCommand proguardCommand = ProguardCommand(
  api: ProguardApi.create(),
);

/// CLI command that uploads Android ProGuard/R8 mapping files to Raygun.
class ProguardCommand extends RaygunCommand {
  /// Creates a ProGuard/R8 command that sends requests through [api].
  const ProguardCommand({required this.api});

  /// API client used to upload mapping files.
  final ProguardApi api;

  /// Name used to invoke this command from the top-level CLI parser.
  @override
  String get name => 'proguard';

  /// Builds the argument parser for ProGuard/R8 upload options.
  @override
  ArgParser buildParser() {
    return ArgParser()
      ..addFlag(
        'help',
        abbr: 'h',
        negatable: false,
        help: 'Print proguard usage information',
      )
      ..addOption('app-id', mandatory: true, help: 'Raygun application ID')
      ..addOption(
        'token',
        mandatory: true,
        help:
            'Raygun personal access token with cr.symbols:write (RAYGUN_TOKEN)',
      )
      ..addOption(
        'path',
        mandatory: true,
        help: 'Path to the ProGuard/R8 mapping file',
      )
      ..addOption(
        'version',
        mandatory: true,
        help: 'Version of the app this mapping file is for',
      )
      ..addFlag(
        'overwrite',
        defaultsTo: false,
        help: 'Overwrite existing mapping file if one exists for this version',
      );
  }

  /// Executes the ProGuard/R8 upload without terminating the process.
  @override
  Future<bool> execute(ArgResults command, bool verbose) async {
    if (command.wasParsed('help')) {
      print('Usage: raygun-cli $name <arguments>');
      print(buildParser().usage);
      return true;
    }

    return Proguard(command: command, verbose: verbose, api: api).upload();
  }
}
