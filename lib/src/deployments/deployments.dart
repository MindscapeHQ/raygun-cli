import 'package:args/args.dart';
import 'package:raygun_cli/src/core/command_input.dart';
import 'package:raygun_cli/src/deployments/deployments_api.dart';
import '../config_props.dart';

/// Deployments command
class Deployments {
  final ArgResults command;
  final bool verbose;
  final DeploymentsApi deploymentsApi;

  Deployments({
    required this.command,
    required this.verbose,
    required this.deploymentsApi,
  });

  /// Notifies Raygun that a new deployment has been made.
  Future<bool> notify() async {
    validateArguments(command);
    final version = requireOption(command, 'version');
    final ownerName = command.option('owner-name');
    final emailAddress = command.option('email-address');
    final comment = command.option('comment');
    final scmIdentifier = command.option('scm-identifier');
    final scmType = command.option('scm-type');
    for (final target in [ConfigProp.appId, ConfigProp.apiKey]) {
      final selected = command.option(target.name);
      if (target.argumentValues(command).any((value) => value != selected)) {
        throw UsageException('Conflicting values for --${target.name}');
      }
    }
    final explicitId = command.option('app-id')?.trim().isNotEmpty ?? false;
    if (explicitId && (command.option('api-key')?.trim().isNotEmpty ?? false)) {
      throw const UsageException(
        'Choose either --app-id or --api-key, not both',
      );
    }

    // Preserve the deployment target of pipelines that already configure both.
    final apiKey = explicitId
        ? null
        : ConfigProp.apiKey.loadOptional(command, verbose: verbose);
    final appId = apiKey == null
        ? ConfigProp.appId.loadOptional(command, verbose: verbose)
        : null;
    if (appId == null && apiKey == null) {
      throw const UsageException(
        'Missing deployment target. Provide --app-id or --api-key, or set '
        'RAYGUN_APP_ID or RAYGUN_API_KEY in the environment or a .env config file. '
        'Empty or whitespace-only values are treated as missing.',
      );
    }
    if (appId != null) {
      for (final candidate in ConfigProp.apiKey.allValues(command)) {
        final key = candidate?.trim();
        if (key != null && key.isNotEmpty && appId.contains(key)) {
          throw const UsageException('--app-id contains a Raygun API key');
        }
      }
    }
    final token = ConfigProp.token.load(command, verbose: verbose);

    validateDeploymentMetadata(
      [version, ownerName, emailAddress, comment, scmIdentifier, scmType],
      ConfigProp.token
          .allValues(command)
          .followedBy(ConfigProp.apiKey.allValues(command)),
    );

    if (verbose) {
      print('version: $version');
      print('owner-name: $ownerName');
      print('email-address: $emailAddress');
      print('comment: $comment');
      print('scm-identifier: $scmIdentifier');
      print('scm-type: $scmType');
    }

    final success = await deploymentsApi.createDeployment(
      token: token,
      appId: appId,
      apiKey: apiKey,
      version: version,
      ownerName: ownerName,
      emailAddress: emailAddress,
      comment: comment,
      scmIdentifier: scmIdentifier,
      scmType: scmType,
    );

    if (success) {
      print('Deployment created successfully');
      return true;
    } else {
      print('Failed to create deployment');
      return false;
    }
  }
}
