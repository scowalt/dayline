import re
import sys
from pathlib import Path

STATE = re.compile(r"@State\s+(?:private\s+)?var\s+(\w+)[^=\n]*(?:=\s*(\w+))?")
CLASS = re.compile(r"\bclass\s+(\w+)")
HOOK = re.compile(r"\.onScrollGeometryChange\b")


def closure_after(text: str, start: int) -> str:
    action = text.find("action:", start)
    if action == -1:
        return ""
    open_brace = text.find("{", action)
    depth = 0
    for i in range(open_brace, len(text)):
        if text[i] == "{":
            depth += 1
        elif text[i] == "}":
            depth -= 1
            if depth == 0:
                return text[open_brace:i]
    return text[open_brace:]


def violations(path: Path) -> list[str]:
    text = path.read_text()
    classes = set(CLASS.findall(text))
    names = {name for name, value in STATE.findall(text) if value not in classes}
    found = []
    for hook in HOOK.finditer(text):
        body = closure_after(text, hook.end())
        for name in names:
            if re.search(rf"(?<![\w.]){name}(?:\.\w+)*\s*(?:[-+*/]?=)(?!=)", body):
                line = text.count("\n", 0, hook.start()) + 1
                found.append(
                    f"{path}:{line}: onScrollGeometryChange writes @State `{name}` on every scroll frame, "
                    "which re-renders the view and makes scrolling jitter. Keep per-frame scroll values in a "
                    "plain class (see ScrollState in ScheduleView.swift) and only read them where needed."
                )
    return found


def main(paths: list[str]) -> int:
    files = [Path(p) for p in paths] or [p for p in Path(".").glob("**/*.swift") if ".build" not in p.parts and "xtool" not in p.parts]
    found = [v for f in files if f.suffix == ".swift" for v in violations(f)]
    print("\n".join(found) or f"Scroll policy: {len(files)} files checked; 0 violations.")
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
