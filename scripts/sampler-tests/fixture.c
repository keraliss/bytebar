#include <stdio.h>
#include <stdlib.h>
#include <signal.h>
#include <unistd.h>
#include <string.h>

int main(void) {
    const char *mode = getenv("MODE");
    signal(SIGTERM, SIG_IGN);
    signal(SIGHUP, SIG_IGN);
    FILE *file = fopen(getenv("PIDS"), "a");
    fprintf(file, "%d %d\n", getppid(), getpid());
    fclose(file);
    alarm(90);
    if (!strcmp(mode, "spin")) for (;;) {}
    if (!strcmp(mode, "fail")) return 1;
    for (;;) {
        if (strcmp(mode, "stall")) {
            puts(",bytes_in,bytes_out,");
            fflush(stdout);
        }
        sleep(2);
    }
}
