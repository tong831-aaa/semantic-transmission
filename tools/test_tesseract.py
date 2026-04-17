from __future__ import annotations

import sys


def main() -> None:
    if len(sys.argv) < 2:
        print("Usage: python test_tesseract.py <image_path>")
        sys.exit(2)

    img_path = sys.argv[1]
    import pytesseract

    try:
        print("tesseract_version=", pytesseract.get_tesseract_version())
    except Exception as e:
        print("tesseract_version_error=", repr(e))
        # 继续尝试 OCR

    from PIL import Image
    img = Image.open(img_path)

    # 尽量用最基础配置直接测
    try:
        txt = pytesseract.image_to_string(img, lang="eng")
        print("txt=", repr(txt[:800]))
    except Exception as e:
        print("ocr_error=", repr(e))


if __name__ == "__main__":
    main()

