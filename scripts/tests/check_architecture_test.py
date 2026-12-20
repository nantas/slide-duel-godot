import json
from pathlib import Path
import tempfile
import unittest

from scripts import check_architecture


class CheckArchitectureTest(unittest.TestCase):
    def make_root(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        root = Path(directory.name)
        (root / "game").mkdir()
        return root

    def test_unclassified_game_directory_fails_closed(self):
        root = self.make_root()
        path = root / "game/systems/unknown/item.gd"
        path.parent.mkdir(parents=True)
        path.write_text("extends Node\n")
        self.assertTrue(any("未分类" in item for item in check_architecture.check_layers(root)))

    def test_class_name_and_extends_on_same_line_is_scanned(self):
        root = self.make_root()
        (root / "game/shared").mkdir(parents=True)
        (root / "game/systems/duel").mkdir(parents=True)
        (root / "game/systems/duel/match.gd").write_text("class_name DuelMatch\n")
        source = root / "game/shared/foo.gd"
        source.write_text("class_name SharedFoo extends DuelMatch\n")
        self.assertTrue(any("DuelMatch" in item for item in check_architecture.check_layers(root)))

    def test_inline_gdscript_source_is_scanned(self):
        root = self.make_root()
        (root / "game/shared").mkdir(parents=True)
        (root / "game/systems/duel").mkdir(parents=True)
        (root / "game/systems/duel/match.gd").write_text("extends Node\n")
        scene = root / "game/shared/inline.tscn"
        scene.write_text('[sub_resource type="GDScript" id="1"]\nsource_code = "preload(\\"res://systems/duel/match.gd\\")"\n')
        self.assertTrue(any("systems/duel/match.gd" in item for item in check_architecture.check_layers(root)))

    def test_subprocess_imports_require_timeout_and_popen_annotation(self):
        root = self.make_root()
        scripts = root / "scripts"
        scripts.mkdir()
        (scripts / "bad.py").write_text("import subprocess as sp\nfrom subprocess import run, Popen\nimport os\nrun([])\nsp.check_output([])\nPopen([])\nos.system('x')\n")
        errors = check_architecture.check_subprocess(root)
        self.assertGreaterEqual(len(errors), 4)

    def test_schema_requires_track_surface_list_and_matching_keys(self):
        root = self.make_root()
        schema_path = root / "game/entities/items/physics_catalog.schema.json"
        catalog_path = root / "game/entities/items/physics_catalog.json"
        schema_path.parent.mkdir(parents=True)
        schema = {"schema_version": 1, "track_fields": ["friction"], "material_fields": ["friction"], "part_fields": ["mass"], "membrane_fields": ["lift"]}
        catalog_path.write_text(json.dumps({"track_surfaces": {"deck": {}}}))
        schema_path.write_text(json.dumps(schema))
        errors = check_architecture.check_schema(root)
        self.assertTrue(any("required_track_surfaces" in item for item in errors))


if __name__ == "__main__":
    unittest.main()
