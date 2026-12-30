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
    final path = requireOption(command, 'path');
    final version = requireOption(command, 'version');
    final externalAccessToken = requireOption(command, 'external-access-token');
    final overwrite = command.wasParsed('overwrite');
    final appId = ConfigProp.appId.load(command, verbose: verbose);

    if (verbose) {
      print('app-id: $appId');
      print('external-access-token: $externalAccessToken');
      print('path: $path');
      print('version: $version');
      print('overwrite: $overwrite');
    }

    final success = await api.uploadProguardMapping(
      appId: appId,
      externalAccessToken: externalAccessToken,
      path: path,
      version: version,
      overwrite: overwrite,
    );

    return success;
  }
}
