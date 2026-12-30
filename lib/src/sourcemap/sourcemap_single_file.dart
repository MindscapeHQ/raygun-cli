import 'package:raygun_cli/src/config_props.dart';
import 'package:raygun_cli/src/core/command_input.dart';
import 'package:raygun_cli/src/sourcemap/sourcemap_base.dart';

/// Uploads a single sourcemap file to Raygun.
class SourcemapSingleFile extends SourcemapBase {
  SourcemapSingleFile({
    required super.command,
    required super.verbose,
    required super.api,
  });

  @override
  Future<bool> upload() async {
    final uri = requireOption(command, 'uri');
    requireHttpUrl(uri);
    final path = requireOption(command, 'input-map');

    final appId = ConfigProp.appId.load(command, verbose: verbose);
    final token = ConfigProp.token.load(command, verbose: verbose);

    if (verbose) {
      print('app-id: $appId');
      print('token: $token');
      print('input-map: $path');
      print('uri: $uri');
    }

    return await api.uploadSourcemap(
      appId: appId,
      token: token,
      path: path,
      uri: uri,
    );
  }
}
