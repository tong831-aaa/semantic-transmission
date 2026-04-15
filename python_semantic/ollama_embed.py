# -*- coding: utf-8 -*-
"""
Ollama 专用 embedding 模型（与生成用 LLM 分离）。
默认 nomic-embed-text；需: ollama pull nomic-embed-text

兼容新 API POST /api/embed（body: input）与旧版 /api/embeddings（body: prompt）。
环境变量：
  OLLAMA_HOST          默认 http://127.0.0.1:11434
  SEMANTIC_EMBED_URL   若设为非空，则只请求该完整 URL（需自行对应 embed / embeddings 路径）
  OLLAMA_EMBED_MODEL   默认 nomic-embed-text（可改 mxbai-embed-large、bge-m3 等）
  SEMANTIC_USE_OLLAMA_EMBED  设为 0/false/off 可在 semantic_extract 侧关闭
"""
from __future__ import annotations

import json
import math
import os
import urllib.request

_DEFAULT_EMBED_MODEL = os.environ.get("OLLAMA_EMBED_MODEL", "nomic-embed-text")


def _post_json(url: str, body: dict, *, timeout_s: float) -> dict:
    data = json.dumps(body, ensure_ascii=False).encode("utf-8")
    req = urllib.request.Request(
        url,
        data=data,
        headers={"Content-Type": "application/json; charset=utf-8"},
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=timeout_s) as resp:
        raw = resp.read().decode("utf-8", errors="replace")
    return json.loads(raw)


def _parse_embedding_response(r: dict) -> list[float]:
    if r.get("error"):
        raise RuntimeError(str(r["error"]))
    embs = r.get("embeddings")
    if isinstance(embs, list) and embs and isinstance(embs[0], list):
        return [float(x) for x in embs[0]]
    emb = r.get("embedding")
    if isinstance(emb, list) and emb:
        return [float(x) for x in emb]
    raise RuntimeError("no embedding in response")


def _embed_once(url: str, model: str, text: str, *, timeout_s: float) -> list[float]:
    u = url.lower()
    if "/api/embeddings" in u or u.rstrip("/").endswith("embeddings"):
        body = {"model": model, "prompt": text}
    else:
        body = {"model": model, "input": text}
    r = _post_json(url, body, timeout_s=timeout_s)
    return _parse_embedding_response(r)


def ollama_embed_raw(text: str, *, timeout_s: float = 90.0) -> list[float]:
    text = (text or "").strip()
    if not text:
        return []
    model = _DEFAULT_EMBED_MODEL
    custom = os.environ.get("SEMANTIC_EMBED_URL", "").strip()
    if custom:
        return _embed_once(custom, model, text[:12000], timeout_s=timeout_s)
    base = os.environ.get("OLLAMA_HOST", "http://127.0.0.1:11434").rstrip("/")
    candidates = [
        f"{base}/api/embed",
        f"{base}/api/embeddings",
    ]
    last: Exception | None = None
    for url in candidates:
        try:
            return _embed_once(url, model, text[:12000], timeout_s=timeout_s)
        except Exception as e:
            last = e
    raise RuntimeError(str(last) if last else "embedding request failed")


def compress_embedding_for_channel(emb: list[float], n_out: int = 32) -> list[int]:
    """将高维向量压成 n_out 个 int8（分块均值 + L2 + 量化），便于进语义包。"""
    n_out = max(4, min(int(n_out), 256))
    e = [float(x) for x in emb if x == x and abs(x) != float("inf")]
    d = len(e)
    if d == 0:
        return [0] * n_out
    chunk = max(1, d // n_out)
    pooled: list[float] = []
    for i in range(n_out):
        lo = i * chunk
        hi = min((i + 1) * chunk, d)
        if lo >= hi:
            pooled.append(0.0)
        else:
            pooled.append(sum(e[lo:hi]) / float(hi - lo))
    norm = math.sqrt(sum(x * x for x in pooled)) + 1e-12
    pooled = [x / norm for x in pooled]
    out: list[int] = []
    for x in pooled:
        q = int(round(x * 127.0))
        out.append(max(-128, min(127, q)))
    return out


def embed_text_compressed(text: str, n_out: int = 32) -> list[int]:
    emb = ollama_embed_raw(text)
    if not emb:
        return [0] * max(4, min(int(n_out), 256))
    return compress_embedding_for_channel(emb, n_out)


def dequantize_emb_q(emb_q: list[int]) -> list[float]:
    v = [float(int(x)) / 127.0 for x in emb_q]
    n = math.sqrt(sum(x * x for x in v)) + 1e-12
    return [x / n for x in v]


def cosine_similarity_compressed(emb_q_a: list[int], emb_q_b: list[int]) -> float:
    if len(emb_q_a) != len(emb_q_b) or not emb_q_a:
        return 0.0
    a = dequantize_emb_q(emb_q_a)
    b = dequantize_emb_q(emb_q_b)
    return float(sum(x * y for x, y in zip(a, b)))


def similarity_rx_vs_ref(emb_q_rx: list[int], ref_text: str, n_out: int = 32) -> float:
    """接收向量 vs 参考文本再嵌入，余弦映射到 [0,1]（仿真评估用）。"""
    ref = (ref_text or "").strip()
    if not ref or not emb_q_rx:
        return 0.0
    q_ref = embed_text_compressed(ref, n_out)
    if len(q_ref) != len(emb_q_rx):
        return 0.0
    c = cosine_similarity_compressed(emb_q_rx, q_ref)
    return max(0.0, min(1.0, (c + 1.0) / 2.0))
