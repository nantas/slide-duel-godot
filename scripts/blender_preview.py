"""按一份镜头清单装配场景，批量渲染、验片后一次发布。"""

import argparse
from fractions import Fraction
import hashlib
import json
import math
import os
from pathlib import Path
import re
import struct
import subprocess
import sys
import tempfile
import time

import blender_export as assets
from blender_export import require


def studio(item):
    return dict(scene="studio", items=[{"id": item}], views=[{"name": "studio"}],
                width=512, height=512, fps=30, frames=5, board=list(range(5)))


def sample_steps(shots, trace):
    require(trace["ids"] == [item["id"] for item in shots["items"]] and len(trace["ids"]) == 2,
            "轨迹 ids 须与两件物品的轨号和顺序一致")
    hz, pairs = trace["fps"], trace["frames"]
    require(type(hz) is int and hz > 0 and isinstance(pairs, list) and pairs, "轨迹帧率或帧序列无效")
    for step, pair in enumerate(pairs):
        require(isinstance(pair, list) and len(pair) == 2, f"轨迹第 {step} 步缺少双轨位姿")
        for lane, pose in enumerate(pair):
            # DuelTrack.score 对变换后的计分锚点限幅，不能由刚体原点反推读数。
            require(isinstance(pose, list) and len(pose) == 8
                    and all(type(v) in (int, float) and math.isfinite(v) for v in pose)
                    and abs(sum(q*q for q in pose[3:7]) - 1) < 1e-4
                    and 0 <= pose[7] <= 35,
                    f"轨迹第 {step} 步轨道 {lane} 的位姿、四元数或刻度无效")
    clock = shots["clock"]
    mode, release = clock["mode"], clock["release"]
    require(set(clock) == {"mode", "release"} and type(release) is int and 0 <= release < shots["frames"],
            "clock 需要 mode 和片内的开闸帧号 release")
    require(mode == "realtime" or (mode == "opening" and hz == 60 and shots["fps"] == 30),
            "clock.mode 须为 realtime 或 opening（60 Hz 转 30 帧/秒）")

    def tick(frame):
        x = max(0, frame - release)
        if mode == "realtime":
            return round(x * hz / shots["fps"])
        # 复现开场试拍的变速剪辑，两个机位只读同一张步号表。
        if x < 31:
            return round(0.47 * x + 1.53 * x * x / 62)
        y = x - 31
        return round(38.285 + 2 * y + 0.034 * max(y - 20, 0) ** 2)

    return [min(len(pairs) - 1, tick(i)) for i in range(shots["frames"])]


def prepare(item, path):
    raw = path.read_bytes() if path else None
    shots = json.loads(raw) if path else studio(item)
    require(shots["scene"] in (("table", "race") if path else ("studio",)), "镜头清单场景应为 table 或 race")
    for key in ("width", "height", "fps", "frames"):
        require(type(shots[key]) is int and shots[key] > 0, f"{key} 须为正整数")
    require(shots["width"] % 2 == shots["height"] % 2 == 0, "H.264 画幅宽高须为偶数")
    board = shots["board"]
    require(isinstance(board, list) and board and all(type(i) is int and 0 <= i < shots["frames"] for i in board),
            "board 须列出片内的分镜帧号")
    views = shots["views"]
    require(isinstance(views, list) and 1 <= len(views) <= 2, "views 需要一或两个机位")
    names = [view["name"] for view in views]
    require(all(re.fullmatch("[a-z][a-z0-9_-]*", name) for name in names) and len(set(names)) == len(names),
            "机位名须唯一，以小写字母开头，仅用小写字母、数字、下划线和连字符")
    require(all(not {"clock", "trajectory", "fps", "frames", "steps", "items"} & view.keys() for view in views),
            "机位必须共用场景的时间线和轨迹")
    require(isinstance(shots["items"], list) and shots["items"], "items 不能为空")
    models, hashes = {}, {}
    catalog = json.loads(assets.MANIFEST.read_bytes())["blender_models"]
    for entry in shots["items"]:
        name = entry["id"]
        if name not in models:
            require(name in catalog, f"模型清单未登记 {name}")
            spec = catalog[name]
            hashes[name] = assets.process(name, spec, False)["sha256"]
            models[name] = str(assets.GAME / spec["target"])

    trace = steps = None
    inputs = {"models_sha256": hashes}
    if path:
        inputs["shots"] = str(path)
        inputs["shots_sha256"] = hashlib.sha256(raw).hexdigest()
    if shots["scene"] == "race":
        source = (path.parent / shots["trajectory"]).resolve()
        raw = source.read_bytes()
        trace = json.loads(raw)
        steps = sample_steps(shots, trace)
        inputs.update(trajectory=str(source), trajectory_sha256=hashlib.sha256(raw).hexdigest(),
                      source_fps=trace["fps"], source_frames=len(trace["frames"]), steps=steps,
                      last_scores=[p[7] for p in trace["frames"][steps[-1]]])
    else:
        require(not {"trajectory", "clock"} & shots.keys(), "轨迹与采样时钟只适用于 race")
    return dict(shots=shots, models=models, trace=trace, steps=steps), inputs


def check_frames(root, shots):
    for view in shots["views"]:
        folder = root / "frames" / view["name"]
        for i in range(shots["frames"]):
            path = folder / f"{i:06d}.png"
            require(path.is_file(), f"缺帧 {path}")
            with path.open("rb") as stream:
                header = stream.read(24)
            require(header[:8] == b"\x89PNG\r\n\x1a\n" and header[12:16] == b"IHDR"
                    and header[16:] == struct.pack(">II", shots["width"], shots["height"]),
                    f"PNG 无效或画幅不符 {path}")
        require(len(list(folder.glob("*.png"))) == shots["frames"], f"多余帧 {folder}")


def encode(root, shots):
    names = [view["name"] for view in shots["views"]]
    fps = str(shots["fps"])
    ffmpeg = ["ffmpeg", "-nostdin", "-v", "error", "-xerror", "-n"]
    outputs = ["storyboard.jpg"]
    board = shots["board"]
    # 一行一个机位，同一列始终使用相同的视频帧号。
    pictures = (root / "frames" / name / f"{i:06d}.png" for name in names for i in board)
    tile = f"scale='min(iw,512)':-2,tile={len(board)}x{len(names)}:padding=4:color=white"
    subprocess.run([*ffmpeg, "-f", "image2pipe", "-c:v", "png", "-i", "-", "-vf", tile,
                    "-frames:v", "1", "-q:v", "2", outputs[0]], cwd=root, check=True, timeout=120,
                   input=b"".join(p.read_bytes() for p in pictures))
    require((root / outputs[0]).stat().st_size > 0, "分镜生成失败")
    if shots["scene"] == "studio":
        return outputs

    def movie(filename, sources, width):
        subprocess.run([*ffmpeg, *sources, "-c:v", "libx264", "-pix_fmt", "yuv420p", "-crf", "16",
                        "-movflags", "+faststart", filename], cwd=root, check=True, timeout=900)
        probe = subprocess.check_output(
            ["ffprobe", "-v", "error", "-select_streams", "v:0", "-count_frames", "-show_entries",
             "stream=width,height,r_frame_rate,nb_read_frames", "-of", "json", filename], cwd=root, timeout=180)
        stream = json.loads(probe)["streams"][0]
        require((stream["width"], stream["height"], Fraction(stream["r_frame_rate"]), int(stream["nb_read_frames"]))
                == (width, shots["height"], shots["fps"], shots["frames"]), f"{filename} 画幅、帧率或解码帧数不符")
        outputs.append(filename)

    sources = []
    for index, name in enumerate(names):
        source = ["-framerate", fps, "-start_number", "0", "-i", f"frames/{name}/%06d.png"]
        movie("alternate.mp4" if index else "preview.mp4", source, shots["width"])
        sources.extend(source)
    if len(names) == 2:
        movie("comparison.mp4", [*sources, "-filter_complex",
              "[0:v]pad=iw+8:ih:0:0:white[left];[left][1:v]hstack=inputs=2"], 2 * shots["width"] + 8)
    return outputs


def read_timings(path, shots):
    timing = json.loads(path.read_bytes())
    require(timing["blender"] == assets.VERSION, f"需要 Blender {assets.VERSION}，实际为 {timing['blender']}")
    later = timing["subsequent_seconds"]
    require(isinstance(later, list) and len(later) == shots["frames"] * len(shots["views"]) - 1
            and all(type(n) in (int, float) and math.isfinite(n) and n >= 0 for n in
                    [timing["startup_seconds"], timing["first_frame_seconds"], *later]), "渲染计时记录不完整")
    return timing


def render(root, job, inputs):
    shots = job["shots"]
    versions = {}
    for tool in ("ffmpeg", "ffprobe"):
        versions[tool] = subprocess.check_output([tool, "-version"], text=True, timeout=15).splitlines()[0]
    job_path = root / "job.json"
    job_path.write_text(json.dumps(job, allow_nan=False), encoding="utf-8")
    start = time.monotonic()
    subprocess.run([os.environ.get("BLENDER_BIN") or "blender", "-b", "--factory-startup",
                    "--python-exit-code", "1", "--python", str(Path(__file__).with_name("preview_render.py")),
                    "--", str(job_path)], check=True, timeout=3600,
                   env={**os.environ, "PREVIEW_START": str(start), "PYTHONDONTWRITEBYTECODE": "1"})
    metadata = root / "render.json"
    timing = read_timings(metadata, shots)
    versions["blender"] = timing.pop("blender")
    check_frames(root, shots)
    outputs = encode(root, shots)
    timing["elapsed_seconds"] = time.monotonic() - start
    manifest = dict(tools=versions, inputs=inputs, shots=shots, timing=timing, outputs=["frames/", *outputs])
    for path in (job_path, metadata):
        path.unlink()
    (root / "manifest.json").write_text(json.dumps(manifest, ensure_ascii=False, indent=2, allow_nan=False) + "\n",
                                        encoding="utf-8")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument("item", nargs="?")
    source.add_argument("--shots", type=Path)
    parser.add_argument("--out", type=Path)
    args = parser.parse_args()
    try:
        job, inputs = prepare(args.item, args.shots.resolve() if args.shots else None)
        parent = (args.out.parent if args.out else Path(tempfile.gettempdir())).resolve()
        require(not any(p == assets.ROOT or (p / ".git").exists() for p in (parent, *parent.parents)),
                "请指定仓库外的输出目录")
        if args.out:
            require(not args.out.is_symlink() and (not args.out.exists() or
                    (args.out.is_dir() and not any(args.out.iterdir()))), "输出须为新目录或空目录，不覆盖旧片")
        parent.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(dir=parent, prefix=".previs-") as temp:
            root = Path(temp)
            out = args.out or root.with_name(root.name[1:])
            render(root, job, inputs)
            root.rename(out)
        print(f"预演完成 {out.resolve() / 'manifest.json'}")
    except (OSError, ValueError, LookupError, TypeError, AttributeError, OverflowError,
            struct.error, subprocess.SubprocessError) as error:
        sys.exit(f"预演失败 {error}")


if __name__ == "__main__":
    main()
