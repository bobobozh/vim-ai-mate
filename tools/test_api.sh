#!/usr/bin/env bash
# 模型接口连通性测试（OpenAI 兼容格式）
#
# 用法：
#   export VIM_AI_URL=https://api.deepseek.com/v1/chat/completions
#   export VIM_AI_KEY=sk-xxxx
#   export VIM_AI_MODEL=deepseek-chat
#   ./test_api.sh
#
# 依次测试非流式与流式两种调用方式，并打印 HTTP 状态与错误详情。

set -u

URL="${VIM_AI_URL:-}"
KEY="${VIM_AI_KEY:-}"
MODEL="${VIM_AI_MODEL:-}"

if [[ -z "$URL" || -z "$KEY" || -z "$MODEL" ]]; then
  echo "缺少环境变量：VIM_AI_URL / VIM_AI_KEY / VIM_AI_MODEL" >&2
  echo "" >&2
  echo "示例：" >&2
  echo "  export VIM_AI_URL=https://api.deepseek.com/v1/chat/completions" >&2
  echo "  export VIM_AI_KEY=sk-xxxx" >&2
  echo "  export VIM_AI_MODEL=deepseek-chat" >&2
  exit 1
fi

if ! command -v curl >/dev/null 2>&1; then
  echo "未找到 curl" >&2
  exit 1
fi

echo "endpoint : $URL"
echo "model    : $MODEL"
echo "key      : ${KEY:0:6}... (${#KEY} 字符)"
echo ""

echo "==== 1. 非流式请求 ===="
RESP=$(curl -sS -m 60 -w '\n%{http_code}' -X POST "$URL" \
  -H 'Content-Type: application/json' \
  -H "Authorization: Bearer $KEY" \
  -d "$(printf '{"model":"%s","messages":[{"role":"user","content":"Reply with exactly: pong"}],"stream":false,"max_tokens":32}' "$MODEL")")
STATUS=$(printf '%s' "$RESP" | tail -n 1)
PAYLOAD=$(printf '%s' "$RESP" | sed '$d')

echo "HTTP $STATUS"
echo "$PAYLOAD"
echo ""

if [[ "$STATUS" == 2* ]]; then
  if command -v python3 >/dev/null 2>&1; then
    echo "---- 解析结果 ----"
    printf '%s' "$PAYLOAD" | python3 -c '
import json, sys
d = json.load(sys.stdin)
print("content:", d["choices"][0]["message"]["content"])
print("usage  :", d.get("usage"))
' 2>&1
  fi
else
  echo "请求失败：请检查 VIM_AI_URL 是否为完整的 /chat/completions 地址、VIM_AI_KEY 是否有效、VIM_AI_MODEL 是否存在。"
  FAIL=1

  # 404 通常是 URL 少了路径，探测同主机的常见 OpenAI 兼容路径
  if [[ "$STATUS" == "404" && "$URL" == *"/api/"* ]]; then
    HOST="${URL%%/api/*}"
    CAND="$HOST/compatible-mode/v1/chat/completions"
    CAND_CODE=$(curl -sS -m 30 -o /tmp/test_api_cand -w '%{http_code}' -X POST "$CAND" \
      -H 'Content-Type: application/json' \
      -H "Authorization: Bearer $KEY" \
      -d "$(printf '{"model":"%s","messages":[{"role":"user","content":"ping"}],"max_tokens":8}' "$MODEL")" 2>/dev/null)
    if [[ "$CAND_CODE" == 2* ]]; then
      echo ""
      echo "发现可用地址，请修改环境变量："
      echo "  export VIM_AI_URL=$CAND"
    fi
  fi
fi

echo ""
echo "==== 2. 流式请求（SSE，前 12 行） ===="
curl -sS -N -m 60 -X POST "$URL" \
  -H 'Content-Type: application/json' \
  -H "Authorization: Bearer $KEY" \
  -d "$(printf '{"model":"%s","messages":[{"role":"user","content":"Say hi"}],"stream":true,"max_tokens":16}' "$MODEL")" \
  2>/dev/null | head -n 12

echo ""
echo "==== 完成 ===="
exit "${FAIL:-0}"
