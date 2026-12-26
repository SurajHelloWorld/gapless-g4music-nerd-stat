# Gapless-Enhanced 4.6.2 — synchronized lyrics edition

## Usage

Select a local track and click the text-lines icon in the player header.
The lyric panel opens in a separate 360-pixel column inside the original
window. Artwork, track information and playback controls remain visible.
The window is not forcibly resized when toggling the drawer; KDE Wayland
controls position. The full window size and drawer state are saved, with the
drawer restored before the toplevel is mapped. Resize the window manually
or maximize for a wide three-column layout. Click a timed line to seek.

Lyrics are read from a same-basename .lrc sidecar, embedded lyric tags, or a
previously cached result. The parser supports LRC repeated timestamps,
decimal fractions, offsets and plain unsynchronized lyrics. The currently
playing line is emphasized and the view animates to the line. Synchronization
uses GStreamer's playback clock; it is line-by-line rather than word-by-word.
Availability and accuracy depend on the provider's matching timestamps.

The Lyrics button itself initiates online lookup. Revision 7 remembers the drawer state across launches and removes the oversized top margin. There is no
checkbox and no separate activation step. Opening the drawer checks local and
cached lyrics first, then automatically requests LRCLIB if no local copy is
available. It searches exact tags, then relaxed soundtrack-title and primary-artist tags,
validating recording duration. If LRCLIB has no timed match, it also tries the public cache-first Better Lyrics
TTML endpoint (https://docs.betterlyrics.org/), converting the real timestamps to
line-synced LRC. If neither source has timed lyrics, an LRCLIB plain match or
lyrics.ovh plain-text result is used. Old plain caches are retried once; the retry
button also remains available on plain results. The source is shown in the drawer. A previously open drawer
can initiate lyric lookup when the app restarts. Closing the drawer stops new requests. An already in-flight lyric
request may finish and be cached, and a result for a different track is ignored.
LRCLIB and Better Lyrics requests contain only title, artist, album and rounded duration; lyrics.ovh receives
only the cleaned title and primary artist. Neither receives audio
or local paths. A received lyric is cached under ~/.cache/g4music/lyrics (or
XDG_CACHE_HOME) with a hashed local track key. Delete that directory to clear
the cache. Retry is available when a lookup fails.

The drawer uses a slide-in/out transition and leaves the main library/player
width unchanged on an unconstrained desktop. It honors GTK's reduced-motion
setting. Lyrics have a crossfade loading view, larger text, subdued inactive
lines, time-based eased scrolling and click-to-seek. Manual wheel scrolling
temporarily suspends auto-follow; use Follow lyrics to return to the live line.

The main player retains the mandatory seccomp policy from revision 2,
blocking direct IP sockets and allowing local UNIX sockets and NETLINK_ROUTE
for the image decoder. A small dedicated child is created before the filter,
waiting over a private socketpair. It is the only component that can open
Internet connections. It accepts bounded metadata fields, constructs fixed
HTTPS LRCLIB /api/get and /api/search requests, Better Lyrics /getLyrics, or a lyrics.ovh /v1 request, disables proxies and redirects, verifies TLS
against the local system trust store, limits response size and request time,
and returns only the selected lyrics field and an optional provider marker. The helper is
not a kernel-enforced destination firewall; its allowed destination is enforced
by its code. It inherits no extra file descriptors and exits when the parent
dies. No telemetry, audio upload or update downloader was added.

## Native build

Install the normal GTK4, libadwaita, GStreamer, Vala, Meson and GCC build
dependencies together with libseccomp, libcurl and libcjson development
packages. On Fedora the included RPM spec lists build prerequisites. For
Debian, use libcurl4-gnutls-dev, libcjson-dev and libseccomp-dev.

    meson setup build --prefix=/usr --buildtype=release --wrap-mode=nodownload
    meson compile -C build
    meson test -C build --print-errorlogs

## AppImage build

The distributed x86_64 AppImage uses the previously working Debian-based
AppDir, GTK 4.18.6 with the DMA-BUF negotiation patch in packaging/,
libadwaita, GStreamer 1.26, old GdkPixbuf image loaders, and the same
AppRun loader configuration. It deliberately retains the older compatible
GTK patch rather than bundling Fedora's newer libraries. The AppDir must
contain the application resources, schemas, GStreamer plugins, GdkPixbuf
loaders, dependencies and their licenses. Build the player in a compatible
Debian 13 environment; install it into the prepared AppDir, including
libseccomp.so.2, libcurl-gnutls.so.4 and libcjson.so.1 with their dependencies.
See packaging/repack-appimage.sh for the final repack process.

GTK upstream source: https://download.gnome.org/sources/gtk/4.18/gtk-4.18.6.tar.xz
Bundled dependency source packages are available from Debian's package archive.
The application GPL license is COPYING. The AppImage carries dependency notices.

## Validation

Prior build validation: Meson checks passed: desktop file, GSettings schema, offline
network policy, LRC playback timing, and helper IPC after the network filter.
An extracted AppImage --help invocation succeeded. The mock Wayland
DMA-BUF v6 test verified that GTK binds protocol v5; the mock has no real
desktop surface. Bundled pixbuf loaders decoded locally generated JPEG and PNG.
A regression test linked against the actual production player objects decoded a synthetic
3-second FLAC with a fake audio sink and confirmed duration retrieval after preroll,
matching equal URIs with distinct storage, and rejection of an unrelated URI. A second
regression test using an isolated X11 test entry point and Xvfb verified the real GTK
layout: width 790 -> 1190 -> 790, main library/player width stayed 790, and both lyrics
and cover were mapped while open. The test used a stubbed lyrics response with
original sample lines, confirmed zero requests before opening, exactly one automatic
request after opening, no checkbox, and correct active-line highlighting after clicking a timed line.
Production main retains the network filter; the test-only entry point did not use it
so Xvfb could communicate over loopback. The sandbox does not have a physical KDE
Wayland desktop. Audible output, live LRCLIB access and synchronized lyric rendering
on that desktop have not been verified. No copyrighted track or live lyrics were downloaded during testing.


Revision 7: timed local, embedded or cached lyrics take precedence; online
synchronized results then take precedence over unsynchronized embedded
or cached lyrics. Cached network results identify LRCLIB, Better Lyrics
or lyrics.ovh. The responsive cover uses up to 85 percent of the player
width and the stats sit underneath. The original album-colored background
is retained. Playback time labels show whole elapsed seconds, seek range
retains fractional duration, and exact FLAC sample duration is preferred.

## R8: Word and syllable timing

R8 retains the start/end timestamps in timed TTML spans and QRC words,
rather than flattening them into line-only LRC. GTK/Pango highlights
each timed segment progressively using UTF-8 byte offsets, with a
frame-clock interpolation bounded by the player's position polls.
Line seeking, pause, and the existing drawer layout remain intact.

The lookup worker prefers Better Lyrics' TTML endpoint (whose primary
upstream is lrc.red), then QQ word timing via its documented API,
then LRCLIB and KuGou line timing; plain text remains a last resort.
A high-resolution result outranks a line-only result. Existing cached
line lyrics are shown during upgrade attempts and remain a fallback.
Cache files retain provider labels and an R8 revision marker.
Better Lyrics may require an API key for uncached TTML; failures fall back.

Direct lrc.red is optional because its public API requires an identifying
application link plus contact email. To enable it, launch with your
own contact (not supplied by this build):

    G4MUSIC_LRC_RED_CONTACT='your-email@example.com' g4music

The contact is passed only in the lrc.red request's User-Agent. Direct
lookup first uses a locally embedded ISRC if available, otherwise strict
title/artist/duration matching via the metadata search endpoint. The
display credits and links to lrc.red. No cover or audio requests use
that endpoint. No private NetEase endpoints or credentials are used.

All network requests remain in the separate lyrics helper. The seccomp
policy of the main player is unchanged; URLs are fixed, HTTPS-only,
redirects and proxies disabled. Test fixtures are synthetic; live
catalog availability and exact song timing depend on providers.

Local enhanced LRC files with inline timestamps are also supported.
Word highlighting uses only supplied timings; untimed segments retain
normal line-level behavior. R8 includes headless parser, Pango attribute,
recording match, and IPC/network-filter regression checks. The GTK
window test harness is included for systems with a working local display.

## R10: Keyless NetEase and direct KuGou

The worker prioritizes the optional direct LRC.RED lookup, then Better Lyrics
TTML and QQ, NetEase YRC/KLyric (and LRC), and the Better Lyrics KuGou
endpoint before committing to a line-only result. LRCLIB and direct KuGou
public LRC supply further line-level fallbacks; lyrics.ovh is plain text.
NetEase uses HTTPS public search and lyric routes only; no account cookies
or private API encryption. NetEase search requires title, artist and duration
within three seconds; KuGou applies the same validation.
The direct KuGou candidate token is not a user credential. No audio, album
art, user files, telemetry, or update requests are sent. Cached line results
are displayed immediately and checked for a higher-resolution result once
per track selection, even when generated by an earlier revision. Word-timed
local and cached results remain preferred. R10 adds synthetic fixtures for
NetEase YRC, recording matching, KuGou decoding and header isolation.
Provider availability and actual catalog coverage are not verified in CI.

## R11: TTML sync repair

The Better Lyrics / LRC.RED TTML parser accepts bare seconds, clock forms,
ms/s durations, nested word spans and lines without a paragraph start. A
missing end can use the next explicitly timed span or paragraph end; no
synthetic word times are generated. Old TTML-provider cache entries are
rechecked, and refresh remains available even on word-timed entries. The
existing lyric-only HTTPS worker and playback clock remain unchanged.

## R12: Better Lyrics auto-follow

Better Lyrics uses the first real word timestamp per paragraph as the line
anchor, leaving the working direct LRC.RED timestamp path unchanged. GTK
tracks the current word's rendered Pango row for wrapped lyrics, retries
following after scroll geometry changes, and avoids restarting animations
for consecutive words on the same visual row. Older Better Lyrics caches
are rechecked. Manual scrolling still suspends follow until resumed.

## R13: Project rename

The project and application display name are Gapless-Enhanced. The RPM is
`gapless-enhanced`, with an upgrade path from `g4music-nerdstats`. The upstream
application ID, GSettings schema, data/cache directories and executable remain
compatible; the RPM also adds the `gapless-enhanced` command.
