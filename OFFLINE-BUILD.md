> This document describes revision 2 of the offline player. The lyrics edition retains the main-player filter but adds a dedicated lyrics-provider helper activated only by opening the lyrics drawer. See LYRICS-README.md for the current privacy model and build dependencies.

# Fedora 45 local-only release

This is the supplied Gapless 4.6.2 NerdStats source, with small changes
to disable remote media and prevent direct network access in the process. Local route-netlink access
is required for Fedora 45 sandboxed artwork decoding.

## Runtime restrictions

- Before GIO, GTK and GStreamer initialize, a mandatory seccomp filter
  rejects IPv4, IPv6 and other remote-network socket families.
  The local kernel NETLINK_ROUTE interface is permitted so Bubblewrap
  can initialize Glycin's isolated image decoder sandbox. Other netlink
  protocols remain blocked.
  It also rejects io_uring_setup, preventing alternative socket creation.
  The filter is inherited by child processes; startup fails if it cannot
  be installed. No root privileges, firewall rules or SELinux changes
  are used.
- Local UNIX sockets remain available to support Wayland, PipeWire,
  PulseAudio, and session D-Bus/MPRIS.
- GIO local VFS and dummy proxy resolver are selected; remote file
  URIs, remote thumbnail preference, MPRIS SMB advertisement and
  clickable About website/issue links are disabled.
- The restriction is not a whole-desktop sandbox. Trusted system
  services reached over local D-Bus, remote filesystem mounts,
  already-open descriptors and files served by other applications
  are outside its direct control. Use local disk files for offline
  operation. The app does not intentionally delegate network requests.

The native package uses Fedora system libraries. No library, codec
bundle, custom installation scriptlet, update downloader or telemetry
service is included. The build is unsigned because no trusted signing key
was provided; SHA-256 checksums allow comparison of the delivered bytes.

## Build reproducibly

Provision normal Fedora 45 development packages from official repositories
using the BuildRequires in the spec. Place this source tarball in SOURCES
and the spec file in SPECS. After dependencies are installed, run:

    rpmbuild -ba SPECS/g4music-nerdstats.spec

Meson is configured with downloads disabled, and RPM checks include a
socket-filter test as well as desktop file and schema validation.
