#!/usr/bin/env bash
# [fork-patch] 判定上游是否已自行实现 cdn-entry 补丁。
# 用法: detect-cdn-entry.sh <upstream-source-tree> | --selftest | --markers
set -uo pipefail

PATCH_ID='cdn-entry'
A='src/router-public.ts'
B='src/utils/direct-upload.ts'

detect() {
  local tree="$1"
  if [ ! -f "$tree/$A" ] || [ ! -f "$tree/$B" ]; then
    echo "RESULT=UNKNOWN"
    echo "REASON=上游树缺少 $A 或 $B（结构可能变化，需更新探测器）"
    return 0
  fi

  local xfh_all xfh_a xfh_b eo_all origin_sites
  xfh_all=$(grep -ril 'x-forwarded-host' "$tree/src" 2>/dev/null | wc -l | tr -d ' ')
  xfh_a=0; grep -qi 'x-forwarded-host' "$tree/$A" 2>/dev/null && xfh_a=1
  xfh_b=0; grep -qi 'x-forwarded-host' "$tree/$B" 2>/dev/null && xfh_b=1
  eo_all=$(grep -ril 'x-edgeone-client-ip\|x-proxy-client-ip' "$tree/src" 2>/dev/null | wc -l | tr -d ' ')
  origin_sites=$(grep -rF 'new URL(request.url).origin' "$tree/src" 2>/dev/null | wc -l | tr -d ' ')

  local ev="xfh_all=${xfh_all} xfh_router=${xfh_a} xfh_upload=${xfh_b} proxy_ip=${eo_all} raw_origin_sites=${origin_sites}"

  if [ "$xfh_a" = "1" ] && [ "$xfh_b" = "1" ]; then
    echo "RESULT=IMPLEMENTED"
    echo "REASON=上游 origin 推导已读取 X-Forwarded-Host（$ev）"
  elif [ "$xfh_all" != "0" ] || [ "$eo_all" != "0" ]; then
    echo "RESULT=SUSPECT"
    echo "REASON=上游出现代理相关痕迹但证据不足（$ev）"
  else
    echo "RESULT=NEEDED"
    echo "REASON=上游仍从 request.url 推导 origin，且无 CDN 客户端 IP 头（$ev）"
  fi
}

selftest() {
  local tmp rc=0
  tmp=$(mktemp -d)
  for d in needed suspect implemented; do
    mkdir -p "$tmp/$d/src/utils"
    printf 'const origin = new URL(request.url).origin;\n' > "$tmp/$d/$A"
    printf 'const origin = new URL(request.url).origin;\n' > "$tmp/$d/$B"
  done
  printf 'const o = request.headers.get("x-forwarded-host");\n' > "$tmp/suspect/$A"
  printf 'const o = request.headers.get("x-forwarded-host");\n' > "$tmp/implemented/$A"
  printf 'const o = request.headers.get("x-forwarded-host");\n' > "$tmp/implemented/$B"

  for c in needed suspect implemented; do
    local got want
    got=$(detect "$tmp/$c" | sed -n 's/^RESULT=//p')
    case "$c" in
      needed) want=NEEDED ;;
      suspect) want=SUSPECT ;;
      implemented) want=IMPLEMENTED ;;
    esac
    if [ "$got" = "$want" ]; then echo "  ok   $c -> $got"; else echo "  FAIL $c -> got=$got want=$want"; rc=1; fi
  done
  rm -rf "$tmp"
  [ $rc -eq 0 ] && echo "SELFTEST: PASS" || echo "SELFTEST: FAIL"
  return $rc
}

case "${1:-}" in
  --selftest) selftest ;;
  --markers) echo "PATCH_ID=$PATCH_ID"; echo "A=$A"; echo "B=$B" ;;
  "") echo "usage: $0 <upstream-source-tree> | --selftest | --markers" >&2; exit 2 ;;
  *) detect "$1" ;;
esac
