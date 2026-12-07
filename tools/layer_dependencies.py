"""Check direct project-script dependencies and presentation dependencies across project layers."""
import posixpath
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BASELINE = ROOT / "tools/layer_dependencies.txt"
FORBIDDEN = {"map": {"sim", "world", "ui"}, "sim": {"world", "ui"}, "world": {"ui"}}
ART_FOLDERS = ("assets/models", "assets/textures", "assets/audio")
ART_EXTENSIONS = {".glb", ".gltf", ".png", ".jpg", ".svg", ".gdshader", ".ogg", ".mp3", ".wav"}
VISUAL_APIS = {"AnimationPlayer", "Camera3D", "MeshInstance3D", "get_camera_3d"}
# Keep strings intact so class names inside labels and comments are ignored.
TOKEN = re.compile(r"""\#[^\n]*|'''[\s\S]*?'''|""" + '"""[\\s\\S]*?"""' +
                   r"""|"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|[A-Za-z_]\w*|[^\s]""")


def resource_path(source, tokens, index):
    literal = tokens[index][1:-1]
    if literal.startswith("res://"):
        return posixpath.normpath(literal[6:])
    reference = tokens[max(0, index - 2):index] in (["preload", "("], ["load", "("], ["exists", "("])
    if reference or literal.startswith(("./", "../")) or tokens[index - 1:index] == ["extends"]:
        return posixpath.normpath(posixpath.join(posixpath.dirname(source), literal))
    return None


def is_art(path):
    return bool(path) and (
        posixpath.splitext(path)[1].lower() in ART_EXTENSIONS or
        any(path == folder or path.startswith(folder + "/") for folder in ART_FOLDERS)
    )


def inventory(root):
    sources = {}
    classes = {}
    for path in sorted((root / "scripts").rglob("*.gd")):
        name = path.relative_to(root).as_posix()
        tokens = [t for t in TOKEN.findall(path.read_text()) if not t.startswith("#")]
        sources[name] = tokens
        for i, token in enumerate(tokens[:-1]):
            if token == "class_name":
                classes[tokens[i + 1]] = name
    edges = set()
    for source, tokens in sources.items():
        layer = source.split("/")[1]
        forbidden = FORBIDDEN.get(layer, set())
        if not forbidden:
            continue
        for i, token in enumerate(tokens):
            target = classes.get(token)
            if layer in {"map", "sim"} and token in VISUAL_APIS:
                edges.add(f"{source} -> {token}")
            if token[:1] in ('"', "'"):
                target = resource_path(source, tokens, i)
                if layer in {"map", "sim"} and is_art(target):
                    edges.add(f"{source} -> {target}")
            if target in sources and target.split("/")[1] in forbidden:
                edges.add(f"{source} -> {target}")
    return edges


def main():
    edges = inventory(ROOT)
    allowed = set(BASELINE.read_text().splitlines())
    for edge in sorted(edges - allowed):
        print(f"New forbidden dependency: {edge}")
    for edge in sorted(allowed - edges):
        print(f"Remove retired dependency from baseline: {edge}")
    print(f"{len(edges)} direct layer dependencies")
    return int(edges != allowed)


if __name__ == "__main__":
    sys.exit(main())
