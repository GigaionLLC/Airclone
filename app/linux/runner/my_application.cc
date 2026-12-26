#include "my_application.h"

#include <dlfcn.h>
#include <string.h>

#include <flutter_linux/flutter_linux.h>
#ifdef GDK_WINDOWING_X11
#include <gdk/gdkx.h>
#endif

#include "flutter/generated_plugin_registrant.h"
// desktop_multi_window: register plugins into each pop-out window's engine too.
#include "desktop_multi_window/desktop_multi_window_plugin.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
  // The main window, once built. A second activate (a second launch handed to
  // this primary instance) presents it instead of building another (#54).
  GtkWindow* window;
  // `--tray` and `--assistant-host`: keep the window hidden until the tray
  // (Dart) or a second launch shows it.
  gboolean start_hidden;
  // `--assistant-host`: started by another program, not for the tray. Dart side:
  // lib/src/assistant/host.dart.
  gboolean assistant_host;
  // Whether the hidden window was ever shown, and who waits to hear of it.
  gboolean shown;
  FlMethodCall* until_shown;
  // The window has the small size of a question, until it is really opened. What
  // it was like is kept when it is hidden, because only then GTK surely knows.
  gboolean small;
  gboolean placed;
  gboolean maximized;
  gint x, y, width, height;
  // 'airclone/window' (#54). Dart side: lib/src/state/desktop_window.dart.
  FlMethodChannel* window_channel;
};

// `--version` / `--help`, answered HERE in C++, before GTK or GL exist at all.
//
// THE BUG THIS FIXES: `./Airclone-x86_64.AppImage --version` aborted with
//
//   Couldn't open libGLESv2.so.2: cannot open shared object file
//
// because the flag did not exist and fell through to the normal launch, which
// builds a window. Dart cannot answer it on Linux without a GL context: the
// public flutter_linux API has no way to START an engine without realizing an
// FlView (fl_engine_new_headless creates one, but only the private
// fl_engine_start runs it, and FlView calls that from its realize callback,
// after the OpenGL manager is set up). So these two are handled before
// g_application_register, which is where GTK opens the display.
//
// The Dart side answers the same flags on Windows and macOS - see
// lib/src/headless/cli_info.dart. cli_info_test.dart reads this file and fails
// if the two stop listing the same options.
static bool HasArg(char** args, const char* want) {
  if (args == nullptr) return false;
  for (char** a = args; *a != nullptr; a++) {
    if (g_strcmp0(*a, want) == 0) return true;
  }
  return false;
}

static bool WantsCliInfo(char** args) {
  return HasArg(args, "--version") || HasArg(args, "--help") ||
         HasArg(args, "-h");
}

// The version from pubspec.yaml, without the build number, to match what the
// app reports everywhere else. Supplied by runner/CMakeLists.txt from the
// FLUTTER_VERSION that flutter_tools generates at build time.
static void PrintVersion() {
#ifdef AIRCLONE_VERSION
  g_autofree gchar* version = g_strdup(AIRCLONE_VERSION);
  gchar* plus = strchr(version, '+');
  if (plus != nullptr) *plus = '\0';
  g_print("Airclone %s\n", version);
#else
  g_print("Airclone (version unknown)\n");
#endif
}

static void PrintHelp() {
  PrintVersion();
  g_print(
      "\n"
      "Usage: airclone [options]\n"
      "\n"
      "With no options, Airclone opens its window.\n"
      "\n"
      "Options:\n"
      "  --webui                 Serve the interface to browsers instead of\n"
      "                          opening a window. Prints its URL and the\n"
      "                          generated password on first run.\n"
      "  --webui-bind ADDRESS    Address for --webui. Default 127.0.0.1\n"
      "                          (loopback only).\n"
      "  --webui-port PORT       Port for --webui. Default 5799.\n"
      "\n"
      "  --run-due               Run every scheduled task that is due, then exit.\n"
      "  --run-task ID           Run one saved task by id, then exit.\n"
      "\n"
      "  --update                Download, check and install a newer release,\n"
      "                          then exit. Refuses on a build installed from\n"
      "                          a store. --check says what would happen,\n"
      "                          --output PATH saves the file instead, and\n"
      "                          --version-tag TAG picks a release.\n"
      "\n"
      "  --tray                  Start hidden in the tray, as the sign-in\n"
      "                          launch does. Opens the window instead when\n"
      "                          the desktop has no tray.\n"
      "\n"
      "  --log-input             Print one line per key event, and whether a\n"
      "                          text field had focus to receive it. For\n"
      "                          working out why a machine will not type.\n"
      "\n"
      "  --version               Print the version and exit.\n"
      "  --help, -h              Print this and exit.\n"
      "  airclone <command> ...  Run a terminal command; see airclone-cli --help.\n"
      "\n"
      "On Linux these open no window, but the app's engine still starts\n"
      "against a display and OpenGL ES. On a machine with neither, install\n"
      "Mesa GLES (sudo apt install libgles2) and run against a virtual\n"
      "display:\n"
      "\n"
      "  xvfb-run -a airclone --webui\n");
}

// Flags that run Dart without wanting a window. Dart branches on these before
// runApp, but on Linux the engine still needs a GL context to start at all, so
// they cannot skip GTK the way --version can. What they CAN do is fail with a
// useful message instead of aborting.
static bool WantsWindowlessDart(char** args) {
  if (args == nullptr) return false;
  for (char** a = args; *a != nullptr; a++) {
    if (g_strcmp0(*a, "--webui") == 0) return true;
    if (g_strcmp0(*a, "--run-due") == 0) return true;
    if (g_strcmp0(*a, "--run-task") == 0) return true;
    if (g_strcmp0(*a, "--update") == 0) return true;
    if (g_str_has_prefix(*a, "--run-task=")) return true;
  }
  return false;
}

static bool WantsAssistantHost(char** args) {
  return !WantsWindowlessDart(args) && HasArg(args, "--assistant-host");
}

// Whether the OpenGL ES library the Flutter engine loads is present.
//
// The reporter's machine (WSL) HAD a display - libEGL loaded and warned about
// DRI3 - and was missing only libGLESv2. libepoxy, which Flutter uses, opens
// exactly "libGLESv2.so.2" and aborts the process when it cannot. Checking the
// same name first turns a core dump into a message saying what to install.
static bool GlesAvailable() {
  void* handle = dlopen("libGLESv2.so.2", RTLD_LAZY | RTLD_LOCAL);
  if (handle == nullptr) return false;
  dlclose(handle);
  return true;
}

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

// Whether anything would show a tray icon (#54). tray_manager uses
// libayatana-appindicator, which talks StatusNotifierItem; a session with no
// org.kde.StatusNotifierWatcher (stock GNOME without the AppIndicator
// extension) shows nothing, and hiding the window there would strand the app.
// The Flatpak manifest grants --talk-name for exactly this name.
static gboolean TrayHostAvailable() {
  g_autoptr(GError) error = nullptr;
  g_autoptr(GDBusConnection) bus =
      g_bus_get_sync(G_BUS_TYPE_SESSION, nullptr, &error);
  if (bus == nullptr) return FALSE;
  g_autoptr(GVariant) reply = g_dbus_connection_call_sync(
      bus, "org.freedesktop.DBus", "/org/freedesktop/DBus",
      "org.freedesktop.DBus", "NameHasOwner",
      g_variant_new("(s)", "org.kde.StatusNotifierWatcher"),
      G_VARIANT_TYPE("(b)"), G_DBUS_CALL_FLAGS_NONE, 1000, nullptr, &error);
  if (reply == nullptr) return FALSE;
  gboolean owned = FALSE;
  g_variant_get(reply, "(b)", &owned);
  return owned;
}

static constexpr gint kWidth = 1280;
static constexpr gint kHeight = 720;

static void hide_window(MyApplication* self) {
  if (self->window == nullptr) return;
  if (!self->small && gtk_widget_get_visible(GTK_WIDGET(self->window))) {
    self->maximized = gtk_window_is_maximized(self->window);
    // The size below a maximized window cannot be asked for.
    if (!self->maximized) {
      gtk_window_get_size(self->window, &self->width, &self->height);
      gtk_window_get_position(self->window, &self->x, &self->y);
      self->placed = TRUE;
    }
  }
  gtk_widget_hide(GTK_WIDGET(self->window));
}

// Shows a hidden window small, for a question. This is not opening Airclone, so
// nobody who waits for that hears of it. Answers whether the window is small, or
// null when it cannot be shown.
static FlValue* show_question(MyApplication* self) {
  if (self->window == nullptr) return nullptr;
  GtkWidget* widget = GTK_WIDGET(self->window);
  const gboolean hidden = !gtk_widget_get_visible(widget);
  constexpr gint width = 480, height = 440;
  if (hidden) {
    self->small = TRUE;
    gtk_window_unmaximize(self->window);
    gtk_window_resize(self->window, width, height);
    gtk_widget_show(widget);
  }
  gtk_window_present(self->window);
  if (!gtk_widget_get_mapped(widget)) return nullptr;
  if (hidden) {
    // Many window managers place a window themselves when it comes up, so it is
    // moved only then. On Wayland it cannot choose its place: nothing happens.
    GdkDisplay* display = gtk_widget_get_display(widget);
    GdkMonitor* monitor = gdk_display_get_primary_monitor(display);
    if (monitor == nullptr) monitor = gdk_display_get_monitor(display, 0);
    if (monitor != nullptr) {
      GdkRectangle area;
      gdk_monitor_get_workarea(monitor, &area);
      gtk_window_move(self->window, area.x + (area.width - width) / 2,
                      area.y + (area.height - height) / 2);
    }
  }
  return fl_value_new_bool(self->small);
}

static void present_window(MyApplication* self) {
  if (self->window == nullptr) return;
  const gboolean was_small = self->small;
  if (was_small) {
    self->small = FALSE;
    gtk_window_resize(self->window, self->width > 0 ? self->width : kWidth,
                      self->height > 0 ? self->height : kHeight);
  }
  gtk_widget_show(GTK_WIDGET(self->window));
  gtk_window_present(self->window);
  if (was_small) {
    if (self->placed) gtk_window_move(self->window, self->x, self->y);
    if (self->maximized) gtk_window_maximize(self->window);
  }
  self->shown = TRUE;
  if (self->until_shown != nullptr) {
    fl_method_call_respond_success(self->until_shown, nullptr, nullptr);
    g_clear_object(&self->until_shown);
  }
}

static void window_method_cb(FlMethodChannel* channel, FlMethodCall* call,
                             gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  const gchar* method = fl_method_call_get_name(call);
  g_autoptr(FlMethodResponse) response = nullptr;
  if (g_strcmp0(method, "untilShown") == 0 && !self->shown) {
    // Answered by present_window.
    g_set_object(&self->until_shown, call);
    return;
  }
  if (g_strcmp0(method, "hide") == 0) {
    hide_window(self);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (g_strcmp0(method, "showQuestion") == 0) {
    g_autoptr(FlValue) small = show_question(self);
    response = small != nullptr
                   ? FL_METHOD_RESPONSE(fl_method_success_response_new(small))
                   : FL_METHOD_RESPONSE(fl_method_error_response_new(
                         "no-window", "the window cannot be shown", nullptr));
  } else if (g_strcmp0(method, "endQuestion") == 0) {
    // Not one that was opened meanwhile.
    const gboolean up = self->small && self->window != nullptr &&
                        gtk_widget_get_visible(GTK_WIDGET(self->window));
    if (up) hide_window(self);
    g_autoptr(FlValue) v = fl_value_new_bool(up);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(v));
  } else if (g_strcmp0(method, "show") == 0) {
    present_window(self);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (g_strcmp0(method, "startedHidden") == 0) {
    g_autoptr(FlValue) v =
        fl_value_new_bool(self->start_hidden && !self->assistant_host);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(v));
  } else if (g_strcmp0(method, "trayHostAvailable") == 0) {
    g_autoptr(FlValue) v = fl_value_new_bool(TrayHostAvailable());
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(v));
  } else if (g_strcmp0(method, "untilShown") == 0) {
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (g_strcmp0(method, "setInterceptClose") == 0) {
    // The close button already reaches Dart as an exit request here.
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else {
    // Sign-in launch on Linux is an XDG autostart file Dart writes itself, and
    // GTK does not say whether a close comes from the session ending.
    response = FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
  }
  fl_method_call_respond(call, response, nullptr);
}

// Called when first Flutter frame received.
static void first_frame_cb(MyApplication* self, FlView* view) {
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
}

// Keyboard focus, every time the view appears - not only once at startup.
//
// THE BUG THIS FIXES: Airclone could be clicked but not typed into, anywhere,
// on every Linux build since the desktop revamp. flutter_acrylic's Linux
// SetEffect hides the window AND the view and shows them again, and a widget
// that is hidden stops being the toplevel's focus widget. Nothing gave it back,
// so key events arrived at a window with no focus widget and the engine never
// saw them - while clicks, which go by position, kept working perfectly.
//
// Airclone no longer calls that plugin on Linux (state/window_backdrop.dart),
// which is the real fix. This is the one that means a future hide/show - by any
// plugin, in any order - cannot quietly cost the user their keyboard again.
static void view_mapped_cb(GtkWidget* widget, gpointer user_data) {
  gtk_widget_grab_focus(widget);
}


// The window's own chrome, rather than whatever GTK theme happened to resolve.
//
// THE BUG THIS FIXES: a thick pale frame around the window on Ubuntu 24.04,
// reported against the AppImage and present on BOTH X11 and Wayland — which is
// the clue that it is not a display-server problem. linuxdeploy bundles
// libgtk-3.so.0 into the AppImage but not GTK's theme data, GSettings schemas
// or icon themes, so the bundled GTK cannot resolve the desktop's real theme
// and falls back toward its compiled-in default. GTK draws client-side
// decorations — the rounded corners and the drop shadow — into a margin it
// allocates AROUND the window, and it paints that margin from the theme. With
// the wrong theme, and with no alpha channel to make a shadow translucent, the
// margin renders as a hard opaque frame in a colour that belongs to no part of
// this app.
//
// Two defences, because they cover different halves and neither is conditional
// on X11 vs Wayland:
//
//  1. Ask for an RGBA visual when the session is composited. That gives the
//     window an alpha channel, which is what lets GTK draw the shadow as a
//     shadow instead of as a solid block. This is the good path and keeps the
//     rounded corners a GNOME user expects.
//
//  2. When there is no alpha to be had — no compositor, or no RGBA visual —
//     collapse the decoration margin entirely. No margin, no frame. A square
//     window without a drop shadow is a cosmetic loss; a white border around
//     every window is a bug.
static void apply_window_chrome(GtkWindow* window) {
  GdkScreen* screen = gtk_widget_get_screen(GTK_WIDGET(window));
  GdkVisual* rgba = gdk_screen_get_rgba_visual(screen);
  if (rgba != nullptr && gdk_screen_is_composited(screen)) {
    gtk_widget_set_visual(GTK_WIDGET(window), rgba);
    return;
  }

  GtkCssProvider* css = gtk_css_provider_new();
  gtk_css_provider_load_from_data(
      css, "decoration { box-shadow: none; margin: 0; border-radius: 0; }",
      -1, nullptr);
  gtk_style_context_add_provider_for_screen(
      screen, GTK_STYLE_PROVIDER(css),
      GTK_STYLE_PROVIDER_PRIORITY_APPLICATION);
  g_object_unref(css);
}

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);

  // Single instance (#54): another `airclone` launched while this one runs is
  // handed here by GApplication. Show the window we have; never build a second
  // app (a second engine, a second scheduler) beside it.
  if (self->window != nullptr) {
    present_window(self);
    return;
  }

  // A windowless run (--webui, --run-due, --run-task) still BUILDS a window,
  // because realizing an FlView is the only public way to start the engine on
  // Linux - but it must never SHOW one.
  //
  // THE BUG THIS FIXES: `airclone --webui` opened an empty window titled
  // "airclone" and left it there for as long as the server ran. Dart never
  // calls runApp on that path, but binding init still schedules a warm-up
  // frame, so "first-frame" fired and first_frame_cb showed the toplevel. Our
  // own --help said "no window is shown", and someone serving the Web UI from a
  // spare machine had a dead window sitting in their session.
  const gboolean windowless =
      WantsWindowlessDart(self->dart_entrypoint_arguments);

  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));
  self->window = window;
  // Cleared by GTK if the window is ever destroyed, so present_window cannot
  // touch a dead one.
  g_object_add_weak_pointer(G_OBJECT(window),
                            reinterpret_cast<gpointer*>(&self->window));

  // Use a header bar when running in GNOME as this is the common style used
  // by applications and is the setup most users will be using (e.g. Ubuntu
  // desktop).
  // If running on X and not using GNOME then just use a traditional title bar
  // in case the window manager does more exotic layout, e.g. tiling.
  // If running on Wayland assume the header bar will work (may need changing
  // if future cases occur).
  gboolean use_header_bar = !windowless;
#ifdef GDK_WINDOWING_X11
  GdkScreen* screen = gtk_window_get_screen(window);
  if (GDK_IS_X11_SCREEN(screen)) {
    const gchar* wm_name = gdk_x11_screen_get_window_manager_name(screen);
    if (g_strcmp0(wm_name, "GNOME Shell") != 0) {
      use_header_bar = FALSE;
    }
  }
#endif
  if (use_header_bar) {
    GtkHeaderBar* header_bar = GTK_HEADER_BAR(gtk_header_bar_new());
    gtk_widget_show(GTK_WIDGET(header_bar));
    gtk_header_bar_set_title(header_bar, "airclone");
    gtk_header_bar_set_show_close_button(header_bar, TRUE);
    gtk_window_set_titlebar(window, GTK_WIDGET(header_bar));
  } else {
    gtk_window_set_title(window, "airclone");
  }

  // Must run BEFORE the window is realized: setting the visual on an
  // already-realized window has no effect.
  apply_window_chrome(window);

  gtk_window_set_default_size(window, kWidth, kHeight);

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  GdkRGBA background_color;
  // Background defaults to black, override it here if necessary, e.g. #00000000
  // for transparent.
  gdk_rgba_parse(&background_color, "#000000");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  // Show the window when Flutter renders - unless this run wants none, in which
  // case nothing ever maps the toplevel and it stays invisible. Realizing still
  // happens either way: that is what creates the GL context the engine starts
  // on.
  // A `--tray` launch is windowed but starts hidden: the tray shows it.
  if (!windowless && !self->start_hidden) {
    g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb),
                             self);
  }
  gtk_widget_realize(GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));

  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  self->window_channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)),
      "airclone/window", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(self->window_channel,
                                            window_method_cb, self, nullptr);

  // Every window desktop_multi_window creates (each pop-out image viewer) gets
  // the generated plugins registered on its own engine.
  desktop_multi_window_plugin_set_window_created_callback(
      [](FlPluginRegistry* registry) { fl_register_plugins(registry); });

  // fl_register_plugins SHOWS THE WINDOW. flutter_acrylic's Linux registrar
  // ends with gtk_widget_show() on the toplevel - see its
  // flutter_acrylic_plugin_register_with_registrar - so registering plugins
  // maps a window whatever this runner intended. Not connecting "first-frame"
  // is therefore not enough on its own; CI caught exactly that
  // ("--webui mapped a window"). Hide it again in the same turn of the loop,
  // before the main loop runs and X flushes.
  if (windowless) {
    gtk_widget_hide(GTK_WIDGET(window));
  } else {
    g_signal_connect(view, "map", G_CALLBACK(view_mapped_cb), nullptr);
    gtk_widget_grab_focus(GTK_WIDGET(view));
    if (self->start_hidden) gtk_widget_hide(GTK_WIDGET(window));
  }
}

// Implements GApplication::local_command_line.
static gboolean my_application_local_command_line(GApplication* application,
                                                  gchar*** arguments,
                                                  int* exit_status) {
  MyApplication* self = MY_APPLICATION(application);
  // Strip out the first argument as it is the binary name.
  self->dart_entrypoint_arguments = g_strdupv(*arguments + 1);

  // Before g_application_register: that is where GTK initialises and opens
  // the display, and --version must not need one.
  if (WantsCliInfo(self->dart_entrypoint_arguments)) {
    if (HasArg(self->dart_entrypoint_arguments, "--help") ||
        HasArg(self->dart_entrypoint_arguments, "-h")) {
      PrintHelp();
    } else {
      PrintVersion();
    }
    *exit_status = 0;
    return TRUE;
  }

  self->assistant_host = WantsAssistantHost(self->dart_entrypoint_arguments);
  const bool unseen = self->assistant_host ||
                      WantsWindowlessDart(self->dart_entrypoint_arguments);
  if (unseen && !GlesAvailable()) {
    g_printerr(
        "Airclone could not start: libGLESv2.so.2 (OpenGL ES) is not "
        "installed.\n"
        "\n"
        "On Linux the app's engine needs it to start, even for --webui, where\n"
        "no window is shown. Install your distribution's Mesa GLES package, for\n"
        "example:\n"
        "\n"
        "  sudo apt install libgles2      (Debian, Ubuntu, WSL)\n"
        "  sudo dnf install mesa-libGLES  (Fedora)\n"
        "\n"
        "then run the same command again.\n");
    *exit_status = 1;
    return TRUE;
  }

  // Windowless does not mean display-free, however much it should. The public
  // flutter_linux API starts an engine only by realizing an FlView, and that
  // needs a GdkWindow, so GTK must be able to open a display even though
  // nothing is ever shown on it. Say so plainly: without this the user meets
  // GTK's own "cannot open display" and has no idea what to do about it.
  if (unseen && g_getenv("DISPLAY") == nullptr &&
      g_getenv("WAYLAND_DISPLAY") == nullptr) {
    g_printerr(
        "Airclone could not start: no display.\n"
        "\n"
        "This command shows no window, but the app's engine can only be\n"
        "started against a display server. On a machine that has none, run it\n"
        "against a virtual one:\n"
        "\n"
        "  sudo apt install xvfb          (Debian, Ubuntu, WSL)\n"
        "  xvfb-run -a airclone --webui\n"
        "\n"
        "Over SSH, `ssh -X` also works.\n");
    *exit_status = 1;
    return TRUE;
  }

  const gboolean windowless =
      WantsWindowlessDart(self->dart_entrypoint_arguments);
  self->start_hidden =
      self->assistant_host ||
      (!windowless && HasArg(self->dart_entrypoint_arguments, "--tray"));

  // Single instance for the windowed app (#54), so "Start in the tray at sign
  // in" plus a launch from the app menu shows the running Airclone instead of
  // starting a second one. Windowless runs stay NON_UNIQUE: the scheduler
  // starts `--run-task` while the app may be open, and that run must happen in
  // its own process, not be handed to this one as an activate. Snap would need
  // a D-Bus slot for the app id, and there is no snap, so it is left out.
  if (!windowless && g_getenv("SNAP") == nullptr) {
    // 0 is G_APPLICATION_DEFAULT_FLAGS, spelled so it builds against GLib
    // older than 2.74 (Ubuntu 22.04) and without the FLAGS_NONE deprecation.
    g_application_set_flags(application, static_cast<GApplicationFlags>(0));
  }

  g_autoptr(GError) error = nullptr;
  if (!g_application_register(application, nullptr, &error)) {
    g_warning("Failed to register: %s", error->message);
    *exit_status = 1;
    return TRUE;
  }

  // Already running: a sign-in launch has nothing to add; anything else asks
  // the running instance (my_application_activate there) to show its window.
  if (g_application_get_is_remote(application)) {
    if (!self->start_hidden) g_application_activate(application);
    *exit_status = 0;
    return TRUE;
  }

  g_application_activate(application);
  *exit_status = 0;

  return TRUE;
}

// Implements GApplication::startup.
static void my_application_startup(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application startup.

  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
}

// Implements GApplication::shutdown.
static void my_application_shutdown(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application shutdown.

  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

// Implements GObject::dispose.
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  g_clear_object(&self->window_channel);
  g_clear_object(&self->until_shown);
  if (self->window != nullptr) {
    g_object_remove_weak_pointer(G_OBJECT(self->window),
                                 reinterpret_cast<gpointer*>(&self->window));
    self->window = nullptr;
  }
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->local_command_line =
      my_application_local_command_line;
  G_APPLICATION_CLASS(klass)->startup = my_application_startup;
  G_APPLICATION_CLASS(klass)->shutdown = my_application_shutdown;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {}

MyApplication* my_application_new() {
  // Set the program name to the application ID, which helps various systems
  // like GTK and desktop environments map this running application to its
  // corresponding .desktop file. This ensures better integration by allowing
  // the application to be recognized beyond its binary name.
  g_set_prgname(APPLICATION_ID);

  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID, "flags",
                                     G_APPLICATION_NON_UNIQUE, nullptr));
}
