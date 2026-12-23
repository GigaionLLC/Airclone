/// Google's limits on the sign-in every rclone app shares, put to the user
/// honestly.
///
/// rclone 1.75 stopped opening Google Drive and Google Photos straight into
/// OAuth. It asks first, because the client id it has always shared is "heavily
/// rate limited" by Google from 1 April 2027. (The text of the question itself
/// still says it "will stop working during 2026", also in 1.76.1: that was the
/// plan before, see `state/google_sign_in.dart`.) rclone's own default answer is
/// to decline it.
///
/// A one-click "Sign in with Google" that quietly answered yes would sign
/// people up to a cloud that turns slow, and they would blame Airclone. So this
/// is a real screen with two honest choices and the reason, linked to the
/// source. It is driven by the question rclone asks, not by a hard-coded list of
/// providers, so if rclone adds the warning elsewhere or drops it, the flow
/// follows.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:airclone_rc/airclone_rc.dart';

import '../../state/add_remote_controller.dart';
import '../../state/google_sign_in.dart';
import '../theme/tokens.dart';
import '../tv.dart' show TvFirst;
import 'fields.dart';

/// The question rclone asks before a Google sign-in.
const String kSharedClientIdQuestion = 'config_shared_client_id';

/// True when [question] is the shared-client_id warning.
bool isSharedClientIdQuestion(ProviderOption? question) =>
    question?.name == kSharedClientIdQuestion;

/// True when [question] is one of the two fields that follow declining it.
bool isOwnClientIdQuestion(ProviderOption? question) =>
    question?.name == 'client_id' || question?.name == 'client_secret';

/// The choice: set up your own sign-in, or use the shared one for now.
class SharedClientIdChoice extends ConsumerWidget {
  const SharedClientIdChoice({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AircloneTheme.of(context);
    final ctrl = ref.read(addRemoteControllerProvider.notifier);
    final state = ref.watch(addRemoteControllerProvider);
    final label = state.providerLabel;
    final limited = ref.watch(googleLimitsNowProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: ListView(
            children: [
              Text(
                'How should Airclone sign in to $label?',
                style: TextStyle(
                  color: c.text,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: Space.x2),
              Text(
                limited
                    ? 'Google now limits the sign-in that every app with rclone '
                          'shares. It is slow and often fails.'
                    : 'Google will limit the sign-in that every app with rclone '
                          'shares. From April 1, 2027, it will be slow and often '
                          'fail.',
                style: TextStyle(color: c.textMuted, fontSize: 13),
              ),
              const SizedBox(height: Space.x2),
              Text(
                'This is Google\'s decision, and it is the same in every app that '
                'uses rclone.',
                style: TextStyle(color: c.textMuted, fontSize: 13),
              ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: () => _open(kGoogleNewsUrl),
                  icon: const Icon(Icons.open_in_new, size: 16),
                  label: const Text('Read what rclone says about it'),
                ),
              ),
              const SizedBox(height: Space.x3),
              TvFirst(
                child: _Choice(
                  key: const ValueKey('own-client-id'),
                  title: 'Set up my own sign-in',
                  recommended: true,
                  body:
                      'About ten minutes on Google\'s website, once. Airclone '
                      'shows the steps. It is yours alone, so these limits do '
                      'not apply to it.',
                  // FALSE declines the shared id, rclone's own default.
                  onTap: () => ctrl.answer('false'),
                ),
              ),
              const SizedBox(height: Space.x3),
              _Choice(
                key: const ValueKey('shared-client-id'),
                title: 'Use the shared one for now',
                body:
                    '${limited ? 'Quick to set up, but slow to use.' : 'Quick, and '
                              'fine until April 1, 2027.'} You can '
                    'change over later with Sign in again, without adding the '
                    'cloud again.',
                onTap: () => ctrl.answer('true'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The walkthrough plus the paste boxes, for `client_id` and `client_secret`.
class OwnClientIdStep extends ConsumerStatefulWidget {
  const OwnClientIdStep({super.key, required this.question});

  final ProviderOption question;

  @override
  ConsumerState<OwnClientIdStep> createState() => _OwnClientIdStepState();
}

class _OwnClientIdStepState extends ConsumerState<OwnClientIdStep> {
  String _value = '';

  bool get _isId => widget.question.name == 'client_id';

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    final ctrl = ref.read(addRemoteControllerProvider.notifier);
    final type = ref.watch(addRemoteControllerProvider).provider?.name;
    final api = type == kGooglePhotosType
        ? 'Photos Library API'
        : 'Google Drive API';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: ListView(
            children: [
              Text(
                _isId ? 'Your own Google sign-in' : 'And the secret',
                style: TextStyle(
                  color: c.text,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: Space.x2),
              if (_isId) ...[
                Text(
                  'In the Google Cloud console:',
                  style: TextStyle(color: c.textMuted, fontSize: 13),
                ),
                const SizedBox(height: Space.x2),
                const _Step(1, 'Create a project (any name).'),
                _Step(2, 'Enable the $api for it.'),
                const _Step(
                  3,
                  'Set up the consent screen: choose External, and add your own '
                  'Google account as a test user.',
                ),
                const _Step(
                  4,
                  'Create an OAuth client of type Desktop app. Keep its ID and '
                  'secret for the next two boxes.',
                ),
                const _Step(
                  5,
                  'Under Audience, press Publish app, or Google signs you out '
                  'every 7 days. If the button is gray, first fill in a home '
                  'page and a privacy policy under Branding.',
                ),
                const SizedBox(height: Space.x1),
                Text(
                  'When you sign in, Google says that it has not verified this '
                  'app. The app is the one you just made: choose Advanced, and '
                  'go on.',
                  style: TextStyle(color: c.textMuted, fontSize: 12),
                ),
                const SizedBox(height: Space.x2),
                TextButton.icon(
                  onPressed: () => _open(ownClientIdGuide(type)),
                  icon: const Icon(Icons.open_in_new, size: 16),
                  label: const Text('Full instructions'),
                ),
                const SizedBox(height: Space.x3),
              ],
              LabeledField(
                label: _isId ? 'Client ID' : 'Client secret',
                help: _isId
                    ? 'Ends in .apps.googleusercontent.com'
                    : 'From the same screen as the client ID.',
                child: TextEntry(
                  key: ValueKey('own-${widget.question.name}'),
                  initial: '',
                  // BOTH obscured, on purpose. rclone does not flag
                  // client_secret as a password or even as sensitive (plan
                  // §2.2), so trusting its flags would print a live secret on
                  // screen — and a screenshot is a publishing channel.
                  obscure: true,
                  onChanged: (v) => setState(() => _value = v),
                  onSubmitted: _value.trim().isEmpty
                      ? null
                      : () => ctrl.answer(_value.trim()),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: Space.x3),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            FilledButton(
              onPressed: _value.trim().isEmpty
                  ? null
                  : () => ctrl.answer(_value.trim()),
              child: const Text('Continue'),
            ),
          ],
        ),
      ],
    );
  }
}

Future<void> _open(String url) =>
    launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);

class _Choice extends StatelessWidget {
  const _Choice({
    super.key,
    required this.title,
    required this.body,
    required this.onTap,
    this.recommended = false,
  });

  final String title;
  final String body;
  final VoidCallback onTap;
  final bool recommended;

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(Radii.md),
      child: Container(
        padding: const EdgeInsets.all(Space.x4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(Radii.md),
          border: Border.all(
            color: recommended ? c.primary : c.border,
            width: recommended ? 1.5 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      color: c.text,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (recommended)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: Space.x2,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: c.successBg,
                      borderRadius: BorderRadius.circular(Radii.full),
                    ),
                    child: Text(
                      'Recommended',
                      style: TextStyle(color: c.success, fontSize: 11),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: Space.x2),
            Text(body, style: TextStyle(color: c.textMuted, fontSize: 12)),
          ],
        ),
      ),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step(this.n, this.text);

  final int n;
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.x2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$n.',
            style: TextStyle(
              color: c.textFaint,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(width: Space.x2),
          Expanded(
            child: Text(
              text,
              style: TextStyle(color: c.textMuted, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}
