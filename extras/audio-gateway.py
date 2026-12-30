#!/usr/bin/env python3

import socket
import struct
import subprocess
import threading
import select
import os
import uuid
import queue
import time
import signal

def shutdown_service(signum, frame):
    raise SystemExit(0)

signal.signal(signal.SIGTERM, shutdown_service)

HOST = "127.0.0.1"
PORT = 9020
DEVICE = "hw:RM502QGL,0"

RATE = 16000
FRAME = 640
PCM_TYPE = 0x12

def log(*args):
    print(*args, flush=True)

def read_exact(reader, length):
    data = bytearray()

    while len(data) < length:
        chunk = reader(length - len(data))
        if not chunk:
            raise EOFError("Fine stream")
        data.extend(chunk)

    return bytes(data)

def write_audio(fd, data):
    pending = memoryview(data)

    while pending:
        _, writable, _ = select.select([], [fd], [], 2)

        if not writable:
            raise TimeoutError("Timeout playback ALSA")

        try:
            count = os.write(fd, pending)
            pending = pending[count:]
        except BlockingIOError:
            continue

def peak(data):
    samples = struct.unpack(
        "<%dh" % (len(data) // 2), data
    )
    return max(map(abs, samples), default=0)

def handle_call(conn):

    capture = None
    playback = None
    worker = None
    stop = threading.Event()
    pcm_queue = queue.Queue(maxsize=8)
    pending_pcm = bytearray()
    play_worker = None
    dropped = 0

    def playback_loop():
        silence = bytes(FRAME)
        inserted = 0
        total = 0

        stop.wait(0.06)
        next_tick = time.monotonic()

        try:
            while not stop.is_set():
                try:
                    data = pcm_queue.get_nowait()
                except queue.Empty:
                    data = silence
                    inserted += 1

                write_audio(fd, data)
                total += 1

                if total % 250 == 0:
                    log("Playback:",
                        total, "frames",
                        "| silence:", inserted,
                        "| queue:", pcm_queue.qsize(),
                        "| dropped:", dropped)

                next_tick += 0.020
                delay = next_tick - time.monotonic()

                if delay < -0.020:
                    next_tick = time.monotonic()
                    delay = 0

                stop.wait(max(0, delay))

        except Exception as exc:
            if not stop.is_set():
                log("Playback error:", exc)
                stop.set()

                try:
                    conn.shutdown(socket.SHUT_RDWR)
                except OSError:
                    pass


    alsa_args = [
        "-q",
        "-D", DEVICE,
        "-t", "raw",
        "-f", "S16_LE",
        "-r", str(RATE),
        "-c", "1",
        "--period-time=20000",
        "--buffer-time=80000"
    ]

    def capture_loop():
        frames = 0
        level = 0

        try:
            while not stop.is_set():
                data = read_exact(capture.stdout.read, FRAME)

                packet = struct.pack(
                    "!BH", PCM_TYPE, len(data)
                ) + data

                conn.sendall(packet)

                frames += 1
                level = max(level, peak(data))

                if frames == 1 or frames % 250 == 0:
                    log("Quectel -> SIP:",
                        frames, "frames | peak:", level)
                    level = 0

        except Exception as exc:
            if not stop.is_set():
                log("Capture error:", exc)

        finally:
            try:
                conn.shutdown(socket.SHUT_RDWR)
            except OSError:
                pass

    try:
        header = read_exact(conn.recv, 3)
        kind, length = struct.unpack("!BH", header)
        payload = read_exact(conn.recv, length)

        if kind != 0x01 or length != 16:
            raise ValueError("UUID AudioSocket non valido")

        log("Nuova chiamata:", uuid.UUID(bytes=payload))

        capture = subprocess.Popen(
            ["arecord"] + alsa_args,
            stdout=subprocess.PIPE,
            bufsize=0
        )

        playback = subprocess.Popen(
            ["aplay"] + alsa_args,
            stdin=subprocess.PIPE,
            bufsize=0
        )

        fd = playback.stdin.fileno()
        os.set_blocking(fd, False)

        log("Dispositivo ALSA:", DEVICE)
        log("Formato: PCM 16000 Hz S16_LE mono")

        worker = threading.Thread(
            target=capture_loop,
            daemon=True
        )
        worker.start()

        play_worker = threading.Thread(
            target=playback_loop,
            daemon=True
        )
        play_worker.start()

        frames = 0
        level = 0

        while not stop.is_set():
            header = read_exact(conn.recv, 3)
            kind, length = struct.unpack("!BH", header)
            payload = read_exact(conn.recv, length)

            if kind == 0x00:
                break

            elif kind == PCM_TYPE:

                if length % 2:
                    raise ValueError("Frame PCM non valido")

                pending_pcm.extend(payload)

                while len(pending_pcm) >= FRAME:
                    block = bytes(pending_pcm[:FRAME])
                    del pending_pcm[:FRAME]

                    try:
                        pcm_queue.put_nowait(block)
                    except queue.Full:
                        try:
                            pcm_queue.get_nowait()
                            dropped += 1
                        except queue.Empty:
                            pass

                        pcm_queue.put_nowait(block)

                frames += 1
                level = max(level, peak(payload))

                if frames == 1 or frames % 250 == 0:
                    log("SIP -> Quectel:",
                        frames, "frames | peak:", level)
                    level = 0

            elif kind == 0x03:
                log("DTMF:", payload.decode(errors="replace"))

            elif kind == 0xff:
                log("Errore AudioSocket:", payload.hex())
                break

            else:
                log("Tipo frame non supportato:", hex(kind))

    except Exception as exc:
        log("Chiamata terminata:", exc)

    finally:
        stop.set()

        try:
            conn.shutdown(socket.SHUT_RDWR)
        except OSError:
            pass

        for process in (capture, playback):
            if process and process.poll() is None:
                process.terminate()

        for process in (capture, playback):
            if process:
                try:
                    process.wait(timeout=2)
                except subprocess.TimeoutExpired:
                    process.kill()
                    process.wait()

        if worker:
            worker.join(timeout=2)

        if play_worker:
            play_worker.join(timeout=3)

        log("Sessione audio chiusa")


with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as server:

    server.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    server.bind((HOST, PORT))
    server.listen(1)

    log("Quectel Audio Gateway")
    log("Listening:", HOST, PORT)
    log("ALSA device:", DEVICE)

    while True:
        conn, addr = server.accept()

        with conn:
            log("Connessione:", addr)
            handle_call(conn)

