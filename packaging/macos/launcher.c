// What macOS starts when somebody opens Scrye.app. It holds both kinds of code, so macOS runs
// the one that fits the Mac, and that one starts the Scrye made for the same processor.
//
// It is needed because the two Scryes cannot be merged with lipo the way the libraries are:
// a .NET single-file program finds its contents by their position in the file, and merging
// moves them. execv keeps the process, so to macOS this and Scrye are one and the same app.
#include <libgen.h>
#include <limits.h>
#include <mach-o/dyld.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

#if defined(__arm64__) || defined(__aarch64__)
#define SCRYE "Scrye-arm64"
#else
#define SCRYE "Scrye-x64"
#endif

int main(int argc, char **argv)
{
    (void)argc;
    char given[PATH_MAX], real[PATH_MAX], target[PATH_MAX + 16];
    uint32_t size = sizeof given;
    if (_NSGetExecutablePath(given, &size) != 0 || realpath(given, real) == NULL) {
        fprintf(stderr, "Scrye: cannot tell where the app is\n");
        return 1;
    }
    snprintf(target, sizeof target, "%s/%s", dirname(real), SCRYE);
    argv[0] = target;
    execv(target, argv);
    perror(target);     // only reached when it could not be started
    return 1;
}
