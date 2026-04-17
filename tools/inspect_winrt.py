from __future__ import annotations

import importlib
import pkgutil


def try_import(name: str) -> None:
    try:
        importlib.import_module(name)
        print("OK:", name)
    except Exception as e:
        print("ERR:", name, "->", repr(e))


def main() -> None:
    try_import("winrt")
    import winrt  # type: ignore
    print("winrt file:", getattr(winrt, "__file__", None))
    if hasattr(winrt, "__path__"):
        print("winrt path:", winrt.__path__)
        mods = [m.name for m in pkgutil.iter_modules(winrt.__path__)]
        print("submodules under winrt:", mods[:50])
    try_import("winrt.windows")
    try_import("winrt.runtime")
    try_import("winrt.weblanguages")


if __name__ == "__main__":
    main()

