from pathlib import Path
import re, textwrap, subprocess
root=Path(__file__).resolve().parents[1]
out=root/'build';out.mkdir(exist_ok=True)
source=(root/'HandCube/MediaPageScripts.swift').read_text()
for name,script in re.findall(r'static let (\w+) = """\n(.*?)\n    """',source,re.S):
 path=out/('media-'+name+'.js');path.write_text(textwrap.dedent(script));subprocess.run(['node','--check',str(path)],check=True)
source=(root/'HandCube/InlineWeb.swift').read_text()
script=re.search(r'let script="""\n(.*?)\n        """',source,re.S)[1]
path=out/'inline-media-check.js';path.write_text(textwrap.dedent(script));subprocess.run(['node','--check',str(path)],check=True)
print('Media page JavaScript syntax passed')
