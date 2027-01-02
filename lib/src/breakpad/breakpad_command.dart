import 'package:args/args.dart';
import 'package:raygun_cli/src/breakpad/breakpad_api.dart';
import 'package:raygun_cli/src/config_props.dart';
import 'package:raygun_cli/src/core/command_input.dart';
import 'package:raygun_cli/src/core/raygun_command.dart';

/// Default command for Raygun's Breakpad endpoint.
final BreakpadCommand breakpadCommand = BreakpadCommand(
  api: BreakpadApi.create(),
);

/// Uploads a Breakpad, portable PDB or Windows PDB file.
class BreakpadCommand extends RaygunCommand {
  const BreakpadCommand({required this.api});

  final BreakpadApi api;

  @override
  String get name => 'breakpad';

  @override
  ArgParser buildParser() => ArgParser()
    ..addFlag(
      'help',
      abbr: 'h',
      negatable: false,
      help: 'Print breakpad usage information',
    )
    ..addOption('app-id', help: 'Raygun application ID (RAYGUN_APP_ID)')
    ..addOption(
      'token',
      help: 'Raygun personal access token with cr.symbols:write (RAYGUN_TOKEN)',
    )
    ..addOption(
      'path',
      mandatory: true,
      help: 'Path to a Breakpad .sym or a portable or Windows .pdb file',
    );

  @override
  Future<bool> execute(ArgResults command, bool verbose) async {
    if (command.flag('help')) {
      print('Usage: raygun-cli $name <arguments>');
      print(buildParser().usage);
      return true;
    }

    validateArguments(command);
    final path = requireOption(command, 'path');
    requireConsistentOption(command, 'path');
    requireConsistentOption(command, 'app-id');
    final token = ConfigProp.token.load(command, verbose: verbose);
    final appId = ConfigProp.appId.load(command, verbose: verbose);
    rejectCredentials('--app-id', [
      appId,
    ], ConfigProp.apiKey.allValues(command));
    rejectCredentials('--path', [path], ConfigProp.credentials(command));
    return api.upload(path: path, token: token, appId: appId);
  }
}
