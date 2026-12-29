#!/usr/bin/env python3
"""把界面文案里的品牌名 Arbor 换成 我的电脑 / My Computer（只改值，不改 key），并补一份 en.lproj。"""
import os, re, sys, glob

RES = sys.argv[1] if len(sys.argv) > 1 else "Arbor/Resources"
EN_NAME = "My Computer"
ZH_NAME = "我的电脑"
LINE = re.compile(r'^("(?:[^"\\]|\\.)*")\s*=\s*("(?:[^"\\]|\\.)*");\s*$')

def brand_sub(value_text: str, name: str) -> str:
    # 只替换作为独立品牌词出现的 Arbor，不碰 arbor.xxx 域名、路径、标识符
    out = re.sub(r'(?<![\w./@\-])Arbor(?![\w./@\-])', name, value_text)
    if name == ZH_NAME:
        # 中文里不留西文式的空格：关于 我的电脑 → 关于我的电脑
        out = re.sub(r'(?<=[\u4e00-\u9fff\u3000-\u303f]) ' + ZH_NAME, ZH_NAME, out)
        out = re.sub(ZH_NAME + r' (?=[\u4e00-\u9fff])', ZH_NAME, out)
    return out

def localized_name(lproj: str) -> str:
    return ZH_NAME if lproj.startswith("zh") else EN_NAME

changed_files = 0
changed_lines = 0
base_keys = []

for lproj_dir in sorted(glob.glob(os.path.join(RES, "*.lproj"))):
    lproj = os.path.basename(lproj_dir)[:-6]
    path = os.path.join(lproj_dir, "Localizable.strings")
    if not os.path.exists(path):
        continue
    name = localized_name(lproj)
    out, dirty = [], 0
    with open(path, encoding="utf-8") as f:
        for line in f:
            m = LINE.match(line.rstrip("\n"))
            if m:
                key, val = m.group(1), m.group(2)
                if lproj == "zh-Hans":
                    base_keys.append(key)
                new_val = brand_sub(val, name)
                if new_val != val:
                    dirty += 1
                out.append(f"{key} = {new_val};\n")
            else:
                out.append(line)
    if dirty:
        with open(path, "w", encoding="utf-8") as f:
            f.writelines(out)
        changed_files += 1
        changed_lines += dirty

# 英文（开发语言）原本直接回退到 key，这里补一份 en.lproj，让英文界面显示 My Computer
en_dir = os.path.join(RES, "en.lproj")
os.makedirs(en_dir, exist_ok=True)
en_lines, en_dirty = [], 0
for key in base_keys:
    bare = key[1:-1]
    new = brand_sub(bare, EN_NAME)
    if new != bare:
        en_dirty += 1
    en_lines.append(f"{key} = \"{new}\";\n")
with open(os.path.join(en_dir, "Localizable.strings"), "w", encoding="utf-8") as f:
    f.writelines(en_lines)

print(f"strings 改写: {changed_files} 个文件 / {changed_lines} 行; en.lproj: {len(en_lines)} 条 (含品牌 {en_dirty} 条)")
