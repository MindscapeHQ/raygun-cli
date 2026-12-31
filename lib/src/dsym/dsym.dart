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
    validateArguments(command);
    final path = requireOption(command, 'path');
    final token = ConfigProp.token.load(command, verbose: verbose);
    final appId = ConfigProp.appId.load(command, verbose: verbose);

    if (verbose) {
      print('app-id: $appId');
      print('path: $path');
    }

    return api.uploadDsym(appId: appId, token: token, path: path);
  }
}
