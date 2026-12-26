# Gapless-Enhanced

**A lightweight, local-first GTK4 music player for people who care about their music library, sound quality and synchronized lyrics.**

Gapless-Enhanced is an independent fork of [G4Music / Gapless](https://gitlab.gnome.org/neithern/g4music). It keeps the original player's familiar interface, fast library browsing and gapless playback, while adding audio-file diagnostics, a dedicated lyrics drawer and a privacy-focused Linux networking model.

## Downloads

**Current Linux release: 4.6.2-r13**

| Platform | Package | Status |
| :--- | :--- | :--- |
| Fedora 45 (x86_64) | [Binary RPM](pkgs/fedora/45/gapless-enhanced-4.6.2-13.fc45.x86_64.rpm) | Built and installation-tested |
| Fedora 45 | [Source RPM](pkgs/fedora/45/gapless-enhanced-4.6.2-13.fc45.src.rpm) | For rebuilding |
| Fedora 45 | [SHA-256 checksums](pkgs/fedora/45/SHA256SUMS) | Integrity verification |
| Windows x86_64 | [Windows build workflow](.github/workflows/windows.yml) | Separate compatibility edition |

Open the target package and select **Download raw file**. The Fedora binary is under 500 KiB; it uses installed system libraries rather than bundling an entire GTK/GStreamer runtime. The packages are not distribution-signed.

On Fedora 45, install or upgrade from the directory containing the downloaded RPM:

```bash
sudo dnf install ./gapless-enhanced-4.6.2-13.fc45.x86_64.rpm
```

Verify the downloaded RPM against its SHA-256 value before installing. An unsigned package and its checksum alone do not establish publisher authenticity. This fork deliberately retains the upstream application ID, schema, data/cache paths and `g4music` executable for compatibility. The renamed RPM replaces earlier `g4music-nerdstats` RPMs on upgrade, adds a `gapless-enhanced` command, and conflicts with the upstream G4Music/Gapless packages. Close the player before upgrading.

The Windows source is maintained separately under [`platforms/windows/`](platforms/windows/). It is **not** a Windows port of the current Linux R13 networking policy or lyric synchronization fixes. The Windows workflow builds that edition and exposes its successful build artifacts through Actions. There is no current R13 AppImage; older builds are not advertised as current downloads.

## What makes NerdStats different?

### Original music-player experience

- Browse, search and sort local music by album, artist and title.
- Gapless playback, playlists, shuffle, ReplayGain and audio peak visualization.
- Local embedded and external album artwork, adaptive artwork-colored backgrounds, and GTK4/libadwaita styling.
- Audio output selection and MPRIS integration on Linux.

### Technical audio information

See useful details under the album cover as the current track plays, when available:

| Format | Audio quality | File information |
| :--- | :--- | :--- |
| Codec / container | Bit depth, sample rate, channels, lossless/lossy | Bitrate, file size, exact duration |

These are reported file/stream properties, not a guarantee of mastering quality or the output device's effective audio format.

### Live synchronized lyrics

Open the lyrics button to reveal a dedicated drawer beside the album artwork. The drawer remembers its open state, follows the playing line and progressively highlights timed words or syllables when such data is available. Click a timed line to seek; scroll manually to browse, then use **Follow lyrics** to resume automatic scrolling.

The Linux R13 lookup prefers higher-quality synchronization over line-only and plain-text results. Previously cached line lyrics remain visible while the app checks for a better match. Local word-timed lyrics take priority.

| Source | Supported timing on Linux | Credential |
| :--- | :--- | :--- |
| Local LRC / embedded lyrics | Word-level (enhanced LRC), line-level or plain text | None |
| LRC.RED | Word/syllable, line-level TTML | Contact email for direct requests |
| Better Lyrics | Word/syllable, line-level TTML | Cache hits free; optional API key |
| QQ Music via Better Lyrics | Word-level QRC | No bundled key; service limitations apply |
| NetEase Cloud Music | Word-level YRC/KLyric or line-level LRC | None for supported public endpoints |
| KuGou | Line-level LRC fallback | None for supported public endpoints |
| LRCLIB | Line-level LRC or plain text | None |
| lyrics.ovh | Plain text | None |

The active provider and synchronization type are identified in the panel. Matches and precision depend on the service and the exact recording; word-by-word timing is not generated when the source has none. Public third-party endpoints may change, become rate-limited, or have incomplete coverage.

### Provider setup

By default the player can use keyless lyric endpoints. To configure direct LRC.RED or an optional Better Lyrics API key, open **Preferences → Lyrics providers** and select **Save**.

- LRC.RED requests an identifying contact email and application link; the email is sent only to that service.
- Better Lyrics cached results do not require a key; uncached lookups can require one. Enter a key you are authorized to use or import it from a private single-line text file.
- Keys and contacts are stored locally as owner-only, unencrypted files in `$XDG_CONFIG_HOME/g4music/providers/` (normally `~/.config/g4music/providers/`). Do not commit them to a repository.
- Refresh the current track after changing provider settings. Use **Clear → Save** to remove saved credentials.

See [implementation and synchronization notes](LYRICS-README.md) for caching, provider fallback and timing details.

## Privacy and network access

The current **Linux edition is designed for local music playback**. Its main player uses a seccomp filter that blocks direct Internet sockets while preserving local desktop and audio communication. An isolated lyrics worker may make bounded HTTPS requests to supported lyric providers when the lyrics drawer needs a lookup.

- No telemetry, audio uploads, remote artwork retrieval or built-in update downloader were added.
- Only the metadata needed to locate lyrics is sent: artist, title, album/duration where applicable, or recording ID; providers can see ordinary connection metadata such as IP address.
- HTTPS verification is enabled; redirects and proxies are disabled by the lyrics worker.
- Lyrics are cached locally. The drawer can be closed to avoid new online lyric lookups (an already-started request may finish).
- The worker's destination restrictions are enforced by its code, not an OS-level egress firewall. This is a design description, not an independent security audit.

The Linux seccomp policy does **not** apply to the Windows compatibility edition. See [network/build notes](OFFLINE-BUILD.md) for details.

## Build from source

### Fedora 45 / Linux

Install build tools and dependencies listed in [the RPM spec](gapless-enhanced.spec):

```bash
sudo dnf install meson ninja-build vala gcc gettext rpm-build dnf-plugins-core
sudo dnf builddep ./gapless-enhanced.spec
meson setup build --buildtype=release --wrap-mode=nodownload
meson compile -C build
meson test -C build --print-errorlogs
```

To rebuild the packaged release, use the source RPM:

```bash
rpmbuild --rebuild ./pkgs/fedora/45/gapless-enhanced-4.6.2-13.fc45.src.rpm
```

Alternatively, the [RPM packaging script](packaging/build-rpm.sh) builds from a committed Git source tree. GTK4, libadwaita, GStreamer, libcurl, cJSON and libseccomp are the principal Linux dependencies.

### Windows

Use MSYS2 UCRT64 with the dependency list in [the Windows workflow](.github/workflows/windows.yml):

```bash
meson setup build-win platforms/windows --buildtype=release --prefix=/ucrt64
meson compile -C build-win
```

The platform directory contains the preserved Windows source from the previous main branch. It is built separately until shared functionality can be consolidated across platforms.

## Project structure

| Path | Purpose |
| :--- | :--- |
| `src/` | Current Linux application and metadata/lyrics implementation |
| `data/` | Application icons, schemas and desktop resources |
| `packaging/` | Build and packaging scripts; test harnesses |
| `pkgs/fedora/45/` | Current Fedora binary RPM, source RPM and checksums |
| `platforms/windows/` | Separate Windows-compatible source |
| `LYRICS-README.md` | Lyrics implementation notes and historical revisions |

## Development status

R13 was compiled for Fedora 45 x86_64; all seven Meson test suites passed, including synthetic TTML and timed highlighting regression tests, input matching, provider credentials/header isolation and offline network policy. The RPM passed its digest, installation and help-command smoke checks. Live provider access, the new scroll behavior on a physical KDE Wayland desktop and the current Windows workflow build are not verified by those tests.

Issues and contributions are welcome. For lyric matching problems, include the provider, track title, artist, version/duration and whether the panel reports word, line or plain synchronization. Please do not post full lyrics, API keys, contact emails or private library paths.

## Credits and license

Based on [G4Music / Gapless](https://gitlab.gnome.org/neithern/g4music) by Neithern and upstream contributors. Thanks to the maintainers of the listed lyrics services and the GTK, libadwaita and GStreamer communities.

Licensed under [GPL-3.0-or-later](COPYING). This independent fork is not affiliated with the upstream project or lyrics services.
