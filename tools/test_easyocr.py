from __future__ import annotations

import sys


def main() -> None:
    if len(sys.argv) < 2:
        print("Usage: python test_easyocr.py <image_path>")
        sys.exit(2)
    img_path = sys.argv[1]

    import easyocr

    reader = easyocr.Reader(["en"], gpu=False)
    res = reader.readtext(img_path, detail=1, paragraph=True)
    print("num=", len(res))
    for item in res[:30]:
        bbox, text, conf = item
        print("conf=", conf, "text=", repr(text))


if __name__ == "__main__":
    main()

