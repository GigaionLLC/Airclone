// What does LOADING an engine do, before anything calls it, and what happens
// with two of them in one process? Run in CI, on a Mac and on a simulator.
//
//   load-probe a.dylib [b.dylib]   opens each in turn, then asks each its version
//   -DLINKED + -force_load librclone.a   the same, with one engine in the program
#include <dlfcn.h>
#include <mach/mach.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

typedef struct { char *Output; int Status; } Result;
typedef void (*Init)(void);
typedef Result (*Rpc)(char *, char *);

#ifdef LINKED
extern void RcloneInitialize(void);
extern Result RcloneRPC(char *, char *);
#endif

static int threads(void) {
  thread_act_array_t list;
  mach_msg_type_number_t n = 0;
  task_threads(mach_task_self(), &list, &n);
  return (int)n;
}

static void ask(const char *what, Init init, Rpc rpc) {
  init();
  Result r = rpc("core/version", "{}");
  const char *v = strstr(r.Output, "\"version\"");
  printf("%s: status %d %.30s threads %d\n", what, r.Status, v ? v : "?", threads());
}

int main(int argc, char **argv) {
  setvbuf(stdout, NULL, _IONBF, 0);
  sleep(1);
  printf("at main, nothing called: threads %d\n", threads());
  void *handles[8] = {0};
  for (int i = 1; i < argc && i < 8; i++) {
    int before = threads();
    handles[i] = dlopen(argv[i], RTLD_NOW | RTLD_LOCAL);
    if (!handles[i]) { printf("dlopen: %s\n", dlerror()); return 2; }
    sleep(1);
    printf("after dlopen %d, nothing called: threads %d -> %d\n", i, before, threads());
  }
#ifdef LINKED
  ask("the linked engine", RcloneInitialize, RcloneRPC);
#endif
  for (int i = 1; i < argc && i < 8; i++) {
    char what[32];
    snprintf(what, sizeof what, "opened engine %d", i);
    ask(what, (Init)dlsym(handles[i], "RcloneInitialize"), (Rpc)dlsym(handles[i], "RcloneRPC"));
  }
  return 0;
}
