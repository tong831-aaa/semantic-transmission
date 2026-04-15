# -*- coding: utf-8 -*-
"""本地 Ollama HTTP /generate 封装，供 llm_extract、llm_recovery 共用。"""
from __future__ import annotations

import json
import os
import urllib.error
import urllib.request

_DEFAULT_URL = os.environ.get("SEMANTIC_LLM_URL", "http://127.0.0.1:11434/api/generate")
# 默认用 8B 指令模型，比 llama3.2(多为 1B/3B)更稳；需先执行: ollama pull llama3.1:8b
# 可改环境变量 OLLAMA_MODEL，例如 qwen2.5:7b、mistral:7b、llama3.3（视机器显存）
_DEFAULT_MODEL = os.environ.get("OLLAMA_MODEL", "llama3.1:8b")
_DEFAULT_NUM_CTX = int(os.environ.get("SEMANTIC_LLM_NUM_CTX", "8192"))


def ollama_generate(
    prompt: str,
    *,
    timeout_s: float = 90.0,
    temperature: float = 0.35,
    num_predict: int = 256,
    num_ctx: int | None = None,
) -> str:
    """返回模型 response 文本；失败抛异常或返回空由调用方决定。"""
    ctx = num_ctx if num_ctx is not None else _DEFAULT_NUM_CTX
    body = {
        "model": _DEFAULT_MODEL,
        "prompt": prompt,
        "stream": False,
        "options": {
            "temperature": temperature,
            "num_predict": num_predict,
            "num_ctx": ctx,
        },
    }
    data = json.dumps(body, ensure_ascii=False).encode("utf-8")
    req = urllib.request.Request(
        _DEFAULT_URL,
        data=data,
        headers={"Content-Type": "application/json; charset=utf-8"},
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=timeout_s) as resp:
        raw = resp.read().decode("utf-8", errors="replace")
    r = json.loads(raw)
    if r.get("error"):
        raise RuntimeError(str(r["error"]))
    return (r.get("response") or "").strip()
