#include "my_application.h"

#include <errno.h>
#include <limits.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

#include <string>
#include <vector>

// The commands that belong to the console program beside the app. Same list as
// kCommandNames in packages/airclone_wire/lib/src/cli/parse.dart; the parity
// test holds them together.
static const char* kCliCommands[] = {
    "places", "ls", "find", "stat", "size", "cat", "mkdir", "copy",
    "move", "rename", "delete", "task", "transfers", "stop", "console", "cli",
    "mcp"};

static bool IsCliCommand(const char* arg) {
  if (arg == nullptr) return false;
  if (strcmp(arg, "--mcp") == 0) return true;
  for (const char* command : kCliCommands) {
    if (strcmp(arg, command) == 0) return true;
  }
  return false;
}

static std::string ExecutableDir(const char* argv0) {
  char buffer[PATH_MAX + 1];
  const ssize_t length = readlink("/proc/self/exe", buffer, PATH_MAX);
  std::string path;
  if (length > 0) {
    buffer[length] = '\0';
    path = buffer;
  } else if (argv0 != nullptr) {
    path = argv0;
  }
  const std::string::size_type slash = path.find_last_of('/');
  return slash == std::string::npos ? std::string(".") : path.substr(0, slash);
}

int main(int argc, char** argv) {
  // `airclone <command>` and `airclone --mcp` belong to airclone-cli beside
  // this program. execv before GTK exists, so no window and no display needed.
  if (argc >= 2 && IsCliCommand(argv[1])) {
    const std::string cli = ExecutableDir(argv[0]) + "/airclone-cli";
    if (access(cli.c_str(), X_OK) != 0) {
      fprintf(stderr,
              "airclone: airclone-cli is missing beside this program "
              "(expected at %s).\n",
              cli.c_str());
      return 1;
    }
    std::vector<char*> forwarded(argv, argv + argc);
    forwarded[0] = const_cast<char*>(cli.c_str());
    forwarded.push_back(nullptr);
    execv(cli.c_str(), forwarded.data());
    fprintf(stderr, "airclone: could not run %s: %s\n", cli.c_str(),
            strerror(errno));
    return 1;
  }
  g_autoptr(MyApplication) app = my_application_new();
  return g_application_run(G_APPLICATION(app), argc, argv);
}
