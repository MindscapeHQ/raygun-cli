import 'package:args/args.dart';

abstract class RaygunCommand {
  const RaygunCommand();

  String get name;

  /// Returns whether the command succeeded, without terminating the process.
  ///
  /// Invalid input throws a UsageException; operation failures return false.
  Future<bool> execute(ArgResults command, bool verbose);

  ArgParser buildParser();
}
