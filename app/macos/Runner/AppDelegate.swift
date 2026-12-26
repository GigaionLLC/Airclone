import Cocoa
import Darwin
import FlutterMacOS
import Security

/// Terminal command words that hand over to `airclone-cli` beside the app. Same
/// list as kCommandNames in packages/airclone_wire/lib/src/cli/parse.dart; the
/// parity test holds them together.
private let cliCommands: Set<String> = [
  "places", "ls", "find", "stat", "size", "cat", "mkdir", "copy",
  "move", "rename", "delete", "task", "transfers", "stop", "cli", "mcp",
]

private let macOSCommandsLine =
  "\n  airclone <command> ...  Run a terminal command; see airclone-cli --help.\n"

/// What `--help` prints. Written a third time here - Dart has `usageText` for
/// the flags it answers, Linux has `PrintHelp` in C++ - because these three
/// cannot share a string. `cli_info_test.dart` holds all three to the same list
/// of flags, which is the part that would otherwise rot.
private let macOSUsageText = """

Usage: airclone [options]

With no options, Airclone opens its window.

Options:
  --webui                 Serve the interface to browsers instead of opening a
                          window. Prints its URL and the generated password on
                          first run.
  --webui-bind ADDRESS    Address for --webui to listen on. Default 127.0.0.1
                          (loopback only).
  --webui-port PORT       Port for --webui. Default 5799.

  --run-due               Run every scheduled task that is due, then exit.
  --run-task ID           Run one saved task by id, then exit.

  --tray                  Start hidden in the menu bar, as the login item does.

  --log-input             Print one line per key event, and whether a text field
                          had focus to receive it.

  --version               Print the version and exit.
  --help, -h              Print this and exit.
"""

/// The version this build was made from, injected by the Xcode build settings
/// that Flutter generates (`FLUTTER_BUILD_NAME` reaches Info.plist as
/// CFBundleShortVersionString).
private func airCloneVersion() -> String {
  let info = Bundle.main.infoDictionary
  let version = info?["CFBundleShortVersionString"] as? String
  return version.map { "Airclone \($0)" } ?? "Airclone (version unknown)"
}

@main
class AppDelegate: FlutterAppDelegate {
  /// Earliest point: before AppKit, the nib or any engine exists.
  ///
  /// `airclone <command>` and `airclone --mcp` belong to `airclone-cli` beside
  /// the app (D3). A macOS App Store build is sandboxed and carries no console
  /// program, so it starts ordinarily; a direct build without the program says
  /// so on stderr and exits 1 with no window.
  static func main() {
    let args = CommandLine.arguments
    if args.count > 1, cliCommands.contains(args[1]) || args[1] == "--mcp" {
      if !appIsSandboxed() { handOverToCli() }
    }
    exit(NSApplicationMain(CommandLine.argc, CommandLine.unsafeArgv))
  }

  private static func appIsSandboxed() -> Bool {
    guard let task = SecTaskCreateFromSelf(nil) else { return false }
    guard
      let value = SecTaskCopyValueForEntitlement(
        task, "com.apple.security.app-sandbox" as CFString, nil
      )
    else { return false }
    return (value as? NSNumber)?.boolValue ?? false
  }

  private static func cliPath() -> String? {
    Bundle.main.executableURL?
      .resolvingSymlinksInPath()
      .deletingLastPathComponent()
      .appendingPathComponent("airclone-cli").path
  }

  private static func handOverToCli() {
    let path = cliPath()
    guard let cli = path, FileManager.default.isExecutableFile(atPath: cli) else {
      let expected = path ?? "airclone-cli"
      let message =
        "airclone: airclone-cli is missing beside this program (expected at \(expected)).\n"
      FileHandle.standardError.write(Data(message.utf8))
      exit(1)
    }
    _ = cli.withCString { execv($0, CommandLine.unsafeArgv) }
    let reason = String(cString: strerror(errno))
    let message = "airclone: could not run \(cli): \(reason)\n"
    FileHandle.standardError.write(Data(message.utf8))
    exit(1)
  }

  /// `--version` and `--help`, answered HERE, before the engine exists.
  ///
  /// THE BUG THIS FIXES: `Airclone.app/Contents/MacOS/Airclone --version` never
  /// answered at all. The Dart entrypoint knows these flags (cli_info.dart), but
  /// reaching Dart means starting an engine inside a view inside a window, and a
  /// process launched from a terminal to ask one question sat there instead -
  /// a CI run waited 25 minutes for a version string before it was killed.
  ///
  /// Answering in Swift costs nothing and cannot hang: no nib, no engine, no
  /// window server. Linux answers the same two flags in C++ for the same reason
  /// (linux/runner/my_application.cc).
  override func applicationWillFinishLaunching(_ notification: Notification) {
    let args = CommandLine.arguments
    if args.contains("--version") {
      print(airCloneVersion())
      exit(0)
    }
    if args.contains("--help") || args.contains("-h") {
      print(airCloneVersion())
      var help = macOSUsageText
      if let cli = AppDelegate.cliPath(),
        FileManager.default.isExecutableFile(atPath: cli)
      {
        help += macOSCommandsLine
      }
      print(help)
      exit(0)
    }
    // macOS keeps to one Airclone only when it is opened, not when a program
    // starts the executable.
    if wantsAssistantHost(args) && anotherAircloneIsRunning() { exit(0) }
    if wantsNoWindow(args) {
      startHeadlessEngine(args)
    } else {
      // Observers, not overrides: these delegate methods may or may not be
      // implemented by FlutterAppDelegate depending on the Flutter version,
      // and a wrong `override` either way does not compile.
      launchObserver = NotificationCenter.default.addObserver(
        forName: NSApplication.didFinishLaunchingNotification,
        object: nil,
        queue: nil
      ) { [weak self] _ in self?.didFinishLaunchingWindowed() }
    }
    super.applicationWillFinishLaunching(notification)
  }

  /// Of two that start at the same moment, the first one stays. One that serves
  /// the Web UI or runs a task has no window (`startHeadlessEngine`) and does not
  /// count.
  private func anotherAircloneIsRunning() -> Bool {
    guard let id = Bundle.main.bundleIdentifier else { return false }
    let me = NSRunningApplication.current
    return NSRunningApplication.runningApplications(withBundleIdentifier: id).contains {
      guard $0.processIdentifier != me.processIdentifier, $0.activationPolicy == .regular
      else { return false }
      guard let its = $0.launchDate, let mine = me.launchDate, its != mine else {
        return $0.processIdentifier < me.processIdentifier
      }
      return its < mine
    }
  }

  private var launchObserver: NSObjectProtocol?

  /// Tray support (#54), set up once AppKit has installed its own Apple event
  /// handlers.
  private func didFinishLaunchingWindowed() {
    if let o = launchObserver {
      NotificationCenter.default.removeObserver(o)
      launchObserver = nil
    }
    // A login-item launch (SMAppService) carries no arguments, so `--tray`
    // cannot say "start hidden"; the open-application Apple event says it was
    // launched as a login item instead.
    let event = NSAppleEventManager.shared().currentAppleEvent
    let asLoginItem =
      event?.eventID == AEEventID(kAEOpenApplication)
      && event?.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue
        == OSType(keyAELaunchedAsLogInItem)
    if asLoginItem, let w = MainFlutterWindow.main, !w.startedHidden {
      w.beginHidden()
    }
    // A Dock click (or opening the app again from Finder) while the window sits
    // in the tray brings it back. Replaces AppKit's reopen handler, which would
    // otherwise only ask the delegate and do nothing for an ordered-out window.
    NSAppleEventManager.shared().setEventHandler(
      self,
      andSelector: #selector(handleReopen(_:withReplyEvent:)),
      forEventClass: AEEventClass(kCoreEventClass),
      andEventID: AEEventID(kAEReopenApplication)
    )
  }

  @objc private func handleReopen(
    _ event: NSAppleEventDescriptor, withReplyEvent reply: NSAppleEventDescriptor
  ) {
    guard let w = MainFlutterWindow.main else { return }
    if !w.isVisible || w.isMiniaturized || w.alphaValue == 0 {
      w.showFromTray()
    } else {
      NSApp.activate(ignoringOtherApps: true)
    }
  }

  /// Runs Dart with NO window, for `--webui` and the scheduled-task flags.
  ///
  /// Hiding the window is not enough on macOS, and the reason is worth writing
  /// down: the engine lives inside the window's content view, and AppKit loads
  /// a content view lazily, when the window is about to appear. A window that
  /// never appears is an app that never runs - CI watched `--webui` sit for 90
  /// seconds without serving, having printed nothing at all.
  ///
  /// So a windowless run does not build a window (MainFlutterWindow returns
  /// early) and starts an engine directly instead. `allowHeadlessExecution` is
  /// exactly what that is for. The activation policy keeps it out of the Dock
  /// and off the menu bar, which is what a process serving a web interface
  /// should look like.
  private func startHeadlessEngine(_ args: [String]) {
    NSApplication.shared.setActivationPolicy(.accessory)
    let project = FlutterDartProject()
    // Dart reads these as main(List<String> args); without them --webui would
    // start the ordinary app, headless, with no way to say so.
    project.dartEntrypointArguments = Array(args.dropFirst())
    let engine = FlutterEngine(
      name: "airclone-headless",
      project: project,
      allowHeadlessExecution: true
    )
    engine.run(withEntrypoint: nil)
    RegisterGeneratedPlugins(registry: engine)
    // Hand-written, so it is not in GeneratedPluginRegistrant. A headless run
    // still resolves saved locations, which is what the bookmarks are.
    SecurityScopedBookmarks.register(with: engine.binaryMessenger)
    headlessEngine = engine
  }

  /// Held so ARC does not collect the engine the moment launching finishes.
  private var headlessEngine: FlutterEngine?

  /// Closing the last window quits - unless there was never meant to be one.
  /// A server that stopped because a window it never showed was closed would be
  /// a baffling way to lose a Web UI.
  ///
  /// With the tray up (#54) the main window is only ever hidden, and quitting
  /// is the tray's Quit or Cmd-Q; closing the last image pop-out while the main
  /// window sits in the tray must not end the app either.
  ///
  /// `--tray` and `--assistant-host` start hidden, so AppKit asks this right
  /// after launch when no window is on screen. Before that window was ever
  /// shown it has not been closed by anyone; hiding it must not quit the engine
  /// or the bridge. Once shown and closed by the user, the old answer applies.
  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    let answer: Bool
    if wantsNoWindow(CommandLine.arguments) {
      answer = false
    } else if let w = MainFlutterWindow.main, w.startedHidden, !w.hasBeenShown {
      answer = false
    } else {
      answer = !(MainFlutterWindow.main?.interceptClose ?? false)
    }
    // TEMP_PROOF: remove after proving the AppKit path in macos-runner.
    NSLog(
      "Airclone lastWindowClosed %@",
      "wantsNoWindow=\(wantsNoWindow(CommandLine.arguments)) startedHidden=\(MainFlutterWindow.main?.startedHidden ?? false) shown=\(MainFlutterWindow.main?.hasBeenShown ?? false) answer=\(answer) args=\(CommandLine.arguments)"
    )
    return answer
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}
