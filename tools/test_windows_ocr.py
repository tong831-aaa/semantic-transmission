from __future__ import annotations

import asyncio
import sys


async def main_async(img_path: str) -> None:
    from winrt.windows.media.ocr import OcrEngine
    from winrt.windows.storage import StorageFile

    # 语言：英文尝试 en-US；如果失败用默认引擎
    engine = None
    try:
        engine = OcrEngine.try_create_from_language("en-US")
    except Exception:
        engine = None
    if engine is None:
        engine = OcrEngine.try_create_from_language("en")
    if engine is None:
        engine = OcrEngine.get_default_ocr_engine()

    file = await StorageFile.get_file_from_path_async(img_path)
    result = await engine.recognize_async(file)
    txt = result.text if result else ""
    print("txt=", repr(txt[:2000]))


def main() -> None:
    if len(sys.argv) < 2:
        print("Usage: python test_windows_ocr.py <image_path>")
        sys.exit(2)
    img_path = sys.argv[1]
    asyncio.run(main_async(img_path))


if __name__ == "__main__":
    main()

