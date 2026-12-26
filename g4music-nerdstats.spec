Name:           g4music-nerdstats
Version:        4.6.2
Release:        10%{?dist}
Summary:        Gapless music player with technical audio statistics and offline mode

License:        GPL-3.0-or-later
URL:            https://gitlab.gnome.org/neithern/g4music
Source0:        %{name}-%{version}.tar.gz
ExclusiveArch:  x86_64

BuildRequires:  gcc
BuildRequires:  meson
BuildRequires:  ninja-build
BuildRequires:  vala
BuildRequires:  gettext
BuildRequires:  desktop-file-utils
BuildRequires:  appstream
BuildRequires:  pkgconfig(gtk4)
BuildRequires:  pkgconfig(libadwaita-1)
BuildRequires:  pkgconfig(gstreamer-1.0)
BuildRequires:  pkgconfig(gstreamer-tag-1.0)
BuildRequires:  pkgconfig(glib-2.0)
BuildRequires:  pkgconfig(libseccomp)
BuildRequires:  libcurl-devel
BuildRequires:  cjson-devel

Requires:       gstreamer1-plugins-base
Requires:       gstreamer1-plugins-good
Recommends:     gstreamer1-plugins-bad-free
Recommends:     gstreamer1-plugins-ugly-free
Recommends:     gstreamer1-plugin-libav
# The desktop file, GSettings schema and executable share upstream paths.
Conflicts:      g4music
Conflicts:      gapless

%description
A lightweight native GTK music player with gapless playback, original
technical track statistics, optional word- and line-synchronized lyrics and a local-only player runtime. Its seccomp policy
prevents creation of IP and remote-network sockets while retaining local
Wayland, audio server, D-Bus and the route-netlink interface needed by
sandboxed image decoders. An opt-in lyrics worker uses HTTPS to LRCLIB, Better Lyrics, optional lrc.red, NetEase, KuGou and lyrics.ovh only. Uses Fedora system libraries
without bundled multimedia runtimes.

%prep
%autosetup -n %{name}-%{version}

%build
%meson --wrap-mode=nodownload
%meson_build

%install
%meson_install
%find_lang g4music

%check
%meson_test

%files -f g4music.lang
%license COPYING
%doc README.md OFFLINE-BUILD.md LYRICS-README.md
%{_bindir}/g4music
%{_datadir}/applications/com.github.neithern.g4music.desktop
%{_datadir}/dbus-1/services/com.github.neithern.g4music.service
%{_datadir}/metainfo/com.github.neithern.g4music.metainfo.xml
%{_datadir}/glib-2.0/schemas/com.github.neithern.g4music.gschema.xml
%{_datadir}/icons/hicolor/scalable/apps/com.github.neithern.g4music.svg
%{_datadir}/icons/hicolor/symbolic/apps/com.github.neithern.g4music-symbolic.svg

%changelog
* Sat Dec 26 2026 Local build <local@localhost> - 4.6.2-9
- Add optional Better Lyrics key import and LRC.RED contact settings.

* Sat Dec 26 2026 Local build <local@localhost> - 4.6.2-8
- Preserve word and syllable timing in lyrics, prefer high-resolution providers and upgrade cached line lyrics.
- Add optional direct lrc.red and QQ/KuGou via Better Lyrics.

* Fri Dec 25 2026 Local build <local@localhost> - 4.6.2-7
- Enlarge responsive artwork, group audio statistics, match gradient dividers and refine typography.
- Prioritize synchronized lyrics and retain provider attribution on cached results.
- Reset stale progress on track changes and use exact FLAC duration when available.

* Fri Dec 25 2026 Local build <local@localhost> - 4.6.2-6
- Keep the lyrics drawer inside the existing window geometry and restore layout before mapping.
- Add a synchronized TTML fallback via Better Lyrics and refresh plain cached results.

* Fri Dec 25 2026 Local build <local@localhost> - 4.6.2-5
- Remember lyrics drawer state, remove oversized top padding and improve lyrics matching.
- Add lyrics.ovh plain-text fallback.

* Fri Dec 25 2026 Local build <local@localhost> - 4.6.2-4
- Polish lyrics drawer, animation and typography; automatically look up lyrics on open.

* Fri Dec 25 2026 Local build <local@localhost> - 4.6.2-3
- Add synchronized lyrics, local LRC, cache and opt-in LRCLIB worker.

* Fri Dec 25 2026 Local build <local@localhost> - 4.6.2-2
- Allow local NETLINK_ROUTE for the Glycin image decoder sandbox.
- Keep IP and other remote-network sockets blocked.

* Fri Dec 25 2026 Local build <local@localhost> - 4.6.2-1
- Package the supplied NerdStats source for Fedora 45.
- Restrict network socket creation and reject remote media URIs.
