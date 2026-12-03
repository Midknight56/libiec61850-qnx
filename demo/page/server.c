/* SPDX-License-Identifier: GPL-3.0-or-later */
#define _POSIX_C_SOURCE 200809L
#define _QNX_SOURCE

#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <sched.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/resource.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <unistd.h>

struct route {
    const char *url;
    const char *file;
    const char *type;
};

static const struct route routes[] = {
    {"/", "index.html", "text/html"},
    {"/page.js", "page.js", "text/javascript"},
    {"/page.css", "page.css", "text/css"},
    {"/events", NULL, "application/x-ndjson"},
    {"/settings", "accepted.conf", "text/plain"},
    {"/settings-result", "result.txt", "text/plain"},
    {"/breaker-log", "breaker.log", "text/plain"}
};

static const char relay_device[] = "/dev/relay/events";

static int lower_priority(void)
{
#ifdef __QNXNTO__
    struct sched_param priority = {.sched_priority = 10};
    if (sched_setscheduler(0, SCHED_RR, &priority) == -1 ||
        sched_getscheduler(0) != SCHED_RR ||
        sched_getparam(0, &priority) == -1 || priority.sched_priority != 10) {
        fputs("Could not set or read back page priority 10\n", stderr);
        return -1;
    }
    printf("Page priority: round robin %d\n", priority.sched_priority);
#else
    if (setpriority(PRIO_PROCESS, 0, 10) == -1 ||
        getpriority(PRIO_PROCESS, 0) != 10) {
        fputs("Could not set or read back page nice value 10\n", stderr);
        return -1;
    }
    puts("Page priority: nice 10");
#endif
    return 0;
}

static void send_file(FILE *reply, const char *file, const char *type)
{
    struct stat info;
    FILE *input = fopen(file, "rb");
    if (input == NULL || fstat(fileno(input), &info) != 0 || !S_ISREG(info.st_mode)) {
        fputs("HTTP/1.0 404 Not Found\r\nCache-Control: no-store\r\n\r\n", reply);
        if (input != NULL)
            fclose(input);
        return;
    }
    fprintf(reply, "HTTP/1.0 200 OK\r\nContent-Type: %s; charset=utf-8\r\n"
                   "Content-Length: %lld\r\nCache-Control: no-store\r\n"
                   "X-Content-Type-Options: nosniff\r\n\r\n",
            type, (long long)info.st_size);
    char buffer[8192];
    off_t remaining = info.st_size;
    while (remaining > 0) {
        size_t requested = remaining < (off_t)sizeof(buffer) ? (size_t)remaining : sizeof(buffer);
        size_t count = fread(buffer, 1, requested, input);
        if (count == 0 || fwrite(buffer, 1, count, reply) != count)
            break;
        remaining -= (off_t)count;
    }
    fclose(input);
}

static void send_events(FILE *reply, const char *type)
{
    int input = open(relay_device, O_RDONLY | O_NONBLOCK);
    if (input == -1) {
        fputs("HTTP/1.0 503 Service Unavailable\r\nCache-Control: no-store\r\n\r\n", reply);
        return;
    }
    char bytes[8192];
    size_t remaining = 512 * 1024;
    ssize_t count = read(input, bytes, sizeof(bytes));
    if (count < 0 && errno != EAGAIN) {
        fputs("HTTP/1.0 503 Service Unavailable\r\nCache-Control: no-store\r\n\r\n", reply);
        close(input);
        return;
    }
    fprintf(reply, "HTTP/1.0 200 OK\r\nContent-Type: %s; charset=utf-8\r\n"
                   "Cache-Control: no-store\r\nX-Content-Type-Options: nosniff\r\n\r\n", type);
    while (count > 0) {
        if (fwrite(bytes, 1, (size_t)count, reply) != (size_t)count)
            break;
        remaining -= (size_t)count;
        if (!remaining)
            break;
        size_t requested = remaining < sizeof(bytes) ? remaining : sizeof(bytes);
        count = read(input, bytes, requested);
    }
    close(input);
}

static int read_url(int client, char url[128])
{
    char request[8192] = {0};
    size_t used = 0;
    while (used < sizeof(request) - 1) {
        ssize_t count = recv(client, request + used, sizeof(request) - used - 1, 0);
        if (count <= 0)
            return -1;
        used += (size_t)count;
        if (strstr(request, "\r\n\r\n") != NULL) {
            char version[9];
            return sscanf(request, "GET %127s %8s", url, version) == 2 &&
                   (strcmp(version, "HTTP/1.0") == 0 || strcmp(version, "HTTP/1.1") == 0)
                   ? 0 : -1;
        }
    }
    return -1;
}

static void serve(int client, char **paths)
{
    struct timeval timeout = {.tv_sec = 2};
    if (setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &timeout, sizeof(timeout)) != 0 ||
        setsockopt(client, SOL_SOCKET, SO_SNDTIMEO, &timeout, sizeof(timeout)) != 0) {
        close(client);
        return;
    }

    FILE *reply = fdopen(client, "w");
    if (reply == NULL) {
        close(client);
        return;
    }
    char url[128];
    if (read_url(client, url) == 0) {
        for (size_t i = 0; i < sizeof(routes) / sizeof(routes[0]); ++i) {
            const struct route *route = &routes[i];
            if (strcmp(route->url, url) != 0)
                continue;
            char file[4096];
            if (route->file == NULL && strcmp(paths[1], relay_device) == 0) {
                send_events(reply, route->type);
            } else if (route->file == NULL) {
                send_file(reply, paths[1], route->type);
            } else {
                const char *directory = i < 3 ? paths[0] : paths[2];
                int length = snprintf(file, sizeof(file), "%s/%s", directory, route->file);
                if (length >= 0 && (size_t)length < sizeof(file))
                    send_file(reply, file, route->type);
                else
                    fputs("HTTP/1.0 500 Internal Server Error\r\n\r\n", reply);
            }
            fclose(reply);
            return;
        }
        fputs("HTTP/1.0 404 Not Found\r\n\r\n", reply);
    } else {
        fputs("HTTP/1.0 400 Bad Request\r\n\r\n", reply);
    }
    fclose(reply);
}

int main(int argc, char **argv)
{
    if (argc != 5) {
        fputs("Usage: relay-page PORT ASSET_DIR EVENTS_PATH SETTINGS_DIR\n", stderr);
        return 2;
    }
    char *end;
    long port = strtol(argv[1], &end, 10);
    if (*argv[1] == '\0' || *end != '\0' || port < 0 || port > 65535)
        return 2;
    if (lower_priority() != 0)
        return 1;

    signal(SIGPIPE, SIG_IGN);
    struct sockaddr_in address = {.sin_family = AF_INET, .sin_port = htons((unsigned short)port)};
#ifdef __QNXNTO__
    address.sin_addr.s_addr = htonl(INADDR_ANY);
#else
    address.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
#endif
    socklen_t size = sizeof(address);
    int server = socket(AF_INET, SOCK_STREAM, 0);
    if (server == -1 || bind(server, (struct sockaddr *)&address, size) != 0 ||
        listen(server, 16) != 0 || getsockname(server, (struct sockaddr *)&address, &size) != 0) {
        perror("Page listener");
        return 1;
    }
    printf("Page port: %u\n", (unsigned)ntohs(address.sin_port));
    fflush(stdout);
    for (;;) {
        int client = accept(server, NULL, NULL);
        if (client >= 0)
            serve(client, argv + 2);
        else if (errno != EINTR) {
            perror("Page accept");
            return 1;
        }
    }
}
