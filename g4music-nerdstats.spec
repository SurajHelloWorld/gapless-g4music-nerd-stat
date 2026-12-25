%global debug_package %{nil}
%global app_id com.github.neithern.g4music

Name:           g4music-nerdstats
Version:        4.6.2
Release:        3%{?dist}
Summary:        Lightweight GTK4/Libadwaita music player with NerdStats & synced lyrics

License:        GPL-3.0-or-later
URL:            https://github.com/SurajHelloWorld/gapless-g4music-nerd-stat
Source0:        g4music-%{version}.tar.gz

BuildRequires:  desktop-file-utils
BuildRequires:  gcc
BuildRequires:  gettext
BuildRequires:  meson >= 0.59.0
BuildRequires:  ninja-build
BuildRequires:  vala >= 0.56.0
BuildRequires:  pkgconfig(gio-2.0)
BuildRequires:  pkgconfig(gstreamer-1.0)
BuildRequires:  pkgconfig(gstreamer-tag-1.0)
BuildRequires:  pkgconfig(gtk4)
BuildRequires:  pkgconfig(json-glib-1.0)
BuildRequires:  pkgconfig(libadwaita-1)
BuildRequires:  pkgconfig(libsoup-3.0)

Requires:       glib-networking
Requires:       gstreamer1-plugins-base
Requires:       gstreamer1-plugins-good
Recommends:     gstreamer1-plugins-bad-free
Recommends:     gstreamer1-plugin-libav

Provides:       g4music = %{version}-%{release}
Conflicts:      g4music
Conflicts:      gapless

%description
A modified build of G4Music (Gapless) 4.6.2 using system GTK4, Libadwaita,
GLib, GStreamer, libsoup3, and json-glib libraries. Adds:
- A compact two-line audiophile technical audio readout ("Stats for Nerds")
  and detailed hover tooltip directly beneath the album artwork.
- A persistent side-by-side Apple Music-style synchronized lyrics panel with
  word-by-word and line-by-line sync, click-to-seek, local caching, and
  multi-provider lookup (lrc.red, LRCLIB, NetEase, KuGou, lyrics.ovh).

%prep
%autosetup -n g4music-%{version}

%build
%meson --buildtype=release
%meson_build

%install
%meson_install
strip --strip-unneeded %{buildroot}%{_bindir}/g4music
%find_lang g4music

%check
desktop-file-validate %{buildroot}%{_datadir}/applications/%{app_id}.desktop

%files -f g4music.lang
%license COPYING
%doc README.md
%{_bindir}/g4music
%{_datadir}/applications/%{app_id}.desktop
%{_datadir}/dbus-1/services/%{app_id}.service
%{_datadir}/glib-2.0/schemas/%{app_id}.gschema.xml
%{_datadir}/icons/hicolor/scalable/apps/%{app_id}.svg
%{_datadir}/icons/hicolor/symbolic/apps/%{app_id}-symbolic.svg
%{_datadir}/metainfo/%{app_id}.metainfo.xml

%changelog
* Fri Dec 25 2026 SurajHelloWorld <suraj@local> - 4.6.2-3
- Add persistent side-by-side synchronized lyrics panel with Wayland sizing fixes
- Add 5-provider parallel lyrics lookup (lrc.red, LRCLIB, NetEase, KuGou, lyrics.ovh)
- Add word-by-word karaoke highlighting, click-to-seek, and local JSON cache
- Preserve NerdStats technical audio readout, artwork, and playback pipeline
