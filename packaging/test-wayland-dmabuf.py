#!/usr/bin/env python3
"""Minimal Wayland wire-level DMA-BUF v6 negotiation regression test."""
import os, socket, struct, subprocess, tempfile, resource, sys, pathlib, time
root = pathlib.Path(__file__).resolve().parent / 'AppDir'
lib = root / 'usr/lib/x86_64-linux-gnu'
app = root / 'usr/bin/g4music'
resource.setrlimit(resource.RLIMIT_CORE, (0,0))
u = lambda *v: struct.pack('<'+'I'*len(v), *v)
def string(s):
    b=s.encode()+b'\0'; return u(len(b))+b+b'\0'*((-len(b))%4)
def arr(b):
    return u(len(b))+b+b'\0'*((-len(b))%4)
def event(sock,obj,opcode,payload=b''):
    sock.sendall(u(obj,((len(payload)+8)<<16)|opcode)+payload)
def read_exact(sock,n):
    data=b''
    while len(data)<n:
        part=sock.recv(n-len(data))
        if not part: raise EOFError
        data+=part
    return data
def test(advertised):
    channel, child = socket.socketpair()
    channel.settimeout(8)
    bound=None; registry=None; dmabuf=None; feedback=None
    with tempfile.TemporaryDirectory() as home:
        env=dict(os.environ, HOME=home, XDG_CACHE_HOME=home, XDG_CONFIG_HOME=home, XDG_DATA_HOME=home,
                 LD_LIBRARY_PATH=str(lib), GDK_BACKEND='wayland', WAYLAND_SOCKET=str(child.fileno()),
                 GTK_A11Y='none', GSETTINGS_BACKEND='memory', GSETTINGS_SCHEMA_DIR=str(root/'usr/share/glib-2.0/schemas'),
                 GST_PLUGIN_SYSTEM_PATH_1_0=str(lib/'gstreamer-1.0'), GST_PLUGIN_SCANNER=str(lib/'gstreamer1.0/gstreamer-1.0/gst-plugin-scanner'))
        p=subprocess.Popen([str(app)], env=env, pass_fds=(child.fileno(),), stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        child.close()
        try:
            while True:
                obj,header=struct.unpack('<II',read_exact(channel,8))
                size,opcode=header>>16,header&0xffff
                b=read_exact(channel,size-8)
                if obj==1 and opcode==1:
                    registry=struct.unpack('<I',b)[0]
                    event(channel,registry,0,u(17)+string('zwp_linux_dmabuf_v1')+u(advertised))
                elif obj==1 and opcode==0:
                    callback=struct.unpack('<I',b)[0]
                    event(channel,callback,0,u(1))
                    event(channel,1,1,u(callback))
                elif obj==registry and opcode==0:
                    name,n=struct.unpack_from('<II',b)
                    iface=b[8:8+n-1].decode()
                    bound,dmabuf=struct.unpack_from('<II',b,8+((n+3)//4)*4)
                    print(f'Compositor advertises {iface} version {advertised}; GTK binds version {bound}',flush=True)
                elif obj==dmabuf and opcode==2:
                    feedback=struct.unpack('<I',b)[0]
                    if bound<=5:
                        event(channel,feedback,2,arr(b'\0'*8))
                    event(channel,feedback,4,arr(b'\0'*8))
                    event(channel,feedback,3)
                    event(channel,feedback,0)
        except (EOFError, ConnectionResetError, BrokenPipeError, socket.timeout):
            pass
        finally:
            channel.close()
            try: out,err=p.communicate(timeout=5)
            except subprocess.TimeoutExpired: p.terminate();out,err=p.communicate(timeout=5)
            print('Client return code:',p.returncode)
            print(err.decode(errors='replace')[-2000:])
            return bound,p.returncode
if __name__=='__main__':
    expect=int(sys.argv[1])
    advertised=int(sys.argv[2]) if len(sys.argv)>2 else 6
    b,rc=test(advertised)
    assert b==expect,(b,expect)
    if expect==6: assert rc==-11,rc
    else: assert rc!=-11,rc
