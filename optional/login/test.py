import socket, subprocess, os, json, struct, tempfile, pathlib
with tempfile.TemporaryDirectory() as tmp:
    path=tmp+'/socket'
    server=socket.socket(socket.AF_UNIX)
    server.bind(path)
    server.listen()
    server.settimeout(4)
    src=pathlib.Path('shell.qml').read_text().replace('win.waiting = true','win.waiting = true; test.start()').replace('    SystemClock', '''    Timer {
        id: test; interval: 100
        onTriggered: {
            if (!field.activeFocus) Qt.exit(4)
            field.text = "test"
            field.accepted()
        }
    }
    SystemClock''')
    qml=pathlib.Path(tmp)/'shell.qml'
    qml.write_text(src)
    (qml.parent/"Wallpaper.qml").symlink_to(pathlib.Path("Wallpaper.qml").resolve())
    subprocess.run(["ffmpeg","-v","error","-f","lavfi","-i","testsrc2=size=320x180:duration=1","-c:v","libx264",str(qml.parent/"wall.mp4"),"-frames:v","1",str(qml.parent/"wall.jpg")],check=True)
    for name, val in {"uid":"test","account":"demo","layout":"us","options":"","theme.json":"{}"}.items():
        (qml.parent/name).write_text(val)
    launcher=pathlib.Path('launch').read_text().replace('/etc/greetd/novae-live',tmp)
    launcher=launcher.replace('exec /usr/bin/agreety --cmd /usr/bin/start-hyprland','exit 43')
    env=dict(os.environ,GREETD_SOCK=path,WLR_BACKENDS='headless',WLR_RENDERER='pixman')
    for name in ('DISPLAY','WAYLAND_DISPLAY','QT_QUICK_BACKEND'):
        env.pop(name,None)
    p=subprocess.Popen(['/bin/sh','-c',launcher],env=env)
    try:
        c,_=server.accept()
        c.settimeout(4)
        def exchange(expected,**reply):
            n,=struct.unpack('<I',c.recv(4))
            data=json.loads(c.recv(n))
            print(data['type'])
            assert data['type']==expected
            payload=json.dumps(reply).encode()
            c.sendall(struct.pack('<I',len(payload))+payload)
            return data
        for i in range(2):
            if i: exchange('cancel_session',type='success')
            assert exchange('create_session',type='auth_message',auth_message_type='secret',auth_message='Password:')['username']=='demo'
            assert exchange('post_auth_message_response',**(dict(type='success') if i else dict(type='error',error_type='auth_error',description='failed')))['response']=='test'
        assert exchange('start_session',type='success')['cmd']==['/usr/bin/start-hyprland']
        assert p.wait(timeout=3)==0
    finally:
        p.terminate()
