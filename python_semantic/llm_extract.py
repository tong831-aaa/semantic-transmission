# -*- coding: utf-8 -*-
"""
发送端：用本地 Ollama 从整段文本中抽取语义关键词（JSON 输出），比纯 YAKE/jieba 更懂上下文。
失败时由 semantic_extract.extract_keywords 回退传统方法。

环境变量 SEMANTIC_USE_LLM_EXTRACT=0 可关闭（仅用 YAKE/jieba）。
"""
from __future__ import annotations

import json
import re
import urllib.error
from typing import List

from ollama_utils import ollama_generate


def _has_cjk(text: str) -> bool:
    return bool(re.search(r"[\u4e00-\u9fff]", text))


def _parse_json_array(raw: str) -> List[str]:
    """从模型输出中抠出 JSON 字符串数组（容忍 markdown 代码块）。"""
    s = raw.strip()
    if "```" in s:
        m = re.search(r"```(?:json)?\s*([\s\S]*?)\s*```", s, re.I)
        if m:
            s = m.group(1).strip()
    m = re.search(r"\[[\s\S]*\]", s)
    if not m:
        return []
    try:
        arr = json.loads(m.group(0))
    except json.JSONDecodeError:
        return []
    if not isinstance(arr, list):
        return []
    out: List[str] = []
    for x in arr:
        if isinstance(x, str) and x.strip():
            out.append(x.strip())
        elif isinstance(x, (int, float)):
            out.append(str(x))
    return out


def extract_keywords_llm(text: str, max_k: int = 8) -> List[str]:
    """
    调用 Ollama 抽取最多 max_k 个关键词/短语（含数字），仅返回列表；失败返回 []。
    """
    text = (text or "").strip()
    if not text:
        return []
    max_k = max(1, min(int(max_k), 64))
    snippet = text[:6000] if len(text) > 6000 else text

    if _has_cjk(text):
        prompt = (
            f"你是中文信息抽取助手。从下面文本中选出最多{max_k}个**最重要**的语义单元："
            "实体、动作、数量、时间、主题词；不要停用词（如「的」「是」），不要重复。\n"
            "只输出一个 JSON 数组，元素为字符串，不要其它说明或 markdown。\n"
            "示例：[\"气温\",\"上升\",\"五度\"]\n\n文本：\n"
            + snippet
        )
    else:
        prompt = (
            f"You extract semantic units for transmission. From the text below, choose up to {max_k} items.\n"
            "Prefer short factual PHRASES (2-6 words) over isolated words, for example "
            '"sea-surface temperature 18.6 C", "pressure fell from 1012 to 1004 hPa", '
            '"winds at 22 knots", "issued a gale warning".\n'
            "Rules: keep core nouns/entities/actions, keep key numbers with units, no duplicates, no stopwords-only items.\n"
            "If trend direction exists (rose/fell/increase/decrease), preserve it in at least one item.\n"
            "Output ONLY a JSON array of strings, no markdown, no explanation.\n"
            + "Text:\n"
            + snippet
        )

    try:
        raw = ollama_generate(
            prompt,
            timeout_s=120.0,
            temperature=0.15,
            num_predict=512,
        )
        kws = _parse_json_array(raw)
        return kws[:max_k]
    except (urllib.error.URLError, TimeoutError, json.JSONDecodeError, OSError, ValueError):
        return []
