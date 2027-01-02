#!/usr/bin/env python3
"""Change the app's visible name: tools/rebrand.py OLD NEW   (for example: Sill Ledge)

Covers menus, settings, alerts, translations and the built app's file name.
The Xcode target, Swift module, bundle ID and URL schemes stay as they are, so
permissions, settings and scripts keep working. After merging upstream changes,
run it again with OLD set to Rectangle.
"""
import pathlib, re, sys

old, new = sys.argv[1:3]
root = pathlib.Path(__file__).resolve().parent.parent
word = re.compile(r"(?<![A-Za-z.])" + re.escape(old) + r"(?![A-Za-z]|\.[A-Z])")
# Lines naming something other than this app.
keep = ("Logger.", "DispatchQueue", "appendingPathComponent", "currentDefaults", "title = \"Rectangle\"")

def rewrite(path, change):
    before = path.read_text(encoding="utf-8")
    after = change(before)
    if after != before:
        path.write_text(after, encoding="utf-8")
        print(path.relative_to(root))

def swift(text):
    def line(l):
        if l.lstrip().startswith("//") or any(k in l for k in keep):
            return l
        return re.sub(r'"(?:[^"\\]|\\.)*"', lambda m: word.sub(new, m[0]), l)
    return "\n".join(map(line, text.split("\n")))

app = root / "Rectangle"
for p in app.rglob("*.swift"): rewrite(p, swift)
for p in app.rglob("*.xcstrings"): rewrite(p, lambda t: word.sub(new, t))
for p in app.rglob("*.storyboard"):
    rewrite(p, lambda t: re.sub(r'\btitle="[^"]*"', lambda m: word.sub(new, m[0]), t))
rewrite(root / "Rectangle.xcodeproj/project.pbxproj",
        lambda t: t.replace(f"PRODUCT_NAME = {old};", f"PRODUCT_NAME = {new};")
                   .replace(f"{old}.app", f"{new}.app").replace(f"MacOS/{old}\"", f"MacOS/{new}\""))
rewrite(root / "Rectangle.xcodeproj/xcshareddata/xcschemes/Rectangle.xcscheme",
        lambda t: t.replace(f"{old}.app", f"{new}.app"))
rewrite(root / ".github/workflows/build.yml",
        lambda t: t.replace(f'"{old}.app"', f'"{new}.app"').replace(f'"{old}.dmg"', f'"{new}.dmg"')
                   .replace(f'DMG_NAME: "{old}"', f'DMG_NAME: "{new}"'))
