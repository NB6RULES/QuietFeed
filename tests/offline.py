"""Check the APK's bundled downloader using only local, synthetic media."""
import functools
import http.server
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import threading
import zipfile

root = Path(__file__).resolve().parents[1]
apk = root / "android/app/build/outputs/apk/debug/app-debug.apk"
with tempfile.TemporaryDirectory() as tmp, zipfile.ZipFile(apk) as package:
    work = Path(tmp)
    engine = package.extract("res/raw/ytdlp", work)
    assert package.read("assets/Filters.js") == (root / "App/Filters.js").read_bytes()
    for abi in ("armeabi-v7a", "arm64-v8a", "x86", "x86_64"):
        for lib in ("libqjs.so", "libpython.so", "libpython.zip.so"):
            assert package.getinfo(f"lib/{abi}/{lib}").file_size > 0

    ffmpeg = ["ffmpeg", "-loglevel", "error"]
    subprocess.run(ffmpeg + ["-f", "lavfi", "-i", "testsrc2=size=160x120",
                   "-f", "lavfi", "-i", "sine=frequency=300", "-t", "1",
                   "-c:v", "libx264", "-c:a", "aac", "clip.mp4"], cwd=work, check=True)
    subprocess.run(ffmpeg + ["-i", "clip.mp4", "-vn", "-c:a", "copy", "clip.m4a"], cwd=work, check=True)

    handler = functools.partial(http.server.SimpleHTTPRequestHandler, directory=tmp)
    with http.server.ThreadingHTTPServer(("127.0.0.1", 0), handler) as server:
        threading.Thread(target=server.serve_forever, daemon=True).start()
        base = f"http://127.0.0.1:{server.server_port}"
        formats = [dict(format_id=ext, url=f"{base}/clip.{ext}", ext=ext,
                        vcodec=codec, acodec="mp4a.40.2")
                   for ext, codec in [("mp4", "avc1.42"), ("m4a", "none")]]
        info = dict(id="abcdefghijk", title="Test", extractor="generic",
                    extractor_key="Generic", webpage_url=base, is_live=False, formats=formats)
        (work / "test.json").write_text(json.dumps(info))
        for ext, selector in [("mp4", "best[ext=mp4][vcodec^=avc1]"), ("m4a", "bestaudio[ext=m4a]")]:
            output = f"download.{ext}"
            subprocess.run([sys.executable, engine, "--ignore-config", "--no-playlist", "--no-mtime",
                            "--match-filter", "!is_live", "--no-simulate", "-f", selector, "-o", output,
                            "--load-info-json", "test.json", "--proxy", ""], cwd=work, check=True, timeout=90)
            assert (work / output).read_bytes() == (work / f"clip.{ext}").read_bytes()
        server.shutdown()
print("Bundled downloader saved the expected video and audio files")
