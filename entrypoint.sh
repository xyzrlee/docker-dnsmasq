#!/bin/sh
# 用法（环境变量）：
#   INPUT_DIR      输入目录（不设置则跳过处理，直接启动 dnsmasq）
#   OUTPUT_DIR     输出目录（不存在则创建）
#   REPLACE_LIST   替换列表，多项用分号或换行分隔，每项为 "原文=替换为"
#                  若 "替换为" 以 resolve: 开头，则把后面的主机名解析成 IP 再替换
#   RESOLVE_RETRIES  主机名解析的重试次数，默认 30（每次间隔 1 秒）
#
# 示例：REPLACE_LIST="@UP@=resolve:dns-a;@PORT@=53"
set -eu

log() { echo "[entrypoint] $*" >&2; }

# 转义 sed 的匹配部分 / 替换部分，保证按字面值替换
esc_pat() { printf '%s' "$1" | sed -e 's/[][\.*^$/]/\\&/g'; }
esc_rep() { printf '%s' "$1" | sed -e 's/[\&/]/\\&/g'; }

resolve_name() {
    name=$1
    tries=${RESOLVE_RETRIES:-30}
    i=0
    while [ "$i" -lt "$tries" ]; do
        # 优先取 IPv4，没有则取第一条
        ip=$(getent hosts "$name" 2>/dev/null | awk '$1 ~ /^[0-9.]+$/ {print $1; exit}')
        [ -z "$ip" ] && ip=$(getent hosts "$name" 2>/dev/null | awk 'NR==1 {print $1}')
        if [ -n "$ip" ]; then
            printf '%s' "$ip"
            return 0
        fi
        i=$((i + 1))
        sleep 1
    done
    return 1
}

process() {
    in=${INPUT_DIR%/}
    out=${OUTPUT_DIR%/}

    [ -d "$in" ] || { log "INPUT_DIR 不是目录: $in"; exit 1; }
    [ -n "$out" ] || { log "已设置 INPUT_DIR 但未设置 OUTPUT_DIR"; exit 1; }
    [ "$in" != "$out" ] || { log "INPUT_DIR 与 OUTPUT_DIR 不能相同"; exit 1; }

    mkdir -p "$out" || { log "无法创建输出目录: $out"; exit 1; }

    # 把所有替换项生成为一份 sed 脚本，逐项按顺序应用
    script=$(mktemp)
    trap 'rm -f "$script"' EXIT

    printf '%s\n' "${REPLACE_LIST:-}" | tr ';' '\n' | while IFS= read -r pair; do
        [ -n "$pair" ] || continue
        case $pair in
            *=*) ;;
            *) log "替换项格式错误（缺少 =）: $pair"; exit 1 ;;
        esac
        from=${pair%%=*}
        to=${pair#*=}
        [ -n "$from" ] || { log "替换项的原文为空: $pair"; exit 1; }

        case $to in
            resolve:*)
                host=${to#resolve:}
                to=$(resolve_name "$host") || { log "无法解析主机名: $host"; exit 1; }
                log "解析 $host -> $to"
                ;;
        esac
        printf 's/%s/%s/g\n' "$(esc_pat "$from")" "$(esc_rep "$to")" >> "$script"
    done

    # 遍历输入目录中的每个文件，保留相对路径
    find "$in" -type f | while IFS= read -r f; do
        rel=${f#"$in"/}
        dest="$out/$rel"
        mkdir -p "$(dirname "$dest")"
        if [ -s "$script" ]; then
            sed -f "$script" "$f" > "$dest"
        else
            cp "$f" "$dest"
        fi
        log "已处理: $rel"
    done
}

if [ -n "${INPUT_DIR:-}" ]; then
    process
    set -- "$@" "--conf-dir=${OUTPUT_DIR%/}"
    log "dnsmasq 参数: $*"
else
    log "未设置 INPUT_DIR，跳过文件处理"
fi

exec dnsmasq "$@"
