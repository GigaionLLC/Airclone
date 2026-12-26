/// Proof trial (lane/airclone-14-proof): a hidden host (no window shown) that
/// can open a window later in the same process on a stdin command.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const String kAssistantHostProbeFlag = '--assistant-host-probe';

bool isAssistantHostProbe(List<String> args) =>
    args.contains(kAssistantHostProbeFlag);

/// Runs the engine hidden, prints HOST_READY, then on `ask` asks the runner's
/// `airclone/window` channel to show the window, on `hide` to hide it, and
/// exits on EOF or `quit`.
Future<void> runAssistantHostProbe() async {
  WidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('airclone/window');
  runApp(const _QuestionProbeApp());
  stdout.writeln('HOST_READY');
  await stdout.flush();

  Future<void> call(String method) async {
    try {
      await channel.invokeMethod<void>(method);
    } catch (e) {
      stderr.writeln('channel $method failed: $e');
    }
  }

  await for (final line
      in stdin.transform(utf8.decoder).transform(const LineSplitter())) {
    switch (line.trim()) {
      case 'ask':
        try {
          await channel.invokeMethod<void>('showSmall');
        } catch (_) {
          await call('show');
        }
        stdout.writeln('SHOW_REQUESTED');
      case 'hide':
        await call('hide');
        stdout.writeln('HIDE_REQUESTED');
      case 'quit':
        await stdout.flush();
        exit(0);
      default:
        stdout.writeln('UNKNOWN ${line.trim()}');
    }
    await stdout.flush();
  }
  exit(0);
}

class _QuestionProbeApp extends StatelessWidget {
  const _QuestionProbeApp();

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        appBar: AppBar(title: const Text('Airclone')),
        body: const Center(child: Text('Allow this action?')),
      ),
    );
  }
}
