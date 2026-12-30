import 'package:raygun_cli/src/dsym/dsym_api.dart';
import 'package:args/args.dart';
import 'package:raygun_cli/src/core/command_input.dart';
import '../config_props.dart';

class Dsym {
  final ArgResults command;
  final bool verbose;
  final DsymApi api;

  Dsym({required this.command, required this.verbose, required this.api});

  Future<bool> upload() async {
    final path = requireOption(command, 'path');
    final externalAccessToken = requireOption(command, 'external-access-token');
    final appId = ConfigProp.appId.load(command, verbose: verbose);

    if (verbose) {
      print('app-id: $appId');
      print('external-access-token: $externalAccessToken');
      print('path: $path');
    }

    final success = await api.uploadDsym(
      appId: appId,
      externalAccessToken: externalAccessToken,
      path: path,
    );

    return success;
  }
}
