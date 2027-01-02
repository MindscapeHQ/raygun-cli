import 'package:raygun_cli/raygun_cli.dart';

// Run the equivalent of `raygun-cli symbols --help` without credentials.
Future<void> main() async {
  final options = symbolsCommand.buildParser().parse(['--help']);
  await symbolsCommand.execute(options, false);
}
