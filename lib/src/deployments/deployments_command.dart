import 'package:args/args.dart';
import 'package:raygun_cli/src/core/raygun_command.dart';
import 'package:raygun_cli/src/deployments/deployments.dart';
import 'package:raygun_cli/src/deployments/deployments_api.dart';

/// Default deployments command wired to the production Raygun API client.
final DeploymentsCommand deploymentsCommand = DeploymentsCommand(
  api: DeploymentsApi.create(),
);

/// CLI command that records a deployment in Raygun.
class DeploymentsCommand extends RaygunCommand {
  /// Creates a deployments command that sends requests through [api].
  const DeploymentsCommand({required this.api});

  /// API client used to create deployment records.
  final DeploymentsApi api;

  /// Name used to invoke this command from the top-level CLI parser.
  @override
  String get name => 'deployments';

  /// Builds the argument parser for deployment notification options.
  @override
  ArgParser buildParser() {
    return ArgParser()
      ..addFlag(
        'help',
        abbr: 'h',
        negatable: false,
        help: 'Print deployments usage information',
      )
      ..addOption(
        'app-id',
        help: 'Raygun application ID (RAYGUN_APP_ID, recommended)',
      )
      ..addOption(
        'api-key',
        help: 'Alternative application API key (RAYGUN_API_KEY)',
      )
      ..addOption(
        'token',
        help: 'Personal access token with deployments:write (RAYGUN_TOKEN)',
      )
      ..addOption(
        'version',
        mandatory: true,
        help:
            'Version of the software you are deploying and want Raygun to know about',
      )
      ..addOption(
        'scm-type',
        mandatory: false,
        allowed: ['GitHub', 'Bitbucket', 'GitLab', 'AzureDevOps'],
        help:
            'Type of the source control management system you are deploying from - if provided, one of [GitHub, Bitbucket, GitLab, AzureDevOps]',
      )
      ..addOption(
        'scm-identifier',
        mandatory: false,
        help: 'Commit that this deployment is based on',
      )
      ..addOption(
        'owner-name',
        mandatory: false,
        help: 'Name of the person deploying the software',
      )
      ..addOption(
        'email-address',
        mandatory: false,
        help: 'Email address of the person deploying the software',
      )
      ..addOption('comment', mandatory: false, help: 'Deployment comment');
  }

  /// Executes the deployment command without terminating the process.
  @override
  Future<bool> execute(ArgResults command, bool verbose) async {
    if (command.wasParsed('help')) {
      print('Usage: raygun-cli $name <arguments>');
      print(buildParser().usage);
      print(
        'Choose --app-id or --api-key. Without an explicit target, the CLI '
        'uses the configured API key first, then the application ID.',
      );
      return true;
    }

    return Deployments(
      command: command,
      verbose: verbose,
      deploymentsApi: api,
    ).notify();
  }
}
