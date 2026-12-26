
sources = [
  'action-handles.vala',
  'application.vala',
  'config.vapi',
  'main.vala',
  'offline.c',
  'offline.vapi',
  'lyrics-network.c',
  'lyrics-network.vapi',
  'ui/lyrics-panel.vala',
  'utils/lrc.vala',
  'gst/ape-demux.c',
  'gst/audio-info.vala',
  'gst/gst-player.vala',
  'gst/peak-calculator.vala',
  'gst/tag-parser.vala',
  'ui/dialogs.vala',
  'ui/leaflet.vala',
  'ui/mini-bar.vala',
  'ui/music-list.vala',
  'ui/music-widgets.vala',
  'ui/narrow-bar.vala',
  'ui/paintables.vala',
  'ui/peak-bar.vala',
  'ui/play-bar.vala',
  'ui/play-panel.vala',
  'ui/playlist-dialog.vala',
  'ui/preferences.vala',
  'ui/stable-label.vala',
  'ui/store-panel.vala',
  'ui/taglist-dialog.vala',
  'ui/volume-button.vala',
  'ui/window.vala',
  'utils/async-task.vala',
  'utils/cover-cache.vala',
  'utils/data-io.vala',
  'utils/dir-cache.vala',
  'utils/dir-monitor.vala',
  'utils/mpris.vala',
  'utils/music.vala',
  'utils/music-library.vala',
  'utils/music-loader.vala',
  'utils/playlist-file.vala',
  'utils/portal.vala',
  'utils/tag-cache.vala',
  'utils/thumbnailer.vala',
]

conf = configuration_data()
conf.set_quoted('APP_ID', app_id)
conf.set_quoted('CODE_NAME', meson.project_name())
conf.set_quoted('VERSION', version + '-r13')
conf.set_quoted('LOCALEDIR', get_option('prefix') / get_option('localedir'))
configure_file(output: 'config.h', configuration: conf)

c_name = meson.project_name()
res_name = c_name + '-resources'

sources += gnome.compile_resources(res_name,
  'gresource.xml',
  c_name: c_name
)

add_project_arguments('-I' + meson.current_source_dir () + '/gst/', language: 'c')
add_project_arguments('-I' + meson.current_source_dir (), language: 'c')

executable(c_name, sources,
  vala_args: [
    # meson.current_source_dir () + '/config.vapi',
    meson.current_source_dir () + '/gst/gst-ext.vapi',
  ],
  dependencies: dependencies,
  install: true,
)

offline_test = executable('offline-test', ['offline-test.c', 'offline.c'],
  dependencies: [dependency('glib-2.0'), c_compiler.find_library('seccomp', required: true)])
test('Offline network policy', offline_test)
lrc_test = executable('lrc-test', ['lrc-test.vala', 'utils/lrc.vala', 'lyrics-network.c'], dependencies: [dependency('glib-2.0'), dependency('gobject-2.0'), dependency('pango'), curl_dep, cjson_dep])
test('LRC playback timing', lrc_test)
lyrics_network_test = executable('lyrics-network-test', ['lyrics-network-test.c', 'lyrics-network.c', 'offline.c'], dependencies: [dependency('glib-2.0'), c_compiler.find_library('seccomp', required: true), curl_dep, cjson_dep])
test('Lyrics IPC under offline filter', lyrics_network_test)
provider_test = executable('provider-test', ['provider-test.c'], dependencies: [dependency('glib-2.0'), curl_dep])
test('Provider import, storage and header isolation', provider_test)
