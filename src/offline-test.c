#include "offline.h"
#include <errno.h>
#include <sys/socket.h>
#include <linux/netlink.h>
#include <sys/wait.h>
#include <unistd.h>
#include <stdlib.h>
#include <stdio.h>

static int denied (int family)
{
    int fd = socket (family, SOCK_STREAM, 0);
    if (fd >= 0) {
        close (fd);
        return 0;
    }
    return errno == EPERM;
}

int main (void)
{
    int pair[2];
    int route_before = socket (AF_NETLINK, SOCK_RAW, NETLINK_ROUTE);
    if (route_before >= 0)
        close (route_before);
    if (!g4_enable_offline_mode ()) {
        fputs ("Unable to install offline filter\n", stderr);
        return 1;
    }
    if (!denied (AF_INET) || !denied (AF_INET6)) {
        fputs ("IP socket not blocked\n", stderr);
        return 2;
    }
    int other_netlink = socket (AF_NETLINK, SOCK_RAW, NETLINK_USERSOCK);
    if (other_netlink >= 0 || errno != EPERM) {
        if (other_netlink >= 0)
            close (other_netlink);
        fputs ("Non-route netlink socket not blocked\n", stderr);
        return 5;
    }
    int route_after = socket (AF_NETLINK, SOCK_RAW, NETLINK_ROUTE);
    if (route_after < 0 && route_before >= 0) {
        perror ("NETLINK_ROUTE blocked by offline filter");
        return 6;
    }
    if (route_after >= 0)
        close (route_after);
    else
        puts ("Host already blocks NETLINK_ROUTE; runtime permit cannot be exercised here");
    if (socketpair (AF_UNIX, SOCK_STREAM, 0, pair) != 0) {
        perror ("UNIX socketpair");
        return 3;
    }
    close (pair[0]);
    close (pair[1]);
    pid_t child = fork ();
    if (child == 0)
        _exit (denied (AF_INET) && denied (AF_INET6) ? 0 : 1);
    int status = 0;
    if (child < 0 || waitpid (child, &status, 0) != child ||
        !WIFEXITED (status) || WEXITSTATUS (status) != 0)
        return 4;
    puts ("IPv4 and IPv6 blocked in parent and child; UNIX socketpair permitted");
    return 0;
}
