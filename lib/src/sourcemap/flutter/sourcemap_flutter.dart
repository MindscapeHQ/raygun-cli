import 'package:raygun_cli/src/config_props.dart';
import 'package:raygun_cli/src/core/command_input.dart';
import 'package:raygun_cli/src/sourcemap/sourcemap_base.dart';

/// Uploads a Flutter web sourcemap file to Raygun.
class SourcemapFlutter extends SourcemapBase {
  SourcemapFlutter({
    required super.command,
    required super.verbose,
    required super.api,
  });

  @override
  Future<bool> upload() async {
    if (command.option('uri') == null && command.option('base-uri') == null) {
      throw const UsageException('Provide either "uri" or "base-uri"');
    }
    final uri = command.wasParsed('uri')
        ? requireOption(command, 'uri')
        : '${requireOption(command, 'base-uri')}main.dart.js';
    requireHttpUrl(uri);
    final path = command.wasParsed('input-map')
        ? requireOption(command, 'input-map')
        : 'build/web/main.dart.js.map';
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
