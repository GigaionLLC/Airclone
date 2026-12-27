/// Apple's verification-code screens: the code sent to trusted devices, the
/// choice of SMS phone number, the SMS code itself, and the password Apple asks
/// for again when the saved one no longer works.
///
/// rclone drives all of this through `config/update` with `nonInteractive`;
/// these are only the screens for the questions it returns. Nothing here is
/// shown for a browser OAuth backend.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:airclone_rc/airclone_rc.dart';

import '../../state/add_remote_controller.dart';
import '../../state/reconnect.dart';
import '../theme/tokens.dart';
import 'fields.dart';

/// Whether [name] is one of the Apple questions with a screen of its own.
bool isICloudQuestion(String? name) =>
    name == kICloudCodeQuestion ||
    name == kICloudPhoneQuestion ||
    name == kICloudSmsQuestion ||
    name == kICloudPasswordQuestion;

/// The right screen for [question], or null for every other question (which
/// keeps the generic renderer, as every other backend always had).
Widget? icloudQuestionStep(ProviderOption? question) =>
    switch (question?.name) {
      kICloudCodeQuestion => ICloudCodeStep(sms: false, detail: question!.help),
      kICloudSmsQuestion => ICloudCodeStep(sms: true, detail: question!.help),
      kICloudPhoneQuestion => ICloudPhoneStep(question: question!),
      kICloudPasswordQuestion => const ICloudPasswordStep(),
      _ => null,
    };

/// The verification code Apple sent to the person's trusted devices, or the
/// text-message code when [sms] is true.
class ICloudCodeStep extends ConsumerStatefulWidget {
  const ICloudCodeStep({super.key, required this.sms, this.detail = ''});

  final bool sms;

  /// rclone's own help for this question, which for an SMS code names the
  /// phone number Apple sent it to.
  final String detail;

  @override
  ConsumerState<ICloudCodeStep> createState() => _ICloudCodeStepState();
}

class _ICloudCodeStepState extends ConsumerState<ICloudCodeStep> {
  String _code = '';

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    final state = ref.watch(addRemoteControllerProvider);
    final ctrl = ref.read(addRemoteControllerProvider.notifier);
    final sms = widget.sms;
    final error = state.questionError ?? state.error;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: ListView(
            key: const ValueKey('icloud-code-list'),
            children: [
              Text(
                sms
                    ? 'Enter the text message code'
                    : 'Enter the verification code',
                style: TextStyle(
                  color: c.text,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: Space.x1),
              Text(
                sms
                    ? (widget.detail.isNotEmpty
                          ? '${widget.detail}. Type the code from that text '
                                'message here.'
                          : 'Apple sent a text message with a verification '
                                'code. Type the code from that message here.')
                    : 'Apple sent a code to the Apple devices signed in to '
                          'your Apple Account. Type that code here. If you do '
                          'not have an Apple device, type sms to get a text '
                          'message instead.',
                style: TextStyle(color: c.textMuted, fontSize: 13),
              ),
              const SizedBox(height: Space.x5),
              LabeledField(
                label: sms ? 'Text message code' : 'Verification code',
                help: sms
                    ? ''
                    : 'The code Apple sent, or sms for a text message.',
                child: TextEntry(
                  key: const ValueKey('icloud-code-field'),
                  initial: '',
                  hint: sms ? '6-digit code' : '6-digit code or sms',
                  onChanged: (v) => _code = v,
                  onSubmitted: () => ctrl.answer(_code),
                ),
              ),
              if (error != null) ...[
                const SizedBox(height: Space.x2),
                Text(
                  error,
                  key: const ValueKey('icloud-code-error'),
                  style: TextStyle(color: c.error, fontSize: 12),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: Space.x3),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            FilledButton(
              key: const ValueKey('icloud-code-continue'),
              onPressed: () => ctrl.answer(_code),
              child: const Text('Continue'),
            ),
          ],
        ),
      ],
    );
  }
}

/// Which trusted phone number Apple should text the code to.
class ICloudPhoneStep extends ConsumerStatefulWidget {
  const ICloudPhoneStep({super.key, required this.question});

  final ProviderOption question;

  @override
  ConsumerState<ICloudPhoneStep> createState() => _ICloudPhoneStepState();
}

class _ICloudPhoneStepState extends ConsumerState<ICloudPhoneStep> {
  late String _selected = widget.question.defaultStr.isNotEmpty
      ? widget.question.defaultStr
      : (widget.question.examples.isNotEmpty
            ? widget.question.examples.first.value
            : '');

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    final state = ref.watch(addRemoteControllerProvider);
    final ctrl = ref.read(addRemoteControllerProvider.notifier);
    final q = widget.question;
    final error = state.questionError ?? state.error;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: ListView(
            key: const ValueKey('icloud-phone-list'),
            children: [
              Text(
                'Choose a phone number',
                style: TextStyle(
                  color: c.text,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: Space.x1),
              Text(
                'Apple will send a text message with a verification code to '
                'the phone number you choose.',
                style: TextStyle(color: c.textMuted, fontSize: 13),
              ),
              const SizedBox(height: Space.x4),
              for (final e in q.examples)
                Padding(
                  padding: const EdgeInsets.only(bottom: Space.x2),
                  child: InkWell(
                    key: ValueKey('icloud-phone-${e.value}'),
                    borderRadius: BorderRadius.circular(Radii.md),
                    onTap: () => setState(() => _selected = e.value),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: Space.x2,
                        vertical: Space.x2,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            _selected == e.value
                                ? Icons.radio_button_checked
                                : Icons.radio_button_unchecked,
                            size: 20,
                            color: _selected == e.value
                                ? c.primary
                                : c.textMuted,
                          ),
                          const SizedBox(width: Space.x2),
                          Expanded(
                            child: Text(
                              e.help.isNotEmpty ? e.help : e.value,
                              style: TextStyle(color: c.text, fontSize: 13),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              if (error != null) ...[
                const SizedBox(height: Space.x2),
                Text(
                  error,
                  key: const ValueKey('icloud-phone-error'),
                  style: TextStyle(color: c.error, fontSize: 12),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: Space.x3),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            FilledButton(
              key: const ValueKey('icloud-phone-continue'),
              onPressed: _selected.isEmpty
                  ? null
                  : () => ctrl.answer(_selected),
              child: const Text('Send code'),
            ),
          ],
        ),
      ],
    );
  }
}

/// Apple did not accept the saved password; let the person type it.
class ICloudPasswordStep extends ConsumerStatefulWidget {
  const ICloudPasswordStep({super.key});

  @override
  ConsumerState<ICloudPasswordStep> createState() => _ICloudPasswordStepState();
}

class _ICloudPasswordStepState extends ConsumerState<ICloudPasswordStep> {
  String _password = '';

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    final state = ref.watch(addRemoteControllerProvider);
    final ctrl = ref.read(addRemoteControllerProvider.notifier);
    final error = state.questionError ?? state.error;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: ListView(
            key: const ValueKey('icloud-password-list'),
            children: [
              Text(
                'Enter your Apple Account password',
                style: TextStyle(
                  color: c.text,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: Space.x1),
              Text(
                'Apple did not accept the saved password for this Apple '
                'Account. Type the password so Apple can send a verification '
                'code.',
                style: TextStyle(color: c.textMuted, fontSize: 13),
              ),
              const SizedBox(height: Space.x5),
              LabeledField(
                label: 'Apple Account password',
                help: '',
                child: TextEntry(
                  key: const ValueKey('icloud-password-field'),
                  initial: '',
                  obscure: true,
                  onChanged: (v) => _password = v,
                  onSubmitted: () => ctrl.answer(_password),
                ),
              ),
              if (error != null) ...[
                const SizedBox(height: Space.x2),
                Text(
                  error,
                  key: const ValueKey('icloud-password-error'),
                  style: TextStyle(color: c.error, fontSize: 12),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: Space.x3),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            FilledButton(
              key: const ValueKey('icloud-password-continue'),
              onPressed: () => ctrl.answer(_password),
              child: const Text('Continue'),
            ),
          ],
        ),
      ],
    );
  }
}
