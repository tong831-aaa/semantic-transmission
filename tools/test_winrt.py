from __future__ import annotations

def main() -> None:
    try:
        import winrt  # noqa: F401
        print("winrt import OK")
    except Exception as e:
        print("winrt import error:", repr(e))

if __name__ == "__main__":
    main()

