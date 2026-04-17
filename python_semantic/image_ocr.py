# -*- coding: utf-8 -*-
"""
图片文字提取：OCR优先，BLIP回退。

设计原则：
- OCR优先：优先提取“图片里真实文字”。
- BLIP回退：OCR失败时，用BLIP生成简短图像描述，保证“图文关联语义”可用。
- 可选依赖：缺依赖时返回空字符串，不抛异常，不中断主流程。
"""
from __future__ import annotations

import os
import re
import sys
from typing import Dict, List, Tuple


def _ensure_third_party_paths() -> None:
    candidates: list[str] = []
    try:
        import site

        if getattr(site, "ENABLE_USER_SITE", True):
            usp = site.getusersitepackages()
            if isinstance(usp, str) and os.path.isdir(usp):
                candidates.append(usp)
    except Exception:
        pass

    home = os.environ.get("USERPROFILE") or os.environ.get("HOME")
    if home:
        for sub in ("Python311", "Python312", "Python310", "Python39"):
            p = os.path.join(home, "AppData", "Roaming", "Python", sub, "site-packages")
            if os.path.isdir(p):
                candidates.append(p)

    seen = set()
    for p in reversed(candidates):
        if p not in seen:
            seen.add(p)
            if p not in sys.path:
                sys.path.insert(0, p)


_ensure_third_party_paths()


def _clean_text(text: str, max_chars: int) -> str:
    s = (text or "").replace("\r", " ").replace("\n", " ")
    s = re.sub(r"\s+", " ", s).strip()
    if max_chars > 0 and len(s) > max_chars:
        s = s[:max_chars].rstrip()
    return s


def _try_ocr(image_path: str, max_chars: int) -> str:
    try:
        from PIL import Image, ImageOps, ImageEnhance
        import pytesseract
    except Exception:
        return ""
    try:
        img = Image.open(image_path).convert("RGB")
        # 轻量预处理：灰度 + 对比度增强，提升截图类文字识别率
        gray = ImageOps.grayscale(img)
        gray = ImageEnhance.Contrast(gray).enhance(1.8)
        # 优先中英混合，失败回退英文
        lang_pref = os.environ.get("SEMANTIC_OCR_LANG", "chi_sim+eng").strip() or "chi_sim+eng"
        langs_to_try = [lang_pref, "eng"]

        # 对截图类文字，尝试多种 psm 与二值化/反色变体
        psms = ["--oem 3 --psm 6", "--oem 3 --psm 11", "--oem 3 --psm 7"]

        # 变体1：对比度增强灰度
        variants: List[Tuple[str, object]] = []
        variants.append(("gray_contrast", gray))

        # 变体2：Otsu 二值化
        try:
            import numpy as np

            arr = np.array(gray)
            # Otsu
            hist, bin_edges = np.histogram(arr.flatten(), bins=256, range=(0, 255))
            total = arr.size
            sum_total = (hist * np.arange(256)).sum()
            sum_b, w_b, w_f, var_max, threshold = 0.0, 0.0, 0.0, 0.0, 0
            for t in range(256):
                w_b += hist[t]
                if w_b == 0:
                    continue
                w_f = total - w_b
                if w_f == 0:
                    break
                sum_b += t * hist[t]
                m_b = sum_b / w_b
                m_f = (sum_total - sum_b) / w_f
                var_between = w_b * w_f * (m_b - m_f) ** 2
                if var_between > var_max:
                    var_max = var_between
                    threshold = t
            bin_img = gray.point(lambda p: 255 if p > threshold else 0)
            variants.append(("otsu_bin", bin_img))
            variants.append(("otsu_inv", ImageOps.invert(bin_img)))
        except Exception:
            # numpy 缺失或 Otsu 失败就跳过
            pass

        for _, var_img in variants:
            for cfg in psms:
                for lang in langs_to_try:
                    try:
                        txt = pytesseract.image_to_string(var_img, lang=lang, config=cfg)
                    except Exception:
                        txt = ""
                    txt = _clean_text(txt, max_chars)
                    if txt:
                        return txt
        return ""
    except Exception:
        return ""


_EASY_READER_CACHE: Dict[str, object] = {}


def _try_easyocr(image_path: str, max_chars: int) -> str:
    try:
        import easyocr  # type: ignore
    except Exception:
        return ""

    try:
        langs_env = os.environ.get("SEMANTIC_OCR_EASY_LANG", "en").strip() or "en"
        langs = [x.strip() for x in langs_env.split(",") if x.strip()]
        key = ",".join(langs)
        reader = _EASY_READER_CACHE.get(key)
        if reader is None:
            reader = easyocr.Reader(langs, gpu=False)
            _EASY_READER_CACHE[key] = reader

        res = reader.readtext(image_path, detail=1, paragraph=True)
        # res: [ [bbox, text, conf], ... ]
        if not res:
            return ""

        # 按 bbox 的 y 坐标从上到下排序，尽量还原段落
        def top_y(item):
            bbox = item[0]
            # bbox[0][1] is top-left y in easyocr's format
            return float(bbox[0][1]) if bbox else 0.0

        res_sorted = sorted(res, key=top_y)
        texts = []
        for item in res_sorted:
            if len(item) < 3:
                continue
            text = item[1] or ""
            conf = item[2]
            if conf is not None and float(conf) < 0.35:
                continue
            t = str(text).strip()
            if t:
                texts.append(t)

        txt = "\n".join(texts)
        txt = _clean_text(txt, max_chars)
        return txt
    except Exception:
        return ""


def _try_blip_caption(image_path: str, max_chars: int) -> str:
    try:
        from transformers import pipeline
    except Exception:
        return ""
    try:
        model_name = os.environ.get(
            "SEMANTIC_BLIP_MODEL", "Salesforce/blip-image-captioning-base"
        ).strip() or "Salesforce/blip-image-captioning-base"
        pipe = pipeline("image-to-text", model=model_name)
        out = pipe(image_path, max_new_tokens=40)
        if not out:
            return ""
        txt = out[0].get("generated_text", "") if isinstance(out[0], dict) else str(out[0])
        return _clean_text(txt, max_chars)
    except Exception:
        return ""


def extract_text_from_image(image_path: str, max_chars: int = 2000) -> str:
    """兼容旧接口：仅返回文字。"""
    text, _ = extract_text_from_image_with_backend(image_path, max_chars)
    return text


def extract_text_from_image_with_backend(image_path: str, max_chars: int = 2000):
    """返回 (text, backend)，backend in {pytesseract, blip, empty}"""
    image_path = (image_path or "").strip()
    if not image_path or not os.path.isfile(image_path):
        return "", "empty"

    m = max(64, int(max_chars))
    txt = _try_ocr(image_path, m)
    if txt:
        return txt, "pytesseract"

    # OCR失败时，用易读OCR（easyocr）做深度学习回退
    txt = _try_easyocr(image_path, m)
    if txt:
        return txt, "easyocr"

    txt = _try_blip_caption(image_path, m)
    if txt:
        return txt, "blip"
    return "", "empty"

