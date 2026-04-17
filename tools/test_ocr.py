from __future__ import annotations

import sys
from pathlib import Path


def main() -> None:
    if len(sys.argv) < 2:
        print("Usage: python test_ocr.py <image_path>")
        sys.exit(2)

    img_path = sys.argv[1]
    # 运行时确保能导入项目根目录下的 python_semantic
    root = Path(__file__).resolve().parents[1]
    if str(root) not in sys.path:
        sys.path.insert(0, str(root))

    from python_semantic.image_ocr import extract_text_from_image_with_backend

    txt, backend = extract_text_from_image_with_backend(img_path, 800)
    print("backend=", backend)
    print("txt=", txt)


if __name__ == "__main__":
    main()

