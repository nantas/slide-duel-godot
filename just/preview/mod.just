set shell := ["bash", "-eu", "-c"]
set positional-arguments
set working-directory := "../.."

[default]
[private]
default *ARGS:
    @case "$#:${1:-}" in 1:-h|1:--help) exec just help preview ;; esac; \
      exec python3 -B scripts/web_preview.py up "$@"

[doc("导出 Web 并启动或复用预览服务。")]
[metadata("option", "--host <addr>", "监听地址，默认 0.0.0.0。")]
[metadata("option", "--port <port>", "监听端口，默认 8088。")]
[metadata("option", "--debug", "使用调试导出和调试模板。")]
[metadata("option", "--foreground", "在前台运行，不转为后台服务。")]
[metadata("example", "just preview")]
[metadata("example", "just preview up --port 18088")]
up *ARGS:
    @case "$#:${1:-}" in 1:-h|1:--help) exec just help preview up ;; esac; \
      exec python3 -B scripts/web_preview.py up "$@"

[doc("导出 Godot Web 包并写入 game/web/meta.json。")]
[metadata("option", "--debug", "使用调试导出和调试模板。")]
[metadata("example", "just preview build")]
build *ARGS:
    @case "$#:${1:-}" in 1:-h|1:--help) exec just help preview build ;; esac; \
      exec python3 -B scripts/web_preview.py build "$@"

[doc("提供已导出的 game/web/。")]
[metadata("option", "--host <addr>", "监听地址，默认 0.0.0.0。")]
[metadata("option", "--port <port>", "监听端口，默认 8088。")]
[metadata("option", "--daemon", "脱离终端，在后台运行。")]
[metadata("example", "just preview serve --daemon --port 18088")]
serve *ARGS:
    @case "$#:${1:-}" in 1:-h|1:--help) exec just help preview serve ;; esac; \
      exec python3 -B scripts/web_preview.py serve "$@"

[doc("查看本仓库预览服务是否在运行。")]
status ARG="":
    @case "${1:-}" in -h|--help) exec just help preview status ;; '') ;; *) echo 'Usage: just preview status' >&2; exit 2 ;; esac; \
      exec python3 -B scripts/web_preview.py status

[doc("停止本仓库的预览服务。")]
stop ARG="":
    @case "${1:-}" in -h|--help) exec just help preview stop ;; '') ;; *) echo 'Usage: just preview stop' >&2; exit 2 ;; esac; \
      exec python3 -B scripts/web_preview.py stop

[doc("整理截图、录屏或报告到局域网 /review/<bundle_id>/ 画廊。")]
[metadata("option", "--title <text>", "画廊页面标题。")]
[metadata("option", "--port <port>", "预览服务端口，默认 8088。")]
[metadata("option", "--thumb <file>", "指定生成缩略图的文件名或相对路径，可重复。")]
[metadata("option", "--max-thumbs <N>", "最多生成的缩略图数量，默认 2。")]
[metadata("option", "--thumb-max-bytes <bytes>", "单张缩略图最大字节数，默认 102400。")]
[metadata("option", "--json", "仅输出结构化 JSON。")]
[metadata("example", "just preview stage smoke-check /tmp/capture.png --json")]
stage *ARGS:
    @case "$#:${1:-}" in 1:-h|1:--help) exec just help preview stage ;; esac; \
      exec python3 -B scripts/web_preview.py stage "$@"
