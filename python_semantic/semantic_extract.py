# -*- coding: utf-8 -*-
"""
供 MATLAB pyversion 调用的轻量语义关键词提取。
- 含中日韩字符：jieba TF-IDF 关键词
- 纯英文为主：YAKE 关键短语（短语可含空格，与 MATLAB RS 分隔兼容）
"""
from __future__ import annotations

import os
import re
import sys
from typing import List


def _ensure_third_party_paths() -> None:
    """
    MATLAB 内嵌 Python 时，常未把 pip --user 的目录加入 sys.path，导致 jieba/yake 找不到。
    在 import 第三方库之前补全常见 Windows 路径。
    """
    candidates: list[str] = []
    try:
        import site

        if getattr(site, "ENABLE_USER_SITE", True):
            usp = site.getusersitepackages()
            if isinstance(usp, str) and os.path.isdir(usp):
                candidates.append(usp)
        try:
            for sp in site.getsitepackages():
                if isinstance(sp, str) and os.path.isdir(sp):
                    candidates.append(sp)
        except Exception:
            pass
    except Exception:
        pass

    home = os.environ.get("USERPROFILE") or os.environ.get("HOME")
    if home:
        for sub in ("Python311", "Python312", "Python310", "Python39"):
            p = os.path.join(home, "AppData", "Roaming", "Python", sub, "site-packages")
            if os.path.isdir(p):
                candidates.append(p)
        p_local = os.path.join(
            home, "AppData", "Local", "Programs", "Python", "Python311", "Lib", "site-packages"
        )
        if os.path.isdir(p_local):
            candidates.append(p_local)

    if os.path.isdir(r"C:\Lib\site-packages"):
        candidates.append(r"C:\Lib\site-packages")

    seen: set[str] = set()
    dedup: list[str] = []
    for p in candidates:
        if p not in seen:
            seen.add(p)
            dedup.append(p)
    for p in reversed(dedup):
        if p not in sys.path:
            sys.path.insert(0, p)


_ensure_third_party_paths()


def _has_cjk(text: str) -> bool:
    return bool(re.search(r"[\u4e00-\u9fff]", text))


def _snap_keywords_to_source(text: str, kws: List[str]) -> List[str]:
    """
    将关键词对齐到原文中的完整词形，修复 YAKE/信道等导致的尾部截断（如 toda→today）。
    规则：若原文某词以小写关键词为前缀且仅多 ≤2 个字母，则用原文词替换（避免 to→today）。
    """
    if not text or not kws:
        return kws
    tokens = re.findall(r"[A-Za-z]+|\d+\.?\d*|[\u4e00-\u9fff]+", text)
    out: List[str] = []
    for w in kws:
        w = (w or "").strip()
        if not w:
            continue
        if re.fullmatch(r"\d+\.?\d*", w):
            out.append(w)
            continue
        wl = w.lower()
        best = w
        fixed = False
        for tok in tokens:
            tl = tok.lower()
            if tl == wl:
                best = tok
                fixed = True
                break
            if (
                len(tl) > len(wl)
                and (len(tl) - len(wl)) <= 2
                and tl.startswith(wl)
                and len(wl) >= 4
            ):
                best = tok
                fixed = True
                break
        # 允许一次编辑修复误码/截断词
        if (not fixed) and re.fullmatch(r"[a-z]+", wl) and len(wl) >= 3:
            for tok in tokens:
                tl = tok.lower()
                if not re.fullmatch(r"[a-z]+", tl):
                    continue
                if abs(len(tl) - len(wl)) > 1:
                    continue
                if _is_one_edit_away(wl, tl):
                    best = tok
                    break
        out.append(best)
    return out


def _is_one_edit_away(a: str, b: str) -> bool:
    if a == b:
        return True
    la, lb = len(a), len(b)
    if abs(la - lb) > 1:
        return False
    i = j = 0
    edits = 0
    while i < la and j < lb:
        if a[i] == b[j]:
            i += 1
            j += 1
            continue
        edits += 1
        if edits > 1:
            return False
        if la == lb:
            i += 1
            j += 1
        elif la > lb:
            i += 1
        else:
            j += 1
    if i < la or j < lb:
        edits += 1
    return edits <= 1


def _merge_numbers_from_text(text: str, kws: List[str], max_k: int) -> List[str]:
    """LLM 偶发漏数时，从原文补数字（去重，不超过 max_k）。"""
    if not text or not kws or len(kws) >= max_k:
        return kws[:max_k]
    nums = re.findall(r"\d+\.?\d*", text)
    out = list(kws)
    for n in nums:
        if n not in out and len(out) < max_k:
            out.append(n)
    return out


def _merge_split_decimals_from_source(text: str, kws: List[str]) -> List[str]:
    """
    修复小数退化问题：
    1) 小数拆分：18.6 -> ["18","6"]
    2) 单整数退化：1.1 -> ["1"]（当原文存在唯一同前缀小数时）
    仅当原文中确实存在该小数字符串时才合并，避免误拼。
    """
    if not text or not kws or len(kws) < 2:
        return kws
    decimals = set(re.findall(r"\d+\.\d+", text))
    if not decimals:
        return kws
    out: List[str] = []
    i = 0
    n = len(kws)
    while i < n:
        cur = (kws[i] or "").strip()
        nxt = (kws[i + 1] or "").strip() if i + 1 < n else ""
        if re.fullmatch(r"\d+", cur) and re.fullmatch(r"\d+", nxt):
            cand = f"{cur}.{nxt}"
            if cand in decimals:
                out.append(cand)
                i += 2
                continue
        out.append(cur)
        i += 1
    # 单 token 退化修复（1 -> 1.1）
    by_int: dict[str, list[str]] = {}
    for d in decimals:
        p = re.match(r"^\d+", d)
        if not p:
            continue
        k = p.group(0)
        by_int.setdefault(k, [])
        if d not in by_int[k]:
            by_int[k].append(d)
    fixed: List[str] = []
    for t in out:
        ts = (t or "").strip()
        if re.fullmatch(r"\d+", ts) and ts in by_int and len(by_int[ts]) == 1:
            fixed.append(by_int[ts][0])
        else:
            fixed.append(ts)
    return fixed


def _normalize_list(items: List[str], max_k: int) -> List[str]:
    seen = set()
    out: List[str] = []
    for s in items:
        s = (s or "").strip()
        if not s:
            continue
        key = s.lower()
        if key in seen:
            continue
        seen.add(key)
        out.append(s)
        if len(out) >= max_k:
            break
    return out


def _english_function_words() -> set[str]:
    # 方案A：仅删除“虚词”，尽量保留内容词与语序
    return {
        "a",
        "an",
        "the",
        "is",
        "are",
        "was",
        "were",
        "am",
        "be",
        "been",
        "being",
        "of",
        "to",
        "in",
        "on",
        "at",
        "for",
        "with",
        "from",
        "by",
        "as",
        "into",
        "onto",
        "over",
        "under",
        "about",
        "after",
        "before",
        "between",
        "through",
        "during",
        "and",
        "or",
        "but",
        "that",
        "which",
        "who",
        "whom",
        "whose",
        "this",
        "these",
        "those",
    }


def _extract_content_tokens_ordered(text: str, max_k: int) -> List[str]:
    """
    按原文顺序提取内容词：保留数字/小数/时间词/名词动词近似，删除虚词。
    """
    # 先修复换行打断的单词（如 ga\nle -> gale）
    text = re.sub(r"([A-Za-z])\s*\n\s*([A-Za-z])", r"\1\2", text)
    tokens = re.findall(r"\d+\.\d+|\d+|[A-Za-z]+(?:-[A-Za-z]+)?|[\u4e00-\u9fff]+", text)
    if not tokens:
        return []
    stop = _english_function_words()
    time_keep = {"yesterday", "today", "tomorrow", "noon", "morning", "evening", "night"}
    units = {"c", "hpa", "knots", "meters", "meter", "km", "mm", "mg", "l", "m/s"}
    out_all: List[str] = []
    seen = set()
    for t in tokens:
        s = t.strip()
        if not s:
            continue
        sl = s.lower()
        keep = False
        if re.fullmatch(r"\d+\.\d+|\d+", s):
            keep = True
        elif sl in time_keep or sl in units:
            keep = True
        elif re.fullmatch(r"[A-Za-z]+(?:-[A-Za-z]+)?", s):
            if sl not in stop and len(sl) >= 3:
                keep = True
        elif re.search(r"[\u4e00-\u9fff]", s):
            keep = len(s) >= 1
        if not keep:
            continue
        if sl in seen:
            continue
        seen.add(sl)
        out_all.append(s)
    # 关键修复：不再“前半段截断”，而是全篇抽取后均匀采样到 max_k
    out = _downsample_evenly(out_all, max_k)
    return _keep_domain_phrases(text, out, max_k)


def _downsample_evenly(items: List[str], max_k: int) -> List[str]:
    if len(items) <= max_k:
        return list(items)
    if max_k <= 1:
        return [items[0]]
    n = len(items)
    idxs = set()
    for i in range(max_k):
        # 线性等距采样，覆盖头/中/尾信息
        pos = round(i * (n - 1) / (max_k - 1))
        idxs.add(int(pos))
    out: List[str] = []
    for i, it in enumerate(items):
        if i in idxs:
            out.append(it)
    return out[:max_k]


def _keep_domain_phrases(text: str, kws: List[str], max_k: int) -> List[str]:
    """
    强制保留关键名词短语/单位词，避免被截断后丢失主体语义。
    """
    low = text.lower()
    force_phrases = [
        "gale warning",
        "harbor station",
        "weather station",
        "wave height",
        "sea-surface temperature",
        "low-pressure system",
    ]
    out = list(kws)
    seen = {x.lower() for x in out}
    for ph in force_phrases:
        if ph in low and ph not in seen and len(out) < max_k:
            out.append(ph)
            seen.add(ph)
    # 单位词强保留（若原文存在）
    for u in ("hpa", "knots", "meter", "meters", "c"):
        if re.search(rf"\b{re.escape(u)}\b", low) and u not in seen and len(out) < max_k:
            out.append(u)
            seen.add(u)
    return out[:max_k]


def _rebalance_keywords_for_long_text(kws: List[str], max_k: int) -> List[str]:
    """
    长文本避免“数字淹没名词”：保留所有关键非数字词，再补数字到上限。
    """
    if not kws:
        return []
    words: List[str] = []
    nums: List[str] = []
    for s in kws:
        if re.fullmatch(r"\d+\.?\d*", s):
            nums.append(s)
        else:
            words.append(s)
    # 至少给非数字词留 60% 配额
    word_budget = max(4, int(round(max_k * 0.6)))
    out = _normalize_list(words, min(max_k, word_budget))
    if len(out) < max_k:
        for n in nums:
            if n.lower() not in {x.lower() for x in out}:
                out.append(n)
                if len(out) >= max_k:
                    break
    return _normalize_list(out, max_k)


def _inject_subject_anchors(text: str, kws: List[str], max_k: int) -> List[str]:
    """
    尽量保留“主语/实体锚点”，避免恢复时只有测量词（temperature/pressure）导致主语漂移。
    """
    if not text:
        return _normalize_list(kws, max_k)

    low = text.lower()
    domain_anchors = [
        "station",
        "weather station",
        "system",
        "forecaster",
        "warning",
        "vessels",
        "imagery",
        "radars",
        "band",
        "basin",
        "sensors",
        "operations",
        "ferry",
        "visibility",
        "gusts",
        "harbor",
        "entrance",
        "waves",
        "winds",
        "rainfall",
    ]
    anchors: List[str] = []
    for a in domain_anchors:
        if a in low:
            anchors.append(a)
        if len(anchors) >= 6:
            break

    weak_measure = {
        "temperature",
        "degrees",
        "degree",
        "celsius",
        "hpa",
        "mm",
        "km",
        "meters",
        "meter",
        "m",
        "mg",
        "l",
        "pressure",
    }
    front_tokens = re.findall(r"[A-Za-z]+", text[:260])
    for t in front_tokens:
        tl = t.lower()
        if len(tl) < 4 or tl in weak_measure:
            continue
        if tl not in anchors:
            anchors.append(tl)
        if len(anchors) >= 10:
            break

    if not anchors:
        return _normalize_list(kws, max_k)

    out = []
    seen = set()
    for a in anchors:
        k = a.lower()
        if k in seen:
            continue
        seen.add(k)
        out.append(a)
        if len(out) >= max_k:
            return out
    for s in kws:
        k = s.lower()
        if k in seen:
            continue
        seen.add(k)
        out.append(s)
        if len(out) >= max_k:
            break
    return _normalize_list(out, max_k)


def extract_keywords(text: str, max_k: int = 8) -> List[str]:
    """
    返回关键词列表（字符串），供 MATLAB 侧 strjoin 编码。
    默认优先 Ollama LLM 抽取（更懂上下文与完整词形），失败或未开 Ollama 时回退 jieba/YAKE。
    环境变量 SEMANTIC_USE_LLM_EXTRACT=0 可关闭 LLM，仅用传统方法。
    """
    text = (text or "").strip()
    if not text:
        return []

    max_k = max(1, min(int(max_k), 64))
    # 默认走“删除虚词”的保守抽取；LLM 抽取改为可选增强
    kws = _extract_content_tokens_ordered(text, max_k)
    kws = _snap_keywords_to_source(text, kws)
    kws = _merge_split_decimals_from_source(text, kws)
    kws = _merge_numbers_from_text(text, kws, max_k)
    kws = _normalize_list(kws, max_k)
    if len(text) > 220:
        kws = _rebalance_keywords_for_long_text(kws, max_k)
        kws = _inject_subject_anchors(text, kws, max_k)

    use_llm = os.environ.get("SEMANTIC_USE_LLM_EXTRACT", "0").strip().lower() not in (
        "0",
        "false",
        "no",
        "off",
    )
    if use_llm:
        try:
            from llm_extract import extract_keywords_llm

            llm_kws = extract_keywords_llm(text, max_k)
            if len(llm_kws) >= 2:
                # 保守并集：先保留规则抽取，再补 LLM 中缺失的高信息词
                merged = list(kws)
                seen = {x.lower() for x in merged}
                for x in llm_kws:
                    xx = (x or "").strip()
                    if not xx:
                        continue
                    xl = xx.lower()
                    if xl in seen:
                        continue
                    merged.append(xx)
                    seen.add(xl)
                    if len(merged) >= max_k:
                        break
                return _normalize_list(merged, max_k)
        except Exception:
            pass
    return kws[:max_k]


def extract_keywords_safe(text: str, max_k: int = 8) -> List[str]:
    """不抛异常版本：失败时返回空列表，便于 MATLAB 回退。"""
    try:
        return extract_keywords(text, max_k)
    except Exception:
        return []


def extract_embedding_channel_int8(text: str, dim: int = 32) -> List[int]:
    """
    用 Ollama 专用 embedding 模型得到压缩 int8 向量，供 MATLAB 写入语义包 emb_q。
    SEMANTIC_USE_OLLAMA_EMBED=0 时返回空列表。
    """
    if os.environ.get("SEMANTIC_USE_OLLAMA_EMBED", "1").strip().lower() in (
        "0",
        "false",
        "no",
        "off",
    ):
        return []
    text = (text or "").strip()
    if not text:
        return []
    try:
        from ollama_embed import embed_text_compressed

        d = max(4, min(int(dim), 256))
        return embed_text_compressed(text, d)
    except Exception:
        return []


def embedding_similarity_rx_ref(emb_q_rx, ref_text: str, dim: int = 32) -> float:
    """
    MATLAB 传入 py.list(int32(...))；与参考文本的再嵌入向量算相似度，用于 decode 侧联合得分。
    """
    try:
        from ollama_embed import similarity_rx_vs_ref

        if emb_q_rx is None:
            return 0.0
        lst = [int(x) for x in list(emb_q_rx)]
        if not lst:
            return 0.0
        return float(similarity_rx_vs_ref(lst, str(ref_text or ""), int(dim)))
    except Exception:
        return 0.0