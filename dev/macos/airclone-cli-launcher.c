/* airclone-cli in Airclone.app: starts the program for this kind of Mac.
 *
 * A Dart program finds its own code by its place in the file, so the programs
 * for Apple and Intel processors cannot be joined into one file: the joined one
 * starts and then finds nothing to run. They lie beside this one instead, and
 * this one, which can be joined, becomes the right one (same process, same
 * input and output, same signals).
 */
#include <limits.h>
#include <mach-o/dyld.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#if defined(__arm64__)
#define KIND "arm64"
#else
#define KIND "x86_64"
#endif

int main(int argc, char **argv) {
  char here[PATH_MAX], real[PATH_MAX], next[PATH_MAX];
  uint32_t size = sizeof(here);
  (void)argc;
  /* realpath: Homebrew and others put a link to this file elsewhere. */
  if (_NSGetExecutablePath(here, &size) != 0 || realpath(here, real) == NULL) {
    fputs("airclone-cli: cannot find its own place\n", stderr);
    return 1;
  }
  char *name = strrchr(real, '/');
  if (name != NULL) *name = '\0';
  int length = snprintf(next, sizeof(next), "%s/airclone-cli-" KIND, real);
  if (length < 0 || (size_t)length >= sizeof(next)) {
    fputs("airclone-cli: the path is too long\n", stderr);
    return 1;
  }
  execv(next, argv);
  perror("airclone-cli: cannot start its program for this Mac");
  return 1;
}
