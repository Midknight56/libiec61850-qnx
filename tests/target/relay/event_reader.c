/* SPDX-License-Identifier: GPL-3.0-or-later */
#define _POSIX_C_SOURCE 200809L

#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>
#include <signal.h>

static const char path[] = "/dev/relay/events";

static void alarm_received(int sig)
{
    (void)sig;
}

static int first_event(int fd)
{
    char byte;
    if (read(fd, &byte, 1) != -1 || errno != EAGAIN) {
        fputs("Expected an empty device to return EAGAIN\n", stderr);
        return 1;
    }
    struct sigaction action = {.sa_handler = alarm_received};
    sigemptyset(&action.sa_mask);
    if (fcntl(fd, F_SETFL, 0) == -1 || sigaction(SIGALRM, &action, NULL) == -1) {
        perror("Prepare blocking read");
        return 1;
    }
    alarm(1);
    ssize_t count = read(fd, &byte, 1);
    alarm(0);
    if (count != -1 || errno != EINTR) {
        fputs("Expected a pending read to end when interrupted\n", stderr);
        return 1;
    }
    fputs("Reader waiting for pickup\n", stderr);
    alarm(15);
    while (read(fd, &byte, 1) == 1) {
        if (putchar(byte) == EOF)
            return 1;
        if (byte == '\n')
            return fflush(stdout) == EOF;
    }
    perror("Read next event");
    return 1;
}

static int snapshot(int fd)
{
    char data[8192];
    for (;;) {
        ssize_t count = read(fd, data, sizeof(data));
        if (count == 0 || (count == -1 && errno == EAGAIN))
            return fflush(stdout) == EOF;
        if (count == -1) {
            perror("Read events");
            return 1;
        }
        if (fwrite(data, 1, (size_t)count, stdout) != (size_t)count)
            return 1;
    }
}

int main(int argc, char **argv)
{
    if (argc != 2 || (strcmp(argv[1], "snapshot") && strcmp(argv[1], "wait")))
        return 2;
    int fd = open(path, O_RDONLY | O_NONBLOCK);
    if (fd == -1) {
        perror(path);
        return 1;
    }
    int status = !strcmp(argv[1], "wait") ? first_event(fd) : snapshot(fd);
    close(fd);
    return status;
}
