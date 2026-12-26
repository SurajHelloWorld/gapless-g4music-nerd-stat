/* Local-only runtime policy for this Fedora build.
 * The filter is installed before GTK, GIO or GStreamer initialize, and
 * inherited by every thread and child. UNIX-domain sockets are retained
 * for Wayland, session D-Bus, MPRIS and PipeWire/PulseAudio.
 */
#include "offline.h"
#include <errno.h>
#include <seccomp.h>
#include <sys/socket.h>
#include <linux/netlink.h>

gboolean
g4_enable_offline_mode (void)
{
    scmp_filter_ctx ctx = seccomp_init (SCMP_ACT_ALLOW);
    if (ctx == NULL)
        return FALSE;

    /* Glycin's bubblewrap image decoder sets up its isolated loopback
     * through NETLINK_ROUTE. Permit that local kernel interface, but
     * no IP, packet, Bluetooth or other network socket families. */
    int err = 0;
    for (int family = 0; family < AF_MAX && err == 0; family++) {
        if (family != AF_UNIX && family != AF_NETLINK)
            err = seccomp_rule_add (ctx, SCMP_ACT_ERRNO (EPERM),
                                    SCMP_SYS (socket), 1,
                                    SCMP_A0 (SCMP_CMP_EQ, family));
    }
    if (err == 0)
        err = seccomp_rule_add (ctx, SCMP_ACT_ERRNO (EPERM),
                                SCMP_SYS (socket), 1,
                                SCMP_A0 (SCMP_CMP_GE, AF_MAX));
    if (err == 0)
        err = seccomp_rule_add (ctx, SCMP_ACT_ERRNO (EPERM),
                                SCMP_SYS (socket), 2,
                                SCMP_A0 (SCMP_CMP_EQ, AF_NETLINK),
                                SCMP_A2 (SCMP_CMP_NE, NETLINK_ROUTE));
    if (err == 0)
        err = seccomp_rule_add (ctx, SCMP_ACT_ERRNO (EPERM),
                                SCMP_SYS (socketpair), 1,
                                SCMP_A0 (SCMP_CMP_NE, AF_UNIX));
    /* Prevent socket creation through io_uring instead of socket(2). */
    if (err == 0)
        err = seccomp_rule_add (ctx, SCMP_ACT_ERRNO (EPERM),
                                SCMP_SYS (io_uring_setup), 0);
    if (err == 0)
        err = seccomp_load (ctx);
    seccomp_release (ctx);
    return err == 0;
}
