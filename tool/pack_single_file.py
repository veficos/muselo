#!/usr/bin/env python3
"""把 PC 版的程序目录打成单个可执行文件。

Flutter 的引擎（flutter_windows.dll / libflutter_linux_gtk.so）只以动态库形式发布，没法静态链接进
可执行文件，所以这里的做法是把整个程序目录附在可执行文件里，运行时解到缓存目录再加载：

  windows  <Release 目录> <输出.exe>
      在 muselo.exe 末尾追加其余文件（逐个原始 DEFLATE 压缩，压不小的原样存；格式见
      windows/runner/single_file.h），exe 启动时自己解包。
  linux    <bundle 目录> <输出文件>
      生成一个自解压的可执行文件：固定 8 KiB 的 sh 头 + tar.gz，解到
      ${XDG_CACHE_HOME:-~/.cache}/muselo/runtime/<版本> 后 exec 里面的 muselo。

同一份内容的版本哈希相同，只在第一次运行（或换了版本）时解包。
"""

import argparse
import gzip
import hashlib
import io
import os
import stat
import struct
import sys
import tarfile
import zlib

MAGIC = b"MUSELOP2"
# 旧版（第 1 版，不压缩）格式的魔数，只用于识别已经打过包的 exe，防止重复打包。
OLD_MAGICS = (b"MUSELOPK",)
METHOD_STORED = 0
METHOD_DEFLATE = 1
LINUX_HEADER_SIZE = 8192


def _files(root, skip=()):
    """按确定的顺序列出目录下的全部文件 (相对路径, 绝对路径)，保证同样内容得到同样的版本哈希。"""
    out = []
    for dirpath, dirnames, filenames in os.walk(root):
        dirnames.sort()
        for name in sorted(filenames):
            full = os.path.join(dirpath, name)
            rel = os.path.relpath(full, root).replace(os.sep, "/")
            if rel in skip:
                continue
            out.append((rel, full))
    return out


def _deflate(data):
    # wbits=-15 输出不带 zlib 头的原始 DEFLATE 流，必须与 runner 中 payload_inflate.cpp 的解码器一致。
    c = zlib.compressobj(9, zlib.DEFLATED, -15, 9)
    return c.compress(data) + c.flush()


def pack_windows(bundle, out, exe_name="muselo.exe"):
    """把 Release 目录里除 exe 外的文件逐个追加到 exe 末尾，最后写 40 字节尾部（魔数、偏移、长度、版本）。

    返回 (版本, 文件数, 原始总字节数, 附加数据字节数)。先写临时文件再原子替换。
    """
    exe_path = os.path.join(bundle, exe_name)
    with open(exe_path, "rb") as f:
        exe = f.read()
    if exe[-40:-32] in (MAGIC,) + OLD_MAGICS:
        raise SystemExit(f"{exe_path} is already packed")
    entries = _files(bundle, skip={exe_name})
    if not any(rel == "flutter_windows.dll" for rel, _ in entries):
        raise SystemExit(f"{bundle} does not look like a Flutter Windows build (no flutter_windows.dll)")
    digest = hashlib.sha256()
    tmp = out + ".tmp"
    raw_total = 0
    with open(tmp, "wb") as f:
        f.write(exe)
        offset = f.tell()
        for rel, full in entries:
            name = rel.encode("utf-8")
            with open(full, "rb") as src:
                data = src.read()
            packed = _deflate(data)
            # 压缩后不变小（图片、字体等本身已压缩）就原样存储，解包时直接拷贝。
            method = METHOD_DEFLATE if len(packed) < len(data) else METHOD_STORED
            body = packed if method == METHOD_DEFLATE else data
            head = (struct.pack("<I", len(name)) + name
                    + struct.pack("<BQQI", method, len(data), len(body), zlib.crc32(data)))
            f.write(head)
            f.write(body)
            digest.update(head)
            digest.update(body)
            raw_total += len(data)
        size = f.tell() - offset
        version = digest.hexdigest()[:16].encode("ascii")
        f.write(MAGIC + struct.pack("<QQ", offset, size) + version)
    os.replace(tmp, out)
    return version.decode(), len(entries), raw_total, size


_LINUX_HEADER = """#!/bin/sh
# Muselo — single-file build. The program files are appended to this script
# (tar.gz from byte {offset}); they are unpacked once per version.
set -e
self=$(readlink -f "$0")
base="${{XDG_CACHE_HOME:-$HOME/.cache}}/muselo/runtime"
dir="$base/{version}"
if [ ! -f "$dir/.complete" ]; then
  mkdir -p "$base"
  rm -rf "$dir"
  tmp=$(mktemp -d "$base/.{version}.XXXXXX")
  if ! tail -c +{offset} "$self" | tar -xzf - -C "$tmp"; then
    rm -rf "$tmp"
    echo "Muselo: failed to unpack program files" >&2
    exit 1
  fi
  : > "$tmp/.complete"
  mv "$tmp" "$dir" 2>/dev/null || rm -rf "$tmp"
  # Remove other versions that are not running (needs fuser to tell).
  command -v fuser >/dev/null 2>&1 && for old in "$base"/*; do
    [ "$old" = "$dir" ] && continue
    [ -d "$old" ] || continue
    fuser "$old/muselo" >/dev/null 2>&1 && continue
    rm -rf "$old"
  done
fi
MUSELO_APP_DIR=$(dirname "$self")
export MUSELO_APP_DIR
exec "$dir/muselo" "$@"
exit 1
"""


def pack_linux(bundle, out):
    """生成自解压文件：固定 LINUX_HEADER_SIZE 字节的 sh 启动头，后接 tar.gz 程序目录。返回 (版本, 负载字节)。"""
    if not os.path.isfile(os.path.join(bundle, "muselo")):
        raise SystemExit(f"{bundle} does not look like a Flutter Linux bundle (no muselo)")
    raw = io.BytesIO()
    # 固定 gzip/tar 时间戳与属主，保证同样的内容得到同样的版本哈希。
    with gzip.GzipFile(fileobj=raw, mode="wb", mtime=0) as gz:
        with tarfile.open(fileobj=gz, mode="w", format=tarfile.GNU_FORMAT) as tar:
            for rel, full in _files(bundle):
                info = tar.gettarinfo(full, arcname=rel)
                info.uid = info.gid = 0
                info.uname = info.gname = ""
                info.mtime = 0
                if info.isfile():
                    with open(full, "rb") as src:
                        tar.addfile(info, src)
                else:
                    tar.addfile(info)
    payload = raw.getvalue()
    version = hashlib.sha256(payload).hexdigest()[:16]
    header = _LINUX_HEADER.format(offset=LINUX_HEADER_SIZE + 1, version=version).encode("utf-8")
    if len(header) > LINUX_HEADER_SIZE - 2:
        raise SystemExit("launcher header too large")
    # 用 # 注释行把头部补齐到固定长度（tail 偏移依赖于此）；exec/exit 之后的内容 sh 不会执行到。
    header += b"#" * (LINUX_HEADER_SIZE - len(header) - 1) + b"\n"
    tmp = out + ".tmp"
    with open(tmp, "wb") as f:
        f.write(header)
        f.write(payload)
    mode = os.stat(tmp).st_mode
    os.chmod(tmp, mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)
    os.replace(tmp, out)
    return version, payload


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("platform", choices=["windows", "linux"])
    p.add_argument("bundle", help="Flutter build output directory")
    p.add_argument("out", help="single executable to write")
    a = p.parse_args(argv)
    os.makedirs(os.path.dirname(os.path.abspath(a.out)), exist_ok=True)
    if a.platform == "windows":
        version, count, raw, stored = pack_windows(a.bundle, a.out)
        print(f"packed {count} files ({raw} -> {stored} bytes) into {a.out} "
              f"(version {version}, {os.path.getsize(a.out)} bytes)")
    else:
        version, _ = pack_linux(a.bundle, a.out)
        print(f"packed {a.bundle} into {a.out} (version {version}, {os.path.getsize(a.out)} bytes)")


if __name__ == "__main__":
    sys.exit(main())
