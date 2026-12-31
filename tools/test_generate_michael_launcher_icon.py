import tempfile
import unittest
from pathlib import Path
from PIL import Image
from generate_michael_launcher_icon import SIZES, generate

class LauncherIconTests(unittest.TestCase):
    def test_all_densities_and_manifest(self):
        with tempfile.TemporaryDirectory() as temporary:
            root=Path(temporary); res=root/"res"; manifest=root/"AndroidManifest.xml"
            manifest.write_text('<manifest><application android:label="Michael"></application></manifest>',encoding="utf-8")
            outputs=generate(res,manifest)
            self.assertEqual(len(outputs),len(SIZES))
            for path in outputs:
                self.assertTrue(path.is_file())
                with Image.open(path) as image:
                    self.assertEqual(image.size,(SIZES[path.parent.name],SIZES[path.parent.name]))
                    self.assertEqual(image.format,"PNG")
            self.assertIn('android:icon="@mipmap/ic_launcher"',manifest.read_text(encoding="utf-8"))

if __name__=="__main__": unittest.main()
