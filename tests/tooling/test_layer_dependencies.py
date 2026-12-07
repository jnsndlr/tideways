"""Exercise the dependency check against small GDScript fixtures."""
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from tools.layer_dependencies import inventory


class LayerDependenciesTest(unittest.TestCase):
    def test_global_names_and_script_paths(self):
        with TemporaryDirectory() as directory:
            root = Path(directory)
            scripts = {
                "world/view.gd": "class_name ModelView",
                "ui/panel.gd": "class_name FleetInspector",
                "world/panel_owner.gd": "var panel: FleetInspector",
                "sim/ui_edge.gd": 'const P = preload("res://scripts/ui/panel.gd")',
                "sim/visual.gd": 'var animator: AnimationPlayer\nvar cam = get_viewport().get_camera_3d()',
                "sim/asset.gd": 'const MODELS = "res://assets/models/%s.glb"',
                "sim/imported.gd": 'var scene = load("sloop.glb").instantiate()',
                "map/asset.gd": 'const ICON = preload("../../assets/textures/icon.png")',
                "sim/clean.gd": 'var r = preload("res://maps/region.tscn").instantiate()\nvar s = Rules.new()',
                "world/parts.gd": "extends RefCounted",
                "sim/rules.gd": "class_name Rules\nvar view: ModelView",
                "map/data.gd": 'extends "../sim/rules.gd"\nconst P = preload("res://scripts/world/parts.gd")',
                "map/layout.gd": 'const P = preload("../world/parts.gd")',
                "map/clean.gd": '# Rules\nvar label = "ModelView"\nvar text = """\nRules\n"""',
            }
            for name, source in scripts.items():
                path = root / "scripts" / name
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text(source)
            self.assertEqual(inventory(root), {
                "scripts/map/data.gd -> scripts/sim/rules.gd",
                "scripts/map/data.gd -> scripts/world/parts.gd",
                "scripts/map/layout.gd -> scripts/world/parts.gd",
                "scripts/sim/rules.gd -> scripts/world/view.gd",
                "scripts/world/panel_owner.gd -> scripts/ui/panel.gd",
                "scripts/sim/ui_edge.gd -> scripts/ui/panel.gd",
                "scripts/sim/visual.gd -> AnimationPlayer",
                "scripts/sim/visual.gd -> get_camera_3d",
                "scripts/sim/asset.gd -> assets/models/%s.glb",
                "scripts/map/asset.gd -> assets/textures/icon.png",
                "scripts/sim/imported.gd -> scripts/sim/sloop.glb",
            })


if __name__ == "__main__":
    unittest.main()
