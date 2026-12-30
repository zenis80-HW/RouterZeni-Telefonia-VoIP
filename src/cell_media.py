"""Optional DTMF relay; leaves the tested PCM gateway on port 9020 untouched."""
import json,queue,re,shutil,socket,socketserver,struct,subprocess,threading,uuid
from cell_agi import rpc

def exact(s,n):
    data=bytearray()
    while len(data)<n:
        chunk=s.recv(n-len(data))
        if not chunk:raise EOFError
        data.extend(chunk)
    return bytes(data)
def frame(s):
    head=exact(s,3);kind,n=struct.unpack('!BH',head)
    return kind,exact(s,n),head

class Relay(socketserver.BaseRequestHandler):
    def handle(self):
        stop=threading.Event();ast=self.request;gateway=None;monitor=None;workers=[];digits=queue.Queue(16)
        token=''
        def close():
            stop.set()
            for s in (ast,gateway):
                if s:
                    try:s.shutdown(socket.SHUT_RDWR)
                    except OSError:pass
        def forward_audio():
            try:
                while not stop.is_set():
                    kind,body,head=frame(gateway)
                    ast.sendall(head+body)
                    if kind==0:break
            except (OSError,EOFError):pass
            finally:close()
        def send_digits():
            while not stop.is_set():
                try:digit=digits.get(timeout=.2)
                except queue.Empty:continue
                rpc(op='tx-dtmf',token=token,digit=digit)
        def receive_digits():
            # ModemManager emits this signal only when supported by the modem.
            for line in monitor.stdout:
                if stop.is_set():break
                m=re.fullmatch(r'\s*string "([0-9A-D*#])"\s*',line)
                if m:rpc(op='rx-dtmf',token=token,digit=m[1])
        try:
            ast.settimeout(5);kind,body,head=frame(ast)
            if kind!=1 or len(body)!=16:return
            token='9'+uuid.UUID(bytes=body).hex
            r=rpc(op='media-open',token=token)
            if r.get('result')!='OK' or not re.fullmatch(r'\d+',r.get('id','')):return
            gateway=socket.create_connection(('127.0.0.1',9020),timeout=5);gateway.settimeout(None);ast.settimeout(None)
            gateway.sendall(head+body)
            for fn in (forward_audio,send_digits):
                t=threading.Thread(target=fn,daemon=True);t.start();workers.append(t)
            if shutil.which('dbus-monitor'):
                match="type='signal',interface='org.freedesktop.ModemManager1.Call',member='DtmfReceived',path='/org/freedesktop/ModemManager1/Call/"+r['id']+"'"
                try:
                    monitor=subprocess.Popen(['dbus-monitor','--system',match],stdout=subprocess.PIPE,stderr=subprocess.DEVNULL,text=True)
                    t=threading.Thread(target=receive_digits,daemon=True);t.start();workers.append(t)
                except OSError:pass
            while not stop.is_set():
                kind,body,head=frame(ast)
                if kind==3:
                    if re.fullmatch(rb'[0-9A-D*#]',body):
                        try:digits.put_nowait(body.decode())
                        except queue.Full:pass
                else:gateway.sendall(head+body)
                if kind==0:break
        except (OSError,EOFError,ValueError):pass
        finally:
            close()
            if monitor:
                monitor.terminate()
                try:monitor.wait(timeout=2)
                except subprocess.TimeoutExpired:monitor.kill();monitor.wait()
            if gateway:gateway.close()
            for t in workers:t.join(timeout=.5)

class Server(socketserver.ThreadingTCPServer):
    daemon_threads=True
    allow_reuse_address=True
def serve():
    try:server=Server(('127.0.0.1',9021),Relay)
    except OSError:return None
    t=threading.Thread(target=server.serve_forever,daemon=True);t.start()
    return server
