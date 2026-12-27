import 'exit_codes.dart';

/// An error carrying one of the stable plan error codes.
class WireError implements Exception {
  final String code;
  final String message;
  final String? approval;
  final int? exitCodeOverride;

  const WireError(
    this.code,
    this.message, {
    this.approval,
    this.exitCodeOverride,
  });

  int get exitCode => exitCodeOverride ?? exitCodeForErrorCode(code);

  @override
  String toString() => 'WireError($code): $message';
}
