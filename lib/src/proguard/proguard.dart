import 'package:raygun_cli/src/proguard/proguard_api.dart';
import 'package:args/args.dart';
import 'package:raygun_cli/src/core/command_input.dart';
import '../config_props.dart';

class Proguard {
  final ArgResults command;
  final bool verbose;
  final ProguardApi api;

  Proguard({required this.command, required this.verbose, required this.api});

  Future<bool> upload() async {
    validateArguments(command);
    if (command.arguments.any((arg) => arg.startsWith('--no-overwrite='))) {
      throw const UsageException('Use --no-overwrite without a value');
    }
    final path = requireOption(command, 'path');
    final version = requireOption(command, 'version');
    final token = ConfigProp.token.load(command, verbose: verbose);
    final overwrite = command.flag('overwrite');
    final appId = ConfigProp.appId.load(command, verbose: verbose);

    if (verbose) {
      print('path: $path');
      print('version: $version');
      print('overwrite: $overwrite');
    }

    return api.uploadProguardMapping(
      appId: appId,
      token: token,
      path: path,
      version: version,
      overwrite: overwrite,
    );
  }
}
