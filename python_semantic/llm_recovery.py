# -*- coding: utf-8 -*-
"""
接收端：用本地 Ollama 根据解码到的关键词生成一句自然语言摘要。
依赖 ollama_utils.py。

可选环境变量：SEMANTIC_LLM_URL、OLLAMA_MODEL、SEMANTIC_LLM_RECOVER_TOKENS、SEMANTIC_LLM_NUM_CTX、
SEMANTIC_USE_LLM_POLISH(1/0)
"""
from __future__ import annotations

import os
import re
from typing import List

from ollama_utils import ollama_generate

# 英文多句恢复需要更大 num_predict；仍可用 SEMANTIC_LLM_RECOVER_TOKENS 覆盖
_DEFAULT_NUM_PREDICT = int(os.environ.get("SEMANTIC_LLM_RECOVER_TOKENS", "512"))


def _has_cjk(text: str) -> bool:
    return any("\u4e00" <= c <= "\u9fff" for c in text)


def _subject_anchors(items: List[str]) -> List[str]:
    weak = {
        "temperature",
        "pressure",
        "degrees",
        "degree",
        "celsius",
        "hpa",
        "mm",
        "km",
        "meters",
        "meter",
        "value",
        "values",
    }
    out: List[str] = []
    seen = set()
    for x in items:
        t = (x or "").strip().lower()
        if not t:
            continue
        if re.fullmatch(r"\d+\.?\d*", t):
            continue
        if t in weak:
            continue
        if len(t) < 4:
            continue
        if t in seen:
            continue
        seen.add(t)
        out.append(t)
        if len(out) >= 6:
            break
    return out


def recover_sentence_from_keywords(
    keywords: List[str],
    *,
    timeout_s: float = 90.0,
) -> str:
    """
    根据关键词列表生成一句自然语言；失败时返回空字符串（MATLAB 侧回退模板）。
    """
    items = [str(k).strip() for k in keywords if k and str(k).strip()]
    if not items:
        return ""

    blob = "，".join(items) if _has_cjk("".join(items)) else ", ".join(items)

    if _has_cjk(blob):
        prompt = (
            "你是中文摘要助手。下面是从无线信道恢复出的**碎片化关键词**（可能有噪声或缺字）。\n"
            "任务：写**恰好一句**通顺的中文，尽量用上多数重要词，合理推断时间/数量关系；"
            "不要编造明显不在关键词中的新实体。\n"
            "禁止分点、禁止引号包裹整句、不要前缀说明。\n"
            f"关键词：{blob}\n"
            "句子："
        )
    else:
        n_items = len(items)
        anchors = _subject_anchors(items)
        anchor_line = ", ".join(anchors) if anchors else "none"
        if n_items >= 16:
            length_rule = "Write 4-6 fluent sentences in chronological/logical order."
        elif n_items >= 10:
            length_rule = "Write 3-4 fluent sentences in chronological/logical order."
        else:
            length_rule = "Write 2-3 fluent sentences."
        prompt = (
            "You reconstruct natural English from an ordered content-token stream.\n"
            f"{length_rule} Keep wording natural, but stay strictly grounded and close to source meaning.\n"
            "Hard constraints:\n"
            "1) Do NOT introduce new named entities, events, causes, or numbers not present in keywords.\n"
            "2) Preserve trend direction words if present (rose/increase vs fell/decrease).\n"
            "3) Keep all important numbers and time words (e.g., yesterday/today).\n"
            "4) If details are missing, stay neutral instead of guessing.\n"
            "5) Prefer subject/entity anchors as sentence subjects; avoid making measurement words "
            "(temperature/pressure) the only subject when anchors exist.\n"
            "6) Use most content tokens; you may only add minimal function words "
            "(a, an, the, is, was, were, to, in, on, at, for, with, by, and, or, but, of, from).\n"
            f"Subject anchors: {anchor_line}\n"
            "No bullet points, no markdown, no preamble.\n"
            f"Keywords: {blob}\n"
            "Passage:"
        )

    try:
        text = ollama_generate(
            prompt,
            timeout_s=timeout_s,
            temperature=0.05,
            num_predict=_DEFAULT_NUM_PREDICT,
        )
        if not text:
            return ""
        raw = text.strip()
        paras = [p.strip() for p in raw.split("\n\n") if p.strip()]
        line = paras[0] if paras else raw.strip()
        # 去掉模型爱加的前缀
        line = re.sub(
            r"^(sentence|passage|output|answer|summary|句子|输出|摘要)\s*[:：]\s*",
            "",
            line,
            flags=re.I,
        ).strip()
        # 去掉首尾多余引号
        if (line.startswith('"') and line.endswith('"')) or (
            line.startswith("'") and line.endswith("'")
        ):
            line = line[1:-1].strip()
        line = re.sub(r"\s+", " ", line).strip()
        return line
    except Exception:
        return ""


def recover_sentence_from_keywords_safe(keywords: List[str]) -> str:
    try:
        return recover_sentence_from_keywords(keywords)
    except Exception:
        return ""


def polish_text_conservative(text: str, anchors: List[str]) -> str:
    """
    语义保真后编辑：仅修拼写/语法/流畅性，不改变事实。
    默认关闭，需设 SEMANTIC_USE_LLM_POLISH=1 才启用。
    """
    use_polish = os.environ.get("SEMANTIC_USE_LLM_POLISH", "0").strip().lower() in (
        "1",
        "true",
        "yes",
        "on",
    )
    src = (text or "").strip()
    if not use_polish or not src:
        return src
    items = [str(x).strip() for x in (anchors or []) if str(x).strip()]
    anchor_blob = ", ".join(items[:40]) if items else "none"
    prompt = (
        "You are a conservative copy editor.\n"
        "Task: polish the passage for spelling, grammar, punctuation, and fluency ONLY.\n"
        "Strict constraints:\n"
        "1) Do NOT add/remove named entities, events, or numbers.\n"
        "2) Keep original meaning, timeline, and polarity exactly.\n"
        "3) Keep sentence count close to input (no major rewrites).\n"
        "4) If unsure, keep original wording.\n"
        f"Anchor tokens (must stay semantically consistent): {anchor_blob}\n"
        f"Input passage:\n{src}\n\n"
        "Output the polished passage only:"
    )
    try:
        out = ollama_generate(
            prompt,
            timeout_s=90.0,
            temperature=0.0,
            num_predict=max(128, min(800, len(src) * 2)),
        ).strip()
        if not out:
            return src
        out = re.sub(r"\s+", " ", out).strip()
        return out or src
    except Exception:
        return src
