# G4Music NerdStats · Fedora 45 · R12

GTK4 local music player with technical track details, local artwork and
synchronized lyrics. This fork is based on G4Music/Gapless. Licensed under GPLv3 or later.

## Platform builds

The repository root is the current Linux/Fedora NerdStats R12 source, including
the isolated lyrics-only network worker and the TTML synchronization fix.

The existing Windows-compatible implementation is preserved under
[`platforms/windows/`](platforms/windows/). This is a separate platform source
tree retained from the earlier main branch, not a Windows port of the R12
Linux-specific seccomp worker. The Windows GitHub Actions workflow continues
to build that tree. On MSYS2 UCRT64, configure it from the repository root:

    meson setup build-win platforms/windows --buildtype=release --prefix=/ucrt64
    meson compile -C build-win

Linux changes are made in the root source; Windows-specific changes are made
in the Windows tree until the common code is consolidated across platforms.
Both histories are retained in the main merge commit.

## Lyrics providers

Open **Preferences → Lyrics providers**. Free lookups are enabled when
the lyrics panel is open. Better Lyrics cached TTML, QQ and KuGou via
Better Lyrics, NetEase, direct KuGou LRC, LRCLIB and lyrics.ovh work without a bundled credential.

Paste an existing Better Lyrics API key or use **Import key** with a local,
single-line text file. Select **Save**. Only the Better Lyrics API host
receives the key. On HTTP 401/403, the app retries without the key.

A contact email enables direct LRC.RED priority and is included in that
service's User-Agent. A saved email overrides G4MUSIC_LRC_RED_CONTACT.
Use **Clear → Save** to remove both files. Unset the environment variable
as well to disable direct queries. Refresh the current track after editing.

Values are stored as unencrypted owner-only files in
`$XDG_CONFIG_HOME/g4music/providers/` (usually `~/.config/g4music/providers/`).
The original imported file is left untouched. Keep it private. No credentials
belong in this repository. See [lyrics notes](LYRICS-README.md) for timing
and caching details. Historical release notes describe older versions. Cached line lyrics remain visible while the app checks for word timing once per track selection.

## Building on Fedora

Install dependencies listed in the spec with `sudo dnf builddep ./g4music-nerdstats.spec`.
Run `meson setup build`, `meson compile -C build` and `meson test -C build`.
For RPM builds use the source RPM with `rpmbuild --rebuild` or run
`bash packaging/build-rpm.sh` from the project root.

## Upstream documentation

<img align="left" alt="Project logo" src="data/icons/hicolor/scalable/apps/app.svg" />

# Gapless
Play your music elegantly.

<img src="https://gitlab.gnome.org/neithern/screenshots/-/raw/main/g4music/window.png" width="1134"/>
<img src="https://gitlab.gnome.org/neithern/screenshots/-/raw/main/g4music/albums.png" width="1134"/>
<img src="https://gitlab.gnome.org/neithern/screenshots/-/raw/main/g4music/playing.png" width="462"/>
<img src="https://gitlab.gnome.org/neithern/screenshots/-/raw/main/g4music/playlist.png" width="466"/>

Gapless (AKA: G4Music) is a light weight music player written in GTK4, focuses on large music collection.

## Features
- Supports most music file types, Samba and any other remote protocols (depends on GIO and GStreamer).
- Fast loading and parsing thousands of music files in very few seconds, monitor local changes.
- Low memory usage for large music collection with album covers (embedded and external), no thumbnail caches to store.
- Group and sorts by album/artist/title, shuffle list, full-text searching.
- Fluent adaptive user interface for different screen (Desktop, Tablet, Mobile).
- Gaussian blurred cover as background, follows GNOME light/dark mode.
- Supports creating and editing playlists, drag cover to change order or add to another playlist.
- Supports drag and drop with other apps.
- Supports audio peaks visualizer.
- Supports gapless playback.
- Supports normalizing volume with ReplayGain.
- Supports specified audio sink.
- Supports MPRIS control.

## Install from Flathub
<a href="https://flathub.org/apps/com.github.neithern.g4music">
<img src="https://flathub.org/assets/badges/flathub-badge-en.png" width="240"/></a>

## Install from Snapcraft (unofficial)
<a href="https://snapcraft.io/g4music">
<img alt="Get it from the Snap Store" src="https://camo.githubusercontent.com/ab077b20ad9938c23fbdac223ab101df5ed27329bbadbe7f98bfd62d5808f0a7/68747470733a2f2f736e617063726166742e696f2f7374617469632f696d616765732f6261646765732f656e2f736e61702d73746f72652d626c61636b2e737667" data-canonical-src="https://snapcraft.io/static/images/badges/en/snap-store-black.svg" width="240" style="max-width: 100%;"> 

## FreeBSD Dependencies

```bash
pkg install vala meson libadwaita gstreamer1-plugins-all gettext gtk4
```

## How to build 
It is written in Vala, simple and clean code, with few third-party dependencies:

1. Clone the code from gitlab.
2. Install vala, develop packages of gtk4, libadwaita, gstreamer.
3. Run in the project directory:

    `meson setup build --buildtype=release`

    `meson install -C build`

## Change Log
Check the [release tags](https://gitlab.gnome.org/neithern/g4music/-/tags) for change log.
